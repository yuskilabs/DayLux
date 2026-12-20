import Foundation
import AppKit
import Security

/// Instala sola las versiones nuevas de BrilloSolar que aparezcan en ~/Downloads/Apps/BrilloSolar-build.
/// Solo acepta apps firmadas con el mismo certificado que la versión en marcha.
final class AutoUpdater {
    static let shared = AutoUpdater()
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads/Apps/BrilloSolar-build")

    /// Mensaje para el panel (se llama en el hilo principal).
    var onStatus: ((String) -> Void)?

    private let queue = DispatchQueue(label: "brillosolar.autoupdate")
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var pending = false
    private var busy = false
    private var rejected = Set<String>()   // zips ya descartados (nombre + fecha)

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func setEnabled(_ on: Bool) {
        source?.cancel(); source = nil
        timer?.invalidate(); timer = nil
        guard on else { status("Desactivada"); return }
        watchFolder()
        // Respaldo: por si la carpeta aún no existía o macOS no avisa del cambio.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.source == nil { self.watchFolder() }
            self.scheduleCheck()
        }
        status("Esperando versiones nuevas")
        scheduleCheck()
    }

    private func watchFolder() {
        let fd = open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else {
            Log.write("autoinstalación: no se puede abrir \(Self.folder.path) (errno \(errno))")
            return
        }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend], queue: queue)
        s.setEventHandler { [weak self] in self?.scheduleCheck() }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
        Log.write("autoinstalación: vigilando \(Self.folder.path)")
    }

    private func scheduleCheck() {
        queue.async {
            guard !self.pending, !self.busy else { return }
            self.pending = true
            self.queue.asyncAfter(deadline: .now() + 3) {
                self.pending = false
                self.check()
            }
        }
    }

    private func status(_ s: String) {
        DispatchQueue.main.async { self.onStatus?(s) }
    }

    // MARK: Comprobación (en la cola propia)

    private func check() {
        guard !busy else { return }
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: Self.folder.path) else {
            status("No puedo leer la carpeta: revisa el permiso de Descargas")
            return
        }
        let zips = names.compactMap { name -> (String, String)? in
            guard name.hasPrefix("BrilloSolar_v"), name.hasSuffix(".zip") else { return nil }
            let v = String(name.dropFirst("BrilloSolar_v".count).dropLast(".zip".count))
            return (name, v)
        }
        cleanOldZips(zips)
        guard let newest = zips.max(by: { Self.compare($0.1, $1.1) < 0 }),
              Self.compare(newest.1, currentVersion) > 0 else { return }

        let zip = Self.folder.appendingPathComponent(newest.0)
        let key = "\(newest.0) \((try? fm.attributesOfItem(atPath: zip.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        guard !rejected.contains(key) else { return }

        busy = true
        defer { busy = false }
        Log.write("autoinstalación: encontrada \(newest.0) (instalada \(currentVersion))")
        status("Preparando la versión \(newest.1)…")

        // Espera a que termine de copiarse.
        var last: Int = -1
        for _ in 0..<30 {
            let size = (try? fm.attributesOfItem(atPath: zip.path)[.size] as? Int) ?? 0
            if size > 0 && size == last { break }
            last = size
            Thread.sleep(forTimeInterval: 2)
        }

        let tmp = fm.temporaryDirectory.appendingPathComponent("BrilloSolar-update-\(UUID().uuidString)")
        try? fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let app = tmp.appendingPathComponent("BrilloSolar.app")
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, tmp.path]) == 0, fm.fileExists(atPath: app.path) else {
            reject(key, tmp, "no se pudo descomprimir \(newest.0)")
            return
        }
        guard Self.sameSigner(app) else {
            reject(key, tmp, "\(newest.0) no está firmada con el mismo certificado; no la instalo")
            return
        }
        let newVersion = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        guard Self.compare(newVersion, currentVersion) > 0 else {
            reject(key, tmp, "\(newest.0) contiene la versión \(newVersion), que no es más nueva")
            return
        }

        Log.write("autoinstalación: firma correcta, instalando \(newVersion)")
        status("Instalando la versión \(newVersion)…")
        install(app: app, tmp: tmp)
    }

    /// Deja solo el zip de la versión instalada y el de la anterior; borra los más antiguos.
    private func cleanOldZips(_ zips: [(String, String)]) {
        let older = zips.filter { Self.compare($0.1, currentVersion) < 0 }
            .sorted { Self.compare($0.1, $1.1) > 0 }
        for (name, _) in older.dropFirst() {
            do {
                try FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name))
                Log.write("autoinstalación: borrado \(name) (antiguo)")
            } catch {
                Log.write("autoinstalación: no se pudo borrar \(name) (\(error.localizedDescription))")
            }
        }
    }

    private func reject(_ key: String, _ tmp: URL, _ why: String) {
        rejected.insert(key)
        try? FileManager.default.removeItem(at: tmp)
        Log.write("autoinstalación: \(why)")
        status("Descartada: \(why)")
    }

    /// Un script aparte cierra esta app, copia la nueva a Aplicaciones y la abre.
    private func install(app: URL, tmp: URL) {
        let script = tmp.appendingPathComponent("instalar.sh")
        let body = """
        #!/bin/bash
        # $1 = carpeta de registro, $2 = app nueva, $3 = carpeta temporal
        {
          echo "== $(date) (autoinstalación)"
          sleep 2
          pkill -x BrilloSolar && sleep 1
          rm -rf /Applications/BrilloSolar.app
          ditto "$2" /Applications/BrilloSolar.app && echo "COPIADO_OK"
          xattr -dr com.apple.quarantine /Applications/BrilloSolar.app 2>/dev/null
          codesign --verify /Applications/BrilloSolar.app && echo "FIRMA_OK"
          touch /Applications/BrilloSolar.app
          open /Applications/BrilloSolar.app
          rm -rf "$3"
          echo "== FIN"
        } > "$1/install.log" 2>&1
        """
        do { try body.write(to: script, atomically: true, encoding: .utf8) } catch {
            Log.write("autoinstalación: no se pudo escribir el script (\(error))")
            return
        }
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let cmd = "nohup /bin/bash \(q(script.path)) \(q(Self.folder.path)) \(q(app.path)) \(q(tmp.path)) >/dev/null 2>&1 &"
        _ = run("/bin/bash", ["-c", cmd])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
    }

    // MARK: Utilidades

    @discardableResult
    private func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Comprueba que la app nueva cumple el requisito designado de la que está en marcha
    /// (mismo identificador y mismo certificado raíz).
    static func sameSigner(_ app: URL) -> Bool {
        var me: SecCode?
        var meStatic: SecStaticCode?
        var req: SecRequirement?
        var other: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &req) == errSecSuccess, let req,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other
        else { return false }
        return SecStaticCodeCheckValidity(other, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), req) == errSecSuccess
    }

    /// Compara versiones tipo 1.2.3 (devuelve -1, 0 o 1).
    static func compare(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }
}

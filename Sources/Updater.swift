import AppKit
import Security

/// Busca versiones nuevas en la rama «app» del repositorio de GitHub y, si se pide, las instala.
/// Solo acepta apps firmadas con el mismo certificado que la que está en marcha.
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable {
        case idle, checking, upToDate, installing
        case available(String)
        case failed(String)
    }

    @Published private(set) var state = State.idle
    /// Buscar sola: al abrir DayLux y cada 6 horas.
    @Published var automatic: Bool {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "checkUpdates")
            if automatic { check() }
        }
    }

    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    private static let base = "https://raw.githubusercontent.com/yuskilabs/DayLux/app/"
    private var lastCheck = Date.distantPast
    private var timer: Timer?

    private struct Failure: Error { let text: String }

    private init() {
        automatic = UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.checkIfDue(6 * 3600) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.checkIfDue(6 * 3600) }
    }

    /// Comprueba solo si está activada la búsqueda y ha pasado ese tiempo desde la última.
    func checkIfDue(_ interval: TimeInterval) {
        guard automatic, Date().timeIntervalSince(lastCheck) >= interval else { return }
        check()
    }

    /// `manual`: la ha pedido el usuario, así que también se avisa si falla.
    func check(manual: Bool = false) {
        guard state != .checking, state != .installing else { return }
        lastCheck = Date()
        let previous = state
        state = .checking
        fetch("VERSION.txt") { result in
            switch result {
            case .success(let data):
                guard let v = Self.version(in: String(decoding: data, as: UTF8.self)) else {
                    self.state = manual ? .failed("GitHub ha dado una respuesta no válida.") : previous
                    return
                }
                let newer = Self.compare(v, self.current) > 0
                if newer && previous != .available(v) { Log.write("actualización: disponible la \(v)") }
                self.state = newer ? .available(v) : .upToDate
            case .failure(let error):
                Log.write("actualización: no se ha podido consultar GitHub (\(error.localizedDescription))")
                self.state = manual ? .failed("No se ha podido consultar GitHub: \(error.localizedDescription)") : previous
            }
        }
    }

    /// Descarga la versión nueva, comprueba su firma, sustituye la app y la vuelve a abrir.
    func install() {
        guard case .available(let version) = state else { return }
        state = .installing
        Log.write("actualización: descargando la \(version)")
        fetch("DayLux_v\(version).zip") { result in
            switch result {
            case .failure(let error): self.fail("No se ha podido descargar: \(error.localizedDescription)")
            case .success(let zip):
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try self.replaceApp(with: zip)
                        DispatchQueue.main.async { NSApp.terminate(nil) }
                    } catch {
                        let text = (error as? Failure)?.text ?? error.localizedDescription
                        DispatchQueue.main.async { self.fail(text) }
                    }
                }
            }
        }
    }

    private func fail(_ text: String) {
        Log.write("actualización: \(text)")
        state = .failed(text)
    }

    /// El resultado llega en el hilo principal.
    private func fetch(_ file: String, completion: @escaping (Result<Data, Error>) -> Void) {
        guard let url = URL(string: Self.base + file) else { return }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        URLSession.shared.dataTask(with: request) { data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                if let data, code == 200 { completion(.success(data)) }
                else { completion(.failure(error ?? URLError(.badServerResponse))) }
            }
        }.resume()
    }

    private func replaceApp(with zip: Data) throws {
        let fm = FileManager.default
        let app = Bundle.main.bundleURL
        guard !app.path.contains("/AppTranslocation/") else {
            throw Failure(text: "Mueve antes DayLux a la carpeta Aplicaciones.")
        }
        // Carpeta temporal en el mismo disco que la app: así se sustituye con un simple cambio de nombre.
        let tmp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        var done = false
        defer { if !done { try? fm.removeItem(at: tmp) } }

        let file = tmp.appendingPathComponent("DayLux.zip")
        try zip.write(to: file)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", file.path, tmp.path]
        try unzip.run()
        unzip.waitUntilExit()
        let new = tmp.appendingPathComponent("DayLux.app")
        guard unzip.terminationStatus == 0, fm.fileExists(atPath: new.path) else {
            throw Failure(text: "El archivo descargado está dañado.")
        }
        guard Self.sameSigner(new) else {
            throw Failure(text: "La versión descargada no lleva la firma de Yuskilabs. No se ha instalado.")
        }
        let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist"))
        let version = info?["CFBundleShortVersionString"] as? String ?? "0"
        guard Self.compare(version, current) > 0 else {
            throw Failure(text: "El archivo descargado no es una versión más nueva.")
        }

        let old = tmp.appendingPathComponent("anterior.app")
        try fm.moveItem(at: app, to: old)
        do {
            try fm.moveItem(at: new, to: app)
            // Espera a que se cierre esta app, abre la nueva y borra la carpeta temporal.
            let open = Process()
            open.executableURL = URL(fileURLWithPath: "/bin/sh")
            open.arguments = ["-c", "for i in $(seq 100); do kill -0 \"$1\" 2>/dev/null || break; sleep 0.1; done; open \"$2\"; rm -rf \"$3\"",
                              "sh", String(getpid()), app.path, tmp.path]
            try open.run()
        } catch {
            try? fm.removeItem(at: app)
            try fm.moveItem(at: old, to: app)
            throw error
        }
        done = true
        Log.write("actualización: instalada la \(version); se reinicia DayLux")
    }

    // MARK: Utilidades

    /// La app cumple el requisito de firma de la que está en marcha (mismo identificador y mismo certificado).
    private static func sameSigner(_ app: URL) -> Bool {
        var me: SecCode?
        var meStatic: SecStaticCode?
        var requirement: SecRequirement?
        var other: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other
        else { return false }
        return SecStaticCodeCheckValidity(other, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), requirement) == errSecSuccess
    }

    /// Saca «2.5.0» de «DayLux v2.5.0 · commit …».
    static func version(in text: String) -> String? {
        text.range(of: #"(?<=v)\d+(\.\d+)+"#, options: .regularExpression).map { String(text[$0]) }
    }

    /// Compara versiones tipo 1.2.3 (negativo, 0 o positivo).
    static func compare(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l - r }
        }
        return 0
    }
}

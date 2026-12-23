import Foundation
import IOKit

/// Comunicación DDC/CI de bajo nivel (Apple Silicon, puerto Thunderbolt/USB-C/DisplayPort).
enum DDC {
    static let chipAddress: UInt32 = 0x37
    static let dataAddress: UInt32 = 0x51
    static let vcpBrightness: UInt8 = 0x10

    /// Servicios AV de todas las pantallas externas conectadas.
    static func externalServices() -> [IOAVService] {
        var result: [IOAVService] = []
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            guard loc == "External" else { continue }
            if let svc = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) {
                result.append(svc)
            }
        }
        return result
    }

    private static func checksum(_ initial: UInt8, _ bytes: ArraySlice<UInt8>) -> UInt8 {
        bytes.reduce(initial, ^)
    }

    private static func send(_ service: IOAVService, _ packet: [UInt8]) -> Bool {
        var buf = packet
        let r = buf.withUnsafeMutableBytes { ptr -> IOReturn in
            IOAVServiceWriteI2C(service, chipAddress, dataAddress, ptr.baseAddress!, UInt32(ptr.count))
        }
        return r == kIOReturnSuccess
    }

    /// Escribe un valor VCP (p. ej. 0x10 = brillo).
    @discardableResult
    static func write(_ service: IOAVService, vcp: UInt8, value: UInt16) -> Bool {
        var packet: [UInt8] = [0x84, 0x03, vcp, UInt8(value >> 8), UInt8(value & 0xFF)]
        packet.append(checksum(0x6E ^ 0x51, packet[...]))
        var ok = false
        for _ in 0..<2 {            // dos ciclos de escritura, como hace MonitorControl
            usleep(10_000)
            if send(service, packet) { ok = true }
        }
        return ok
    }

    /// Lee un valor VCP. Devuelve (actual, máximo) o nil si el monitor no responde.
    static func read(_ service: IOAVService, vcp: UInt8) -> (current: Int, max: Int)? {
        var packet: [UInt8] = [0x82, 0x01, vcp]
        packet.append(checksum(0x6E ^ 0x51, packet[...]))
        for _ in 0..<4 {
            usleep(10_000)
            guard send(service, packet) else { usleep(20_000); continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 11)
            let r = reply.withUnsafeMutableBytes { ptr -> IOReturn in
                IOAVServiceReadI2C(service, chipAddress, 0, ptr.baseAddress!, UInt32(ptr.count))
            }
            if r == kIOReturnSuccess,
               reply[10] == checksum(0x50, reply[0..<10]),
               reply[4] == vcp, reply[3] == 0 {
                let maxV = Int(reply[6]) << 8 | Int(reply[7])
                let cur = Int(reply[8]) << 8 | Int(reply[9])
                return (cur, maxV)
            }
            usleep(20_000)
        }
        return nil
    }
}

/// Envía el brillo al monitor en un hilo aparte, con transición suave opcional.
/// Trabaja en unidades DDC (0-rawMax; 0-400 en el PA32QCV), así que cada paso es 1/4 de punto.
final class DisplayController {
    private let queue = DispatchQueue(label: "daylux.ddc", qos: .userInitiated)
    private let lock = NSLock()
    private var services: [IOAVService] = []
    private var current: Int?          // último valor escrito, en unidades DDC
    private var target: Int?
    private var smooth = false
    private var running = false
    private var rawMax = 400           // escala DDC del monitor (PA32QCV: 400)
    private var readable = false       // el monitor respondió a la lectura al buscarlo
    private var confirmed = false      // el monitor ha devuelto alguna vez el valor que se le escribió
    private var generation = 0         // cuenta las peticiones de brillo
    /// Resultado de cada tanda de escrituras (true si al menos un monitor la aceptó). Se llama en el hilo principal.
    var onWriteResult: ((Bool) -> Void)?

    func setRawMax(_ v: Int) {
        lock.lock(); rawMax = min(65535, max(1, v)); current = nil; confirmed = false; lock.unlock()
    }

    /// Valor DDC que corresponde a un brillo 0-100.
    func raw(for value: Double) -> Int {
        lock.lock(); let scale = rawMax; lock.unlock()
        return Int((min(100, max(0, value)) / 100 * Double(scale)).rounded())
    }

    /// Busca monitores externos. completion(encontrado, brillo actual 0-100, máximo informado por el monitor)
    func discover(completion: @escaping (Bool, Int?, Int?) -> Void) {
        queue.async {
            let all = DDC.externalServices()
            var responding: [IOAVService] = []
            var reading: (current: Int, max: Int)?
            for s in all {
                if let r = DDC.read(s, vcp: DDC.vcpBrightness) {
                    responding.append(s)
                    if reading == nil { reading = r }
                }
            }
            self.lock.lock()
            // Si ninguno responde a la lectura, probamos a escribir igualmente en todos.
            self.services = responding.isEmpty ? all : responding
            self.readable = !responding.isEmpty
            self.confirmed = false
            let scale = self.rawMax
            if let r = reading { self.current = min(scale, max(0, r.current)) }
            let cur = self.current.map { Int((Double($0) / Double(scale) * 100).rounded()) }
            self.lock.unlock()
            DispatchQueue.main.async { completion(!all.isEmpty, reading == nil ? nil : cur, reading?.max) }
        }
    }

    /// Comprueba si el monitor sigue respondiendo por DDC (lee el brillo).
    /// Si el monitor nunca respondió a la lectura, no se puede comprobar así y se da por bueno.
    func check(completion: @escaping (Bool) -> Void) {
        queue.async {
            self.lock.lock(); let svcs = self.services; let canRead = self.readable; self.lock.unlock()
            let ok: Bool
            if svcs.isEmpty { ok = false }
            else if !canRead { ok = true }
            else { ok = svcs.contains { DDC.read($0, vcp: DDC.vcpBrightness) != nil } }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    /// Mira si el brillo ha cambiado fuera de DayLux (botones del monitor). onChange recibe el valor nuevo (0-100).
    /// Solo cuenta si antes el monitor devolvía lo que se le escribía: así, un modo del monitor que
    /// ignore el brillo no se confunde con un cambio hecho a mano. `completion` se llama siempre al terminar, en el hilo principal.
    func pollExternalChange(onChange: @escaping (Double) -> Void, completion: @escaping () -> Void) {
        queue.async {
            defer { DispatchQueue.main.async(execute: completion) }
            self.lock.lock()
            let idle = !self.running, svc = self.readable ? self.services.first : nil
            let written = self.current, scale = self.rawMax, wasConfirmed = self.confirmed, gen = self.generation
            self.lock.unlock()
            guard idle, let svc, let written, let first = DDC.read(svc, vcp: DDC.vcpBrightness)?.current else { return }
            let tolerance = max(1, scale / 100)
            if abs(first - written) < tolerance {
                self.lock.lock(); self.confirmed = true; self.lock.unlock()
                return
            }
            guard wasConfirmed else { return }
            usleep(300_000)     // si aún se está moviendo, se deja para la próxima vez
            guard let second = DDC.read(svc, vcp: DDC.vcpBrightness)?.current, second == first else { return }
            DispatchQueue.main.async {
                self.lock.lock()
                let valid = self.generation == gen
                if valid { self.current = min(scale, max(0, second)) }
                self.lock.unlock()
                if valid { onChange(min(100, max(0, Double(second) / Double(scale) * 100))) }
            }
        }
    }

    /// Pide un brillo (0-100, con decimales). Si llegan peticiones nuevas mientras se aplica, se usa la última.
    func set(_ value: Double, smooth: Bool) {
        let r = raw(for: value)
        lock.lock()
        target = r
        generation += 1
        self.smooth = smooth
        let start = !running
        running = true
        lock.unlock()
        if start { queue.async { self.loop() } }
    }

    /// Escribe un brillo y espera a que el monitor lo tenga (para el apagado del Mac). Anula lo que estuviera en marcha.
    func setNow(_ value: Double) {
        let r = raw(for: value)
        lock.lock(); target = nil; generation += 1; lock.unlock()
        queue.sync {
            lock.lock(); let svcs = services, canRead = readable; current = r; lock.unlock()
            for s in svcs {
                for _ in 0..<3 {
                    DDC.write(s, vcp: DDC.vcpBrightness, value: UInt16(r))
                    if !canRead || DDC.read(s, vcp: DDC.vcpBrightness)?.current == r { break }
                }
            }
        }
    }

    /// El último brillo escrito está comprobado (o el monitor no admite lectura y no se puede saber).
    var isConfirmed: Bool {
        lock.lock(); defer { lock.unlock() }
        return confirmed || !readable
    }

    /// Lee el brillo recién escrito y, si el monitor no lo tiene, lo repite hasta dos veces.
    /// Se deja en cuanto llega otra petición. Devuelve false si el monitor no aceptó ninguna escritura.
    private func verify(_ value: Int, wrote: Bool) -> Bool {
        var wrote = wrote
        lock.lock(); let svcs = services, canRead = readable, gen = generation, tolerance = max(1, rawMax / 100); lock.unlock()
        for attempt in 0..<3 {
            lock.lock(); let superseded = generation != gen; lock.unlock()
            if superseded { return wrote }
            if attempt > 0 {
                for s in svcs where DDC.write(s, vcp: DDC.vcpBrightness, value: UInt16(value)) { wrote = true }
            }
            if !canRead {
                if wrote { return true }
            } else if let s = svcs.first, let r = DDC.read(s, vcp: DDC.vcpBrightness)?.current, abs(r - value) < tolerance {
                lock.lock(); confirmed = true; lock.unlock()
                return true
            }
        }
        lock.lock(); confirmed = false; lock.unlock()
        return wrote
    }

    private func loop() {
        var step = 1, stepTarget: Int?
        while true {
            lock.lock()
            guard let t = target else { running = false; lock.unlock(); return }
            let cur = current ?? t
            let isSmooth = smooth
            let svcs = services
            lock.unlock()

            // Suave: pasos de una unidad DDC cuando falta poco; más largos en saltos grandes
            // (unas 25 escrituras como mucho, a 50 ms cada una). El paso se fija al empezar cada transición.
            let diff = t - cur
            if stepTarget != t { stepTarget = t; step = max(1, Int((Double(abs(diff)) / 25).rounded(.up))) }
            let next = (isSmooth && abs(diff) > step) ? cur + (diff > 0 ? step : -step) : t
            var wrote = false
            for s in svcs where DDC.write(s, vcp: DDC.vcpBrightness, value: UInt16(max(0, next))) { wrote = true }

            lock.lock()
            current = next
            let finished = next == target
            if finished { target = nil }
            lock.unlock()
            if finished {      // solo cuenta el resultado final: un fallo a mitad de la transición no importa
                let ok = verify(next, wrote: wrote)
                DispatchQueue.main.async { self.onWriteResult?(ok) }
            }
            if isSmooth { usleep(50_000) }
        }
    }
}

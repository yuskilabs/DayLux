import SwiftUI
import AppKit
enum Fake { static var now = Date(); static var scene: SkyScene? ; static var temp = 14.0 }
extension AppDelegate {
    @objc func applicationDidFinishLaunching(_ n: Notification) { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Task { @MainActor in await Shot.run() } } }
}
@MainActor enum Shot {
    static var log = ""
    static let dir = CommandLine.arguments.last!
    static func out(_ s: String) { log += s + "\n"; try? log.write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8) }
    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func shot(_ w: Int, _ name: String) async {
        await wait(0.5)
        try? "\(w) \(name)\n".write(toFile: dir + "/req", atomically: true, encoding: .utf8)
        for _ in 0..<120 where FileManager.default.fileExists(atPath: dir + "/req") { await wait(0.05) }
    }
    static func at(_ h: Double, _ s: SkyScene = SkyScene(), _ t: Double = 14) {
        let e = Engine.shared
        Fake.now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(h * 3600); Fake.scene = s; Fake.temp = t
        e.elevation = Solar.elevation(at: Fake.now, latitude: e.latitude, longitude: e.longitude)
        e.connected = true; e.status = "Conectado por DDC/CI"; e.ddcWarning = nil; e.cloudCover = max(s.low, s.mid, s.high)
        if e.autoMode { e.brightness = e.curveValue(elevation: e.elevation, afternoon: e.isAfternoon(Fake.now)) }
    }
    static func run() async {
        let e = Engine.shared
        e.useSystemLocation = false; e.latitude = 36.7213; e.longitude = -4.4214
        await wait(4)
        out("Open-Meteo real: \(e.cloudStatus) | \(e.skyText) | \(e.skyScene)")
        e.cloudEnabled = true
        e.curve = BrightnessCurve(night: 20, noon: 70, morning: [.init(t: 0.3, value: 57), .init(t: 0.7, value: 66)],
                                  afternoon: [.init(t: 0.35, value: 42), .init(t: 0.6, value: 53), .init(t: 0.82, value: 62)])
        await wait(0.5)
        let bar = NSApp.windows.first { String(describing: type(of: $0)).contains("StatusBar") }
        func find(_ v: NSView?) -> NSButton? { guard let v else { return nil }; if let b = v as? NSButton { return b }; for s in v.subviews { if let b = find(s) { return b } }; return nil }
        let button = find(bar?.contentView)
        func summer(_ on: Bool) {
            let base = on ? Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 21))! : Calendar.current.startOfDay(for: Date())
            e.day = Solar.dayInfo(for: base.addingTimeInterval(43200), latitude: e.latitude, longitude: e.longitude); e.dayStart = base
            e.daySamples = (0...720).map { Solar.elevation(at: base.addingTimeInterval(Double($0) * 120), latitude: e.latitude, longitude: e.longitude) }
            e.noonIndex = Int((e.day.noon!.timeIntervalSince(base) / 120).rounded())
            let w = DayWindow(e); out("ventana: \(w.start * 24) - \(w.end * 24) horas \(w.hours)")
        }
        func hour(_ h: Double, _ s: SkyScene) { at(h, s); Fake.now = e.dayStart.addingTimeInterval(h * 3600); e.elevation = Solar.elevation(at: Fake.now, latitude: e.latitude, longitude: e.longitude); if e.autoMode { e.brightness = e.curveValue(elevation: e.elevation, afternoon: e.isAfternoon(Fake.now)) } }
        summer(false)
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: ap)
            button?.performClick(nil); await wait(1)
            if let p = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("MenuBarExtra") }) {
                let n = p.windowNumber
                if m == "claro" {
                    hour(12, SkyScene(low: 28)); await shot(n, "01-dia")
                    hour(16, SkyScene(low: 95, rain: 2)); await shot(n, "02-lluvia")
                    hour(18, SkyScene(high: 40)); await shot(n, "03-atardecer")
                    summer(true); hour(15, SkyScene(low: 20)); await shot(n, "04-verano"); summer(false)
                    hour(12, SkyScene(low: 28)); await wait(0.3)
                    let f = p.frame, sh = NSScreen.screens[0].frame.height
                    CGWarpMouseCursorPosition(CGPoint(x: f.minX + 200, y: sh - f.minY - 120)); await wait(0.2)
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: f.minX + 235, y: sh - f.minY - 120), mouseButton: .left)?.post(tap: .cghidEventTap)
                    await wait(0.4); await shot(n, "05-raton"); CGWarpMouseCursorPosition(CGPoint(x: 20, y: 700))
                } else {
                    hour(22.6, SkyScene()); await shot(n, "06-noche"); hour(4, SkyScene(low: 45)); await shot(n, "07-madrugada")
                }
                button?.performClick(nil); await wait(0.5)
            } else { out("sin panel") }
            SettingsWindow.shared.navigation.section = .curve; SettingsWindow.shared.show(); hour(m == "claro" ? 12 : 22.6, SkyScene())
            let w = SettingsWindow.shared.window!; await shot(w.windowNumber, "aj-\(m)")
            if m == "claro" {
                func mouse(_ t: NSEvent.EventType, _ x: Double, _ y: Double) {
                    let ev = NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: Double(w.contentView!.frame.height) - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                    w.sendEvent(ev)
                }
                // Gráfica: x desde 208 hasta el borde; y de 52 a 236.
                let win = DayWindow(e), gw = Double(w.contentView!.frame.width) - 208
                func pt(_ h: Double, _ v: Double) -> (Double, Double) { (208 + gw * win.place(h / 24), 52 + 184 * (1 - v / 100)) }
                out("antes: \(e.curve)")
                let a = pt(14.5, 90); mouse(.leftMouseDown, a.0, a.1); await wait(0.1); mouse(.leftMouseUp, a.0, a.1); await wait(0.3)
                out("clic a las 14:30 y 90 %: \(e.curve.afternoon.map { ($0.t, $0.value) }) t esperada \(e.tFor(elevation: Solar.elevation(at: e.dayStart.addingTimeInterval(14.5 * 3600), latitude: e.latitude, longitude: e.longitude)))")
                await shot(w.windowNumber, "aj-punto")
                let b = pt(16, 80); mouse(.leftMouseDown, a.0, a.1); await wait(0.1)
                for k in 1...5 { let q = Double(k) / 5; mouse(.leftMouseDragged, a.0 + (b.0 - a.0) * q, a.1 + (b.1 - a.1) * q); await wait(0.05) }
                mouse(.leftMouseUp, b.0, b.1); await wait(0.3)
                out("arrastrado a las 16:00 y 80 %: \(e.curve.afternoon.map { ($0.t, $0.value) }) t esperada \(e.tFor(elevation: Solar.elevation(at: e.dayStart.addingTimeInterval(16 * 3600), latitude: e.latitude, longitude: e.longitude)))")
                await shot(w.windowNumber, "aj-arrastre")
            }
            SettingsWindow.shared.close(); await wait(0.3)
        }
        out("fin"); exit(0)
    }
}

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
        await wait(0.35)
        try? "\(w) \(name)\n".write(toFile: dir + "/req", atomically: true, encoding: .utf8)
        for _ in 0..<80 where FileManager.default.fileExists(atPath: dir + "/req") { await wait(0.05) }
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
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: ap)
            button?.performClick(nil); await wait(1)
            if let p = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("MenuBarExtra") }) {
                let n = p.windowNumber
                if m == "claro" {
                    let list: [(String, Double, SkyScene, Double)] = [
                        ("01-manana-altas", 9.5, SkyScene(high: 60), 11), ("02-amanecer", 8.6, SkyScene(), 7), ("03-mediodia", 13.3, SkyScene(), 17),
                        ("04-bajas-pocas", 12, SkyScene(low: 25), 16), ("05-bajas", 15, SkyScene(low: 62, high: 30), 15), ("06-medias", 11, SkyScene(mid: 55), 14),
                        ("07-cubierto", 12.5, SkyScene(low: 100), 12), ("08-llovizna", 10.5, SkyScene(low: 85, rain: 0.4), 11), ("09-lluvia", 15, SkyScene(low: 100, mid: 90, rain: 4.5), 10),
                        ("10-tormenta", 16, SkyScene(low: 95, rain: 5, storm: true), 13), ("11-niebla", 9.2, SkyScene(low: 100, fog: true), 6), ("12-nieve", 12, SkyScene(low: 100, snow: 1), 0),
                        ("13-atardecer", 17.9, SkyScene(low: 40, high: 30), 14), ("14-atardecer-medias", 18.0, SkyScene(mid: 60, high: 40), 14), ("15-crepusculo", 18.5, SkyScene(high: 40), 12)]
                    for (name, h, s, t) in list where ["01", "06", "14", "09"].contains(String(name.prefix(2))) { at(h, s, t); await shot(n, name) }
                    e.showPresets = true; Updater.shared.state = .available("2.9.0"); at(9.5, SkyScene(low: 30), 11); await shot(n, "20-atajos-actualizar")
                    e.autoMode = false; e.applyPreset(1); at(9.5, SkyScene(low: 30), 11); e.ddcWarning = "El monitor no responde por DDC/CI."; await shot(n, "21-manual-aviso")
                    e.showPresets = false; Updater.shared.state = .idle; e.autoMode = true; e.manualOffset = 8; at(9.5); await shot(n, "22-ajuste"); e.manualOffset = 0
                    at(9.5, SkyScene(high: 60), 11); await wait(0.3)
                    let f = p.frame, sh = NSScreen.screens[0].frame.height
                    CGWarpMouseCursorPosition(CGPoint(x: f.minX + 200, y: sh - f.minY - 90)); await wait(0.2)
                    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: f.minX + 215, y: sh - f.minY - 90), mouseButton: .left)?.post(tap: .cghidEventTap)
                    await wait(0.4); await shot(n, "23-raton")
                    CGWarpMouseCursorPosition(CGPoint(x: 20, y: 700))
                } else {
                    at(22.6, SkyScene(), 9); await shot(n, "30-noche"); at(23.5, SkyScene(low: 45, high: 30), 9); await shot(n, "31-noche-nubes")
                    at(4, SkyScene(low: 100, rain: 2), 8); await shot(n, "32-noche-lluvia"); at(7.9, SkyScene(high: 50), 7); await shot(n, "33-alba")
                }
                button?.performClick(nil); await wait(0.5)
            } else { out("sin panel") }
            for s in m == "claro" ? [SettingsSection.curve] : [.curve, .clouds, .presets, .about] {
                SettingsWindow.shared.navigation.section = s; SettingsWindow.shared.show(); at(m == "claro" ? 14.2 : 22.6, SkyScene(low: 20))
                await shot(SettingsWindow.shared.window!.windowNumber, "aj-\(m)-\(s)")
            }
            SettingsWindow.shared.close(); await wait(0.3)
        }
        out("fin"); exit(0)
    }
}

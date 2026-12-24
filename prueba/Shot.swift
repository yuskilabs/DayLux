import SwiftUI
import AppKit
enum Fake { static var now = Date(); static var dull = 0.0 }
extension AppDelegate {
    @objc func applicationDidFinishLaunching(_ n: Notification) { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Task { @MainActor in await Shot.run() } } }
}
@MainActor enum Shot {
    static var log = ""
    static let dir = CommandLine.arguments.last!
    static func out(_ s: String) { log += s + "\n"; try? log.write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8) }
    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
    static func shot(_ w: Int, _ name: String) async {
        await wait(0.7)
        try? "\(w) \(name)\n".write(toFile: dir + "/req", atomically: true, encoding: .utf8)
        for _ in 0..<60 where FileManager.default.fileExists(atPath: dir + "/req") { await wait(0.1) }
    }
    static func at(_ h: Double, _ dull: Double = 0, cloud: Double = 15) {
        let e = Engine.shared
        Fake.now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(h * 3600); Fake.dull = dull
        e.elevation = Solar.elevation(at: Fake.now, latitude: e.latitude, longitude: e.longitude)
        e.brightness = e.curveValue(elevation: e.elevation, afternoon: e.isAfternoon(Fake.now))
        e.connected = true; e.status = "Conectado por DDC/CI"; e.ddcWarning = nil; e.cloudCover = cloud
    }
    static func run() async {
        let e = Engine.shared
        UserDefaults.standard.set(false, forKey: "checkUpdates")
        e.useSystemLocation = false; e.latitude = 36.7213; e.longitude = -4.4214; e.cloudEnabled = true
        e.curve = BrightnessCurve(night: 20, noon: 70, morning: [.init(t: 0.3, value: 57), .init(t: 0.7, value: 66)],
                                  afternoon: [.init(t: 0.35, value: 42), .init(t: 0.6, value: 53), .init(t: 0.82, value: 62)])
        await wait(1)
        for w in NSApp.windows { out("\(type(of: w)) \(w.windowNumber) \(w.frame)") }
        let bar = NSApp.windows.first { String(describing: type(of: $0)).contains("StatusBar") }
        func find(_ v: NSView?) -> NSButton? { guard let v else { return nil }; if let b = v as? NSButton { return b }; for s in v.subviews { if let b = find(s) { return b } }; return nil }
        let button = find(bar?.contentView)
        out("boton=\(String(describing: button))")
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: ap)
            at(m == "claro" ? 13.6 : 22.6)
            button?.performClick(nil); await wait(1.5)
            if let p = NSApp.windows.first(where: { $0.isVisible && String(describing: type(of: $0)).contains("MenuBarExtra") }) {
                out("panel \(p.frame) opaco=\(p.isOpaque)")
                at(m == "claro" ? 13.6 : 22.6)
                await shot(p.windowNumber, "\(m)-panel"); await shot(0, "\(m)-pantalla")
                if m == "claro" {
                    for (n, h, d) in [("amanecer", 8.5, 0.0), ("manana", 9.6, 0), ("nublado", 12.0, 1), ("tarde", 16.8, 0), ("atardecer", 18.05, 0), ("crepusculo", 18.6, 0)] {
                        at(h, d, cloud: d > 0 ? 100 : 15); await shot(p.windowNumber, "hora-\(n)")
                    }
                    e.autoMode = false; e.applyPreset(2); at(13.6); e.brightness = 100; e.ddcWarning = "El monitor no responde por DDC/CI."
                    await shot(p.windowNumber, "aviso"); e.autoMode = true; e.manualOffset = 8; at(13.6); await shot(p.windowNumber, "ajuste"); e.manualOffset = 0
                }
                button?.performClick(nil); await wait(0.6)
            } else { out("sin panel: " + NSApp.windows.map { "\(type(of: $0)) \($0.isVisible)" }.joined(separator: ", ")) }
            for s in SettingsSection.allCases {
                SettingsWindow.shared.navigation.section = s; SettingsWindow.shared.show(); at(m == "claro" ? 14.2 : 22.6)
                await shot(SettingsWindow.shared.window!.windowNumber, "\(m)-\(s)")
            }
            SettingsWindow.shared.close(); await wait(0.3)
        }
        out("fin"); exit(0)
    }
}

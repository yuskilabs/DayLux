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
        SettingsWindow.shared.navigation.section = .about; SettingsWindow.shared.show()
        await shot(SettingsWindow.shared.window!.windowNumber, "aj-claro-about")
        NSApp.appearance = NSAppearance(named: .darkAqua); await shot(SettingsWindow.shared.window!.windowNumber, "aj-oscuro-about")
        out("fin"); exit(0)
    }
}

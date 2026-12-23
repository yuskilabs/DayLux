import SwiftUI
import AppKit
@main struct Shot {
    static func main() {
        let dir = CommandLine.arguments[1]
        var log = ""
        func out(_ s: String) { log += s + "\n"; try? log.write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8) }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        let e = Engine.shared
        func pump(_ s: Double) {
            let end = Date().addingTimeInterval(s)
            while Date() < end {
                if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) { app.sendEvent(ev) }
            }
        }
        func check(_ n: String, _ ok: Bool) { out((ok ? "OK   " : "FALLO ") + n + "  brillo=\(e.brightness) offset=\(e.manualOffset)") }
        e.useSystemLocation = false; e.latitude = 36.7213; e.longitude = -4.4214
        pump(2)
        // Lógica del brillo por app
        e.appActivated("com.apple.finder")
        e.autoMode = true; e.manualOffset = 0
        let auto = e.brightness
        e.appRules = [AppRule(bundleID: "com.apple.Safari", name: "Safari", value: 33), AppRule(bundleID: "com.apple.TextEdit", name: "TextEdit", value: 90)]
        check("sin app: curva", e.brightness == auto && e.activeRule == nil)
        e.appActivated("com.apple.Safari"); check("Safari 33", e.brightness == 33)
        e.appActivated(Bundle.main.bundleIdentifier); check("DayLux no cuenta", e.brightness == 33)
        e.appRules[0].value = 40; check("slider en vivo", e.brightness == 40)
        e.userSetBrightness(55); check("cambio pasajero sin offset", e.brightness == 55 && e.manualOffset == 0 && e.appRules[0].value == 40)
        let before = e.curve; e.addCurrentToCurve(); check("no se aprende", e.curve == before)
        e.appActivated("com.apple.TextEdit"); check("de app a app", e.brightness == 90)
        e.appActivated("com.apple.finder"); check("vuelve la curva", abs(e.brightness - e.autoTarget) < 0.01 && e.activeRule == nil)
        e.autoMode = false; e.userSetBrightness(22)
        e.appActivated("com.apple.Safari"); check("manual: Safari", e.brightness == 40)
        e.appActivated("com.apple.finder"); check("manual: vuelve a 22", e.brightness == 22)
        e.appActivated("com.apple.Safari"); e.applyPreset(1); e.appActivated("com.apple.finder"); check("atajo se mantiene", e.brightness == 50 && !e.autoMode)
        e.appActivated("com.apple.Safari"); e.autoMode = true; check("auto dentro de la app no cambia", e.brightness == 50 || e.brightness == 40)
        e.appRules.removeFirst(); check("quitar la app", abs(e.brightness - e.autoTarget) < 0.01 && e.activeRule == nil)
        e.appRules.insert(AppRule(bundleID: "com.apple.Safari", name: "Safari", value: 40), at: 0)
        check("añadir la app actual", e.brightness == 40)

        func shot(_ w: NSWindow, _ name: String) {
            pump(1)
            // La captura la hace la terminal, que sí tiene permiso.
            try? "\(w.windowNumber) \(name)".write(toFile: dir + "/req", atomically: true, encoding: .utf8)
            for _ in 0..<50 where FileManager.default.fileExists(atPath: dir + "/req") { pump(0.1) }
        }
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            app.appearance = NSAppearance(named: ap)
            let h = NSHostingView(rootView: PanelView().environmentObject(e))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: h.fittingSize), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = h; w.center()
            app.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            shot(w, "\(m)-panel"); w.orderOut(nil)
            for s in [SettingsSection.curve, .apps, .about] {
                SettingsWindow.shared.navigation.section = s
                SettingsWindow.shared.show()
                shot(SettingsWindow.shared.window!, "\(m)-\(s)")
            }
            out("activa=\(app.isActive) clave=\(SettingsWindow.shared.window!.isKeyWindow)")
            SettingsWindow.shared.close(); pump(0.3)
        }
        out("fin"); exit(0)
    }
}

import SwiftUI
import AppKit
import Carbon

// Monitor falso para probar sin hardware.
enum Fake { static var value = 200; static var max = 400; static var stuck = false; static var writes = 0 }
extension DDC {
    static func externalServices() -> [IOAVService] { ["falso" as CFString] }
    static func write(_ s: IOAVService, vcp: UInt8, value: UInt16) -> Bool { Fake.writes += 1; if !Fake.stuck { Fake.value = Int(value) }; return true }
    static func read(_ s: IOAVService, vcp: UInt8) -> (current: Int, max: Int)? { (Fake.value, Fake.max) }
}

@main struct Shot {
    static func main() {
        let dir = CommandLine.arguments[1]
        var log = ""
        func out(_ s: String) { log += s + "\n"; try? log.write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8) }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.finishLaunching()
        UserDefaults.standard.set(false, forKey: "checkUpdates")
        let e = Engine.shared
        func pump(_ s: Double) {
            let end = Date().addingTimeInterval(s)
            while Date() < end {
                if let ev = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.05), inMode: .default, dequeue: true) { app.sendEvent(ev) }
            }
        }
        func check(_ n: String, _ ok: Bool) { out((ok ? "OK   " : "FALLO ") + n + "  brillo=\(e.brightness) offset=\(e.manualOffset) monitor=\(Fake.value) vuelve=\(String(describing: e.returnDate))") }
        e.useSystemLocation = false; e.latitude = 36.7213; e.longitude = -4.4214
        e.smoothTransitions = false
        pump(3)
        let ws = NSWorkspace.shared.notificationCenter
        let off = { ws.post(name: NSWorkspace.willPowerOffNotification, object: nil) }
        // Automático
        e.autoMode = true; pump(1); let a = Fake.value
        off(); check("auto: 50 % al momento", Fake.value == 200 && a != 200)
        e.rediscover(); pump(16.5); check("no lo pisa mientras se apaga", Fake.value == 200)
        e.expirePowerOff(); pump(16); check("cancelado: vuelve la curva", Fake.value == a)
        // Manual
        e.autoMode = false; e.userSetBrightness(22); pump(0.3); e.powerOffBrightness = 60
        off(); check("manual: 60 %", Fake.value == 240 && UserDefaults.standard.double(forKey: "manualBeforePowerOff") == 22)
        // Arranque siguiente: el monitor sigue al 60 % y la app aún no sabe nada
        e.simulateBoot(); e.brightness = 50; e.rediscover(); pump(0.8)
        check("al arrancar vuelve el 22", Fake.value == 88 && e.brightness == 22 && UserDefaults.standard.object(forKey: "manualBeforePowerOff") == nil)
        e.rediscover(); pump(0.8); check("y se queda", e.brightness == 22 && Fake.value == 88)
        // Con transición a medias
        e.smoothTransitions = true; e.autoMode = true; e.applyPreset(2); pump(0.2); off()
        check("corta la transición", Fake.value == 240); pump(1); check("y no sigue", Fake.value == 240)
        e.simulateBoot(); e.smoothTransitions = false; e.powerOffEnabled = false; e.userSetBrightness(30); pump(0.4)
        off(); check("desactivado: nada", Fake.value == 120); e.powerOffEnabled = true; e.powerOffBrightness = 50
        // Evento de cierre
        let d = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        d.setAttribute(NSAppleEventDescriptor(enumCode: OSType(kAEShutDown)), forKeyword: AEKeyword(kAEQuitReason))
        check("motivo del cierre", d.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil)
        e.autoMode = true

        func shot(_ w: NSWindow, _ name: String) {
            pump(1)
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
            for s in [SettingsSection.monitor] {
                SettingsWindow.shared.navigation.section = s
                SettingsWindow.shared.show()
                shot(SettingsWindow.shared.window!, "\(m)-\(s)")
            }
            SettingsWindow.shared.close(); pump(0.3)
        }
        out("fin"); exit(0)
    }
}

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
        // Botones del monitor
        e.autoMode = false; e.userSetBrightness(50); pump(0.5)
        check("escribe", Fake.value == 200)
        e.pollMonitor(); pump(0.3); check("sin cambios", e.brightness == 50)
        Fake.value = 100; e.pollMonitor(); pump(0.7); check("manual: sigue al monitor", e.brightness == 25 && !e.autoMode)
        e.autoMode = true; pump(0.5); e.pollMonitor(); pump(0.3)
        let auto = e.brightness
        Fake.value += 60; let w = Fake.writes; e.pollMonitor(); pump(0.7)
        check("auto: es un ajuste sobre la curva", e.autoMode && abs(e.manualOffset - 15) < 0.6 && abs(e.brightness - auto - 15) < 0.6 && Fake.writes == w)
        pump(16); check("auto: no se lo pisa", abs(e.brightness - auto - 15) < 0.8)
        e.resetOffset(); pump(0.5)
        Fake.value = 390; e.pollMonitor(); e.userSetBrightness(30); pump(1); check("gana el cambio hecho en la app", abs(e.brightness - 30) < 0.01 && Fake.value == 120)
        e.resetOffset(); pump(0.5); Fake.stuck = true; Fake.value = 300; e.userSetBrightness(20); pump(0.3)
        e.rediscover(); pump(0.5); Fake.value = 300; e.pollMonitor(); pump(0.7); e.pollMonitor(); pump(0.7)
        check("monitor que ignora el brillo: no se confunde", abs(e.brightness - 20) < 0.5)
        Fake.stuck = false; e.followMonitor = false; e.resetOffset(); pump(0.4); e.rediscover(); pump(0.5)
        // Vuelta a la curva
        e.presetReturn = 60; e.applyPreset(2)
        check("atajo: vuelve en 1 h", !e.autoMode && abs(e.returnDate!.timeIntervalSinceNow - 3600) < 5)
        e.presetReturn = -1; let s = e.returnDate!
        check("al amanecer", s > Date() && s.timeIntervalSinceNow < 86400 && abs(Solar.elevation(at: s, latitude: 36.7213, longitude: -4.4214) + 0.833) < 0.1)
        e.autoMode = true; check("auto a mano la anula", e.returnDate == nil)
        e.applyPreset(0); e.presetReturn = 0; check("nunca", e.returnDate == nil && !e.autoMode)
        e.presetReturn = 60; e.applyPreset(2); e.setReturnForTest(Date().addingTimeInterval(1)); pump(17)
        check("vuelve sola", e.autoMode && e.returnDate == nil)
        // Teclas
        func ev(_ code: Int, _ f: NSEvent.ModifierFlags, _ c: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: UInt16(code))!
        }
        let f13 = PresetKey(event: ev(kVK_F13, .function, ""))
        out("F13=\(f13?.label ?? "nil") ⌃⌥1=\(PresetKey(event: ev(kVK_ANSI_1, [.control, .option], "1"))?.label ?? "nil")")
        check("no valen F1 ni una letra sola", f13 != nil && PresetKey(event: ev(kVK_F1, .function, "")) == nil && PresetKey(event: ev(kVK_ANSI_A, [], "a")) == nil)
        e.setPresetKey(f13, for: e.presets[0].id); e.setPresetKey(f13, for: e.presets[2].id)
        check("una tecla, un atajo", e.presets[0].key == nil && e.presets[2].key == f13)
        let old = #"[{"id":"\#(UUID().uuidString)","name":"A","value":3}]"#
        check("atajos de versiones anteriores", (try? JSONDecoder().decode([BrightnessPreset].self, from: Data(old.utf8)))?.first?.value == 3)
        e.autoMode = true
        // Pulsación real de Carbon
        var ref: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &ref)
        var id = EventHotKeyID(signature: MediaKeyTap.hotKeySignature, id: 13)
        SetEventParameter(ref, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(ref, GetApplicationEventTarget()); pump(0.3)
        check("la tecla activa Fotos", e.brightness == 100 && !e.autoMode && e.returnDate != nil)
        e.setPresetKey(PresetKey(event: ev(kVK_ANSI_1, [.control, .option], "1")), for: e.presets[0].id)
        check("versiones", Updater.version(in: "DayLux v2.4.1 · commit 2ad573c") == "2.4.1" && Updater.compare("2.10.0", "2.9.9") > 0 && Updater.compare("2.5", "2.5.0") == 0)
        e.presetReturn = -1; pump(2)

        func shot(_ w: NSWindow, _ name: String) {
            pump(1)
            try? "\(w.windowNumber) \(name)".write(toFile: dir + "/req", atomically: true, encoding: .utf8)
            for _ in 0..<50 where FileManager.default.fileExists(atPath: dir + "/req") { pump(0.1) }
        }
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            app.appearance = NSAppearance(named: ap)
            Updater.shared.setForTest(m == "claro" ? .available("2.6.0") : .installing)
            let h = NSHostingView(rootView: PanelView().environmentObject(e))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: h.fittingSize), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = h; w.center()
            app.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil)
            shot(w, "\(m)-panel"); w.orderOut(nil)
            for s in [SettingsSection.presets, .monitor, .general] {
                SettingsWindow.shared.navigation.section = s
                SettingsWindow.shared.show()
                shot(SettingsWindow.shared.window!, "\(m)-\(s)")
            }
            SettingsWindow.shared.close(); pump(0.3)
        }
        out("fin"); exit(0)
    }
}

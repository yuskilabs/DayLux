import AppKit
import Carbon

/// Tecla global de un atajo de brillo (código de tecla y modificadores de Carbon).
struct PresetKey: Codable, Equatable {
    var code: UInt32
    var modifiers: UInt32
    var label: String

    private static let functionKeys: [Int: String] = [
        kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9",
        kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private static let otherKeys: [Int: String] = [
        kVK_Space: "Espacio", kVK_Return: "↩", kVK_Tab: "⇥", kVK_ANSI_KeypadEnter: "⌤",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    ]

    /// Vale una tecla de función sola (menos F1 y F2) o cualquier otra con ⌘ o ⌃. Si no, nil.
    init?(event: NSEvent) {
        let code = Int(event.keyCode), flags = event.modifierFlags
        guard code != kVK_F1, code != kVK_F2 else { return nil }
        let function = Self.functionKeys[code]
        guard function != nil || flags.contains(.command) || flags.contains(.control) else { return nil }
        guard let name = function ?? Self.otherKeys[code] ?? event.characters(byApplyingModifiers: [])?.uppercased(),
              !name.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty else { return nil }
        var mods = 0, text = ""
        if flags.contains(.control) { mods |= controlKey; text += "⌃" }
        if flags.contains(.option) { mods |= optionKey; text += "⌥" }
        if flags.contains(.shift) { mods |= shiftKey; text += "⇧" }
        if flags.contains(.command) { mods |= cmdKey; text += "⌘" }
        self.code = UInt32(code)
        self.modifiers = UInt32(mods)
        self.label = text + name
    }

    func sameKeys(as other: PresetKey?) -> Bool { other?.code == code && other?.modifiers == modifiers }
}

/// Graba la tecla de un atajo en la ventana de ajustes.
final class PresetKeyRecorder: ObservableObject {
    /// Atajo que se está grabando.
    @Published private(set) var recording: UUID?
    private var monitor: Any?
    private var observer: NSObjectProtocol?

    func toggle(_ id: UUID) {
        let same = recording == id
        stop()
        guard !same else { return }
        recording = id
        MediaKeyTap.shared.setPresetHotKeys([])      // para poder pulsar una que ya está en uso
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil
        }
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
    }

    func stop() {
        guard recording != nil else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        monitor = nil
        observer = nil
        recording = nil
        Engine.shared.registerPresetKeys()
    }

    private func handle(_ event: NSEvent) {
        guard let id = recording else { return }
        if Int(event.keyCode) == kVK_Escape { stop(); return }
        guard let key = PresetKey(event: event) else { NSSound.beep(); return }
        Engine.shared.setPresetKey(key, for: id)
        stop()
    }
}

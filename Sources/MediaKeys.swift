import AppKit
import ApplicationServices
import Carbon
import SwiftUI

/// Teclas de brillo del teclado para controlar el monitor externo.
/// - Teclas multimedia de brillo: event tap (en macOS 27.3 requiere el permiso de anulación de protecciones).
/// - F1/F2 como teclas de función estándar: atajos globales de Carbon, que no necesitan ningún permiso.
final class MediaKeyTap {
    static let shared = MediaKeyTap()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hotKeys: [EventHotKeyRef] = []
    private var presetHotKeys: [EventHotKeyRef] = []
    private var handlerInstalled = false
    /// Tecla de un atajo de brillo (posición del atajo).
    var presetHandler: ((Int) -> Void)?
    static let hotKeySignature = OSType(0x42534F4C)   // 'BSOL'
    static let firstPresetID: UInt32 = 11

    /// Si es false, las teclas multimedia pasan al sistema sin tocarlas.
    var active = true
    /// (subir, paso fino)
    var handler: ((Bool, Bool) -> Void)?

    var isRunning: Bool { tap != nil }
    /// true si el tap solo escucha (Monitorización de entrada): no puede «quedarse» la tecla.
    private(set) var listenOnly = false
    private var listenRequested = false
    private var lastStartLogged: Bool?

    static func hasPermission() -> Bool { CGPreflightPostEventAccess() || CGPreflightListenEventAccess() }
    static func requestPermission() {
        _ = CGRequestPostEventAccess()
        _ = CGRequestListenEventAccess()
    }

    /// Intenta crear el event tap. Devuelve false si macOS no lo permite todavía.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << 14)
        // 1) Interceptar (necesita «Anulación de las protecciones del sistema y las apps»).
        var t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                  eventsOfInterest: mask, callback: mediaKeyCallback, userInfo: nil)
        var onlyListen = false
        // 2) Solo escuchar (necesita «Monitorización de los dispositivos de entrada»).
        if t == nil {
            t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                  eventsOfInterest: mask, callback: mediaKeyCallback, userInfo: nil)
            onlyListen = t != nil
            if t == nil && !listenRequested {
                listenRequested = true
                let ok = CGRequestListenEventAccess()
                Log.write("pedido permiso de Monitorización de entrada (respuesta inmediata=\(ok))")
            }
        }
        guard let tapRef = t else {
            if lastStartLogged != false {
                Log.write("event tap: NO se pudo crear (postEvent=\(CGPreflightPostEventAccess()), listen=\(CGPreflightListenEventAccess()), AX=\(AXIsProcessTrusted()))")
                lastStartLogged = false
            }
            return false
        }
        listenOnly = onlyListen
        Log.write("event tap: creado y activo (\(onlyListen ? "solo escucha" : "interceptando"))")
        lastStartLogged = true
        tap = tapRef
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tapRef, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tapRef, enable: true)
        return true
    }

    private var lastDispatch = Date.distantPast
    private var lastSource = ""

    /// Punto común para todas las vías (event tap, HID, atajos). Evita dobles pulsaciones.
    func dispatch(up: Bool, fine: Bool, source: String) {
        guard active else { return }
        let now = Date()
        let gap = now.timeIntervalSince(lastDispatch)
        // El mismo teclado puede aparecer como dos dispositivos HID: ignora el duplicado inmediato.
        if gap < 0.06 { return }
        if source != lastSource && gap < 0.15 { return }
        lastDispatch = now
        lastSource = source
        handler?(up, fine)
    }

    func reenable() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
    }

    // MARK: Atajos F1/F2 (sin permisos)

    func setFunctionKeyHotKeys(_ on: Bool) {
        hotKeys.forEach { UnregisterEventHotKey($0) }
        hotKeys.removeAll()
        guard on else { return }
        installHotKeyHandler()
        let fine = UInt32(shiftKey | optionKey)
        let keys: [(UInt32, UInt32, UInt32)] = [
            (UInt32(kVK_F1), 0, 1), (UInt32(kVK_F2), 0, 2),
            (UInt32(kVK_F1), fine, 3), (UInt32(kVK_F2), fine, 4),
        ]
        for (code, mods, id) in keys {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: Self.hotKeySignature, id: id)
            if RegisterEventHotKey(code, mods, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let r = ref {
                hotKeys.append(r)
            }
        }
    }

    private func installHotKeyHandler() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &spec, nil, nil)
        handlerInstalled = true
    }

    /// Teclas globales de los atajos de brillo (tampoco necesitan permisos).
    func setPresetHotKeys(_ keys: [(index: Int, key: PresetKey)]) {
        presetHotKeys.forEach { UnregisterEventHotKey($0) }
        presetHotKeys.removeAll()
        guard !keys.isEmpty else { return }
        installHotKeyHandler()
        for (index, key) in keys {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.firstPresetID + UInt32(index))
            let r = RegisterEventHotKey(key.code, key.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if r == noErr, let ref { presetHotKeys.append(ref) } else { Log.write("atajo \(index + 1): no se pudo registrar su tecla (\(r))") }
        }
    }
}

private func hotKeyCallback(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    var hk = EventHotKeyID()
    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
    if hk.id >= MediaKeyTap.firstPresetID {
        let index = Int(hk.id - MediaKeyTap.firstPresetID)
        DispatchQueue.main.async { MediaKeyTap.shared.presetHandler?(index) }
        return noErr
    }
    let up = hk.id == 2 || hk.id == 4
    let fine = hk.id >= 3
    DispatchQueue.main.async { MediaKeyTap.shared.dispatch(up: up, fine: fine, source: "atajo") }
    return noErr
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    let pass = Unmanaged.passUnretained(event)
    let keys = MediaKeyTap.shared

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        Log.write("event tap: desactivado por macOS (\(type.rawValue)), reactivando")
        keys.reenable()
        return pass
    }
    // Teclas multimedia de brillo (NX_SYSDEFINED, subtipo 8).
    guard type.rawValue == 14, let ns = NSEvent(cgEvent: event) else { return pass }
    let data1 = ns.data1
    let keyCode = (data1 & 0xFFFF0000) >> 16
    guard keys.active, ns.subtype.rawValue == 8 else { return pass }
    guard keyCode == 2 || keyCode == 3 else { return pass }   // 2 = brillo +, 3 = brillo −
    let state = (data1 & 0xFF00) >> 8
    if state == 0xA {   // tecla pulsada (incluye autorrepetición)
        let flags = ns.modifierFlags
        let fine = flags.contains(.shift) && flags.contains(.option)
        DispatchQueue.main.async { keys.dispatch(up: keyCode == 2, fine: fine, source: "tap") }
    }
    return keys.listenOnly ? pass : nil   // si interceptamos, nos la quedamos
}

// MARK: - Indicador en pantalla

final class HUDModel: ObservableObject {
    @Published var value: Double = 50
}

struct HUDView: View {
    @ObservedObject var model: HUDModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 64, weight: .regular))
                .foregroundStyle(.primary)
            HStack(spacing: 2) {
                ForEach(0..<16, id: \.self) { i in
                    Rectangle()
                        .fill(Double(i) < (model.value / 100 * 16).rounded() ? Color.primary : Color.primary.opacity(0.2))
                        .frame(width: 7, height: 7)
                }
            }
            Text("\(Int(model.value.rounded())) %").font(.system(size: 13, weight: .medium)).monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .frame(width: 200, height: 200)
    }
}

final class BrightnessHUD {
    static let shared = BrightnessHUD()
    private var panel: NSPanel?
    private let model = HUDModel()
    private var hideWork: DispatchWorkItem?

    private func build() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let blur = NSVisualEffectView(frame: p.contentRect(forFrameRect: p.frame))
        blur.material = .hudWindow
        blur.state = .active
        blur.blendingMode = .behindWindow
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 18
        blur.layer?.masksToBounds = true

        let host = NSHostingView(rootView: HUDView(model: model))
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        p.contentView = blur
        return p
    }

    /// Pantalla donde mostrarlo: la externa si la hay.
    private func targetScreen() -> NSScreen? {
        let external = NSScreen.screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(id.uint32Value) == 0
        }
        return external ?? NSScreen.main
    }

    func show(_ value: Double) {
        let p = panel ?? build()
        panel = p
        model.value = value
        if let s = targetScreen() {
            let f = s.frame
            p.setFrameOrigin(NSPoint(x: f.midX - 100, y: f.minY + 140))
        }
        hideWork?.cancel()
        p.alphaValue = 1
        p.orderFrontRegardless()
        let work = DispatchWorkItem { [weak p] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.4
                p?.animator().alphaValue = 0
            }, completionHandler: { if (p?.alphaValue ?? 0) < 0.01 { p?.orderOut(nil) } })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }
}

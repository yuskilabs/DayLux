import AppKit
import IOKit.hid

/// Lee el teclado a nivel HID (necesita «Monitorización de los dispositivos de entrada»).
/// En macOS 27.3, sin pantalla integrada, las teclas de brillo no llegan como evento del sistema,
/// pero el teclado sí envía F1/F2 (o las teclas de brillo del bloque de consumo).
final class HIDKeys {
    static let shared = HIDKeys()
    private var manager: IOHIDManager?
    fileprivate var fnDown = false
    /// Modo «teclas de función estándar»: entonces el brillo es fn + F1/F2.
    var standardFunctionKeys = false
    var isOpen = false

    func start() {
        guard manager == nil else { return }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard],
            [kIOHIDDeviceUsagePageKey: kHIDPage_Consumer, kIOHIDDeviceUsageKey: kHIDUsage_Csmr_ConsumerControl],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(m, matching as CFArray)
        IOHIDManagerRegisterInputValueCallback(m, hidValueCallback, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = r == kIOReturnSuccess
        let devices = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.compactMap {
            IOHIDDeviceGetProperty($0, kIOHIDProductKey as CFString) as? String
        } ?? []
        Log.write("HID: abierto=\(isOpen) (0x\(String(UInt32(bitPattern: r), radix: 16))) dispositivos=\(devices)")
        manager = m
    }

    /// Reintenta abrir (por si el permiso se concede después de arrancar).
    func retryIfNeeded() {
        guard !isOpen, let m = manager else { return }
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        if r == kIOReturnSuccess {
            isOpen = true
            Log.write("HID: abierto tras reintento")
        }
    }

    // MARK: Teclas

    /// El HID solo avisa al pulsar y al soltar: la repetición al mantener la tecla la hace la app.
    private static let repeatDelay: TimeInterval = 0.4
    private static let repeatInterval: TimeInterval = 0.08     // por encima del antirrebote (0,06 s)
    private static let repeatLimit: TimeInterval = 10          // por si se perdiera el aviso de soltar
    private var repeatTimer: Timer?
    private var heldUp: Bool?

    func handle(page: UInt32, usage: UInt32, value v: Int) {
        // Tecla fn de los teclados Apple (página de fabricante 0xFF, uso 0x03).
        if (page == 0xFF || page == 0xFF01) && usage == 0x03 {
            fnDown = v != 0
            return
        }

        var up: Bool?
        var fromFKey = false
        if page == 0x07 && usage == 0x3A { up = false; fromFKey = true }        // F1
        else if page == 0x07 && usage == 0x3B { up = true; fromFKey = true }    // F2
        else if page == 0x0C && usage == 0x70 { up = false }                     // brillo −
        else if page == 0x0C && usage == 0x6F { up = true }                      // brillo +
        guard let isUp = up else { return }

        guard v != 0 else {
            if heldUp == isUp { stopRepeat() }
            return
        }
        if fromFKey {
            // Teclado en modo normal: F1/F2 = brillo sin fn. En modo estándar: con fn.
            let isBrightness = standardFunctionKeys ? fnDown : !fnDown
            guard isBrightness else { return }
        }
        press(up: isUp)
        startRepeat(up: isUp)
    }

    private func press(up: Bool) {
        let fine = NSEvent.modifierFlags.isSuperset(of: [.shift, .option])
        MediaKeyTap.shared.dispatch(up: up, fine: fine, source: "HID")
    }

    private func startRepeat(up: Bool) {
        stopRepeat()
        heldUp = up
        let start = Date()
        let t = Timer(fire: start.addingTimeInterval(Self.repeatDelay), interval: Self.repeatInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard Date().timeIntervalSince(start) < Self.repeatLimit else { self.stopRepeat(); return }
            self.press(up: up)
        }
        // Mismo modo que el HID: si no puede llegar el aviso de soltar, tampoco se repite.
        RunLoop.main.add(t, forMode: .default)
        repeatTimer = t
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        heldUp = nil
    }
}

private func hidValueCallback(_ context: UnsafeMutableRawPointer?, _ result: IOReturn,
                              _ sender: UnsafeMutableRawPointer?, _ value: IOHIDValue) {
    let element = IOHIDValueGetElement(value)
    HIDKeys.shared.handle(page: IOHIDElementGetUsagePage(element), usage: IOHIDElementGetUsage(element),
                          value: IOHIDValueGetIntegerValue(value))
}

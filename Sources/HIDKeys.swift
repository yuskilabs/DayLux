import Foundation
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
}

private func hidValueCallback(_ context: UnsafeMutableRawPointer?, _ result: IOReturn,
                              _ sender: UnsafeMutableRawPointer?, _ value: IOHIDValue) {
    let element = IOHIDValueGetElement(value)
    let page = IOHIDElementGetUsagePage(element)
    let usage = IOHIDElementGetUsage(element)
    let v = IOHIDValueGetIntegerValue(value)
    let hid = HIDKeys.shared

    // Tecla fn de los teclados Apple (página de fabricante 0xFF, uso 0x03).
    if (page == 0xFF || page == 0xFF01) && usage == 0x03 {
        hid.fnDown = v != 0
        return
    }

    var up: Bool?
    var fromFKey = false
    if page == 0x07 && usage == 0x3A { up = false; fromFKey = true }        // F1
    else if page == 0x07 && usage == 0x3B { up = true; fromFKey = true }    // F2
    else if page == 0x0C && usage == 0x70 { up = false }                     // brillo −
    else if page == 0x0C && usage == 0x6F { up = true }                      // brillo +
    guard let isUp = up else { return }

    Log.write("HID: página=0x\(String(page, radix: 16)) uso=0x\(String(usage, radix: 16)) valor=\(v) fn=\(hid.fnDown)")
    guard v != 0 else { return }
    if fromFKey {
        // Teclado en modo normal: F1/F2 = brillo sin fn. En modo estándar: con fn.
        let isBrightness = hid.standardFunctionKeys ? hid.fnDown : !hid.fnDown
        guard isBrightness else { return }
    }
    DispatchQueue.main.async { MediaKeyTap.shared.dispatch(up: isUp, fine: false, source: "HID") }
}

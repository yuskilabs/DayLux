import SwiftUI
import AppKit
@main struct Shot {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let e = Engine.shared
        e.useSystemLocation = false
        e.latitude = 36.7213; e.longitude = -4.4214
        e.cloudEnabled = true; e.resetOffsetDaily = true
        func pump(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func shot(_ w: NSWindow, _ name: String) {
            w.orderFrontRegardless(); pump(1.2)
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-o", "-l", "\(w.windowNumber)", "shots/\(name).png"]
            try? p.run(); p.waitUntilExit()
            if !FileManager.default.fileExists(atPath: "shots/\(name).png"), let v = w.contentView,
               let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: r)
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "shots/\(name)-cache.png"))
            }
        }
        pump(4)
        for (m, ap) in [("claro", NSAppearance.Name.aqua), ("oscuro", .darkAqua)] {
            app.appearance = NSAppearance(named: ap)
            let nav = SettingsNavigation()
            func one(_ v: AnyView, _ size: NSSize?, _ name: String) {
                let h = NSHostingView(rootView: v.environment(\.controlActiveState, .key))
                let w = NSWindow(contentRect: NSRect(origin: .zero, size: size ?? h.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = h; w.center()
                shot(w, name); w.orderOut(nil)
            }
            one(AnyView(PanelView().environmentObject(e)), nil, "\(m)-panel")
            for s in [SettingsSection.curve, .clouds] {
                nav.section = s
                one(AnyView(SettingsRootView().environmentObject(e).environmentObject(nav)), NSSize(width: 780, height: 660), "\(m)-\(s)")
            }
            SettingsWindow.shared.show(); pump(0.5)
            print("activa:", NSApp.isActive, "clave:", SettingsWindow.shared.window?.isKeyWindow ?? false)
            SettingsWindow.shared.close(); pump(0.5)
            print("liberada:", SettingsWindow.shared.window == nil)
        }
        exit(0)
    }
}

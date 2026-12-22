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
            let h = NSHostingView(rootView: PanelView().environmentObject(e))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: h.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = h; w.center()
            shot(w, "\(m)-panel"); w.orderOut(nil)
            for s in SettingsSection.allCases {
                SettingsWindow.shared.navigation.section = s
                SettingsWindow.shared.show()
                shot(SettingsWindow.shared.window!, "\(m)-\(s)")
            }
            SettingsWindow.shared.close(); pump(0.5)
            print("liberada:", SettingsWindow.shared.window == nil)
        }
        exit(0)
    }
}

import SwiftUI
import AppKit
import Carbon

@main
struct DayLuxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = Engine.shared

    init() {
        // Modo diagnóstico desde Terminal:  DayLux.app/Contents/MacOS/DayLux --probe
        if CommandLine.arguments.contains("--probe") {
            let services = DDC.externalServices()
            print("Pantallas externas encontradas: \(services.count)")
            for (i, s) in services.enumerated() {
                if let r = DDC.read(s, vcp: DDC.vcpBrightness) {
                    print("  [\(i)] brillo actual = \(r.current), máximo informado = \(r.max)")
                } else {
                    print("  [\(i)] no responde a la lectura DDC")
                }
            }
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView().environmentObject(engine)
        } label: {
            Image(nsImage: MenuBarIcon.image(filled: engine.autoMode,
                                             percent: engine.showPercent ? Int(engine.brightness.rounded()) : nil))
        }
        .menuBarExtraStyle(.window)
    }
}

/// Recibe las URL daylux:// (BetterTouchTool, Atajos, Terminal con «open»).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { Engine.shared.handle(url: url) }
    }

    /// Si macOS cierra la app porque se apaga, se reinicia o se cierra la sesión, se prepara el monitor.
    /// Refuerza el aviso willPowerOff, por si el apagado tardó y DayLux ya había recuperado su brillo.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let reason = AEKeyword(kAEQuitReason)
        if event?.attributeDescriptor(forKeyword: reason) != nil || event?.paramDescriptor(forKeyword: reason) != nil {
            Engine.shared.prepareForPowerOff()
        }
        return .terminateNow
    }
}

// MARK: - Panel

struct PanelView: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared

    private let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Banner().frame(height: 44)
                HStack(spacing: 5) {
                    Circle().fill(engine.connected ? Color.green : Color.red).frame(width: 7, height: 7)
                    Text(engine.status).font(.caption).foregroundStyle(.secondary)
                }
                if let warning = engine.ddcWarning {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(warning).font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Reintentar") { engine.rediscover() }.controlSize(.small)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
                }
                updateNotice
            }

            Divider()

            HStack {
                Image(systemName: "sun.min")
                Slider(value: Binding(get: { engine.brightness },
                                      set: { engine.userSetBrightness($0) }),
                       in: 0...100)
                    .tint(.daylux)
                Image(systemName: "sun.max")
                Text("\(Int(engine.brightness.rounded()))").monospacedDigit().frame(width: 30, alignment: .trailing)
            }

            HStack {
                Text("Automático según el sol")
                Spacer()
                Toggle("Automático según el sol", isOn: $engine.autoMode).labelsHidden().toggleStyle(.switch).tint(.daylux)
            }

            if let date = engine.returnDate {
                HStack {
                    Text("Vuelve a la curva \(returnText(date))").font(.caption)
                    Spacer()
                    Button("No volver") { engine.cancelReturn() }.controlSize(.small)
                        .help("Sigue en manual hasta que actives el automático")
                }
            }

            if let rule = engine.activeRule {
                HStack(spacing: 6) {
                    AppIcon(bundleID: rule.bundleID, size: 16)
                    Text(String(format: "Brillo de %@: %.0f %%", rule.name, rule.value)).font(.caption)
                }
                .help("Al cambiar de app vuelve el brillo de antes")
            } else if engine.autoMode && abs(engine.manualOffset) >= 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "Ajuste manual sobre la curva: %+.0f", engine.manualOffset))
                        .font(.caption)
                    HStack {
                        Button("Añadir este brillo a la curva") { engine.addCurrentToCurve() }
                        Spacer()
                        Button("Quitar") { engine.resetOffset() }
                    }
                    .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                ForEach(Array(engine.presets.enumerated()), id: \.element.id) { i, p in
                    Button { engine.applyPreset(i) } label: {
                        VStack(spacing: 0) {
                            Text(p.name.isEmpty ? "Atajo \(i + 1)" : p.name).lineLimit(1)
                            Text("\(Int(p.value)) %").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .controlSize(.small)

            DayCurveView(editable: false)
                .frame(height: 90)

            HStack(spacing: 14) {
                Label(engine.day.sunrise.map { timeFormat.string(from: $0) } ?? "–", systemImage: "sunrise")
                Label(engine.day.sunset.map { timeFormat.string(from: $0) } ?? "–", systemImage: "sunset")
                if engine.cloudEnabled, let c = engine.cloudCover {
                    Label(String(format: "%.0f %%", c), systemImage: c >= 60 ? "cloud.fill" : (c >= 20 ? "cloud.sun" : "sun.max"))
                        .help(engine.cloudStatus)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()

            HStack {
                Button { SettingsWindow.shared.show() } label: { Label("Ajustes…", systemImage: "gearshape") }
                Spacer()
                Button("Salir") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear {
            engine.pollMonitor()
            updater.checkIfDue(3600)
        }
    }

    private func returnText(_ date: Date) -> String {
        let time = "a las \(timeFormat.string(from: date))"
        return Calendar.current.isDateInToday(date) ? time : "mañana \(time)"
    }

    /// Aviso de versión nueva, con el botón para instalarla.
    @ViewBuilder private var updateNotice: some View {
        switch updater.state {
        case .available(let version):
            notice("arrow.down.circle.fill", "DayLux \(version) disponible") {
                Button("Actualizar") { updater.install() }
            }
        case .installing:
            notice("arrow.down.circle.fill", "Actualizando… DayLux se reiniciará sola") {
                ProgressView().controlSize(.small)
            }
        case .failed(let text):
            notice("exclamationmark.triangle.fill", text) {
                Button("Reintentar") { updater.check(manual: true) }
            }
        default: EmptyView()
        }
    }

    private func notice<Control: View>(_ icon: String, _ text: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(text).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control().controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
    }

}

// MARK: - Banner (versión clara u oscura según el modo del sistema)

struct Banner: View {
    @Environment(\.colorScheme) private var scheme

    private static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "png").flatMap { NSImage(contentsOf: $0) }
    }
    private static let light = load("banner-claro")    // para fondo claro
    private static let dark = load("banner-oscuro")    // para fondo oscuro

    var body: some View {
        if let img = scheme == .dark ? Self.dark : Self.light {
            Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("DayLux")
        } else {
            Text("DayLux").font(.system(size: 20, weight: .bold, design: .rounded))
        }
    }
}

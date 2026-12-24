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
        CloudRenderer.shared.warmUp()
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
        VStack(spacing: 0) {
            SkyHeader()
            modules.padding(14)
            Divider()
            HStack(spacing: 2) {
                Banner().frame(height: 24).help(engine.status)
                Spacer()
                Button { SettingsWindow.shared.show() } label: { Image(systemName: "gearshape") }
                    .help("Ajustes…").accessibilityLabel("Ajustes")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .help("Salir de DayLux").accessibilityLabel("Salir de DayLux")
            }
            .buttonStyle(IconButtonStyle())
            .padding(.leading, 16).padding(.trailing, 11).padding(.vertical, 9)
        }
        .frame(width: 340)
        .onAppear {
            engine.pollMonitor()
            updater.checkIfDue(3600)
        }
    }

    private var modules: some View {
        VStack(spacing: 9) {
            if let warning = engine.ddcWarning {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(warning).font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Reintentar") { engine.rediscover() }.controlSize(.small)
                }
                .padding(11)
                .module(tint: .orange, opacity: 0.14)
            } else if !engine.connected {
                HStack(spacing: 6) {
                    Circle().fill(Color.red).frame(width: 7, height: 7)
                    Text(engine.status).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
            }

            BrightnessSlider(value: Binding(get: { engine.brightness }, set: { engine.userSetBrightness($0) }))
                .padding(9)
                .module(radius: 22)

            HStack(spacing: 9) {
                ToggleTile(title: "Automático", detail: engine.autoMode ? "Según el sol" : "En manual",
                           icon: "sun.max.fill", color: .daylux, isOn: $engine.autoMode)
                ToggleTile(title: "Nubes", detail: cloudDetail, icon: "cloud.fill",
                           color: Color(red: 0.29, green: 0.56, blue: 0.85), isOn: $engine.cloudEnabled)
                    .help("Baja el brillo cuando el cielo está gris")
            }

            brightnessNote

            if engine.showPresets {
                HStack(spacing: 9) {
                    ForEach(Array(engine.presets.enumerated()), id: \.element.id) { i, p in
                        Button { engine.applyPreset(i) } label: {
                            VStack(spacing: 0) {
                                Text("\(Int(p.value)) %").font(.kanit(17))
                                Text(p.name.isEmpty ? "Atajo \(i + 1)" : p.name).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .padding(.horizontal, 6).padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                .buttonStyle(ModuleButtonStyle())
            }

            CurveModule()
            updateNotice
        }
    }

    private var cloudDetail: String {
        guard engine.cloudEnabled else { return "Sin aplicar" }
        return engine.cloudCover.map { String(format: "%.0f %% ahora", $0) } ?? "Sin datos"
    }

    /// Por qué el brillo no es el de la curva: atajo, app con brillo propio o ajuste manual.
    @ViewBuilder private var brightnessNote: some View {
        if let date = engine.returnDate {
            HStack {
                Text("Vuelve a la curva \(returnText(date))").font(.caption)
                Spacer()
                Button("No volver") { engine.cancelReturn() }.controlSize(.small)
                    .help("Sigue en manual hasta que actives el automático")
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .module()
        }
        if let rule = engine.activeRule {
            HStack(spacing: 6) {
                AppIcon(bundleID: rule.bundleID, size: 16)
                Text(String(format: "Brillo de %@: %.0f %%", rule.name, rule.value)).font(.caption)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .module()
            .help("Al cambiar de app vuelve el brillo de antes")
        } else if engine.autoMode && abs(engine.manualOffset) >= 1 {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "Ajuste manual sobre la curva: %+.0f", engine.manualOffset))
                    .font(.caption)
                HStack {
                    Button("Añadir este brillo a la curva") { engine.addCurrentToCurve() }
                    Spacer()
                    Button("Quitar") { engine.resetOffset() }
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 13).padding(.vertical, 9)
            .module()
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
                Button("Actualizar") { updater.install() }.buttonStyle(AccentButtonStyle())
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
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(.secondary)
            Text(text).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control().controlSize(.small)
        }
        .padding(.leading, 13).padding(.trailing, 9).padding(.vertical, 9)
        .module()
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
                .accessibilityLabel("DayLux")
        } else {
            Text("DayLux").font(.system(size: 20, weight: .bold, design: .rounded))
        }
    }
}

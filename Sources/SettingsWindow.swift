import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    /// Naranja de la marca: solo en interruptores, sliders y la curva (los textos van en negro o blanco).
    static let daylux = Color(red: 0.96, green: 0.53, blue: 0.12)
}

// MARK: - Ventana

enum SettingsSection: String, CaseIterable, Identifiable {
    case curve = "Curva", clouds = "Días nublados", apps = "Apps", presets = "Atajos"
    case keyboard = "Teclado", monitor = "Monitor", general = "General", about = "Acerca de"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .curve: return "sun.max"
        case .clouds: return "cloud"
        case .apps: return "square.grid.2x2"
        case .presets: return "slider.horizontal.3"
        case .keyboard: return "keyboard"
        case .monitor: return "display"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }
}

final class SettingsNavigation: ObservableObject {
    @Published var section = SettingsSection.curve
}

/// Ventana de ajustes. Se crea al abrirla y se libera al cerrarla.
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()
    let navigation = SettingsNavigation()
    private(set) var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Ajustes de DayLux"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none
            // Barra de herramientas vacía: coloca los botones de la ventana dentro de la barra lateral flotante.
            w.toolbar = NSToolbar()
            w.toolbarStyle = .unified
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsRootView()
                .environmentObject(Engine.shared)
                .environmentObject(navigation))
            w.contentMinSize = NSSize(width: 720, height: 480)
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { self.window = nil }
    }
}

// MARK: - Estructura

private extension View {
    /// Barra lateral flotante: cristal en macOS 26 y posteriores, material translúcido en los anteriores.
    @ViewBuilder func sidebarBackground() -> some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(shape.fill(.regularMaterial).shadow(color: .black.opacity(0.15), radius: 8, y: 2))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08)))
        }
    }
}

struct SettingsRootView: View {
    @EnvironmentObject var navigation: SettingsNavigation
    @EnvironmentObject var engine: Engine

    private let sidebarWidth: CGFloat = 200

    var body: some View {
        let curve = navigation.section == .curve
        ZStack(alignment: .topLeading) {
            Color(nsColor: .windowBackgroundColor)
            if curve {      // el cielo pasa por detrás de la barra lateral
                SkyView(scene: engine.skyScene, weather: false).equatable().frame(height: CurveSky.height)
            }
            VStack(alignment: .leading, spacing: 0) {
                if curve {
                    CurveSky()      // no se desplaza, para ver la curva mientras se mueven los sliders
                } else {
                    Text(navigation.section.rawValue)
                        .font(.kanit(24))
                        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 12)
                }
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.bottom, 24).padding(.top, curve ? 14 : 2)
                }
                .id(navigation.section)     // cada sección empieza arriba
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, sidebarWidth + 8)
            sidebar.padding(8)
        }
        .ignoresSafeArea()
        .toggleStyle(.switch)
        .background(
            // La app no tiene barra de menús: ⌘W cierra la ventana desde aquí.
            Button("Cerrar") { SettingsWindow.shared.close() }
                .keyboardShortcut("w").opacity(0).accessibilityHidden(true)
        )
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsSection.allCases) { s in
                let selected = navigation.section == s
                Button { navigation.section = s } label: {
                    HStack(spacing: 9) {
                        Image(systemName: s.icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(selected ? Color.daylux : Color.primary)
                            .frame(width: 22)
                        Text(s.rawValue).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(selected ? 0.1 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 50)      // deja sitio a los botones de la ventana
        .frame(width: sidebarWidth)
        .sidebarBackground()
    }

    @ViewBuilder private var content: some View {
        switch navigation.section {
        case .curve: CurveSettings()
        case .clouds: CloudSettings()
        case .apps: AppSettings()
        case .presets: PresetSettings()
        case .keyboard: KeyboardSettings()
        case .monitor: MonitorSettings()
        case .general: GeneralSettings()
        case .about: AboutView()
        }
    }
}

// MARK: - Piezas comunes

/// Grupo de filas con fondo y borde redondeado.
private struct Card<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(scheme == .dark ? Color.white.opacity(0.055) : Color.white))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// Fila: título y explicación a la izquierda, control a la derecha.
private struct Row<Control: View>: View {
    var title: String
    var detail: String?
    var control: Control

    init(_ title: String, _ detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(minHeight: 46)
    }
}

private struct ToggleRow: View {
    var title: String
    var detail: String?
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        Row(title, detail) { Toggle(title, isOn: $isOn).labelsHidden().tint(.daylux) }
    }
}

private struct SliderRow: View {
    var title: String
    var detail: String?
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: String

    var body: some View {
        Row(title, detail) {
            Slider(value: $value, in: range) { Text(title) }.labelsHidden().tint(.daylux).frame(width: 180)
            Text(String(format: format, value)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
    }
}

/// Slider con la cifra en grande.
private struct BigSlider: View {
    var title: String
    @Binding var value: Double

    var body: some View {
        Card {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                    Spacer(minLength: 4)
                    Text(String(format: "%.0f %%", value)).font(.kanit(24)).monospacedDigit()
                }
                Slider(value: $value, in: 0...100) { Text(title) }.labelsHidden().tint(.daylux)
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        }
    }
}

private struct Line: View {
    var body: some View { Divider().padding(.leading, 16) }
}

private struct Note: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

// MARK: - Curva

/// Editor de la curva sobre el cielo de ahora.
private struct CurveSky: View {
    static let height: CGFloat = 272

    var body: some View {
        ZStack(alignment: .topLeading) {
            DayCurveView(editable: true, includeOffset: false, bleed: 36)
                .padding(.top, 52).padding(.bottom, 36)
            Text(SettingsSection.curve.rawValue).font(.kanit(24))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .padding(.leading, 24).padding(.top, 14)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            HStack {
                Text("0 h"); Spacer(); Text("6 h"); Spacer(); Text("12 h"); Spacer(); Text("18 h"); Spacer(); Text("24 h")
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .padding(.horizontal, 12).padding(.bottom, 10)
            .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .frame(height: Self.height)
        .clipped()
    }
}

private struct CurveSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Note("Clic: añadir punto. Arrastrar: mover. Doble clic: borrar.\nLa mañana y la tarde son independientes, y la curva se adapta sola a cada estación.")
                Spacer()
                Button("Restablecer") { engine.curve = .standard }
            }
            HStack(spacing: 12) {
                BigSlider(title: "Mínimo (noche)", value: Binding(get: { engine.curve.night }, set: { engine.setCurveEnds(night: $0) }))
                BigSlider(title: "Máximo (mediodía)", value: Binding(get: { engine.curve.noon }, set: { engine.setCurveEnds(noon: $0) }))
            }
            Card {
                SliderRow(title: "Altura del sol para el brillo de noche",
                          detail: "−6°: fin del crepúsculo",
                          value: $engine.darkElevation, range: -18...5, format: "%.0f°")
            }
            Card {
                ToggleRow("Aprender de mis ajustes",
                          "Un ajuste manual mantenido 2 minutos se guarda como punto de la curva",
                          isOn: $engine.learnFromAdjustments)
                Line()
                ToggleRow("Borrar el ajuste manual cada mañana",
                          "Al amanecer, la curva vuelve a la normalidad",
                          isOn: $engine.resetOffsetDaily)
            }
            if engine.learnFromAdjustments && engine.resetOffsetDaily {
                Note("Con las dos opciones activadas, un ajuste mantenido 2 minutos ya se ha guardado en la curva y no se borra por la mañana.")
            }
        }
    }
}

// MARK: - Días nublados

private struct CloudSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ToggleRow("Bajar el brillo si está nublado",
                          "Reduce el brillo por encima del mínimo de noche según lo gris que esté el cielo",
                          isOn: $engine.cloudEnabled)
                if engine.cloudEnabled {
                    Line()
                    Row("Cómo se mide", engine.skyMethod.detail) {
                        Picker("Cómo se mide", selection: $engine.skyMethod) {
                            ForEach(SkyMethod.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                    Line()
                    SliderRow(title: "Reducción con el cielo gris",
                              detail: "Lo máximo que baja, con el cielo cubierto y oscuro",
                              value: $engine.cloudStrength, range: 0...60, format: "%.0f %%")
                }
            }
            if engine.cloudEnabled {
                if !engine.cloudStatus.isEmpty {
                    Card {
                        HStack(spacing: 10) {
                            Image(systemName: "cloud").foregroundStyle(.secondary)
                            Text(engine.cloudStatus)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                    }
                }
                if !engine.skyComparison.isEmpty { Note(engine.skyComparison) }
                Note("«Luz» es la que llega al suelo comparada con la de un día despejado a la misma hora. Los datos son la previsión de Open-Meteo para tu ubicación: se consultan cada 30 minutos y necesitan internet. Sin datos, se usa la curva normal.")
            }
        }
    }
}

// MARK: - Apps

/// Icono de una app instalada (genérico si ya no está).
struct AppIcon: View {
    var bundleID: String
    var size: CGFloat

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .applicationBundle))
            .resizable().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private struct AppSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                if engine.appRules.isEmpty {
                    Text("Todavía no hay ninguna app. Añade una y elige su brillo.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16).padding(.vertical, 22)
                }
                ForEach(engine.appRules) { rule in
                    HStack(spacing: 12) {
                        AppIcon(bundleID: rule.bundleID, size: 26)
                        Text(rule.name).lineLimit(1).frame(width: 130, alignment: .leading)
                        Slider(value: value(of: rule), in: 0...100) { Text("Brillo de \(rule.name)") }
                            .labelsHidden().tint(.daylux)
                        Text(String(format: "%.0f %%", rule.value)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                        Button { engine.appRules.removeAll { $0.id == rule.id } } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Quitar \(rule.name)")
                        .accessibilityLabel("Quitar \(rule.name)")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    if rule.id != engine.appRules.last?.id { Line() }
                }
            }
            Menu("Añadir app") {
                ForEach(openApps(), id: \.bundleID) { app in
                    Button(app.name) { add(app) }
                }
                Divider()
                Button("Elegir otra…") { DispatchQueue.main.async { choose() } }
            }
            .fixedSize()
            Note("Mientras la app está delante se usa su brillo, también en modo manual. Al cambiar de app vuelve la curva o el brillo que tenías. Si lo mueves con F1/F2 o el panel, el cambio dura hasta que salgas de la app.")
        }
    }

    private func value(of rule: AppRule) -> Binding<Double> {
        Binding(get: { rule.value }, set: { v in
            if let i = engine.appRules.firstIndex(where: { $0.id == rule.id }), engine.appRules[i].value != v.rounded() {
                engine.appRules[i].value = v.rounded()
            }
        })
    }

    /// Apps abiertas que aún no están en la lista.
    private func openApps() -> [AppRule] {
        var seen = Set(engine.appRules.map(\.bundleID))
        if let own = Bundle.main.bundleIdentifier { seen.insert(own) }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return AppRule(bundleID: id, name: app.localizedName ?? id, value: 0)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func add(_ app: AppRule) {
        guard app.bundleID != Bundle.main.bundleIdentifier,
              !engine.appRules.contains(where: { $0.bundleID == app.bundleID }) else { return }
        var rule = app
        rule.value = engine.brightness.rounded()    // parte del brillo actual
        engine.appRules.append(rule)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Elegir una app"
        panel.prompt = "Añadir"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        add(AppRule(bundleID: id, name: name, value: 0))
    }
}

// MARK: - Atajos

private struct PresetSettings: View {
    @EnvironmentObject var engine: Engine
    @StateObject private var recorder = PresetKeyRecorder()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ForEach($engine.presets) { $p in
                    HStack(spacing: 12) {
                        TextField("Nombre", text: $p.name)
                            .textFieldStyle(.roundedBorder).frame(width: 110)
                        Slider(value: Binding(get: { p.value }, set: { p.value = $0.rounded() }), in: 0...100) {
                            Text("Brillo")
                        }
                        .labelsHidden().tint(.daylux)
                        Text(String(format: "%.0f %%", p.value)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                        keyButton(p)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    if p.id != engine.presets.last?.id { Line() }
                }
            }
            Card {
                ToggleRow("Mostrar los atajos en el panel", isOn: $engine.showPresets)
                Line()
                Row("Volver a la curva", "Tras usar un atajo, el automático se activa solo") {
                    Picker("Volver a la curva", selection: $engine.presetReturn) {
                        Text("A los 30 minutos").tag(30)
                        Text("A la hora").tag(60)
                        Text("A las 2 horas").tag(120)
                        Text("A las 4 horas").tag(240)
                        Text("Al amanecer").tag(-1)
                        Text("Nunca").tag(0)
                    }
                    .labelsHidden().fixedSize()
                }
            }
            Note("Cada atajo fija su brillo y desactiva el automático. Para asignar una tecla, pulsa «Tecla…» y después una de F3 a F20 o una combinación con ⌘ o ⌃. Esc cancela.")
        }
        .onDisappear { recorder.stop() }
    }

    private func keyButton(_ p: BrightnessPreset) -> some View {
        let recording = recorder.recording == p.id
        return HStack(spacing: 4) {
            Button { recorder.toggle(p.id) } label: {
                Text(recording ? "Pulsa…" : (p.key?.label ?? "Tecla…"))
                    .foregroundStyle(recording || p.key == nil ? .secondary : .primary)
                    .lineLimit(1).frame(width: 62)
            }
            .help("Tecla para activar este atajo desde cualquier app")
            Button { engine.setPresetKey(nil, for: p.id) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(p.key != nil && !recording ? 1 : 0)
            .disabled(p.key == nil || recording)
            .accessibilityLabel("Quitar la tecla")
        }
    }
}

// MARK: - Teclado

private struct KeyboardSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ToggleRow("Teclas de brillo del teclado (F1/F2)",
                          "Mantén la tecla para seguir cambiando. Con Mayúsculas + Opción, los pasos son más finos",
                          isOn: $engine.keysEnabled)
                if engine.keysEnabled {
                    Line()
                    Row("Paso de cada pulsación") {
                        Picker("Paso de cada pulsación", selection: $engine.keyStep) {
                            Text("1 %").tag(1.0)
                            Text("2 %").tag(2.0)
                            Text("3 %").tag(3.0)
                            Text("4 %").tag(4.0)
                            Text("5 %").tag(5.0)
                            Text("6 % (16 pasos)").tag(6.25)
                            Text("10 %").tag(10.0)
                        }
                        .labelsHidden().fixedSize()
                    }
                    Line()
                    Row("Permiso", engine.keysPermission ? nil
                        : "Activa DayLux en Privacidad y seguridad › Monitorización de los dispositivos de entrada") {
                        if engine.keysPermission {
                            Label("Concedido", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Abrir ajustes") { engine.requestKeysPermission() }
                        }
                    }
                }
            }
            if engine.keysEnabled {
                Card {
                    ToggleRow("Usar F1/F2 como teclas de función",
                              "No necesita permisos. Actívalo si tienes marcado «Usar F1, F2, etc. como teclas de función estándar» en Ajustes del Sistema › Teclado",
                              isOn: $engine.plainFKeys)
                }
            }
        }
    }
}

// MARK: - Monitor

private struct MonitorSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                Row("Estado", engine.ddcWarning) {
                    HStack(spacing: 6) {
                        Circle().fill(engine.ddcWarning != nil ? Color.orange : (engine.connected ? Color.green : Color.red))
                            .frame(width: 8, height: 8)
                        Text(engine.status).foregroundStyle(.secondary)
                    }
                }
                Line()
                Row("Detección", "Se repite sola al despertar el Mac o reconectar el monitor") {
                    Button("Volver a buscar") { engine.rediscover() }
                }
            }
            Card {
                ToggleRow("Transiciones suaves", "Cambia el brillo poco a poco", isOn: $engine.smoothTransitions)
                Line()
                ToggleRow("Tener en cuenta los botones del monitor",
                          "Si cambias el brillo en el propio monitor, DayLux lo toma como un ajuste manual",
                          isOn: $engine.followMonitor)
                Line()
                Row("Escala DDC del monitor",
                    engine.reportedMax.map { "El monitor informa de un máximo de \($0)" } ?? "En el PA32QCV es 400") {
                    TextField("Escala", value: $engine.ddcMax, format: .number.grouping(.never))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                }
            }
            Card {
                ToggleRow("Preparar el monitor al apagar el Mac",
                          "Así se ve bien la pantalla de bloqueo al encenderlo, antes de que arranque DayLux",
                          isOn: $engine.powerOffEnabled)
                if engine.powerOffEnabled {
                    Line()
                    SliderRow(title: "Brillo al encender", value: $engine.powerOffBrightness, range: 0...100, format: "%.0f %%")
                }
            }
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @EnvironmentObject var engine: Engine
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ToggleRow("Abrir al iniciar sesión", isOn: $engine.launchAtLogin)
                Line()
                ToggleRow("Mostrar el % junto al icono", isOn: $engine.showPercent)
            }
            Card {
                ToggleRow("Buscar versiones nuevas",
                          "En GitHub, cada 6 horas. Solo se instalan si pulsas «Actualizar»",
                          isOn: $updater.automatic)
                Line()
                Row("DayLux \(updater.current)", updateText) {
                    if case .available = updater.state {
                        Button("Actualizar") { updater.install() }
                    } else {
                        Button("Buscar ahora") { updater.check(manual: true) }
                            .disabled(updater.state == .checking || updater.state == .installing)
                    }
                }
            }
            Card {
                ToggleRow("Usar la ubicación del Mac",
                          "Sirve para calcular la altura del sol y consultar las nubes",
                          isOn: $engine.useSystemLocation)
                Line()
                if engine.useSystemLocation {
                    Row("Coordenadas") { Text(engine.locationText).foregroundStyle(.secondary) }
                } else {
                    Row("Latitud") { coordinate("Latitud", $engine.latitude, limit: 90) }
                    Line()
                    Row("Longitud") { coordinate("Longitud", $engine.longitude, limit: 180) }
                }
            }
            Card {
                Row("Copia de seguridad", "La curva, los atajos y el resto de ajustes, en un archivo") {
                    Button("Importar…") { DispatchQueue.main.async { engine.importSettings() } }
                    Button("Exportar…") { DispatchQueue.main.async { engine.exportSettings() } }
                }
            }
        }
    }

    private var updateText: String? {
        switch updater.state {
        case .idle: return nil
        case .checking: return "Buscando…"
        case .upToDate: return "Tienes la última versión"
        case .installing: return "Actualizando… DayLux se reiniciará sola"
        case .available(let version): return "Disponible la \(version)"
        case .failed(let text): return text
        }
    }

    private func coordinate(_ title: String, _ value: Binding<Double>, limit: Double) -> some View {
        TextField(title, value: value, format: CoordinateFormat(limit: limit))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 100)
    }
}

// MARK: - Acerca de

private struct AboutView: View {
    @Environment(\.colorScheme) private var scheme

    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text("DayLux").font(.title.weight(.semibold))
                Text("Versión \(version)").foregroundStyle(.secondary)
                Text("El brillo de tu monitor, al ritmo del sol.").padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)

            Card {
                VStack(spacing: 10) {
                    Text("Creado por").font(.caption).foregroundStyle(.secondary)
                    if let logo {
                        Image(nsImage: logo).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 190)
                            .accessibilityLabel("Yuski Labs")
                    } else {
                        Text("Yuski Labs").font(.title3.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }

            Card {
                Row("Código fuente") { link("GitHub", "https://github.com/yuskilabs/DayLux") }
                Line()
                Row("Datos del cielo") { link("Open-Meteo (CC BY 4.0)", "https://open-meteo.com") }
            }
        }
    }

    private var logo: NSImage? {
        Bundle.main.url(forResource: scheme == .dark ? "yuskilabs-oscuro" : "yuskilabs-claro", withExtension: "svg")
            .flatMap { NSImage(contentsOf: $0) }
    }

    private func link(_ title: String, _ address: String) -> some View {
        Button(title) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }
    }
}

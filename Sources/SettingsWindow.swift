import SwiftUI
import AppKit

extension Color {
    /// Naranja de la marca (interruptores, sliders y sección elegida).
    static let daylux = Color(red: 0.96, green: 0.53, blue: 0.12)
}

// MARK: - Ventana

enum SettingsSection: String, CaseIterable, Identifiable {
    case curve = "Curva", clouds = "Días nublados", presets = "Atajos"
    case keyboard = "Teclado", monitor = "Monitor", general = "General"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .curve: return "sun.max.fill"
        case .clouds: return "cloud.fill"
        case .presets: return "slider.horizontal.3"
        case .keyboard: return "keyboard.fill"
        case .monitor: return "display"
        case .general: return "gearshape.fill"
        }
    }

    var color: Color {
        switch self {
        case .curve: return .daylux
        case .clouds: return Color(red: 0.29, green: 0.56, blue: 0.85)
        case .presets: return Color(red: 0.63, green: 0.36, blue: 0.84)
        case .keyboard: return Color(red: 0.42, green: 0.45, blue: 0.50)
        case .monitor: return Color(red: 0.16, green: 0.63, blue: 0.60)
        case .general: return Color(red: 0.56, green: 0.56, blue: 0.58)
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
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 660),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Ajustes de DayLux"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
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

/// Fondo translúcido de barra lateral, como en Ajustes del Sistema.
private struct SidebarBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        return v
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct SettingsRootView: View {
    @EnvironmentObject var navigation: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(navigation.section.rawValue)
                    .font(.title2.weight(.semibold))
                    .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 12)
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 2)
                }
                .id(navigation.section)     // cada sección empieza arriba
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea()
        .tint(.daylux)
        .toggleStyle(.switch)
        .background(
            // La app no tiene barra de menús: ⌘W cierra la ventana desde aquí.
            Button("Cerrar") { SettingsWindow.shared.close() }
                .keyboardShortcut("w").opacity(0).accessibilityHidden(true)
        )
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(SettingsSection.allCases) { s in
                let selected = navigation.section == s
                Button { navigation.section = s } label: {
                    HStack(spacing: 9) {
                        Image(systemName: s.icon)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(selected ? Color.white.opacity(0.25) : s.color))
                        Text(s.rawValue).foregroundStyle(selected ? Color.white : Color.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Color.daylux : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 52)      // deja sitio a los botones de la ventana
        .frame(width: 196)
        .background(SidebarBackground())
    }

    @ViewBuilder private var content: some View {
        switch navigation.section {
        case .curve: CurveSettings()
        case .clouds: CloudSettings()
        case .presets: PresetSettings()
        case .keyboard: KeyboardSettings()
        case .monitor: MonitorSettings()
        case .general: GeneralSettings()
        }
    }
}

// MARK: - Piezas comunes

/// Grupo de filas con fondo y borde redondeado.
private struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.09)))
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
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(minHeight: 42)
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
        Row(title, detail) { Toggle(title, isOn: $isOn).labelsHidden() }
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
            Slider(value: $value, in: range) { Text(title) }.labelsHidden().frame(width: 180)
            Text(String(format: format, value)).monospacedDigit().foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
        }
    }
}

private struct Line: View {
    var body: some View { Divider().padding(.leading, 14) }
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

private struct CurveSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                VStack(spacing: 5) {
                    DayCurveView(editable: true, includeOffset: false).frame(height: 200)
                    HStack {
                        Text("0 h"); Spacer(); Text("6 h"); Spacer(); Text("12 h"); Spacer(); Text("18 h"); Spacer(); Text("24 h")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(12)
            }
            HStack(alignment: .top) {
                Note("Clic: añadir punto. Arrastrar: mover. Doble clic: borrar.\nLa mañana y la tarde son independientes, y la curva se adapta sola a cada estación.")
                Spacer()
                Button("Restablecer") { engine.curve = .standard }
            }
            Card {
                SliderRow(title: "Brillo mínimo (noche)",
                          value: Binding(get: { engine.curve.night }, set: { engine.setCurveEnds(night: $0) }),
                          range: 0...100, format: "%.0f %%")
                Line()
                SliderRow(title: "Brillo máximo (mediodía)",
                          value: Binding(get: { engine.curve.noon }, set: { engine.setCurveEnds(noon: $0) }),
                          range: 0...100, format: "%.0f %%")
                Line()
                SliderRow(title: "Altura del sol para el brillo de noche",
                          detail: "−6° es el fin del crepúsculo; 0°, la puesta de sol",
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
                          "Reduce el brillo por encima del mínimo de noche según las nubes",
                          isOn: $engine.cloudEnabled)
                if engine.cloudEnabled {
                    Line()
                    SliderRow(title: "Reducción con el cielo cubierto",
                              detail: "Empieza a notarse a partir del 20 % de nubes",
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
                        .padding(.horizontal, 14).padding(.vertical, 11)
                    }
                }
                Note("La nubosidad es la de tu ubicación, según Open-Meteo. Se consulta cada 30 minutos y necesita internet; sin datos, se usa la curva normal.")
            }
        }
    }
}

// MARK: - Atajos

private struct PresetSettings: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ForEach($engine.presets) { $p in
                    HStack(spacing: 12) {
                        TextField("Nombre", text: $p.name)
                            .textFieldStyle(.roundedBorder).frame(width: 130)
                        Slider(value: Binding(get: { p.value }, set: { p.value = $0.rounded() }), in: 0...100) {
                            Text("Brillo")
                        }
                        .labelsHidden()
                        Text(String(format: "%.0f %%", p.value)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    if p.id != engine.presets.last?.id { Line() }
                }
            }
            Note("Son los tres botones del panel. Al pulsar uno se fija ese brillo y se desactiva el automático; para volver a la curva, activa «Automático según el sol».")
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
                          "Con Mayúsculas + Opción, los pasos son más finos",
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
                Row("Escala DDC del monitor",
                    engine.reportedMax.map { "El monitor informa de un máximo de \($0)" } ?? "En el PA32QCV es 400") {
                    TextField("Escala", value: $engine.ddcMax, format: .number.grouping(.never))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                }
            }
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @EnvironmentObject var engine: Engine

    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card {
                ToggleRow("Abrir al iniciar sesión", isOn: $engine.launchAtLogin)
                Line()
                ToggleRow("Mostrar el % junto al icono", isOn: $engine.showPercent)
            }
            Card {
                ToggleRow("Usar la ubicación del Mac",
                          "Sirve para calcular la altura del sol y consultar las nubes",
                          isOn: $engine.useSystemLocation)
                Line()
                if engine.useSystemLocation {
                    Row("Coordenadas") { Text(engine.locationText).foregroundStyle(.secondary) }
                } else {
                    Row("Latitud") { coordinate("Latitud", $engine.latitude) }
                    Line()
                    Row("Longitud") { coordinate("Longitud", $engine.longitude) }
                }
            }
            Card {
                Row("Copia de seguridad", "La curva, los atajos y el resto de ajustes, en un archivo") {
                    Button("Importar…") { DispatchQueue.main.async { engine.importSettings() } }
                    Button("Exportar…") { DispatchQueue.main.async { engine.exportSettings() } }
                }
            }
            Card {
                Row("Versión") { Text("DayLux \(version)").foregroundStyle(.secondary) }
            }
        }
    }

    private func coordinate(_ title: String, _ value: Binding<Double>) -> some View {
        TextField(title, value: value, format: .number.precision(.fractionLength(4)))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 100)
    }
}

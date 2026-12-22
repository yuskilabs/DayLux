import SwiftUI
import AppKit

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
}

// MARK: - Panel

struct PanelView: View {
    @EnvironmentObject var engine: Engine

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
            }

            Divider()

            HStack {
                Image(systemName: "sun.min")
                Slider(value: Binding(get: { engine.brightness },
                                      set: { engine.userSetBrightness($0) }),
                       in: 0...100)
                Image(systemName: "sun.max")
                Text("\(Int(engine.brightness.rounded()))").monospacedDigit().frame(width: 30, alignment: .trailing)
            }

            Toggle("Automático según el sol", isOn: $engine.autoMode)

            if engine.autoMode && abs(engine.manualOffset) >= 1 {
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
                Button { engine.autoMode = true } label: {
                    VStack(spacing: 0) {
                        Image(systemName: "sun.max")
                        Text("Curva solar").font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(engine.autoMode)
            }
            .controlSize(.small)

            DayCurveView(editable: false)
                .frame(height: 90)

            HStack(spacing: 14) {
                Label(String(format: "%.1f°", engine.elevation), systemImage: "angle")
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

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { engine.showSettings.toggle() }
            } label: {
                HStack {
                    Image(systemName: "gearshape.fill")
                    Text(engine.showSettings ? "Ocultar ajustes" : "Ajustes")
                    Spacer()
                    Image(systemName: engine.showSettings ? "chevron.up" : "chevron.down")
                }
                .font(.body.weight(.medium))
                .padding(.vertical, 8)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if engine.showSettings {
                SettingsView()   // sin desplazamiento: el panel crece hacia abajo
            }

            Divider()

            HStack {
                Button("Volver a buscar monitor") { engine.rediscover() }
                Spacer()
                Button("Salir") { NSApp.terminate(nil) }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 340)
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

// MARK: - Ajustes

struct SettingsView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Brillo mínimo (noche)", value: Binding(get: { engine.curve.night }, set: { engine.setCurveEnds(night: $0) }),
                range: 0...100, format: "%.0f")
            row("Brillo máximo (mediodía)", value: Binding(get: { engine.curve.noon }, set: { engine.setCurveEnds(noon: $0) }),
                range: 0...100, format: "%.0f")
            Button {
                CurveEditorWindow.shared.show()
            } label: {
                Label("Editar curva…", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    .frame(maxWidth: .infinity)
            }
            Toggle("Aprender de mis ajustes", isOn: $engine.learnFromAdjustments)
            Text("Si mantienes un ajuste manual 2 minutos, se guarda como punto de la curva.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Borrar el ajuste manual cada mañana", isOn: $engine.resetOffsetDaily)
            Text(engine.learnFromAdjustments && engine.resetOffsetDaily
                 ? "Al amanecer la curva vuelve a la normalidad. Ojo: con «Aprender de mis ajustes», un ajuste mantenido 2 minutos ya se ha guardado en la curva y no se borra."
                 : "Al amanecer se quita el ajuste manual y la curva vuelve a la normalidad (útil tras un día nublado).")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Bajar el brillo si está nublado", isOn: $engine.cloudEnabled)
            if engine.cloudEnabled {
                row("Reducción con cielo cubierto", value: $engine.cloudStrength, range: 0...60, format: "%.0f %%")
                Text("Baja el brillo por encima del mínimo según la nubosidad (desde el 20 % de nubes). Datos de Open-Meteo para tu ubicación cada 30 min; necesita internet.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !engine.cloudStatus.isEmpty {
                    Text(engine.cloudStatus).font(.caption2).foregroundStyle(.secondary)
                }
            }
            row("Altura del sol para el brillo de noche", value: $engine.darkElevation, range: -18...5, format: "%.0f°")
            Text("Con el sol por debajo de esta altura se usa el brillo mínimo. −6° = fin del crepúsculo, unos 25-30 min después de la puesta; 0° = justo en la puesta.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Text("Atajos de brillo").font(.callout.weight(.medium))
            ForEach($engine.presets) { $p in
                HStack {
                    TextField("Nombre", text: $p.name)
                    TextField("", value: $p.value, format: .number)
                        .frame(width: 44)
                        .multilineTextAlignment(.trailing)
                    Text("%")
                }
            }

            Divider()

            Toggle("Mostrar el % junto al icono", isOn: $engine.showPercent)

            Toggle("Transiciones suaves", isOn: $engine.smoothTransitions)

            Toggle("Teclas de brillo del teclado (F1/F2)", isOn: $engine.keysEnabled)
            if engine.keysEnabled {
                if engine.keysPermission {
                    Text("Teclas de brillo activas. Mayús + Opción: pasos finos").font(.caption2).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Para las teclas de brillo, activa DayLux en Ajustes del Sistema › Privacidad y seguridad › Monitorización de los dispositivos de entrada.")
                            .font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Abrir Privacidad y seguridad") { engine.requestKeysPermission() }.controlSize(.small)
                    }
                }
                Picker("Paso de cada pulsación", selection: $engine.keyStep) {
                    Text("1 %").tag(1.0)
                    Text("2 %").tag(2.0)
                    Text("3 %").tag(3.0)
                    Text("4 %").tag(4.0)
                    Text("5 %").tag(5.0)
                    Text("6 % (16 pasos)").tag(6.25)
                    Text("10 %").tag(10.0)
                }
                Toggle("Usar F1/F2 como teclas de función (no necesita permisos)", isOn: $engine.plainFKeys)
                Text("Actívalo si tienes marcado «Usar F1, F2, etc. como teclas de función estándar» en Ajustes › Teclado.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Text("Escala DDC del monitor")
                Spacer()
                TextField("", value: $engine.ddcMax, format: .number)
                    .frame(width: 60)
                    .multilineTextAlignment(.trailing)
            }
            if let r = engine.reportedMax {
                Text("El monitor informa de un máximo de \(r). En el PA32QCV suele hacer falta 400.")
                    .font(.caption2).foregroundStyle(.secondary)
            }

            Divider()

            Toggle("Usar la ubicación del Mac", isOn: $engine.useSystemLocation)
            HStack {
                Text("Lat")
                TextField("", value: $engine.latitude, format: .number.precision(.fractionLength(4)))
                    .disabled(engine.useSystemLocation)
                Text("Lon")
                TextField("", value: $engine.longitude, format: .number.precision(.fractionLength(4)))
                    .disabled(engine.useSystemLocation)
            }
            Text(engine.locationText).font(.caption2).foregroundStyle(.secondary)

            Divider()

            Toggle("Abrir al iniciar sesión", isOn: $engine.launchAtLogin)

            Divider()

            Text("Copia de seguridad").font(.callout.weight(.medium))
            HStack {
                Button("Exportar ajustes…") { DispatchQueue.main.async { engine.exportSettings() } }
                    .frame(maxWidth: .infinity)
                Button("Importar ajustes…") { DispatchQueue.main.async { engine.importSettings() } }
                    .frame(maxWidth: .infinity)
            }
            Text("Guarda en un archivo la curva, los atajos y el resto de ajustes, o cárgalos desde uno.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private func row(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String, shown: Double? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: format, shown ?? value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}

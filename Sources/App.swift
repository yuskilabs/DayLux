import SwiftUI
import AppKit

@main
struct BrilloSolarApp: App {
    @StateObject private var engine = Engine.shared

    init() {
        // Modo diagnóstico desde Terminal:  BrilloSolar.app/Contents/MacOS/BrilloSolar --probe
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
            Image(nsImage: engine.autoMode ? MenuBarIcon.filled : MenuBarIcon.outline)
        }
        .menuBarExtraStyle(.window)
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
                Banner().frame(height: 34)
                HStack(spacing: 5) {
                    Circle().fill(engine.connected ? Color.green : Color.red).frame(width: 7, height: 7)
                    Text(engine.status).font(.caption).foregroundStyle(.secondary)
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
                HStack {
                    Text(String(format: "Ajuste manual sobre la curva: %+.0f", engine.manualOffset))
                        .font(.caption)
                    Spacer()
                    Button("Quitar") { engine.resetOffset() }.controlSize(.small)
                }
            }

            CurveChart(points: engine.curvePoints, now: dayFraction())
                .frame(height: 80)

            HStack(spacing: 14) {
                Label(String(format: "%.1f°", engine.elevation), systemImage: "angle")
                Label(engine.day.sunrise.map { timeFormat.string(from: $0) } ?? "–", systemImage: "sunrise")
                Label(engine.day.sunset.map { timeFormat.string(from: $0) } ?? "–", systemImage: "sunset")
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

    private func dayFraction() -> Double {
        let start = Calendar.current.startOfDay(for: Date())
        return Date().timeIntervalSince(start) / 86400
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
                .accessibilityLabel("BrilloSolar")
        } else {
            Text("BrilloSolar").font(.system(size: 20, weight: .bold, design: .rounded))
        }
    }
}

// MARK: - Ajustes

struct SettingsView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Brillo mínimo (noche)", value: $engine.minBrightness, range: 0...100, format: "%.0f")
            row("Brillo máximo (mediodía)", value: $engine.maxBrightness, range: 0...100, format: "%.0f")
            // Escala logarítmica: 0,05-5 con la misma precisión en valores pequeños y grandes.
            row("Curva (1 = lineal, <1 sube antes)",
                value: Binding(get: { log10(engine.curveFactor) },
                               set: { engine.curveFactor = (pow(10, $0) * 100).rounded() / 100 }),
                range: log10(0.05)...log10(5), format: "%.2f", shown: engine.curveFactor)
            row("Sol a partir del cual es «noche»", value: $engine.darkElevation, range: -18...5, format: "%.0f°")

            Toggle("Transiciones suaves", isOn: $engine.smoothTransitions)

            Toggle("Teclas de brillo del teclado (F1/F2)", isOn: $engine.keysEnabled)
            if engine.keysEnabled {
                if engine.keysPermission {
                    Text("Teclas de brillo activas. Mayús + Opción: pasos finos").font(.caption2).foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Para las teclas de brillo, activa BrilloSolar en Ajustes del Sistema › Privacidad y seguridad › Monitorización de los dispositivos de entrada.")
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

// MARK: - Gráfica de la curva del día

struct CurveChart: View {
    let points: [Double]   // 97 valores (cada 15 min), 0-100
    let now: Double        // fracción del día (0-1)

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let path = Path { p in
                for (i, v) in points.enumerated() {
                    let x = w * Double(i) / Double(max(points.count - 1, 1))
                    let y = h - h * v / 100
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05))
                ForEach([6, 12, 18], id: \.self) { hour in
                    Rectangle().fill(Color.primary.opacity(0.08))
                        .frame(width: 1, height: h)
                        .offset(x: w * Double(hour) / 24)
                }
                path.stroke(Color.orange, lineWidth: 2)
                Rectangle().fill(Color.accentColor)
                    .frame(width: 2, height: h)
                    .offset(x: w * now - 1)
            }
        }
    }
}

import SwiftUI
import CoreText

// MARK: - Cabecera

/// El cielo de ahora, con el arco del día y el brillo en grande.
struct SkyHeader: View {
    @EnvironmentObject var engine: Engine

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    var body: some View {
        let now = Date()
        let progress = DayProgress(now: now, day: engine.day, elevation: engine.elevation)
        let phase = Moon.phase(at: now)
        let scene = engine.skyScene
        ZStack(alignment: .top) {
            SkyView(scene: scene, clouds: CloudRequest(scene: scene, progress: progress, now: now)).equatable()
            DayArc(progress: progress, moonPhase: phase, southern: engine.latitude < 0, gray: scene.gray)
                .frame(width: 282, height: 170)
                .padding(.top, 26)
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(engine.brightness.rounded()))").font(.kanit(58)).monospacedDigit()
                    Text("%").font(.kanit(24))
                }
                .frame(height: 58)
                Text(engine.skyText)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: 196)
            }
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            .padding(.top, 91)
            .accessibilityElement(children: .combine)
            HStack {
                time(progress.start, progress.night ? "sunset.fill" : "sunrise.fill", progress.night ? "Ocaso" : "Amanecer")
                Spacer()
                time(progress.end, progress.night ? "sunrise.fill" : "sunset.fill", progress.night ? "Amanecer" : "Ocaso")
            }
            .padding(.horizontal, 27).padding(.top, 180)
        }
        .foregroundStyle(.white)
        .frame(height: 214)
        .clipped()
        .contentShape(Rectangle())
        .help([progress.remaining(at: now), progress.night ? Moon.name(phase) : nil].compactMap { $0 }.joined(separator: " · "))
    }

    private func time(_ date: Date?, _ icon: String, _ name: String) -> some View {
        let text = date.map { Self.timeFormat.string(from: $0) } ?? "–"
        return HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text).monospacedDigit()
        }
        .font(.system(size: 11.5, weight: .semibold))
        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        .frame(width: 74)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(text)")
    }
}

// MARK: - Letra de la marca

extension Font {
    private static let kanitLoaded: Bool = {
        guard let url = Bundle.main.url(forResource: "Kanit-Medium", withExtension: "ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    /// Kanit, la letra del logo, para cifras y títulos.
    static func kanit(_ size: CGFloat) -> Font {
        kanitLoaded ? .custom("Kanit-Medium", fixedSize: size) : .system(size: size, weight: .semibold, design: .rounded)
    }
}

// MARK: - Módulos

extension View {
    /// Fondo de los módulos del panel.
    func module(radius: CGFloat = 17, tint: Color = .primary, opacity: Double = 0.065) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint.opacity(opacity)))
    }
}

/// Slider grueso de brillo, como el del Centro de control.
struct BrightnessSlider: View {
    @Binding var value: Double

    private let height: CGFloat = 36

    var body: some View {
        GeometryReader { g in
            let travel = max(1, g.size.width - height)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.13))
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.98, green: 0.50, blue: 0.23), Color(red: 1, green: 0.71, blue: 0.17)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: height + travel * min(1, max(0, value / 100)))
                Image(systemName: "sun.max.fill").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                    .frame(width: height)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                value = min(100, max(0, Double((v.location.x - height / 2) / travel) * 100))
            })
        }
        .frame(height: height)
        .accessibilityRepresentation {
            Slider(value: $value, in: 0...100, step: 1) { Text("Brillo") }
        }
    }
}

/// Módulo que se activa y se desactiva al pulsarlo.
struct ToggleTile: View {
    var title: String
    var detail: String
    var icon: String
    var color: Color
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isOn ? Color.white : Color.secondary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(isOn ? color : Color.primary.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(10)
        }
        .buttonStyle(ModuleButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "Activado, \(detail)" : "Desactivado")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isOn.toggle() }
    }
}

/// Horas bajo la gráfica, cada una en su sitio.
struct HourScale: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        let window = DayWindow(engine)
        GeometryReader { g in
            ForEach(window.hours, id: \.self) { hour in
                Text("\(hour) h").fixedSize()
                    .position(x: g.size.width * window.place(Double(hour) / 24), y: 7)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

/// La curva de hoy sobre el cielo, igual que en Ajustes. Al pasar el ratón muestra la hora y el brillo exacto.
struct CurveModule: View {
    @EnvironmentObject var engine: Engine
    @State private var reading: String?

    var body: some View {
        ZStack(alignment: .top) {
            SkyView(scene: engine.skyScene).equatable()
            DayCurveView(editable: false, bleed: 26) { reading = $0 }
                .padding(.top, 32).padding(.bottom, 26)
            HStack {
                Text("Tu curva")
                Spacer()
                Text(reading ?? String(format: "%.0f–%.0f %%", engine.curve.night, engine.curve.noon)).monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
            .padding(.horizontal, 13).padding(.top, 10)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            HourScale()
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .padding(.bottom, 6)
                .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .frame(height: 176)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}

// MARK: - Botones

/// Módulo que se puede pulsar: se marca al pasar el ratón y al pulsarlo.
struct ModuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { ModuleButton(configuration: configuration) }

    private struct ModuleButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .module(opacity: configuration.isPressed ? 0.16 : (hovering ? 0.10 : 0.065))
                .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .onHover { hovering = $0 }
        }
    }
}

/// Icono suelto, con fondo solo al pasar el ratón.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { IconButton(configuration: configuration) }

    private struct IconButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.17 : (hovering ? 0.09 : 0))))
                .contentShape(Circle())
                .onHover { hovering = $0 }
        }
    }
}

/// Botón naranja de «Actualizar».
struct AccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(Color.daylux))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

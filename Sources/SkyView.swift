import SwiftUI
import AppKit
import CoreText

// MARK: - Colores del cielo

/// Color del cielo según la altura del sol, la mitad del día y lo gris que esté.
struct SkyPalette {
    typealias RGB = SIMD3<Double>
    let top, middle, bottom: RGB

    private init(_ top: Int, _ middle: Int, _ bottom: Int) {
        func rgb(_ hex: Int) -> RGB {
            RGB(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) / 255
        }
        self.init(top: rgb(top), middle: rgb(middle), bottom: rgb(bottom))
    }

    private init(top: RGB, middle: RGB, bottom: RGB) {
        self.top = top; self.middle = middle; self.bottom = bottom
    }

    private func mixed(with other: SkyPalette, _ k: Double) -> SkyPalette {
        SkyPalette(top: top + (other.top - top) * k, middle: middle + (other.middle - middle) * k,
                   bottom: bottom + (other.bottom - bottom) * k)
    }

    private static let night = SkyPalette(0x070B1F, 0x131B42, 0x28335F)
    private static let noon = SkyPalette(0x1C62BD, 0x3F8FDD, 0x7FB8EC)
    private static let cloudy = SkyPalette(0x4F5D6E, 0x73818F, 0x98A4AF)

    /// Altura del sol y color de un cielo despejado, de noche a pleno día.
    private static let dawn: [(Double, SkyPalette)] = [
        (-12, night), (-6, SkyPalette(0x141C48, 0x46467F, 0x9A6488)), (0, SkyPalette(0x33406F, 0xB9637C, 0xF5A868)),
        (8, SkyPalette(0x2F6BB5, 0x6E9FCF, 0xDDB48C)), (16, noon)]
    private static let dusk: [(Double, SkyPalette)] = [
        (-12, night), (-6, SkyPalette(0x15164A, 0x54336F, 0xA04E68)), (0, SkyPalette(0x2A2458, 0x9C3F6C, 0xF0854A)),
        (8, SkyPalette(0x33609F, 0x8794B8, 0xE5A873)), (16, noon)]

    static func at(elevation e: Double, afternoon: Bool, dullness: Double) -> SkyPalette {
        let steps = afternoon ? dusk : dawn
        var clear = e <= steps[0].0 ? steps[0].1 : steps[steps.count - 1].1
        for i in 1..<steps.count where e > steps[i - 1].0 && e <= steps[i].0 {
            clear = steps[i - 1].1.mixed(with: steps[i].1, (e - steps[i - 1].0) / (steps[i].0 - steps[i - 1].0))
        }
        let daylight = min(1, max(0, (e + 6) / 12))     // de noche las nubes no aclaran el cielo
        return clear.mixed(with: cloudy, min(1, max(0, dullness)) * daylight * 0.92)
    }

    var gradient: LinearGradient {
        func color(_ c: RGB) -> Color { Color(red: c.x, green: c.y, blue: c.z) }
        return LinearGradient(stops: [.init(color: color(top), location: 0), .init(color: color(middle), location: 0.55),
                                      .init(color: color(bottom), location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

/// Fondo de cielo, con estrellas de noche.
struct SkyBackground: View {
    var elevation: Double
    var afternoon: Bool
    var dullness: Double

    var body: some View {
        let stars = min(1, max(0, (-elevation - 5) / 7)) * (1 - 0.8 * dullness)
        SkyPalette.at(elevation: elevation, afternoon: afternoon, dullness: dullness).gradient
            .overlay {
                if stars > 0 { Stars().opacity(stars) }
            }
            .accessibilityHidden(true)
    }
}

/// Estrellas siempre en el mismo sitio, repartidas por la parte alta.
private struct Stars: View {
    var body: some View {
        Canvas { context, size in
            for i in 0..<60 {
                let n = Double(i)
                let x = (n * 0.754877666).truncatingRemainder(dividingBy: 1) * size.width
                let y = (n * 0.569840291).truncatingRemainder(dividingBy: 1) * size.height * 0.75
                let r = i % 5 == 0 ? 1.1 : 0.65
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity(0.35 + Double(i % 4) * 0.15)))
            }
        }
    }
}

// MARK: - Cabecera del panel

/// El cielo de ahora, con el brillo en grande y el sol sobre la curva del día.
struct SkyHeader: View {
    @EnvironmentObject var engine: Engine

    static let height: CGFloat = 206

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    var body: some View {
        ZStack(alignment: .topLeading) {
            SkyBackground(elevation: engine.elevation, afternoon: engine.isAfternoon(Date()), dullness: engine.skyDullness)
            DayCurveView(editable: false, bleed: 36)
                .padding(.top, 58).padding(.bottom, 36)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Int(engine.brightness.rounded()))").font(.kanit(50)).monospacedDigit()
                    Text("%").font(.kanit(24))
                }
                .frame(height: 50)
                Text(engine.dayPeriod).font(.system(size: 12, weight: .semibold))
            }
            .shadow(color: .black.opacity(0.28), radius: 4, y: 1)
            .padding(.leading, 18).padding(.top, 14)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
        .overlay(alignment: .bottom) {
            HStack {
                time(engine.day.sunrise, "sunrise.fill", "Amanecer")
                Spacer()
                if engine.cloudEnabled, let c = engine.cloudCover {
                    Label(String(format: "%.0f %%", c), systemImage: "cloud.fill").help(engine.cloudStatus)
                    Spacer()
                }
                time(engine.day.sunset, "sunset.fill", "Ocaso")
            }
            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .padding(.horizontal, 18).padding(.bottom, 10)
        }
        .foregroundStyle(.white)
        .frame(height: Self.height)
        .clipped()
    }

    private func time(_ date: Date?, _ icon: String, _ name: String) -> some View {
        Label(date.map { Self.timeFormat.string(from: $0) } ?? "–", systemImage: icon)
            .labelStyle(.titleAndIcon)
            .help(name)
            .accessibilityLabel("\(name): \(date.map { Self.timeFormat.string(from: $0) } ?? "–")")
    }
}

// MARK: - Letra de la marca

extension Font {
    private static let kanitLoaded: Bool = {
        guard let url = Bundle.main.url(forResource: "Kanit-Medium", withExtension: "ttf") else { return false }
        return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()

    /// Kanit, la letra del logo, para las cifras grandes.
    static func kanit(_ size: CGFloat) -> Font {
        kanitLoaded ? .custom("Kanit-Medium", fixedSize: size) : .system(size: size, weight: .semibold, design: .rounded)
    }
}

// MARK: - Botones del panel

/// Botón redondeado y plano, que se marca al pasar el ratón y al pulsarlo.
struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { SoftButton(configuration: configuration) }

    private struct SoftButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.17 : (hovering ? 0.11 : 0.065))))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

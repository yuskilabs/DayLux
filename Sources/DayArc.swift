import SwiftUI

/// En qué punto del día (del amanecer al ocaso) o de la noche (del ocaso al amanecer) estamos.
struct DayProgress {
    var night: Bool
    /// 0 al empezar, 1 al acabar.
    var fraction: Double
    var start: Date?, end: Date?

    init(now: Date, day: Solar.DayInfo, elevation: Double) {
        guard let sunrise = day.sunrise, let sunset = day.sunset, sunrise < sunset else {
            // Sol de medianoche o noche polar
            night = elevation < -0.833
            fraction = 0.5
            return
        }
        // Los días seguidos se parecen: el ocaso de ayer y el amanecer de mañana, a un día de los de hoy.
        let from: Date, to: Date
        if now < sunrise { (night, from, to) = (true, sunset.addingTimeInterval(-86400), sunrise) }
        else if now > sunset { (night, from, to) = (true, sunset, sunrise.addingTimeInterval(86400)) }
        else { (night, from, to) = (false, sunrise, sunset) }
        fraction = min(1, max(0, now.timeIntervalSince(from) / to.timeIntervalSince(from)))
        start = from
        end = to
    }

    /// «Quedan 2 h 05 min de sol», para la ayuda del arco.
    func remaining(at now: Date) -> String? {
        guard let end else { return nil }
        let minutes = max(0, Int(end.timeIntervalSince(now) / 60))
        let time = minutes >= 60 ? String(format: "%d h %02d min", minutes / 60, minutes % 60) : "\(minutes) min"
        return night ? "Faltan \(time) para el amanecer" : "Quedan \(time) de sol"
    }
}

/// Fase de la luna: 0 nueva, 0,25 cuarto creciente, 0,5 llena, 0,75 cuarto menguante.
enum Moon {
    static func phase(at date: Date) -> Double {
        let cycles = (date.timeIntervalSince1970 - 947_182_440) / 86400 / 29.530588853      // desde la luna nueva del 6/1/2000
        return cycles - cycles.rounded(.down)
    }

    static func name(_ phase: Double) -> String {
        switch phase {
        case ..<0.03, 0.97...: return "Luna nueva"
        case ..<0.22: return "Luna creciente"
        case ..<0.28: return "Cuarto creciente"
        case ..<0.47: return "Luna creciente"
        case ..<0.53: return "Luna llena"
        case ..<0.72: return "Luna menguante"
        case ..<0.78: return "Cuarto menguante"
        default: return "Luna menguante"
        }
    }
}

/// El arco del logo, con el sol (o la luna) donde va el día (o la noche).
struct DayArc: View {
    var progress: DayProgress
    var moonPhase: Double
    /// En el hemisferio sur la luna se ve al revés.
    var southern = false
    /// Con el cielo gris, el sol se apaga un poco.
    var gray = 0.0

    var body: some View {
        Canvas { context, size in
            let r = size.width * 0.4
            let center = CGPoint(x: size.width / 2, y: size.width / 2)
            func point(_ t: Double, _ offset: Double) -> CGPoint {
                CGPoint(x: center.x - (r + offset) * cos(.pi * t), y: center.y - (r + offset) * sin(.pi * t))
            }
            /// Tramo del arco, afilado en los extremos.
            func band(_ a: Double, _ b: Double) -> Path {
                let ts: [Double] = (0...80).map { a + (b - a) * Double($0) / 80 }
                func half(_ t: Double) -> Double {
                    let bulge: Double = pow(max(0, sin(Double.pi * t)), 0.8)
                    return 1.5 + 6.5 * bulge
                }
                var p = Path()
                let outside: [CGPoint] = ts.map { point($0, half($0)) }
                let inside: [CGPoint] = ts.reversed().map { point($0, -half($0)) }
                p.addLines(outside + inside)
                p.closeSubpath()
                return p
            }
            let t = progress.fraction, gap = 0.062
            if t + gap < 1 {
                // Una sombra fina lo separa de las nubes blancas.
                var ahead = context
                ahead.addFilter(.shadow(color: .black.opacity(0.45), radius: 2.5))
                ahead.fill(band(t + gap, 1), with: .color(.white.opacity(0.42)))
            }
            if t > gap {
                let colors = progress.night
                    ? [Color(red: 0.44, green: 0.50, blue: 0.82), Color(red: 0.76, green: 0.80, blue: 1)]
                    : [Color(red: 1, green: 0.38, blue: 0.22), Color(red: 1, green: 0.76, blue: 0.18)]
                context.fill(band(0, t - gap), with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: center.x - r, y: 0),
                                                                     endPoint: CGPoint(x: center.x + r, y: 0)))
            }
            let spot = point(t, 0)
            if progress.night { moon(context, at: spot) } else { sun(context, at: spot, angle: atan2(spot.y - center.y, spot.x - center.x)) }
        }
        .accessibilityHidden(true)
    }

    private func sun(_ context: GraphicsContext, at c: CGPoint, angle: Double) {
        let gold = Color(red: 1, green: 0.69 + 0.08 * gray, blue: 0.35 * gray)
        for i in -2...2 {
            let a: Double = angle + Double(i) * 0.52
            var ray = Path()
            ray.move(to: CGPoint(x: c.x + 17 * cos(a), y: c.y + 17 * sin(a)))
            ray.addLine(to: CGPoint(x: c.x + 23 * cos(a), y: c.y + 23 * sin(a)))
            context.stroke(ray, with: .color(gold.opacity(1 - 0.35 * gray)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
        }
        context.fill(Path(ellipseIn: CGRect(x: c.x - 11.5, y: c.y - 11.5, width: 23, height: 23)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.88, blue: 0.48 + 0.2 * gray), gold]),
                                           center: CGPoint(x: c.x - 2.5, y: c.y - 3.5), startRadius: 0, endRadius: 14))
    }

    private func moon(_ outer: GraphicsContext, at c: CGPoint) {
        let r = 11.5
        let waning = moonPhase > 0.5
        let edge = cos(2 * .pi * (waning ? 1 - moonPhase : moonPhase))       // 1 nueva, 0 cuarto, -1 llena
        let side = waning != southern ? -1.0 : 1.0
        let angles: [Double] = (0...40).map { Double($0) / 40 * Double.pi - Double.pi / 2 }
        var lit = Path()
        func limb(_ a: Double, _ width: Double) -> CGPoint { CGPoint(x: c.x + side * width * cos(a), y: c.y + r * sin(a)) }
        let rim: [CGPoint] = angles.map { limb($0, r) }
        let inner: [CGPoint] = angles.reversed().map { limb($0, edge * r) }
        lit.addLines(rim + inner)
        lit.closeSubpath()
        outer.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                   with: .color(Color(red: 0.27, green: 0.31, blue: 0.48)))
        outer.drawLayer { context in
            context.addFilter(.shadow(color: Color(red: 0.78, green: 0.83, blue: 1).opacity(0.7), radius: 6))
            context.fill(lit, with: .radialGradient(Gradient(colors: [.white, Color(red: 0.79, green: 0.83, blue: 1)]),
                                                    center: CGPoint(x: c.x - 3, y: c.y - 4), startRadius: 0, endRadius: 17))
        }
    }
}

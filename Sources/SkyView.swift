import SwiftUI

/// Cómo está el cielo en un momento: altura del sol y tiempo que hace.
struct SkyScene: Equatable {
    var elevation = 30.0
    var afternoon = false
    /// Nubes de cada capa, en %.
    var low = 0.0, mid = 0.0, high = 0.0
    /// Lluvia en mm/h y nieve en cm/h.
    var rain = 0.0, snow = 0.0
    var fog = false, storm = false

    /// Luz de día: 0 de noche, 1 con el sol ya alto.
    var daylight: Double { min(1, max(0, (elevation + 8) / 14)) }

    /// Lo gris que se ve (0-1).
    var gray: Double {
        let l: Double = pow(low / 100, 2.2), m: Double = 0.75 * pow(mid / 100, 2.2), h: Double = 0.25 * pow(high / 100, 2)
        var v = max(l, m, h)
        if rain > 0 || snow > 0 { v = max(v, 0.75) }
        if fog { v = max(v, 0.8) }
        if storm { v = max(v, 0.95) }
        return min(1, v)
    }

    /// El tiempo en dos palabras.
    var summary: String {
        if storm { return "tormenta" }
        if snow > 0 { return "nieve" }
        if rain >= 4 { return "lluvia fuerte" }
        if rain >= 0.5 { return "lluvia" }
        if rain > 0 { return "llovizna" }
        if fog { return "niebla" }
        let most = max(low, mid, high)
        if most < 12 { return "despejado" }
        if max(low, mid) >= 88 { return "cubierto" }
        if most < 35 { return "pocas nubes" }
        if low == most { return "nubes bajas" }
        return mid == most ? "nubes medias" : "nubes altas"
    }
}

// MARK: - Colores

private typealias RGB = SIMD3<Double>

private func rgb(_ hex: Int) -> RGB {
    RGB(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) / 255
}
private func mix(_ a: RGB, _ b: RGB, _ k: Double) -> RGB { a + (b - a) * k }
private func color(_ c: RGB, _ alpha: Double = 1) -> Color { Color(red: c.x, green: c.y, blue: c.z).opacity(alpha) }
private func clamp(_ v: Double) -> Double { min(1, max(0, v)) }

/// Colores que cambian con la altura del sol.
private struct ColorRamp {
    let steps: [(elevation: Double, colors: [RGB])]

    init(_ steps: [(Double, [Int])]) { self.steps = steps.map { ($0.0, $0.1.map(rgb)) } }

    func at(_ e: Double) -> [RGB] {
        guard let i = steps.firstIndex(where: { e <= $0.elevation }) else { return steps[steps.count - 1].colors }
        guard i > 0 else { return steps[0].colors }
        let a = steps[i - 1], b = steps[i]
        let k = (e - a.elevation) / (b.elevation - a.elevation)
        return zip(a.colors, b.colors).map { mix($0, $1, k) }
    }

    /// Cielo despejado: arriba, centro y horizonte.
    static let dawn = ColorRamp([
        (-18, [0x050817, 0x0D1433, 0x1A2347]), (-12, [0x0A1030, 0x1B2452, 0x3A3A6B]), (-6, [0x18214F, 0x4B4A86, 0xA56D8B]),
        (-2, [0x2A3970, 0x8A6A96, 0xE79A86]), (1, [0x3B5590, 0xB98A9C, 0xF7B27C]), (5, [0x3A6BB0, 0x86A3C8, 0xF0C795]),
        (11, [0x2A69B8, 0x64A0D8, 0xB9D3E4]), (22, [0x1B5FBD, 0x3D8CDB, 0x86BDEC]), (45, [0x1453B4, 0x2C7FD8, 0x72B2EC])])
    static let dusk = ColorRamp([
        (-18, [0x050817, 0x0D1433, 0x1A2347]), (-12, [0x0B0E30, 0x241F52, 0x4A3266]), (-6, [0x1A1850, 0x5B3576, 0xB5506A]),
        (-2, [0x2B2A68, 0x97437A, 0xEE6F52]), (1, [0x3A4283, 0xB8607C, 0xFB9550]), (5, [0x3B62A6, 0x9D98B4, 0xF6B878]),
        (11, [0x2E67B2, 0x74A2D0, 0xD6CDBB]), (22, [0x1B5FBD, 0x3D8CDB, 0x86BDEC]), (45, [0x1453B4, 0x2C7FD8, 0x72B2EC])])
    /// Nubes: parte iluminada y sombra.
    static let dawnClouds = ColorRamp([
        (-14, [0x2C3658, 0x141B38]), (-6, [0x7F7199, 0x3B3560]), (-1, [0xFFB9A0, 0x80638C]), (4, [0xFFE3C2, 0xB594A4]), (12, [0xFFFFFF, 0xB4C7DD])])
    static let duskClouds = ColorRamp([
        (-14, [0x2C3658, 0x141B38]), (-6, [0x8A5F86, 0x3B3560]), (-1, [0xFF9F86, 0x7A4672]), (4, [0xFFE3C2, 0xB594A4]), (12, [0xFFFFFF, 0xB4C7DD])])
}

private extension SkyScene {
    /// Arriba, centro y horizonte.
    var skyColors: [RGB] {
        let overcast: [Int]
        if storm { overcast = [0x2B3040, 0x474D60, 0x6A7080] }
        else if rain > 0 || snow > 0 { overcast = [0x3E4B5C, 0x5F6E7F, 0x8593A0] }
        else if fog { overcast = [0x74808A, 0x8D979F, 0xA5ADB3] }
        else { overcast = [0x55677B, 0x7B8B9B, 0xA3B0BB] }
        // Al amanecer y al atardecer, un cielo cubierto conserva algo de color.
        let k = gray * (elevation < 4 && !storm && rain == 0 ? 0.68 : 0.9)
        return zip((afternoon ? ColorRamp.dusk : .dawn).at(elevation), overcast).map {
            mix($0, mix(rgb(0x0A0E1E), rgb($1), 0.12 + 0.88 * daylight), k)
        }
    }

    var cloudColors: (light: RGB, shade: RGB) {
        let c = (afternoon ? ColorRamp.duskClouds : .dawnClouds).at(elevation)
        let k = gray * 0.84, lum = 0.12 + 0.88 * daylight
        return (mix(c[0], mix(rgb(0x1C2236), rgb(storm ? 0x6D7686 : (rain > 0 ? 0x96A1AD : 0xC6CFD7)), lum), k),
                mix(c[1], mix(rgb(0x0E1224), rgb(storm ? 0x3A4152 : (rain > 0 ? 0x5B6876 : 0x8492A0)), lum), k))
    }
}

// MARK: - Dibujo del cielo

/// Cielo con sus estrellas, nubes de cada tipo, niebla, lluvia, nieve o tormenta.
/// Es fijo: solo se vuelve a dibujar cuando cambia la escena.
struct SkyView: View, Equatable {
    var scene: SkyScene
    /// En el editor de la curva solo interesan los colores.
    var weather = true

    var body: some View {
        Canvas { context, size in
            SkyPainter(scene: scene, size: size).paint(context, weather: weather)
        }
        .accessibilityHidden(true)
    }
}

private struct SkyPainter {
    let scene: SkyScene
    let size: CGSize
    private let light: RGB, shade: RGB

    init(scene: SkyScene, size: CGSize) {
        self.scene = scene
        self.size = size
        (light, shade) = scene.cloudColors
    }

    private var w: Double { size.width }
    private var h: Double { size.height }

    /// Número «al azar» entre 0 y 1, siempre el mismo para los mismos índices.
    private func random(_ i: Int, _ k: Int) -> Double {
        let v = sin(Double(i) * 127.1 + Double(k) * 311.7) * 43758.5453
        return v - v.rounded(.down)
    }
    /// Reparto uniforme de puntos, sin repetirse.
    private func spread(_ i: Int) -> (x: Double, y: Double) {
        ((Double(i) * 0.754877666).truncatingRemainder(dividingBy: 1), (Double(i) * 0.569840291).truncatingRemainder(dividingBy: 1))
    }
    private func oval(_ x: Double, _ y: Double, _ a: Double, _ b: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - a, y: y - b, width: 2 * a, height: 2 * b))
    }
    private func vertical(_ stops: [Gradient.Stop], from y0: Double, to y1: Double) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1))
    }

    func paint(_ context: GraphicsContext, weather: Bool) {
        let c = scene.skyColors
        let all = Path(CGRect(origin: .zero, size: size))
        context.fill(all, with: vertical([.init(color: color(c[0]), location: 0), .init(color: color(c[1]), location: 0.55),
                                          .init(color: color(c[2]), location: 1)], from: 0, to: h))
        stars(context)
        guard weather else { return }
        if scene.high > 4 { cirrus(context) }
        if scene.mid > 4 { altocumulus(context) }
        if scene.low > 4 { lowClouds(context) }
        if scene.fog { fog(context) }
        if scene.storm { lightning(context) }
        if scene.rain > 0 { rain(context) }
        if scene.snow > 0 { snow(context) }

        // Oscurece un poco detrás de la cifra y de las horas para que se lean con cualquier cielo.
        let cover = scene.fog ? 1 : max(scene.low, scene.mid, scene.high * 0.5) / 100
        let navy = Color(red: 0.05, green: 0.09, blue: 0.20)
        context.fill(all, with: .radialGradient(Gradient(colors: [navy.opacity(0.36 * cover), navy.opacity(0)]),
                                                center: CGPoint(x: w / 2, y: h * 0.56), startRadius: 0, endRadius: 86))
        context.fill(all, with: vertical([.init(color: navy.opacity(0), location: 0), .init(color: navy.opacity(0.36), location: 1)],
                                         from: h * 0.7, to: h))
    }

    private func stars(_ context: GraphicsContext) {
        let cover: Double = max(scene.low, scene.mid * 0.8, scene.high * 0.3) / 91
        let visible: Double = clamp((-scene.elevation - 5) / 8) * (1 - clamp(cover))
        guard visible > 0 else { return }
        for i in 0..<60 {
            let p = spread(i), r = i % 5 == 0 ? 1.1 : 0.65
            let alpha: Double = visible * (0.35 + Double(i % 4) * 0.15)
            context.fill(oval(p.x * w, p.y * h * 0.8, r, r), with: .color(.white.opacity(alpha)))
        }
    }

    /// Nubes altas: hebras finas.
    private func cirrus(_ outer: GraphicsContext) {
        let places: [(x: Double, y: Double)] = [(0.16, 0.2), (0.78, 0.16), (0.02, 0.5), (0.9, 0.5), (0.45, 0.08), (0.66, 0.36), (0.25, 0.42)]
        outer.drawLayer { context in
            context.addFilter(.blur(radius: 0.8))
            if scene.high > 70 {
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color(light, 0.16 * (scene.high - 70) / 30)))
            }
            for i in 0..<min(places.count, Int((scene.high / 100 * 7).rounded(.up))) {
                for j in 0..<7 {
                    let dx: Double = random(i, j) * 26 - 30
                    let dy: Double = Double(j) * 3.6 + random(j, i) * 3 - 10
                    let x: Double = places[i].x * w + dx, y: Double = places[i].y * h + dy
                    let l: Double = 46 + random(i, j + 9) * 50
                    let rise: Double = 15 + random(j, i + 2) * 8
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: y))
                    p.addCurve(to: CGPoint(x: x + l, y: y - rise),
                               control1: CGPoint(x: x + l * 0.35, y: y - 9), control2: CGPoint(x: x + l * 0.7, y: y - 5))
                    context.stroke(p, with: .color(color(light, 0.16 + random(i, j + 3) * 0.3)),
                                   style: StrokeStyle(lineWidth: 0.8 + random(j, i + 4) * 1.7, lineCap: .round))
                }
            }
        }
    }

    /// Nubes medias: grupos de copos pequeños.
    private func altocumulus(_ outer: GraphicsContext) {
        let places: [(x: Double, y: Double)] = [(0.84, 0.2), (0.12, 0.24), (0.96, 0.55), (0.01, 0.58), (0.4, 0.09), (0.66, 0.08), (0.27, 0.45)]
        outer.drawLayer { context in
            context.addFilter(.blur(radius: 1.2))
            if scene.mid > 75 {
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .color(color(mix(light, shade, 0.4), 0.4 * (scene.mid - 75) / 25)))
            }
            for i in 0..<min(places.count, Int((scene.mid / 100 * 7).rounded(.up))) {
                for r in 0..<4 {
                    for q in 0..<6 where random(i * 7 + r, q) > 0.2 {
                        let edge: Double = 1 - abs(Double(q) - 2.5) / 5         // los del centro del grupo, más grandes
                        let column = Double(q) - 2.5, row = Double(r) - 1.5
                        let dx: Double = column * 14.5 + row * 5 + random(q, i + r) * 8
                        let dy: Double = row * 8 - column * 1.2 + random(r, q + i) * 5 - 3
                        let x: Double = places[i].x * w + dx, y: Double = places[i].y * h + dy
                        let a: Double = (4.5 + random(q + r, i) * 4.5) * edge + 1.5
                        let b: Double = (2.6 + random(i, q + r) * 1.8) * edge + 0.8
                        context.fill(oval(x, y + 1.7, a, b), with: .color(color(shade, 0.35)))
                        context.fill(oval(x, y, a, b), with: .color(color(light, 0.4 + random(r, q + i * 3) * 0.3)))
                    }
                }
            }
        }
    }

    /// Nubes bajas: cúmulos sueltos y, si casi tapan el cielo, una capa continua detrás.
    private func lowClouds(_ context: GraphicsContext) {
        let deck = clamp((scene.low - 65) / 30)
        if deck > 0 {
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 5))
                for r in 0..<4 {
                    for q in 0..<7 {
                        let shift: Double = r % 2 == 1 ? 0.5 : 0
                        let x: Double = (Double(q) + shift) / 6.2 * w
                        let y: Double = h * Double(r) * 0.13 + random(q, r) * 12
                        let a: Double = 38 + random(r, q) * 22
                        let b: Double = 15 + random(q + 3, r) * 8
                        layer.fill(oval(x, y, a, b), with: vertical([.init(color: color(light, 0.55 * deck), location: 0),
                                                                     .init(color: color(shade, 0.6 * deck), location: 1)], from: y - b, to: y + b))
                    }
                }
            }
        }
        let places: [(x: Double, y: Double, scale: Double)] = [(0.1, 0.3, 0.85), (0.92, 0.38, 0.95), (0.8, 0.12, 0.62), (0.24, 0.09, 0.58), (0.0, 0.68, 0.85), (1.0, 0.72, 0.8), (0.52, 0.05, 0.7)]
        for i in 0..<min(places.count, Int((scene.low / 100 * 8).rounded(.up))) {
            cumulus(context, x: places[i].x * w, y: places[i].y * h, scale: places[i].scale * (0.8 + scene.low / 250),
                    index: i, opacity: 0.93 - deck * 0.3)
        }
    }

    private func cumulus(_ outer: GraphicsContext, x: Double, y: Double, scale: Double, index i: Int, opacity: Double) {
        let flip = i % 2 == 0 ? 1.0 : -1.0
        let base: [(x: Int, y: Int, r: Int)] = [(-30, 0, 13), (-15, -9, 16), (3, -15, 20), (20, -7, 15), (33, 1, 11)]
        let puffs: [(x: Double, y: Double, r: Double)] = base.map { p in
            let px: Double = Double(p.x) * flip + (random(i, p.r) - 0.5) * 6
            let py: Double = Double(p.y) + (random(i, p.x + 50) - 0.5) * 5
            let pr: Double = Double(p.r) * (0.9 + random(i, p.r + 7) * 0.22)
            return (px, py, pr)
        }
        var shape = Path(roundedRect: CGRect(x: -44, y: -3, width: 88, height: 15), cornerRadius: 7.5)
        for p in puffs { shape.addPath(oval(p.x, p.y, p.r, p.r)) }
        outer.drawLayer { context in
            context.opacity = opacity
            context.translateBy(x: x, y: y)
            context.scaleBy(x: scale, y: scale)
            context.addFilter(.blur(radius: 0.7))
            context.drawLayer { cloud in
                cloud.fill(shape, with: vertical([.init(color: color(light), location: 0), .init(color: color(mix(light, shade, 0.12)), location: 0.45),
                                                  .init(color: color(shade), location: 1)], from: -34, to: 13))
                cloud.clip(to: shape)
                for p in puffs {        // volumen: cada bulto recibe la luz por arriba
                    cloud.fill(oval(p.x, p.y, p.r, p.r),
                               with: .radialGradient(Gradient(colors: [color(mix(light, RGB(1, 1, 1), 0.25), 0.6), color(light, 0)]),
                                                     center: CGPoint(x: p.x - p.r * 0.25, y: p.y - p.r * 0.4), startRadius: 0, endRadius: p.r * 1.2))
                }
            }
        }
    }

    private func fog(_ outer: GraphicsContext) {
        let tone = mix(rgb(0x2A3040), rgb(0xD3D9DD), 0.12 + 0.88 * scene.daylight)
        outer.drawLayer { context in
            context.addFilter(.blur(radius: 9))
            for i in 0..<5 {
                let x: Double = w * (0.2 + 0.6 * random(i, 1)), y: Double = h * (0.4 + Double(i) * 0.14)
                context.fill(oval(x, y, w * 0.7, 11), with: .color(color(tone, 0.3)))
            }
        }
    }

    private func lightning(_ outer: GraphicsContext) {
        var bolt = Path()
        let zigzag: [(x: Double, y: Double)] = [(4, 0), (-7, 21), (0, 21), (-5, 42), (11, 15), (3, 15), (11, 0)]
        bolt.addLines(zigzag.map { CGPoint(x: w * 0.9 + $0.x, y: h * 0.5 + $0.y) })
        bolt.closeSubpath()
        outer.drawLayer { context in
            context.addFilter(.shadow(color: Color(red: 1, green: 0.93, blue: 0.59).opacity(0.95), radius: 7))
            context.fill(bolt, with: .color(Color(red: 1, green: 0.95, blue: 0.72)))
        }
    }

    private func rain(_ context: GraphicsContext) {
        for i in 0..<min(130, 34 + Int(scene.rain * 26)) {
            let p = spread(i)
            let x: Double = p.x * (w + 30), y: Double = h * (0.12 + 0.9 * p.y)
            let l: Double = (7 + random(i, 2) * 7) * (0.8 + min(0.6, scene.rain / 8))
            let alpha: Double = (0.2 + random(i, 5) * 0.3) * (0.55 + 0.45 * scene.daylight)
            var drop = Path()
            drop.move(to: CGPoint(x: x, y: y))
            drop.addLine(to: CGPoint(x: x - l * 0.3, y: y + l))
            context.stroke(drop, with: .color(Color(red: 0.84, green: 0.90, blue: 0.96).opacity(alpha)),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }
    }

    private func snow(_ context: GraphicsContext) {
        for i in 0..<min(110, 45 + Int(scene.snow * 40)) {
            let p = spread(i), r = 0.9 + random(i, 3) * 1.2
            context.fill(oval(p.x * w, p.y * h, r, r), with: .color(.white.opacity(0.5 + random(i, 1) * 0.45)))
        }
    }
}

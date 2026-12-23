import Foundation

/// Punto de la curva: t = fracción de la altura del sol entre la «noche» (0) y el mediodía solar (1).
/// Guardarlo por altura del sol, no por hora, hace que la curva se adapte sola a cada estación.
struct CurvePoint: Codable, Equatable, Identifiable {
    var id = UUID()
    var t: Double
    var value: Double
}

/// Curva de brillo editable: noche y mediodía compartidos, y puntos propios para la mañana y la tarde.
struct BrightnessCurve: Codable, Equatable {
    var night: Double
    var noon: Double
    var morning: [CurvePoint]
    var afternoon: [CurvePoint]

    /// Curva equivalente a los ajustes antiguos (mínimo, máximo y factor de curva).
    static func from(min lo: Double, max hi: Double, factor: Double) -> BrightnessCurve {
        let pts = { [0.25, 0.5, 0.75].map { CurvePoint(t: $0, value: lo + (hi - lo) * pow($0, factor)) } }
        return BrightnessCurve(night: lo, noon: hi, morning: pts(), afternoon: pts())
    }

    static let standard = from(min: 10, max: 80, factor: 0.8)

    /// Brillo para una fracción t (0-1) de la mañana o de la tarde.
    func value(t: Double, afternoon isAfternoon: Bool) -> Double {
        let inner = (isAfternoon ? afternoon : morning)
            .filter { $0.t > 0.001 && $0.t < 0.999 }
            .sorted { $0.t < $1.t }
        let xs = [0] + inner.map(\.t) + [1]
        let ys = [night] + inner.map(\.value) + [noon]
        return min(100, max(0, Self.monotoneCubic(xs, ys, min(1, max(0, t)))))
    }

    /// Interpolación cúbica monótona (Fritsch-Carlson): pasa por los puntos sin picos ni rebotes.
    static func monotoneCubic(_ x: [Double], _ y: [Double], _ v: Double) -> Double {
        let n = x.count
        guard n > 1 else { return y.first ?? 0 }
        var d = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) { d[i] = (y[i + 1] - y[i]) / max(1e-9, x[i + 1] - x[i]) }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        for i in 0..<(n - 1) where d[i] == 0 { m[i] = 0; m[i + 1] = 0 }
        for i in 0..<(n - 1) where d[i] != 0 {
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let s = a * a + b * b
            if s > 9 { let k = 3 / s.squareRoot(); m[i] = k * a * d[i]; m[i + 1] = k * b * d[i] }
        }
        var k = 0
        while k < n - 2 && v > x[k + 1] { k += 1 }
        let h = max(1e-9, x[k + 1] - x[k]), s = (v - x[k]) / h
        let h00 = 2 * s * s * s - 3 * s * s + 1, h10 = s * s * s - 2 * s * s + s
        let h01 = -2 * s * s * s + 3 * s * s, h11 = s * s * s - s * s
        return h00 * y[k] + h10 * h * m[k] + h01 * y[k + 1] + h11 * h * m[k + 1]
    }

    /// Añade un punto o sustituye el más cercano (a menos de 0,06) en esa mitad del día.
    mutating func set(t: Double, value: Double, afternoon isAfternoon: Bool) {
        let v = min(100, max(0, value))
        if t <= 0.03 { night = v; return }
        if t >= 0.97 { noon = v; return }
        var pts = isAfternoon ? afternoon : morning
        if let i = pts.indices.min(by: { abs(pts[$0].t - t) < abs(pts[$1].t - t) }), abs(pts[i].t - t) < 0.06 {
            pts[i].t = t; pts[i].value = v
        } else {
            pts.append(CurvePoint(t: t, value: v))
        }
        if isAfternoon { afternoon = pts } else { morning = pts }
    }
}

/// Atajo de brillo con nombre y valor elegidos en Ajustes.
struct BrightnessPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var value: Double
    var key: PresetKey?

    static let defaults = [BrightnessPreset(name: "Series", value: 10),
                           BrightnessPreset(name: "Normal", value: 50),
                           BrightnessPreset(name: "Fotos", value: 100)]
}

/// Brillo fijo para una app mientras está delante.
struct AppRule: Codable, Equatable, Identifiable {
    var bundleID: String
    var name: String
    var value: Double

    var id: String { bundleID }
}

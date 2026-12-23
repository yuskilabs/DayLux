import Foundation

/// Coordenada escrita a mano: admite coma o punto decimal en cualquier idioma y rechaza lo que esté fuera de rango.
struct CoordinateFormat: ParseableFormatStyle {
    var limit: Double

    func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(4)).grouping(.never))
    }

    struct Strategy: ParseStrategy {
        var limit: Double
        func parse(_ text: String) throws -> Double {
            let s = text.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: ",", with: ".")
                .replacingOccurrences(of: "\u{2212}", with: "-")
            guard let v = Double(s), abs(v) <= limit else { throw CocoaError(.formatting) }
            return v
        }
    }
    var parseStrategy: Strategy { Strategy(limit: limit) }
}

/// Posición del sol (algoritmo de la NOAA). Precisión de sobra para esto (< 0,1°).
enum Solar {
    private static func rad(_ d: Double) -> Double { d * .pi / 180 }
    private static func deg(_ r: Double) -> Double { r * 180 / .pi }

    /// Elevación del sol sobre el horizonte, en grados.
    static func elevation(at date: Date, latitude lat: Double, longitude lon: Double) -> Double {
        let unix = date.timeIntervalSince1970
        let jd = unix / 86400.0 + 2440587.5
        let t = (jd - 2451545.0) / 36525.0

        var l0 = (280.46646 + t * (36000.76983 + t * 0.0003032)).truncatingRemainder(dividingBy: 360)
        if l0 < 0 { l0 += 360 }
        let m = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
        let mr = rad(m)
        let c = sin(mr) * (1.914602 - t * (0.004817 + 0.000014 * t))
              + sin(2 * mr) * (0.019993 - 0.000101 * t)
              + sin(3 * mr) * 0.000289
        let omega = 125.04 - 1934.136 * t
        let lambda = l0 + c - 0.00569 - 0.00478 * sin(rad(omega))
        let eps0 = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60) / 60
        let eps = eps0 + 0.00256 * cos(rad(omega))
        let decl = asin(sin(rad(eps)) * sin(rad(lambda)))

        let y = pow(tan(rad(eps) / 2), 2)
        let l0r = rad(l0)
        let eqTime = 4 * deg(y * sin(2 * l0r) - 2 * e * sin(mr) + 4 * e * y * sin(mr) * cos(2 * l0r)
                             - 0.5 * y * y * sin(4 * l0r) - 1.25 * e * e * sin(2 * mr))   // minutos

        var secondsOfDay = unix.truncatingRemainder(dividingBy: 86400)
        if secondsOfDay < 0 { secondsOfDay += 86400 }
        var tst = (secondsOfDay / 60 + eqTime + 4 * lon).truncatingRemainder(dividingBy: 1440)
        if tst < 0 { tst += 1440 }
        let ha = tst / 4 - 180

        let cosZ = sin(rad(lat)) * sin(decl) + cos(rad(lat)) * cos(decl) * cos(rad(ha))
        let zenith = acos(min(1, max(-1, cosZ)))
        return 90 - deg(zenith)
    }

    struct DayInfo {
        var noonElevation: Double
        var sunrise: Date?
        var sunset: Date?
        var noon: Date? = nil
    }

    /// Elevación máxima del día (mediodía solar), amanecer y ocaso, en la zona horaria local.
    static func dayInfo(for date: Date, latitude: Double, longitude: Double) -> DayInfo {
        let start = Calendar.current.startOfDay(for: date)
        let horizon = -0.833
        let step: TimeInterval = 300
        var info = DayInfo(noonElevation: -90, sunrise: nil, sunset: nil)
        var prev: Double?
        for i in 0...288 {
            let d = start.addingTimeInterval(Double(i) * step)
            let e = elevation(at: d, latitude: latitude, longitude: longitude)
            if e > info.noonElevation { info.noonElevation = e; info.noon = d }
            if let p = prev {
                let frac = (horizon - p) / (e - p)
                if p < horizon && e >= horizon { info.sunrise = d.addingTimeInterval(-step + step * frac) }
                if p >= horizon && e < horizon { info.sunset = d.addingTimeInterval(-step + step * frac) }
            }
            prev = e
        }
        return info
    }
}

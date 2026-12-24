import Foundation

/// Cómo se mide lo gris que está el cielo (Ajustes › Días nublados).
enum SkyMethod: String, CaseIterable, Identifiable {
    case combined, radiation, layers, total

    var id: String { rawValue }

    var name: String {
        switch self {
        case .combined: return "Combinado (recomendado)"
        case .radiation: return "Radiación solar"
        case .layers: return "Nubes por capas"
        case .total: return "Nubosidad total"
        }
    }

    var detail: String {
        switch self {
        case .combined: return "Sobre todo la luz que llega, corregida con las nubes por capas"
        case .radiation: return "Compara la luz que llega al suelo con la de un día despejado"
        case .layers: return "Las nubes bajas cuentan mucho más que las altas y finas"
        case .total: return "Todas las nubes cuentan igual, a partir del 20 %"
        }
    }
}

/// Previsión de una hora: nubes en % (en ese instante) y luz recibida en W/m² (media de la hora anterior).
struct SkyHour {
    var date: Date
    var total, low, mid, high: Double
    var radiation: Double?
    /// Código de tiempo de la OMM en ese instante, y lluvia (mm) y nieve (cm) de la hora anterior.
    var code = 0
    var rain = 0.0, snow = 0.0
    /// Temperatura en °C.
    var temperature: Double?
}

/// Previsión del cielo por horas. Calcula lo gris que está: 0 = despejado, 1 = cubierto y oscuro.
/// Las fórmulas están ajustadas con un año de datos por horas de Open-Meteo en Málaga (2026).
struct SkyForecast {
    let hours: [SkyHour]
    /// Luz recibida entre la de un cielo despejado, en el centro de cada hora (nil de noche o con el sol muy bajo).
    private let lightIndex: [(date: Date, index: Double)]
    private let latitude: Double, longitude: Double

    init(hours: [SkyHour], latitude: Double, longitude: Double) {
        self.hours = hours
        self.latitude = latitude
        self.longitude = longitude
        lightIndex = hours.compactMap { h in
            guard let r = h.radiation else { return nil }
            let clear = (0..<12).map { i in
                Self.clearSky(elevation: Solar.elevation(at: h.date.addingTimeInterval(-3450 + Double(i) * 300), latitude: latitude, longitude: longitude))
            }.reduce(0, +) / 12
            return clear > 40 ? (h.date.addingTimeInterval(-1800), r / clear) : nil
        }
    }

    /// Luz de un cielo despejado sobre el suelo, en W/m² (modelo de Haurwitz).
    static func clearSky(elevation e: Double) -> Double {
        let c = sin(e * .pi / 180)
        return c > 0.01 ? 1098 * c * exp(-0.057 / c) : 0
    }

    /// Nubes interpoladas entre horas (nil fuera de la previsión).
    func clouds(at date: Date) -> SkyHour? {
        guard let j = hours.firstIndex(where: { $0.date > date }) else { return nil }
        guard j > 0 else { return hours[0] }
        let a = hours[j - 1], b = hours[j]
        let k = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        return SkyHour(date: date, total: mix(a.total, b.total), low: mix(a.low, b.low), mid: mix(a.mid, b.mid), high: mix(a.high, b.high))
    }

    /// Temperatura interpolada entre horas.
    func temperature(at date: Date) -> Double? {
        guard let j = hours.firstIndex(where: { $0.date > date }), let b = hours[j].temperature else { return nil }
        guard j > 0, let a = hours[j - 1].temperature else { return b }
        return a + (b - a) * date.timeIntervalSince(hours[j - 1].date) / hours[j].date.timeIntervalSince(hours[j - 1].date)
    }

    /// Tiempo que hace, para dibujar el cielo (la altura del sol la pone Engine).
    func scene(at date: Date) -> SkyScene? {
        guard let c = clouds(at: date), let next = hours.firstIndex(where: { $0.date > date }) else { return nil }
        let after = hours[next], before = hours[max(0, next - 1)]
        let nearest = date.timeIntervalSince(before.date) < after.date.timeIntervalSince(date) ? before : after
        var s = SkyScene(low: c.low, mid: c.mid, high: c.high)
        // Lo caído en la hora en curso es el dato de la hora siguiente.
        if after.snow > 0 { s.snow = after.snow } else if after.rain >= 0.1 { s.rain = after.rain }
        s.fog = nearest.code == 45 || nearest.code == 48
        s.storm = nearest.code >= 95
        if s.storm { s.low = max(s.low, 85); s.rain = max(s.rain, 1) }
        return s
    }

    /// Fracción de la luz de un día despejado que llega ahora (nil si no se puede saber).
    func light(at date: Date) -> Double? {
        let near = lightIndex.filter { abs($0.date.timeIntervalSince(date)) <= 3600 }
        guard let b = near.first(where: { $0.date > date }) else { return near.last?.index }
        guard let a = near.last(where: { $0.date <= date }) else { return b.index }
        let k = date.timeIntervalSince(a.date) / b.date.timeIntervalSince(a.date)
        return a.index + (b.index - a.index) * k
    }

    /// Lo gris que está el cielo (0-1) según el método elegido. nil si no hay datos para esa hora.
    func dullness(at date: Date, method: SkyMethod) -> Double? {
        guard let c = clouds(at: date) else { return nil }
        if method == .total { return min(1, max(0, (c.total - 20) / 80)) }

        // Capas: las bajas tapan del todo; las altas, casi nada. Unas pocas nubes sueltas apenas quitan luz.
        func cover(_ v: Double) -> Double { pow(min(1, max(0, v / 100)), 2.5) }
        let layers = 1 - (1 - cover(c.low)) * (1 - 0.6 * cover(c.mid)) * (1 - 0.15 * cover(c.high))
        guard method != .layers, let index = light(at: date) else { return layers }

        // Radiación: con el 90 % o más de la luz de un día despejado no se toca; con el 25 % está del todo gris.
        let dark = min(1, max(0, (0.9 - index) / 0.65))
        // Con el sol muy bajo el dato es poco fiable: se pasa poco a poco a las capas.
        let clear = Self.clearSky(elevation: Solar.elevation(at: date, latitude: latitude, longitude: longitude))
        let trust = min(1, max(0, (clear - 60) / 140)) * (method == .combined ? 0.7 : 1)
        return dark * trust + layers * (1 - trust)
    }
}

import Foundation
import AppKit
import CoreLocation
import ServiceManagement
import UniformTypeIdentifiers

/// Lógica principal: calcula el brillo según el sol y lo envía al monitor.
final class Engine: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Engine()

    private let defaults = UserDefaults.standard
    private let display = DisplayController()
    private let locationManager = CLLocationManager()
    private var timer: Timer?
    private var lastSent: Int?
    private var dayKey = ""
    private var loading = true

    // MARK: Estado visible
    @Published var brightness: Double = 50
    @Published var connected = false
    @Published var status = "Buscando monitor…"
    /// Aviso discreto en el panel cuando el monitor no responde por DDC (nil = todo bien).
    @Published var ddcWarning: String?
    private var healthTimer: Timer?
    private var healthFailures = 0
    private var writeFailures = 0
    private var screensAsleep = false
    @Published var reportedMax: Int?
    @Published var elevation: Double = 0
    @Published var day = Solar.DayInfo(noonElevation: 0, sunrise: nil, sunset: nil)
    /// Altura del sol durante el día de hoy, cada 2 minutos (para la gráfica y el editor).
    @Published var daySamples: [Double] = []
    @Published var dayStart = Calendar.current.startOfDay(for: Date())
    @Published var noonIndex = 360
    static let sampleStep: TimeInterval = 120
    @Published var locationText = ""

    // MARK: Ajustes (se guardan solos)
    @Published var autoMode = true          { didSet { save(autoMode, "autoMode"); if autoMode { returnDate = nil }; apply(force: true) } }
    @Published var minBrightness = 10.0     { didSet { save(minBrightness, "minBrightness"); settingsChanged() } }
    @Published var maxBrightness = 80.0     { didSet { save(maxBrightness, "maxBrightness"); settingsChanged() } }
    @Published var curveFactor = 0.8        { didSet { save(curveFactor, "curveFactor"); settingsChanged() } }
    @Published var darkElevation = -6.0     { didSet { save(darkElevation, "darkElevation"); settingsChanged() } }
    @Published var manualOffset = 0.0       { didSet { save(manualOffset, "manualOffset"); settingsChanged() } }
    @Published var smoothTransitions = true { didSet { save(smoothTransitions, "smooth") } }
    @Published var ddcMax = 400             { didSet { ddcMaxChanged(from: oldValue) } }
    static let ddcRange = 1...65535         // el valor viaja en 16 bits
    @Published var useSystemLocation = true { didSet { save(useSystemLocation, "useSystemLocation"); if useSystemLocation && !loading { requestLocation() }; if !loading { updateLocationText() } } }
    @Published var latitude = 36.7213       { didSet { save(latitude, "latitude"); locationChanged() } }
    @Published var longitude = -4.4214      { didSet { save(longitude, "longitude"); locationChanged() } }
    @Published var keysEnabled = true       { didSet { save(keysEnabled, "keysEnabled"); updateKeys() } }
    @Published var plainFKeys = false       { didSet { save(plainFKeys, "plainFKeys"); updateKeys() } }
    /// Tamaño del paso de F1/F2, en % de brillo (6,25 = 16 pasos, como el teclado de Apple).
    @Published var keyStep = 6.25           { didSet { save(keyStep, "keyStep") } }
    @Published var keysPermission = false
    /// Curva de brillo con puntos editables (sustituye a mínimo, máximo y factor desde la 1.8).
    @Published var curve = BrightnessCurve.standard { didSet { if !loading { saveJSON(curve, "curve") }; settingsChanged() } }
    @Published var learnFromAdjustments = false { didSet { save(learnFromAdjustments, "learn") } }
    @Published var presets = BrightnessPreset.defaults { didSet { if !loading { saveJSON(presets, "presets"); if presets.map(\.key) != oldValue.map(\.key) { registerPresetKeys() } } } }
    /// Cuándo se vuelve a la curva tras usar un atajo: minutos, 0 = nunca, -1 = al amanecer siguiente.
    @Published var presetReturn = -1        { didSet { save(presetReturn, "presetReturn"); if !loading && returnDate != nil { scheduleReturn() } } }
    /// Momento en que se volverá a la curva (nil si no está previsto).
    @Published private(set) var returnDate: Date? { didSet { if !loading { defaults.set(returnDate, forKey: "returnDate") } } }
    /// Al apagar el Mac, deja el monitor a este brillo para que se vea la pantalla de bloqueo al encenderlo
    /// (el monitor recuerda el último valor y DayLux no arranca hasta iniciar sesión).
    @Published var powerOffEnabled = true   { didSet { save(powerOffEnabled, "powerOffEnabled") } }
    @Published var powerOffBrightness = 50.0 { didSet { save(powerOffBrightness, "powerOffBrightness") } }
    /// Mientras se apaga no se toca el brillo. Si pasa este momento, es que el apagado se canceló.
    private var powerOffUntil: Date?
    /// Recoge los cambios de brillo hechos con los botones del monitor.
    @Published var followMonitor = true     { didSet { save(followMonitor, "followMonitor") } }
    @Published var showPercent = false      { didSet { save(showPercent, "showPercent") } }
    /// Muestra los tres atajos en el panel.
    @Published var showPresets = false      { didSet { save(showPresets, "showPresets") } }
    /// Borra el ajuste manual sobre la curva al amanecer de cada día.
    @Published var resetOffsetDaily = false { didSet { save(resetOffsetDaily, "resetOffsetDaily"); if resetOffsetDaily && !loading { markResetDone() } } }
    /// Baja la curva cuando está nublado (datos de Open-Meteo).
    @Published var cloudEnabled = false     { didSet { save(cloudEnabled, "cloudEnabled"); if !loading { settingsChanged(); if cloudEnabled { fetchClouds(onlyIfStale: true) } } } }
    /// Reducción (en %) del brillo por encima del mínimo con el cielo totalmente cubierto.
    @Published var cloudStrength = 25.0     { didSet { save(cloudStrength, "cloudStrength"); settingsChanged() } }
    /// Con qué datos se decide lo gris que está el cielo.
    @Published var skyMethod = SkyMethod.combined { didSet { save(skyMethod.rawValue, "skyMethod"); settingsChanged() } }
    /// Nubosidad actual (0-100) o nil si no hay datos.
    @Published var cloudCover: Double?
    @Published var cloudStatus = ""
    /// Lo que bajaría ahora cada método, para comparar en Ajustes.
    @Published var skyComparison = ""
    private var sky: SkyForecast?
    private var cloudFetched: Date?
    private var cloudTimer: Timer?
    /// Brillo propio de algunas apps mientras están delante.
    @Published var appRules: [AppRule] = [] { didSet { if !loading { saveJSON(appRules, "appRules"); updateActiveRule() } } }
    /// Regla que se está aplicando ahora (nil = manda la curva o el brillo manual).
    @Published private(set) var activeRule: AppRule?
    private var frontApp: String?
    private var brightnessBeforeRule = 50.0
    /// Hasta la primera lectura del monitor no se sabe qué brillo había antes de la app.
    private var brightnessKnown = false
    private var learnPaused = false
    /// Brillo elegido a mano por debajo del mínimo de noche (nil si no lo está), y si se eligió de noche.
    private var offsetLow: Double?
    private var offsetLowAtNight = false
    /// Cuenta los brillos enviados, para no pisarlos con una lectura del monitor empezada antes.
    private var sends = 0
    /// Al despertar o reconectar, el monitor tarda unos segundos en obedecer: lo que diga entonces no es un ajuste del usuario.
    private var pollPausedUntil = Date.distantPast
    private var learnWork: DispatchWorkItem?
    @Published var launchAtLogin = false    { didSet { if !loading { setLaunchAtLogin(launchAtLogin) } } }

    private override init() {
        super.init()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.write("==== DayLux \(version) arrancando (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
        migrateFromBrilloSolar()
        load()
        loading = false
        display.setRawMax(ddcMax)
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        if useSystemLocation { requestLocation() }
        updateLocationText()

        recomputeDay(force: true)
        rediscover()
        setupKeys()
        MediaKeyTap.shared.presetHandler = { [weak self] i in self?.applyPresetShowing(i) }
        registerPresetKeys()
        defaults.removeObject(forKey: "autoUpdate")   // ajuste de la 1.4-1.5, ya sin uso

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        healthTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.checkHealth() }
        display.onWriteResult = { [weak self] ok in self?.writeResult(ok) }
        cloudTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.fetchClouds() }
        fetchClouds()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.appActivated(app?.bundleIdentifier)
        }
        appActivated(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        Updater.shared.start()
        ws.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            self?.prepareForPowerOff()
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.pausePolling()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self?.rediscover() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self?.fetchClouds(onlyIfStale: true) }
        }
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = true
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = false
            self?.pausePolling()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.rediscover() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.pausePolling()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.rediscover() }
        }
    }

    // MARK: Persistencia
    private func save(_ v: Any, _ key: String) { if !loading { defaults.set(v, forKey: key) } }
    private func saveJSON<T: Encodable>(_ v: T, _ key: String) {
        if let data = try? JSONEncoder().encode(v) { defaults.set(data, forKey: key) }
    }

    /// Primera vez como DayLux: trae los ajustes, la curva y los atajos de BrilloSolar (identificador antiguo).
    private func migrateFromBrilloSolar() {
        guard !defaults.bool(forKey: "migratedFromBrilloSolar") else { return }
        defaults.set(true, forKey: "migratedFromBrilloSolar")
        guard let old = defaults.persistentDomain(forName: "com.yuskilabs.brillosolar"), !old.isEmpty else { return }
        for (k, v) in old where defaults.object(forKey: k) == nil { defaults.set(v, forKey: k) }
        Log.write("Ajustes traídos de BrilloSolar (\(old.count) claves)")
    }

    private func load() {
        func d(_ k: String) -> Double? { defaults.object(forKey: k) as? Double }
        func b(_ k: String) -> Bool? { defaults.object(forKey: k) as? Bool }
        autoMode = b("autoMode") ?? autoMode
        minBrightness = d("minBrightness") ?? minBrightness
        maxBrightness = d("maxBrightness") ?? maxBrightness
        curveFactor = d("curveFactor") ?? curveFactor
        darkElevation = d("darkElevation") ?? darkElevation
        manualOffset = d("manualOffset") ?? manualOffset
        offsetLow = d("offsetLow")
        offsetLowAtNight = b("offsetLowAtNight") ?? false
        smoothTransitions = b("smooth") ?? smoothTransitions
        if let v = defaults.object(forKey: "ddcMax") as? Int, Self.ddcRange.contains(v) { ddcMax = v }
        useSystemLocation = b("useSystemLocation") ?? useSystemLocation
        if let v = d("latitude"), abs(v) <= 90 { latitude = v }
        if let v = d("longitude"), abs(v) <= 180 { longitude = v }
        keysEnabled = b("keysEnabled") ?? keysEnabled
        plainFKeys = b("plainFKeys") ?? plainFKeys
        keyStep = d("keyStep") ?? keyStep
        if let data = defaults.data(forKey: "curve"), let c = try? JSONDecoder().decode(BrightnessCurve.self, from: data) {
            curve = c
        } else {
            curve = .from(min: minBrightness, max: maxBrightness, factor: curveFactor)   // migración desde la 1.7
        }
        if let data = defaults.data(forKey: "presets"), let p = try? JSONDecoder().decode([BrightnessPreset].self, from: data), p.count == 3 {
            presets = p
        }
        presetReturn = defaults.object(forKey: "presetReturn") as? Int ?? presetReturn
        returnDate = autoMode ? nil : defaults.object(forKey: "returnDate") as? Date
        powerOffEnabled = b("powerOffEnabled") ?? powerOffEnabled
        powerOffBrightness = d("powerOffBrightness") ?? powerOffBrightness
        followMonitor = b("followMonitor") ?? followMonitor
        learnFromAdjustments = b("learn") ?? learnFromAdjustments
        showPercent = b("showPercent") ?? showPercent
        showPresets = b("showPresets") ?? showPresets
        if let data = defaults.data(forKey: "appRules"), let r = try? JSONDecoder().decode([AppRule].self, from: data) {
            appRules = r
        }
        resetOffsetDaily = b("resetOffsetDaily") ?? resetOffsetDaily
        cloudEnabled = b("cloudEnabled") ?? cloudEnabled
        cloudStrength = d("cloudStrength") ?? cloudStrength
        skyMethod = defaults.string(forKey: "skyMethod").flatMap(SkyMethod.init) ?? skyMethod
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Curva
    /// Fracción de la altura del sol entre la «noche» (0) y el mediodía solar de hoy (1).
    func tFor(elevation e: Double) -> Double {
        let low = darkElevation
        guard day.noonElevation > low + 0.5 else { return 0 }      // día sin sol (latitudes extremas)
        return min(1, max(0, (e - low) / (day.noonElevation - low)))
    }

    func isAfternoon(_ date: Date) -> Bool { day.noon.map { date > $0 } ?? false }

    /// Brillo de la curva (sin ajuste manual) para una elevación solar dada.
    func curveValue(elevation e: Double, afternoon: Bool) -> Double {
        curve.value(t: tFor(elevation: e), afternoon: afternoon)
    }

    var autoTarget: Double {
        let now = Date()
        return withOffset(cloudAdjusted(curveValue(elevation: elevation, afternoon: isAfternoon(now)), at: now), elevation: elevation)
    }

    private func isNight(elevation e: Double) -> Bool { tFor(elevation: e) <= 0.03 }

    /// Suma el ajuste manual a un brillo de la curva. Un ajuste hecho de día no baja la noche del mínimo;
    /// solo se baja de ahí si el usuario eligió un brillo menor, y mientras dure esa parte del día.
    func withOffset(_ base: Double, elevation e: Double) -> Double {
        var v = base + manualOffset
        if manualOffset < 0 {
            var floor = curve.night
            if let low = offsetLow, offsetLowAtNight || !isNight(elevation: e) { floor = min(floor, low) }
            v = max(v, min(base, floor))
        }
        return min(100, max(0, v))
    }

    private func setOffsetLow(_ low: Double?, atNight: Bool = false) {
        offsetLow = low
        offsetLowAtNight = atNight
        defaults.set(low, forKey: "offsetLow")
        defaults.set(atNight, forKey: "offsetLowAtNight")
    }

    /// Parte del día en palabras, para la cabecera del panel.
    var dayPeriod: String {
        let now = Date(), afternoon = isAfternoon(now)
        if elevation < -6 { return "Noche" }
        if elevation < 5 { return afternoon ? "Atardecer" : "Amanecer" }
        if let noon = day.noon, abs(now.timeIntervalSince(noon)) < 3600 { return "Mediodía" }
        return afternoon ? "Tarde" : "Mañana"
    }

    // MARK: Nubosidad
    /// El momento del día y el tiempo que hace: «Mañana · nubes altas · 14°».
    var skyText: String {
        guard let sky = currentSky else { return dayPeriod }
        let degrees = sky.temperature(at: Date()).map { [String(format: "%.0f°", $0.rounded() + 0)] } ?? []
        return ([dayPeriod, skyScene.summary] + degrees).joined(separator: " · ")
    }

    /// El cielo de ahora, para dibujarlo. Sin datos, despejado.
    var skyScene: SkyScene {
        let now = Date()
        var s = currentSky?.scene(at: now) ?? SkyScene()
        s.elevation = (elevation * 5).rounded() / 5     // así no se vuelve a dibujar por cambios que no se ven
        s.afternoon = isAfternoon(now)
        return s
    }

    /// Fracción (0-1) en que se reduce el brillo por encima del mínimo por las nubes.
    /// Con el cielo despejado no se toca; con el cielo del todo gris se aplica la reducción completa.
    func cloudReduction(at date: Date, method: SkyMethod? = nil) -> Double {
        guard cloudEnabled, let d = currentSky?.dullness(at: date, method: method ?? skyMethod) else { return 0 }
        return min(0.9, max(0, cloudStrength / 100)) * d
    }

    /// Brillo de la curva con la corrección por nubes. El mínimo de noche no cambia.
    func cloudAdjusted(_ v: Double, at date: Date) -> Double {
        let r = cloudReduction(at: date)
        let n = curve.night
        guard r > 0, v > n else { return v }
        return n + (v - n) * (1 - r)
    }

    /// Previsión del cielo (nil si no hay datos recientes).
    private var currentSky: SkyForecast? {
        guard let f = cloudFetched, Date().timeIntervalSince(f) < 3 * 3600 else { return nil }
        return sky
    }

    private struct OpenMeteo: Decodable {
        struct Hourly: Decodable {
            let time: [Double]
            let cloud_cover: [Double?]
            let cloud_cover_low, cloud_cover_mid, cloud_cover_high, shortwave_radiation: [Double?]?
            let weather_code, precipitation, snowfall, temperature_2m: [Double?]?
        }
        let hourly: Hourly

        /// Si faltan las capas, se cuenta toda la nubosidad como nubes bajas.
        var hours: [SkyHour] {
            func at(_ list: [Double?]?, _ i: Int) -> Double? { list.flatMap { $0.indices.contains(i) ? $0[i] : nil } }
            return hourly.time.indices.compactMap { i in
                guard let total = at(hourly.cloud_cover, i) else { return nil }
                return SkyHour(date: Date(timeIntervalSince1970: hourly.time[i]), total: total,
                               low: at(hourly.cloud_cover_low, i) ?? total, mid: at(hourly.cloud_cover_mid, i) ?? 0,
                               high: at(hourly.cloud_cover_high, i) ?? 0, radiation: at(hourly.shortwave_radiation, i),
                               code: Int(at(hourly.weather_code, i) ?? 0), rain: at(hourly.precipitation, i) ?? 0, snow: at(hourly.snowfall, i) ?? 0,
                               temperature: at(hourly.temperature_2m, i))
            }
        }
    }

    /// Descarga las nubes, la lluvia y la radiación solar por horas de Open-Meteo (gratis, sin clave). Cada 30 minutos.
    /// Sirve para dibujar el cielo del panel y, si está activado, para bajar el brillo con el cielo gris.
    func fetchClouds(onlyIfStale: Bool = false) {
        if onlyIfStale, let f = cloudFetched, Date().timeIntervalSince(f) < 20 * 60 { return }
        let s = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&hourly=cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,shortwave_radiation,weather_code,precipitation,snowfall,temperature_2m&past_days=1&forecast_days=2&timeformat=unixtime&timezone=GMT",
                       latitude, longitude)
        guard let url = URL(string: s) else { return }
        if cloudFetched == nil { cloudStatus = "Consultando la nubosidad…" }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            let parsed = data.flatMap { try? JSONDecoder().decode(OpenMeteo.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let hours = parsed?.hours, !hours.isEmpty else {
                    Log.write("nubosidad: error al consultar Open-Meteo (\(error?.localizedDescription ?? "respuesta no válida"))")
                    if self.currentSky == nil { self.cloudStatus = "Sin datos de nubosidad (¿sin internet?)"; self.cloudCover = nil }
                    return
                }
                self.sky = SkyForecast(hours: hours, latitude: self.latitude, longitude: self.longitude)
                self.cloudFetched = Date()
                self.updateCloudStatus()
                self.apply()
            }
        }.resume()
    }

    private func updateCloudStatus() {
        let now = Date()
        cloudCover = currentSky?.clouds(at: now)?.total
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        if let sky = currentSky, let c = cloudCover {
            func drop(_ m: SkyMethod) -> String {
                let r = Int((cloudReduction(at: now, method: m) * 100).rounded())
                return r > 0 ? "−\(r) %" : "0 %"
            }
            let light = sky.light(at: now).map { String(format: " · luz %.0f %%", min(100, $0 * 100)) } ?? ""
            cloudStatus = String(format: "Nubes ahora: %.0f %%%@ · brillo %@ · Open-Meteo, %@", c, light,
                                 drop(skyMethod), f.string(from: cloudFetched ?? now))
            skyComparison = "Ahora bajaría: combinado \(drop(.combined)), radiación \(drop(.radiation)), capas \(drop(.layers)), nubosidad total \(drop(.total))."
        } else {
            if cloudFetched != nil { cloudStatus = "Sin datos del cielo" }
            skyComparison = ""
        }
    }

    // MARK: Ajuste manual: borrado diario
    private static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()
    private func markResetDone() { defaults.set(Self.dayFormat.string(from: Date()), forKey: "offsetResetDay") }

    /// Al amanecer (cuando el sol supera la altura de noche), una vez al día.
    private func dailyResetIfNeeded() {
        guard resetOffsetDaily, elevation > darkElevation else { return }
        let today = Self.dayFormat.string(from: Date())
        guard defaults.string(forKey: "offsetResetDay") != today else { return }
        defaults.set(today, forKey: "offsetResetDay")
        guard abs(manualOffset) >= 0.01 else { return }
        learnWork?.cancel()
        learnWork = nil
        learnPaused = false
        Log.write(String(format: "ajuste manual borrado al amanecer (era %+.1f)", manualOffset))
        manualOffset = 0
    }

    private func recomputeDay(force: Bool = false) {
        let now = Date()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let key = f.string(from: now) + "\(latitude),\(longitude)"
        if force || key != dayKey {
            dayKey = key
            day = Solar.dayInfo(for: now, latitude: latitude, longitude: longitude)
            let start = Calendar.current.startOfDay(for: now)
            dayStart = start
            daySamples = (0...720).map { i in
                Solar.elevation(at: start.addingTimeInterval(Double(i) * Self.sampleStep), latitude: latitude, longitude: longitude)
            }
            noonIndex = day.noon.map { min(719, max(1, Int(($0.timeIntervalSince(start) / Self.sampleStep).rounded()))) } ?? 360
        }
        elevation = Solar.elevation(at: now, latitude: latitude, longitude: longitude)
        updateCloudStatus()
    }

    private func settingsChanged() {
        guard !loading else { return }
        updateCloudStatus()
        apply(force: true)
    }

    private func ddcMaxChanged(from old: Int) {
        guard Self.ddcRange.contains(ddcMax) else { ddcMax = old; return }     // valor imposible: se queda el anterior
        save(ddcMax, "ddcMax")
        display.setRawMax(ddcMax)
        lastSent = nil
        guard !loading, powerOffUntil == nil else { return }
        if autoMode || activeRule != nil { apply(force: true) } else { send(brightness, smooth: false) }
    }

    private func locationChanged() {
        guard !loading else { return }
        updateLocationText()
        recomputeDay(force: true)
        apply(force: true)
        cloudLocationWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.fetchClouds() }
        cloudLocationWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }
    private var cloudLocationWork: DispatchWorkItem?

    // MARK: Bucle
    private func tick() {
        if let until = powerOffUntil, Date() >= until { powerOffCancelled() }
        recomputeDay()
        dailyResetIfNeeded()
        if let r = returnDate, Date() >= r {
            Log.write("vuelta automática a la curva")
            autoMode = true
        }
        guard !screensAsleep else { return }     // con la pantalla en reposo el monitor no obedece; al despertar se vuelve a aplicar
        // Primero se mira si han tocado los botones del monitor: si no, la curva pisaría ese cambio.
        pollMonitor { [weak self] in
            guard let self else { return }
            if !self.display.isConfirmed { self.lastSent = nil }    // el monitor no tiene el último brillo: se repite
            self.apply()
        }
    }

    private func pausePolling() { pollPausedUntil = Date().addingTimeInterval(10) }

    private func apply(force: Bool = false) {
        guard !loading, powerOffUntil == nil else { return }
        if activeRule != nil {      // manda la app; solo se reenvía si hace falta (monitor reconectado, otra escala…)
            if force { send(brightness, smooth: smoothTransitions) }
            return
        }
        guard autoMode else { return }
        let target = autoTarget
        brightness = target
        let v = display.raw(for: target)   // unidades DDC: cambia cada 1/4 de punto en el PA32QCV
        if force || v != lastSent {
            lastSent = v
            display.set(target, smooth: smoothTransitions)
        }
    }

    private func send(_ v: Double, smooth: Bool) {
        sends += 1
        lastSent = display.raw(for: v)
        display.set(v, smooth: smooth)
    }

    // MARK: Apagado del Mac
    /// Se llama al apagar, reiniciar o cerrar sesión. Espera a que el monitor tenga el brillo (unas décimas de segundo).
    func prepareForPowerOff() {
        guard powerOffEnabled, connected else { return }
        // En manual, al volver a arrancar se recupera el brillo que había.
        if !autoMode { defaults.set(activeRule == nil ? brightness : brightnessBeforeRule, forKey: "manualBeforePowerOff") }
        powerOffUntil = Date().addingTimeInterval(60)
        display.setNow(powerOffBrightness)
        lastSent = nil
        Log.write(String(format: "apagado del Mac: monitor al %.0f %%", powerOffBrightness))
    }

    private func powerOffCancelled() {
        powerOffUntil = nil
        defaults.removeObject(forKey: "manualBeforePowerOff")
        Log.write("apagado cancelado: vuelve el brillo de antes")
        if autoMode || activeRule != nil { apply(force: true) } else { send(brightness, smooth: smoothTransitions) }
    }

    // MARK: Brillo por app
    /// Cambia la app que está delante. DayLux no cuenta: así, al abrir sus ajustes se sigue viendo el brillo de la app.
    func appActivated(_ bundleID: String?) {
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        frontApp = bundleID
        updateActiveRule()
    }

    private func updateActiveRule() {
        let rule = appRules.first { $0.bundleID == frontApp }
        guard rule != activeRule else { return }
        let old = activeRule
        if old == nil {
            brightnessBeforeRule = brightness
            // El brillo de la app no debe aprenderse como punto de la curva.
            learnPaused = learnWork != nil
            learnWork?.cancel()
            learnWork = nil
        }
        activeRule = rule
        if let rule {
            guard old?.bundleID != rule.bundleID || old?.value != rule.value else { return }
            brightness = rule.value
            send(rule.value, smooth: smoothTransitions)
        } else {
            if autoMode {
                apply(force: true)
            } else {
                brightness = brightnessBeforeRule
                send(brightness, smooth: smoothTransitions)
            }
            if learnPaused && learnFromAdjustments { scheduleLearning() }
            learnPaused = false
        }
    }

    /// El usuario mueve el control de brillo.
    func userSetBrightness(_ v: Double) {
        adopt(v)
        send(v, smooth: false)
    }

    /// Recoge el brillo puesto con los botones del monitor. Vale como un ajuste manual más.
    func pollMonitor(then done: @escaping () -> Void = {}) {
        guard followMonitor, connected, !screensAsleep, ddcWarning == nil, Date() >= pollPausedUntil else { done(); return }
        display.pollExternalChange(onChange: { [weak self] v in
            guard let self, self.followMonitor, !self.screensAsleep, Date() >= self.pollPausedUntil else { return }
            Log.write(String(format: "brillo cambiado en el monitor: %.0f %%", v))
            self.adopt(v)
            self.lastSent = self.display.raw(for: v)
        }, completion: done)
    }

    /// Da por bueno un brillo elegido por el usuario, sin enviarlo al monitor.
    private func adopt(_ v: Double) {
        brightness = v
        guard activeRule == nil else { return }     // cambio pasajero: no toca ni la curva ni el brillo guardado de la app
        if autoMode {
            // Se aprende como desplazamiento sobre la curva (como el ajuste manual de Lunar).
            let now = Date()
            let offset = v - cloudAdjusted(curveValue(elevation: elevation, afternoon: isAfternoon(now)), at: now)
            loading = true; manualOffset = offset; loading = false
            defaults.set(offset, forKey: "manualOffset")
            setOffsetLow(v < curve.night ? v : nil, atNight: isNight(elevation: elevation))
            if learnFromAdjustments { scheduleLearning() }
        }
    }

    func resetOffset() { manualOffset = 0 }

    /// Sliders de mínimo y máximo: mueven los puntos de noche y mediodía y escalan
    /// los intermedios en proporción, para que la curva conserve su forma.
    func setCurveEnds(night: Double? = nil, noon: Double? = nil) {
        let n1 = (night ?? curve.night).rounded(), m1 = (noon ?? curve.noon).rounded()
        guard n1 != curve.night || m1 != curve.noon else { return }
        // Se parte siempre de la curva de antes de tocar los sliders: así, juntar mínimo y máximo no borra la forma.
        if curve != scaledCurve || scaleBase == nil { scaleBase = curve }
        var c = scaleBase ?? curve
        let n0 = c.night, m0 = c.noon
        let flat = (c.morning + c.afternoon).allSatisfy { abs($0.value - n0) < 0.001 }
        func scale(_ p: CurvePoint) -> Double {
            let v: Double
            if abs(m0 - n0) > 0.001 { v = n1 + (p.value - n0) * (m1 - n1) / (m0 - n0) }
            else if flat { v = n1 + (m1 - n1) * pow(p.t, 0.8) }      // curva plana: toma la forma de la estándar
            else { v = p.value }
            return min(100, max(0, v))
        }
        for i in c.morning.indices { c.morning[i].value = scale(c.morning[i]) }
        for i in c.afternoon.indices { c.afternoon[i].value = scale(c.afternoon[i]) }
        c.night = n1; c.noon = m1
        scaledCurve = c
        curve = c
    }
    private var scaleBase: BrightnessCurve?
    private var scaledCurve: BrightnessCurve?

    /// Guarda el brillo actual como punto de la curva, a la altura del sol de ahora.
    func addCurrentToCurve() {
        guard activeRule == nil else { return }
        learnWork?.cancel()
        learnWork = nil
        var c = curve
        // Con nubes, el punto se guarda como brillo de cielo despejado para no estropear la curva.
        let r = cloudReduction(at: Date())
        var value = brightness
        if r > 0, brightness > c.night { value = min(100, c.night + (brightness - c.night) / (1 - r)) }
        c.set(t: tFor(elevation: elevation), value: value, afternoon: isAfternoon(Date()))
        Log.write(String(format: "curva: punto añadido (t=%.2f, %.1f %%, nubes −%.0f %%)", tFor(elevation: elevation), value, r * 100))
        loading = true; manualOffset = 0; loading = false
        defaults.set(0.0, forKey: "manualOffset")
        curve = c
    }

    /// «Aprender de mis ajustes»: si el ajuste manual se mantiene 2 minutos, se convierte en punto.
    private func scheduleLearning() {
        learnWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.learnWork = nil
            guard self.autoMode, self.learnFromAdjustments, abs(self.manualOffset) >= 0.5 else { return }
            self.addCurrentToCurve()
        }
        learnWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: w)
    }

    /// Atajo de brillo: fija el valor y desactiva la curva hasta que se vuelva a ella.
    func applyPreset(_ i: Int) {
        guard presets.indices.contains(i) else { return }
        autoMode = false
        let v = min(100, max(0, presets[i].value))
        brightnessKnown = true
        brightnessBeforeRule = v        // si manda una app, el atajo se mantiene al salir de ella
        userSetBrightness(v)
        scheduleReturn()
    }

    /// Atajo pedido con una tecla o una URL: muestra también el indicador en pantalla.
    private func applyPresetShowing(_ i: Int) {
        guard presets.indices.contains(i) else { return }
        applyPreset(i)
        BrightnessHUD.shared.show(brightness)
    }

    private func scheduleReturn() {
        switch presetReturn {
        case 0: returnDate = nil
        case -1: returnDate = nextSunrise()
        default: returnDate = Date().addingTimeInterval(Double(presetReturn) * 60)
        }
    }

    /// Sigue en manual, sin volver a la curva.
    func cancelReturn() { returnDate = nil }

    private func nextSunrise() -> Date {
        let now = Date()
        for days in 0...1 {
            guard let d = Calendar.current.date(byAdding: .day, value: days, to: now) else { continue }
            if let s = Solar.dayInfo(for: d, latitude: latitude, longitude: longitude).sunrise, s > now { return s }
        }
        return now.addingTimeInterval(86400)     // latitudes sin amanecer
    }

    // MARK: Teclas de los atajos
    func registerPresetKeys() {
        MediaKeyTap.shared.setPresetHotKeys(presets.enumerated().compactMap { i, p in p.key.map { (index: i, key: $0) } })
    }

    /// Asigna una tecla (nil la quita). Si la tenía otro atajo, se le quita.
    func setPresetKey(_ key: PresetKey?, for id: UUID) {
        var p = presets
        for i in p.indices {
            if p[i].id == id { p[i].key = key } else if let key, key.sameKeys(as: p[i].key) { p[i].key = nil }
        }
        presets = p
    }

    // MARK: URL (BetterTouchTool, Atajos…)
    /// daylux://auto · manual · toggle · up · down · set?brightness=70 · preset/1
    func handle(url: URL) {
        guard url.scheme?.lowercased() == "daylux" else { return }
        Log.write("URL: \(url.absoluteString)")
        let cmd = (url.host ?? "").lowercased()
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func number(_ k: String) -> Double? { items.first { $0.name == k }?.value.flatMap { Double($0) } }
        switch cmd {
        case "auto": autoMode = true
        case "manual": autoMode = false; cancelReturn()
        case "toggle": autoMode.toggle()
        case "up", "down": brightnessKey(up: cmd == "up", fine: false)
        case "set":
            if let v = number("brightness") ?? number("value") {
                let c = min(100, max(0, v))
                userSetBrightness(c)
                BrightnessHUD.shared.show(c)
            }
        case "preset":
            if let n = Int(url.lastPathComponent) { applyPresetShowing(n - 1) }
        default: break
        }
    }

    func rediscover() {
        status = "Buscando monitor…"
        let sendsBefore = sends
        display.discover { [weak self] found, current, reported in
            guard let self else { return }
            let changed = self.sends != sendsBefore     // se ha elegido otro brillo mientras se buscaba: manda ese
            self.connected = found
            Log.write("monitor: encontrado=\(found) brillo=\(current.map(String.init) ?? "sin lectura") máx=\(reported.map(String.init) ?? "-")")
            self.updateKeys()
            self.reportedMax = reported
            self.healthFailures = 0
            self.writeFailures = 0
            if !found {
                self.status = "No se detecta ningún monitor externo"
                self.setWarning("No se detecta el monitor. Comprueba que está encendido y conectado.")
            } else if current == nil {
                self.status = "Monitor detectado (sin lectura DDC)"
                self.setWarning("El monitor no responde por DDC/CI. Comprueba que DDC/CI está activado en su menú.")
            } else {
                self.status = "Conectado por DDC/CI"
                self.setWarning(nil)
            }
            var current = current
            if current != nil, !self.brightnessKnown {
                // Primer arranque tras apagar en manual: se recupera el brillo que había, no el de la pantalla de bloqueo.
                if !self.autoMode, !changed || self.activeRule != nil, let saved = self.defaults.object(forKey: "manualBeforePowerOff") as? Double {
                    current = Int(saved.rounded())
                    if self.activeRule == nil { self.send(saved, smooth: self.smoothTransitions) }
                }
                self.defaults.removeObject(forKey: "manualBeforePowerOff")
            }
            if let c = current, !self.autoMode, self.activeRule == nil, self.powerOffUntil == nil, !changed { self.brightness = Double(c) }
            if let c = current, !self.brightnessKnown {
                // Si DayLux arranca con una app con brillo propio delante, al salir se vuelve al que tenía el monitor.
                if self.activeRule != nil { self.brightnessBeforeRule = self.autoMode ? self.autoTarget : Double(c) }
                self.brightnessKnown = true
            }
            self.lastSent = nil
            self.recomputeDay()
            self.apply(force: true)
        }
    }

    // MARK: Aviso de DDC
    private func setWarning(_ text: String?) {
        guard text != ddcWarning else { return }
        ddcWarning = text
        Log.write(text.map { "aviso DDC: \($0)" } ?? "aviso DDC: resuelto")
    }

    /// Cada minuto: si hay aviso, vuelve a buscar el monitor; si no, comprueba que sigue respondiendo.
    /// Con las pantallas en reposo no se comprueba (el monitor no contesta y no es un fallo).
    private func checkHealth() {
        guard !screensAsleep else { return }
        if ddcWarning != nil { rediscover(); return }
        guard connected else { return }
        display.check { [weak self] ok in
            guard let self, !self.screensAsleep else { return }
            if ok {
                self.healthFailures = 0
            } else {
                self.healthFailures += 1
                if self.healthFailures >= 2 {
                    self.setWarning("El monitor ha dejado de responder por DDC/CI. Se reintentará cada minuto.")
                }
            }
        }
    }

    private func writeResult(_ ok: Bool) {
        guard !screensAsleep, connected else { return }
        if ok {
            writeFailures = 0
        } else {
            lastSent = nil      // se repite en la próxima comprobación
            writeFailures += 1
            if writeFailures >= 3 {
                setWarning("El monitor no acepta los cambios de brillo por DDC/CI. Se reintentará cada minuto.")
            }
        }
    }

    // MARK: Exportar e importar ajustes
    func exportSettings() {
        let backup = SettingsBackup(
            app: "DayLux",
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            exported: Date(),
            curve: curve, presets: presets, darkElevation: darkElevation, manualOffset: manualOffset,
            autoMode: autoMode, smoothTransitions: smoothTransitions, ddcMax: ddcMax,
            useSystemLocation: useSystemLocation, latitude: latitude, longitude: longitude,
            keysEnabled: keysEnabled, plainFKeys: plainFKeys, keyStep: keyStep,
            learnFromAdjustments: learnFromAdjustments, showPercent: showPercent, showPresets: showPresets,
            resetOffsetDaily: resetOffsetDaily, cloudEnabled: cloudEnabled, cloudStrength: cloudStrength, skyMethod: skyMethod.rawValue,
            appRules: appRules, presetReturn: presetReturn, followMonitor: followMonitor,
            powerOffEnabled: powerOffEnabled, powerOffBrightness: powerOffBrightness,
            checkUpdates: Updater.shared.automatic)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let panel = NSSavePanel()
        panel.title = "Exportar ajustes de DayLux"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DayLux-ajustes-\(f.string(from: Date())).json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            try enc.encode(backup).write(to: url, options: .atomic)
            Log.write("ajustes exportados a \(url.lastPathComponent)")
        } catch {
            alert("No se pudieron exportar los ajustes", error.localizedDescription)
        }
    }

    func importSettings() {
        let panel = NSOpenPanel()
        panel.title = "Importar ajustes de DayLux"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let b = try? dec.decode(SettingsBackup.self, from: data), b.app == "DayLux" else {
            alert("No es un archivo de ajustes de DayLux", "Elige un archivo creado con «Exportar ajustes…».")
            return
        }
        if let v = b.curve { curve = v }
        if let v = b.presets, v.count == 3 { presets = v }
        if let v = b.darkElevation { darkElevation = v }
        if let v = b.manualOffset { setOffsetLow(nil); manualOffset = v }
        if let v = b.smoothTransitions { smoothTransitions = v }
        if let v = b.ddcMax { ddcMax = v }
        if let v = b.useSystemLocation { useSystemLocation = v }
        if let v = b.latitude, !useSystemLocation, abs(v) <= 90 { latitude = v }
        if let v = b.longitude, !useSystemLocation, abs(v) <= 180 { longitude = v }
        if let v = b.keysEnabled { keysEnabled = v }
        if let v = b.plainFKeys { plainFKeys = v }
        if let v = b.keyStep { keyStep = v }
        if let v = b.learnFromAdjustments { learnFromAdjustments = v }
        if let v = b.showPercent { showPercent = v }
        if let v = b.showPresets { showPresets = v }
        if let v = b.resetOffsetDaily { resetOffsetDaily = v }
        if let v = b.appRules { appRules = v }
        if let v = b.presetReturn { presetReturn = v }
        if let v = b.followMonitor { followMonitor = v }
        if let v = b.powerOffEnabled { powerOffEnabled = v }
        if let v = b.powerOffBrightness { powerOffBrightness = min(100, max(0, v)) }
        if let v = b.checkUpdates { Updater.shared.automatic = v }
        if let v = b.cloudStrength { cloudStrength = v }
        if let v = b.skyMethod.flatMap(SkyMethod.init) { skyMethod = v }
        if let v = b.cloudEnabled { cloudEnabled = v }
        if let v = b.autoMode { autoMode = v }
        Log.write("ajustes importados de \(url.lastPathComponent)")
        alert("Ajustes importados", "Se han cargado la curva, los atajos y los ajustes de «\(url.lastPathComponent)».")
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Ubicación
    func requestLocation() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard useSystemLocation, let loc = locations.last else { return }
        let lat = (loc.coordinate.latitude * 10000).rounded() / 10000
        let lon = (loc.coordinate.longitude * 10000).rounded() / 10000
        DispatchQueue.main.async {
            self.locationRetry?.cancel()
            self.updateLocationText()       // quita el aviso de un fallo anterior
            if abs(lat - self.latitude) > 0.001 || abs(lon - self.longitude) > 0.001 {
                self.latitude = lat
                self.longitude = lon
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.updateLocationText(error: true)
            // Fallo pasajero (p. ej., sin wifi al arrancar): se vuelve a pedir a los 5 minutos.
            self.locationRetry?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self, self.useSystemLocation, self.locationManager.authorizationStatus == .authorizedAlways else { return }
                self.locationManager.requestLocation()
            }
            self.locationRetry = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 300, execute: w)
        }
    }
    private var locationRetry: DispatchWorkItem?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if useSystemLocation && manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        }
    }

    private func updateLocationText(error: Bool = false) {
        let coords = String(format: "%.3f, %.3f", latitude, longitude)
        locationText = error && useSystemLocation ? "\(coords) (sin acceso a la ubicación)" : coords
    }

    // MARK: Teclas de brillo
    private var permissionTimer: Timer?

    private func setupKeys() {
        MediaKeyTap.shared.handler = { [weak self] up, fine in self?.brightnessKey(up: up, fine: fine) }
        HIDKeys.shared.standardFunctionKeys = plainFKeys
        HIDKeys.shared.start()
        Log.write("teclas: activadas=\(keysEnabled) F1F2=\(plainFKeys) postEvent=\(CGPreflightPostEventAccess()) listen=\(CGPreflightListenEventAccess())")
        updateKeys()
        guard keysEnabled else { return }
        keysPermission = MediaKeyTap.shared.start() || HIDKeys.shared.isOpen
        if !(MediaKeyTap.shared.isRunning && HIDKeys.shared.isOpen) {
            MediaKeyTap.requestPermission()
            waitForPermission()
        }
    }

    /// macOS no avisa al conceder el permiso: probamos a crear el event tap cada pocos segundos.
    private func waitForPermission() {
        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            HIDKeys.shared.retryIfNeeded()
            if MediaKeyTap.shared.start() || HIDKeys.shared.isOpen {
                self.keysPermission = true
            }
            if MediaKeyTap.shared.isRunning && HIDKeys.shared.isOpen { t.invalidate() }
        }
    }

    func requestKeysPermission() {
        MediaKeyTap.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") {
            NSWorkspace.shared.open(url)
        }
        waitForPermission()
    }

    private func updateKeys() {
        guard !loading else { return }
        MediaKeyTap.shared.active = keysEnabled && connected
        MediaKeyTap.shared.setFunctionKeyHotKeys(keysEnabled && plainFKeys && connected)
        HIDKeys.shared.standardFunctionKeys = plainFKeys
        if keysEnabled && !MediaKeyTap.shared.isRunning {
            keysPermission = MediaKeyTap.shared.start()
        }
    }

    private func brightnessKey(up: Bool, fine: Bool) {
        let base = min(25, max(1, keyStep))
        let step = fine ? max(1, base / 4) : base
        let current = (brightness / step).rounded()
        let next = min(100, max(0, (current + (up ? 1 : -1)) * step))
        userSetBrightness(next)
        BrightnessHUD.shared.show(next)
    }

    // MARK: Inicio de sesión
    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("DayLux: no se pudo cambiar el arranque al iniciar sesión: \(error)")
        }
    }
}

/// Copia de seguridad de los ajustes (archivo .json). Todo opcional para que sirvan archivos de otras versiones.
struct SettingsBackup: Codable {
    var app: String
    var version: String?
    var exported: Date?
    var curve: BrightnessCurve?
    var presets: [BrightnessPreset]?
    var darkElevation: Double?
    var manualOffset: Double?
    var autoMode: Bool?
    var smoothTransitions: Bool?
    var ddcMax: Int?
    var useSystemLocation: Bool?
    var latitude: Double?
    var longitude: Double?
    var keysEnabled: Bool?
    var plainFKeys: Bool?
    var keyStep: Double?
    var learnFromAdjustments: Bool?
    var showPercent: Bool?
    var showPresets: Bool?
    var resetOffsetDaily: Bool?
    var cloudEnabled: Bool?
    var cloudStrength: Double?
    var skyMethod: String?
    var appRules: [AppRule]?
    var presetReturn: Int?
    var followMonitor: Bool?
    var powerOffEnabled: Bool?
    var powerOffBrightness: Double?
    var checkUpdates: Bool?
}

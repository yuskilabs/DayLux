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
    @Published var curvePoints: [Double] = []
    /// Altura del sol durante el día de hoy, cada 2 minutos (para la gráfica y el editor).
    @Published var daySamples: [Double] = []
    @Published var dayStart = Calendar.current.startOfDay(for: Date())
    @Published var noonIndex = 360
    static let sampleStep: TimeInterval = 120
    @Published var locationText = ""
    @Published var showSettings = false

    // MARK: Ajustes (se guardan solos)
    @Published var autoMode = true          { didSet { save(autoMode, "autoMode"); apply(force: true) } }
    @Published var minBrightness = 10.0     { didSet { save(minBrightness, "minBrightness"); settingsChanged() } }
    @Published var maxBrightness = 80.0     { didSet { save(maxBrightness, "maxBrightness"); settingsChanged() } }
    @Published var curveFactor = 0.8        { didSet { save(curveFactor, "curveFactor"); settingsChanged() } }
    @Published var darkElevation = -6.0     { didSet { save(darkElevation, "darkElevation"); settingsChanged() } }
    @Published var manualOffset = 0.0       { didSet { save(manualOffset, "manualOffset"); settingsChanged() } }
    @Published var smoothTransitions = true { didSet { save(smoothTransitions, "smooth") } }
    @Published var ddcMax = 400             { didSet { save(ddcMax, "ddcMax"); display.setRawMax(ddcMax); lastSent = nil; apply(force: true) } }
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
    @Published var presets = BrightnessPreset.defaults { didSet { if !loading { saveJSON(presets, "presets") } } }
    @Published var showPercent = false      { didSet { save(showPercent, "showPercent") } }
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
        defaults.removeObject(forKey: "autoUpdate")   // ajuste de la 1.4-1.5, ya sin uso

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        healthTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.checkHealth() }
        display.onWriteResult = { [weak self] ok in self?.writeResult(ok) }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self?.rediscover() }
        }
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = true
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensAsleep = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.rediscover() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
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
        smoothTransitions = b("smooth") ?? smoothTransitions
        ddcMax = defaults.object(forKey: "ddcMax") as? Int ?? ddcMax
        useSystemLocation = b("useSystemLocation") ?? useSystemLocation
        latitude = d("latitude") ?? latitude
        longitude = d("longitude") ?? longitude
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
        learnFromAdjustments = b("learn") ?? learnFromAdjustments
        showPercent = b("showPercent") ?? showPercent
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
        min(100, max(0, curveValue(elevation: elevation, afternoon: isAfternoon(Date())) + manualOffset))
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
        rebuildCurve()
    }

    private func rebuildCurve() {
        curvePoints = daySamples.enumerated().map { i, e in
            min(100, max(0, curveValue(elevation: e, afternoon: i > noonIndex) + manualOffset))
        }
    }

    private func settingsChanged() {
        guard !loading else { return }
        rebuildCurve()
        apply(force: true)
    }

    private func locationChanged() {
        guard !loading else { return }
        updateLocationText()
        recomputeDay(force: true)
        apply(force: true)
    }

    // MARK: Bucle
    private func tick() {
        recomputeDay()
        apply()
    }

    private func apply(force: Bool = false) {
        guard !loading, autoMode else { return }
        let target = autoTarget
        brightness = target
        let v = display.raw(for: target)   // unidades DDC: cambia cada 1/4 de punto en el PA32QCV
        if force || v != lastSent {
            lastSent = v
            display.set(target, smooth: smoothTransitions)
        }
    }

    /// El usuario mueve el control de brillo.
    func userSetBrightness(_ v: Double) {
        brightness = v
        if autoMode {
            // Se aprende como desplazamiento sobre la curva (como el ajuste manual de Lunar).
            let offset = v - curveValue(elevation: elevation, afternoon: isAfternoon(Date()))
            loading = true; manualOffset = offset; loading = false
            defaults.set(offset, forKey: "manualOffset")
            rebuildCurve()
            if learnFromAdjustments { scheduleLearning() }
        }
        lastSent = display.raw(for: v)
        display.set(v, smooth: false)
    }

    func resetOffset() { manualOffset = 0 }

    /// Sliders de mínimo y máximo: mueven los puntos de noche y mediodía y escalan
    /// los intermedios en proporción, para que la curva conserve su forma.
    func setCurveEnds(night: Double? = nil, noon: Double? = nil) {
        var c = curve
        let n0 = c.night, m0 = c.noon
        let n1 = (night ?? n0).rounded(), m1 = (noon ?? m0).rounded()
        guard n1 != n0 || m1 != m0 else { return }
        func scale(_ v: Double) -> Double {
            guard abs(m0 - n0) > 0.001 else { return v + (n1 - n0) }
            return min(100, max(0, n1 + (v - n0) * (m1 - n1) / (m0 - n0)))
        }
        for i in c.morning.indices { c.morning[i].value = scale(c.morning[i].value) }
        for i in c.afternoon.indices { c.afternoon[i].value = scale(c.afternoon[i].value) }
        c.night = n1; c.noon = m1
        curve = c
    }

    /// Guarda el brillo actual como punto de la curva, a la altura del sol de ahora.
    func addCurrentToCurve() {
        learnWork?.cancel()
        var c = curve
        c.set(t: tFor(elevation: elevation), value: brightness, afternoon: isAfternoon(Date()))
        Log.write(String(format: "curva: punto añadido (t=%.2f, %.1f %%)", tFor(elevation: elevation), brightness))
        loading = true; manualOffset = 0; loading = false
        defaults.set(0.0, forKey: "manualOffset")
        curve = c
    }

    /// «Aprender de mis ajustes»: si el ajuste manual se mantiene 2 minutos, se convierte en punto.
    private func scheduleLearning() {
        learnWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.autoMode, self.learnFromAdjustments, abs(self.manualOffset) >= 0.5 else { return }
            self.addCurrentToCurve()
        }
        learnWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: w)
    }

    /// Atajo de brillo: fija el valor y desactiva la curva hasta que se vuelva a ella.
    func applyPreset(_ i: Int) {
        guard presets.indices.contains(i) else { return }
        autoMode = false
        userSetBrightness(min(100, max(0, presets[i].value)))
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
        case "manual": autoMode = false
        case "toggle": autoMode.toggle()
        case "up", "down": brightnessKey(up: cmd == "up", fine: false)
        case "set":
            if let v = number("brightness") ?? number("value") {
                let c = min(100, max(0, v))
                userSetBrightness(c)
                BrightnessHUD.shared.show(c)
            }
        case "preset":
            if let n = Int(url.lastPathComponent), presets.indices.contains(n - 1) {
                applyPreset(n - 1)
                BrightnessHUD.shared.show(min(100, max(0, presets[n - 1].value)))
            }
        default: break
        }
    }

    func rediscover() {
        status = "Buscando monitor…"
        display.discover { [weak self] found, current, reported in
            guard let self else { return }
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
            if let c = current, !self.autoMode { self.brightness = Double(c) }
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
            learnFromAdjustments: learnFromAdjustments, showPercent: showPercent)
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
        if let v = b.manualOffset { manualOffset = v }
        if let v = b.smoothTransitions { smoothTransitions = v }
        if let v = b.ddcMax, v > 0 { ddcMax = v }
        if let v = b.useSystemLocation { useSystemLocation = v }
        if let v = b.latitude, !useSystemLocation { latitude = v }
        if let v = b.longitude, !useSystemLocation { longitude = v }
        if let v = b.keysEnabled { keysEnabled = v }
        if let v = b.plainFKeys { plainFKeys = v }
        if let v = b.keyStep { keyStep = v }
        if let v = b.learnFromAdjustments { learnFromAdjustments = v }
        if let v = b.showPercent { showPercent = v }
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
            if abs(lat - self.latitude) > 0.001 || abs(lon - self.longitude) > 0.001 {
                self.latitude = lat
                self.longitude = lon
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.updateLocationText(error: true) }
    }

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
}

import Foundation
import AppKit
import CoreLocation
import ServiceManagement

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
    @Published var reportedMax: Int?
    @Published var elevation: Double = 0
    @Published var day = Solar.DayInfo(noonElevation: 0, sunrise: nil, sunset: nil)
    @Published var curvePoints: [Double] = []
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
    /// Instala sola las versiones nuevas que aparezcan en Descargas › Apps › BrilloSolar-build.
    @Published var autoUpdate = false       { didSet { save(autoUpdate, "autoUpdate"); if !loading { AutoUpdater.shared.setEnabled(autoUpdate) } } }
    @Published var autoUpdateStatus = ""
    @Published var launchAtLogin = false    { didSet { if !loading { setLaunchAtLogin(launchAtLogin) } } }

    private override init() {
        super.init()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.write("==== BrilloSolar \(version) arrancando (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")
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
        AutoUpdater.shared.onStatus = { [weak self] s in self?.autoUpdateStatus = s }
        AutoUpdater.shared.setEnabled(autoUpdate)

        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self?.rediscover() }
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.rediscover() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.rediscover() }
        }
    }

    // MARK: Persistencia
    private func save(_ v: Any, _ key: String) { if !loading { defaults.set(v, forKey: key) } }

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
        autoUpdate = b("autoUpdate") ?? autoUpdate
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Curva
    /// Brillo de la curva (sin ajuste manual) para una elevación solar dada.
    func curveValue(elevation e: Double) -> Double {
        let low = darkElevation
        let high = max(day.noonElevation, low + 1)
        let lo = min(minBrightness, maxBrightness), hi = max(minBrightness, maxBrightness)
        guard day.noonElevation > low else { return lo }     // día sin sol (latitudes extremas)
        let t = min(1, max(0, (e - low) / (high - low)))
        return lo + (hi - lo) * pow(t, curveFactor)
    }

    var autoTarget: Double {
        min(100, max(0, curveValue(elevation: elevation) + manualOffset))
    }

    private func recomputeDay(force: Bool = false) {
        let now = Date()
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let key = f.string(from: now) + "\(latitude),\(longitude)"
        if force || key != dayKey {
            dayKey = key
            day = Solar.dayInfo(for: now, latitude: latitude, longitude: longitude)
        }
        elevation = Solar.elevation(at: now, latitude: latitude, longitude: longitude)
        rebuildCurve()
    }

    private func rebuildCurve() {
        let start = Calendar.current.startOfDay(for: Date())
        curvePoints = (0...96).map { i in
            let d = start.addingTimeInterval(Double(i) * 900)
            let e = Solar.elevation(at: d, latitude: latitude, longitude: longitude)
            return min(100, max(0, curveValue(elevation: e) + manualOffset))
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
            let offset = v - curveValue(elevation: elevation)
            loading = true; manualOffset = offset; loading = false
            defaults.set(offset, forKey: "manualOffset")
            rebuildCurve()
        }
        lastSent = display.raw(for: v)
        display.set(v, smooth: false)
    }

    func resetOffset() { manualOffset = 0 }

    func rediscover() {
        status = "Buscando monitor…"
        display.discover { [weak self] found, current, reported in
            guard let self else { return }
            self.connected = found
            Log.write("monitor: encontrado=\(found) brillo=\(current.map(String.init) ?? "sin lectura") máx=\(reported.map(String.init) ?? "-")")
            self.updateKeys()
            self.reportedMax = reported
            if !found {
                self.status = "No se detecta ningún monitor externo"
            } else if current == nil {
                self.status = "Monitor detectado (sin lectura DDC)"
            } else {
                self.status = "Conectado por DDC/CI"
            }
            if let c = current, !self.autoMode { self.brightness = Double(c) }
            self.lastSent = nil
            self.recomputeDay()
            self.apply(force: true)
        }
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
        MediaKeyTap.shared.startDiagnosticMonitor()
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
        Log.write("tecla de brillo: \(up ? "subir" : "bajar")\(fine ? " (fino)" : "")")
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
            NSLog("BrilloSolar: no se pudo cambiar el arranque al iniciar sesión: \(error)")
        }
    }
}

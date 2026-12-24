import SwiftUI
import AppKit

/// Qué punto de la curva se está tocando.
enum CurveHandle: Equatable {
    case night, noon, morning(UUID), afternoon(UUID)
}

/// Horas que enseña la gráfica, en fracciones del día: desde una hora antes de que cambie el brillo hasta una hora después.
/// El resto es de noche y siempre igual.
struct DayWindow {
    var start = 0.0, end = 1.0

    init(_ engine: Engine) {
        let s = engine.daySamples, noon = engine.noonIndex
        guard s.count > 2, noon < s.count,
              let first = s[...noon].firstIndex(where: { $0 > engine.darkElevation }),
              let last = s[noon...].lastIndex(where: { $0 > engine.darkElevation }) else { return }
        let n = Double(s.count - 1)
        start = max(0, Double(first) / n - 1.0 / 24)
        end = min(1, Double(last) / n + 1.0 / 24)
    }

    /// Sitio de un momento en la gráfica: 0 a la izquierda, 1 a la derecha.
    func place(_ day: Double) -> Double { (day - start) / (end - start) }
    func day(at place: Double) -> Double { start + place * (end - start) }

    /// Horas pares que caben sin tocar los bordes.
    var hours: [Int] {
        stride(from: 0, through: 24, by: 2).filter { (0.04...0.96).contains(place(Double($0) / 24)) }
    }
}

/// Gráfica del día por horas, en blanco sobre el cielo. En el editor, los puntos se pueden añadir, arrastrar y borrar.
struct DayCurveView: View {
    @EnvironmentObject var engine: Engine
    var editable: Bool
    var includeOffset = true
    /// Lo que se prolonga hacia abajo el relleno, para llegar al borde del cielo.
    var bleed: CGFloat = 0
    /// Hora y brillo bajo el ratón (nil al salir). Si no se pone, se muestran sobre la gráfica.
    var onRead: ((String?) -> Void)?

    @State private var hoverX: CGFloat?
    @State private var dragHandle: CurveHandle?
    @State private var dragHit = false

    private static let timeFormat: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    private struct Marker: Identifiable {
        let id: String
        let handle: CurveHandle
        let x: Double       // fracción del día
        let value: Double
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let n = engine.daySamples.count
            let window = DayWindow(engine)
            ZStack(alignment: .topLeading) {
                ForEach(window.hours, id: \.self) { hour in
                    Rectangle().fill(Color.white.opacity(0.13))
                        .frame(width: 1, height: h + bleed)
                        .offset(x: w * window.place(Double(hour) / 24))
                }
                ForEach([25, 50, 75, 100], id: \.self) { v in
                    Rectangle().fill(Color.white.opacity(0.13))
                        .frame(width: w, height: 1)
                        .offset(y: h - h * Double(v) / 100)
                }
                let line = curvePath(w: w, h: h)
                Path { p in
                    guard n > 1 else { return }
                    p.addPath(line)
                    p.addLine(to: CGPoint(x: w, y: h + bleed))
                    p.addLine(to: CGPoint(x: 0, y: h + bleed))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.02, green: 0.07, blue: 0.18).opacity(0.34))
                line.stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))

                if n > 1 {
                    // De noche, fuera de la gráfica, se queda en el borde.
                    let now = nowFraction(), size: CGFloat = editable ? 20 : 17
                    let x = min(w - size * 0.7, max(size * 0.7, w * window.place(now)))
                    sun(size).position(x: x, y: h - h * value(at: index(forDay: now)) / 100)
                }
                ForEach(markers()) { m in
                    // En el panel los puntos van sobre la línea, que baja con las nubes.
                    let v = editable ? shown(m.value) : value(at: index(forDay: m.x))
                    dot.position(x: w * window.place(m.x), y: h - h * v / 100)
                }

                if let hx = hoverX, n > 1 {
                    let i = index(forX: hx, width: w)
                    if onRead == nil {
                        Text(tooltip(i))
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Capsule().fill(Color.black.opacity(0.5)))
                            .fixedSize()
                            .position(x: min(max(hx, 60), w - 60), y: 12)
                            .allowsHitTesting(false)
                    }
                    Rectangle().fill(Color.white.opacity(0.35))
                        .frame(width: 1, height: h)
                        .offset(x: hx)
                        .allowsHitTesting(false)
                    if !editable {
                        Circle().fill(Color.white).frame(width: 7, height: 7)
                            .position(x: hx, y: h - h * value(at: i) / 100)
                            .allowsHitTesting(false)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    hoverX = min(w, max(0, p.x))
                    if n > 1 { onRead?(reading(index(forX: p.x, width: w))) }
                case .ended:
                    hoverX = nil
                    onRead?(nil)
                }
            }
            .gesture(dragGesture(w: w, h: h), including: editable ? .all : .none)
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { ev in
                guard let m = hit(ev.location, w: w, h: h) else { return }
                switch m.handle {
                case .morning(let id): engine.curve.morning.removeAll { $0.id == id }
                case .afternoon(let id): engine.curve.afternoon.removeAll { $0.id == id }
                default: break
                }
            }, including: editable ? .all : .none)
        }
    }

    private var dot: some View {
        Circle().fill(Color.white)
            .overlay(Circle().strokeBorder(Color(red: 0.10, green: 0.33, blue: 0.65), lineWidth: editable ? 2 : 1.5))
            .frame(width: editable ? 13 : 9, height: editable ? 13 : 9)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    /// El sol en el momento actual (de noche, la luna; con el cielo gris, apagado).
    private func sun(_ size: CGFloat) -> some View {
        let night = engine.elevation < -4
        let gray = night ? 0 : engine.skyScene.gray
        let color = night ? Color(red: 0.90, green: 0.92, blue: 1)
            : Color(red: 1 - 0.07 * gray, green: 0.83 + 0.11 * gray, blue: 0.30 + 0.66 * gray)
        let glow = night ? Color(red: 0.65, green: 0.72, blue: 1) : Color(red: 1, green: 0.87, blue: 0.48)
        return Circle().fill(color)
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
            .frame(width: size, height: size)
            .background(RadialGradient(colors: [glow.opacity(0.75), glow.opacity(0.28), glow.opacity(0)],
                                       center: .center, startRadius: size * 0.3, endRadius: size * 2)
                .frame(width: size * 4, height: size * 4)
                .opacity(1 - 0.6 * gray))
            .allowsHitTesting(false)
    }

    // MARK: Datos

    private func curvePath(w: CGFloat, h: CGFloat) -> Path {
        let n = engine.daySamples.count
        return Path { p in
            guard n > 1 else { return }
            let window = DayWindow(engine)
            let from = index(forDay: window.start), to = index(forDay: window.end)
            for i in from...to {
                let pt = CGPoint(x: w * window.place(Double(i) / Double(n - 1)), y: h - h * value(at: i) / 100)
                if i == from { p.move(to: pt) } else { p.addLine(to: pt) }
            }
        }
    }

    private func shown(_ v: Double) -> Double {
        min(100, max(0, v))
    }

    private func value(at i: Int) -> Double {
        let afternoon = i > engine.noonIndex
        let v = engine.curveValue(elevation: engine.daySamples[i], afternoon: afternoon)
        // En el panel se ve el brillo real (con nubes); en el editor, la curva de cielo despejado.
        guard includeOffset else { return shown(v) }
        return engine.withOffset(engine.cloudAdjusted(v, at: engine.dayStart.addingTimeInterval(Double(i) * Engine.sampleStep)),
                                 elevation: engine.daySamples[i])
    }

    private func nowFraction() -> Double {
        Date().timeIntervalSince(engine.dayStart) / 86400
    }

    private func index(forX x: CGFloat, width: CGFloat) -> Int {
        index(forDay: DayWindow(engine).day(at: min(1, max(0, Double(x) / Double(width)))))
    }

    private func index(forDay day: Double) -> Int {
        let n = engine.daySamples.count
        return min(n - 1, max(0, Int((day * Double(n - 1)).rounded())))
    }

    private func reading(_ i: Int) -> String {
        let t = engine.dayStart.addingTimeInterval(Double(i) * Engine.sampleStep)
        return String(format: "%@ · %.0f %%", Self.timeFormat.string(from: t), value(at: i))
    }

    private func tooltip(_ i: Int) -> String {
        reading(i) + String(format: " · %.0f°", engine.daySamples[i])
    }

    /// Fracción del día en que el sol pasa por una altura, por la mañana o por la tarde.
    private func crossing(_ e: Double, afternoon: Bool) -> Double? {
        let s = engine.daySamples, ni = engine.noonIndex
        guard s.count > 2, ni > 0, ni < s.count - 1 else { return nil }
        let range = afternoon ? Array((ni + 1)..<s.count) : Array(1...ni)
        for i in range where afternoon ? s[i] <= e : s[i] >= e {
            let a = s[i - 1], b = s[i]
            let fr = b == a ? 0 : min(1, max(0, (e - a) / (b - a)))
            return (Double(i - 1) + fr) / Double(s.count - 1)
        }
        return nil
    }

    private func markers() -> [Marker] {
        let s = engine.daySamples
        guard s.count > 2 else { return [] }
        let c = engine.curve
        let low = engine.darkElevation, high = max(engine.day.noonElevation, low + 1)
        var out: [Marker] = []
        if let x = crossing(low, afternoon: false) { out.append(Marker(id: "nm", handle: .night, x: x, value: c.night)) }
        if let x = crossing(low, afternoon: true) { out.append(Marker(id: "na", handle: .night, x: x, value: c.night)) }
        out.append(Marker(id: "noon", handle: .noon, x: Double(engine.noonIndex) / Double(s.count - 1), value: c.noon))
        for p in c.morning {
            if let x = crossing(low + p.t * (high - low), afternoon: false) {
                out.append(Marker(id: p.id.uuidString, handle: .morning(p.id), x: x, value: p.value))
            }
        }
        for p in c.afternoon {
            if let x = crossing(low + p.t * (high - low), afternoon: true) {
                out.append(Marker(id: p.id.uuidString, handle: .afternoon(p.id), x: x, value: p.value))
            }
        }
        return out
    }

    private func hit(_ loc: CGPoint, w: CGFloat, h: CGFloat) -> Marker? {
        let window = DayWindow(engine)
        return markers()
            .map { m in (m, hypot(w * window.place(m.x) - loc.x, (h - h * shown(m.value) / 100) - loc.y)) }
            .filter { $0.1 < 11 }
            .min { $0.1 < $1.1 }?.0
    }

    // MARK: Edición

    private func dragGesture(w: CGFloat, h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if dragHandle == nil && !dragHit {
                    dragHit = true
                    dragHandle = hit(v.startLocation, w: w, h: h)?.handle
                }
                if let d = dragHandle, hypot(v.translation.width, v.translation.height) > 1 {
                    move(d, to: v.location, w: w, h: h)
                }
            }
            .onEnded { v in
                if dragHandle == nil && hypot(v.translation.width, v.translation.height) < 3 {
                    add(at: v.location, w: w, h: h)
                }
                dragHandle = nil
                dragHit = false
            }
    }

    private func valueFor(y: CGFloat, h: CGFloat) -> Double {
        (min(100, max(0, Double((h - y) / h * 100))) * 2).rounded() / 2
    }

    private func move(_ handle: CurveHandle, to loc: CGPoint, w: CGFloat, h: CGFloat) {
        let v = valueFor(y: loc.y, h: h)
        let s = engine.daySamples, ni = engine.noonIndex
        var c = engine.curve
        switch handle {
        case .night: c.night = v
        case .noon: c.noon = v
        case .morning(let id):
            let i = min(ni, index(forX: loc.x, width: w))
            if let k = c.morning.firstIndex(where: { $0.id == id }) {
                c.morning[k].t = min(0.97, max(0.03, engine.tFor(elevation: s[i])))
                c.morning[k].value = v
            }
        case .afternoon(let id):
            let i = max(ni, index(forX: loc.x, width: w))
            if let k = c.afternoon.firstIndex(where: { $0.id == id }) {
                c.afternoon[k].t = min(0.97, max(0.03, engine.tFor(elevation: s[i])))
                c.afternoon[k].value = v
            }
        }
        engine.curve = c
    }

    private func add(at loc: CGPoint, w: CGFloat, h: CGFloat) {
        let i = index(forX: loc.x, width: w)
        let t = engine.tFor(elevation: engine.daySamples[i])
        guard t > 0.03, t < 0.97 else { return }       // la noche y el mediodía ya tienen su punto
        var c = engine.curve
        let p = CurvePoint(t: t, value: valueFor(y: loc.y, h: h))
        if i > engine.noonIndex { c.afternoon.append(p) } else { c.morning.append(p) }
        engine.curve = c
    }
}

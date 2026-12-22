import SwiftUI
import AppKit

/// Qué punto de la curva se está tocando.
enum CurveHandle: Equatable {
    case night, noon, morning(UUID), afternoon(UUID)
}

/// Gráfica del día por horas. En el editor, los puntos se pueden añadir, arrastrar y borrar.
struct DayCurveView: View {
    @EnvironmentObject var engine: Engine
    var editable: Bool
    var includeOffset = true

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
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05))
                ForEach([6, 12, 18], id: \.self) { hour in
                    Rectangle().fill(Color.primary.opacity(0.08))
                        .frame(width: 1, height: h)
                        .offset(x: w * Double(hour) / 24)
                }
                if editable {
                    ForEach([25, 50, 75], id: \.self) { v in
                        Rectangle().fill(Color.primary.opacity(0.06))
                            .frame(width: w, height: 1)
                            .offset(y: h - h * Double(v) / 100)
                    }
                }
                Path { p in
                    guard n > 1 else { return }
                    for i in 0..<n {
                        let pt = CGPoint(x: w * Double(i) / Double(n - 1), y: h - h * value(at: i) / 100)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .stroke(Color.orange, lineWidth: 2)

                Rectangle().fill(Color.accentColor)
                    .frame(width: 2, height: h)
                    .offset(x: w * nowFraction() - 1)

                ForEach(markers()) { m in
                    Circle().fill(Color.orange)
                        .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: editable ? 2 : 1))
                        .frame(width: editable ? 13 : 6, height: editable ? 13 : 6)
                        .position(x: w * m.x, y: h - h * shown(m.value) / 100)
                }

                if let hx = hoverX, n > 1 {
                    let i = index(forX: hx, width: w)
                    Text(tooltip(i))
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(.regularMaterial))
                        .fixedSize()
                        .position(x: min(max(hx, 60), w - 60), y: 12)
                        .allowsHitTesting(false)
                    Rectangle().fill(Color.primary.opacity(0.25))
                        .frame(width: 1, height: h)
                        .offset(x: hx)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hoverX = p.x
                case .ended: hoverX = nil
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

    // MARK: Datos

    private func shown(_ v: Double) -> Double {
        min(100, max(0, v + (includeOffset ? engine.manualOffset : 0)))
    }

    private func value(at i: Int) -> Double {
        let afternoon = i > engine.noonIndex
        let v = engine.curveValue(elevation: engine.daySamples[i], afternoon: afternoon)
        // En el panel se ve el brillo real (con nubes); en el editor, la curva de cielo despejado.
        guard includeOffset else { return shown(v) }
        return shown(engine.cloudAdjusted(v, at: engine.dayStart.addingTimeInterval(Double(i) * Engine.sampleStep)))
    }

    private func nowFraction() -> Double {
        Date().timeIntervalSince(engine.dayStart) / 86400
    }

    private func index(forX x: CGFloat, width: CGFloat) -> Int {
        let n = engine.daySamples.count
        return min(n - 1, max(0, Int((Double(x) / Double(width) * Double(n - 1)).rounded())))
    }

    private func tooltip(_ i: Int) -> String {
        let t = engine.dayStart.addingTimeInterval(Double(i) * Engine.sampleStep)
        return String(format: "%@ · %.0f %% · %.0f°", Self.timeFormat.string(from: t), value(at: i), engine.daySamples[i])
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
        markers()
            .map { m in (m, hypot(w * m.x - loc.x, (h - h * shown(m.value) / 100) - loc.y)) }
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

// MARK: - Ventana del editor

final class CurveEditorWindow {
    static let shared = CurveEditorWindow()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 480),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = "Curva de brillo"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: CurveEditorView().environmentObject(Engine.shared))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }
}

struct CurveEditorView: View {
    @EnvironmentObject var engine: Engine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Curva de brillo").font(.title3.weight(.semibold))
            HStack(alignment: .top, spacing: 6) {
                VStack {
                    Text("100").frame(maxHeight: .infinity, alignment: .top)
                    Text("50")
                    Text("0").frame(maxHeight: .infinity, alignment: .bottom)
                }
                .font(.caption2).foregroundStyle(.secondary).frame(width: 24, height: 320)
                VStack(spacing: 4) {
                    DayCurveView(editable: true, includeOffset: false).frame(height: 320)
                    HStack {
                        Text("0 h"); Spacer(); Text("6 h"); Spacer(); Text("12 h"); Spacer(); Text("18 h"); Spacer(); Text("24 h")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Text("Clic en la curva: añadir punto · Arrastrar: mover · Doble clic: borrar. La mañana y la tarde son independientes. Los puntos se guardan por altura del sol, así que la curva se adapta sola a cada estación.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Aprender de mis ajustes (si ajustas a mano y lo dejas así 2 minutos, se añade un punto)", isOn: $engine.learnFromAdjustments)
            HStack {
                Button("Restablecer curva") { engine.curve = .standard }
                Spacer()
                Button("Cerrar") { CurveEditorWindow.shared.close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 470)
    }
}

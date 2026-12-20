import AppKit

/// Icono de la barra de menús: el logo de DayLux en monocromo (arco afilado y sol con rayos pasado el mediodía).
/// Es una plantilla: macOS lo pinta en blanco o negro según la barra.
/// El porcentaje opcional se dibuja dentro de la misma imagen para que quede centrado con el icono.
enum MenuBarIcon {
    private static var cache: [String: NSImage] = [:]

    /// filled = modo automático (sol relleno); manual = sol hueco.
    static func image(filled: Bool, percent: Int? = nil) -> NSImage {
        let key = "\(filled)-\(percent.map(String.init) ?? "")"
        if let img = cache[key] { return img }
        let img = make(filled: filled, percent: percent)
        cache[key] = img
        return img
    }

    private static let iconWidth: CGFloat = 22, height: CGFloat = 18

    private static func make(filled: Bool, percent: Int?) -> NSImage {
        let text = percent.map { "\($0) %" }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let textWidth = text.map { ceil(($0 as NSString).size(withAttributes: attrs).width) } ?? 0
        let width = iconWidth + (text == nil ? 0 : 4 + textWidth)

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            drawLogo(filled: filled)
            if let text {
                // Centro de las mayúsculas a la altura del centro visual del logo.
                let y = 9.2 - font.capHeight / 2 + font.descender
                (text as NSString).draw(at: NSPoint(x: iconWidth + 4, y: y), withAttributes: attrs)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "DayLux"
        return image
    }

    /// Misma geometría que el logo (assets/marca/one.py), a escala 0,0385.
    private static func drawLogo(filled: Bool) {
        let s: CGFloat = 0.0385
        let c = NSPoint(x: 10.2, y: 2.3)            // centro del arco (pies del arco)
        let R = 250 * s
        NSColor.black.setFill()
        NSColor.black.setStroke()

        // Arco afilado en los extremos y más grueso arriba.
        let band = NSBezierPath()
        let n = 60
        var inner: [NSPoint] = []
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            let a = (180 - 180 * t) * .pi / 180
            let w = max(1.15, (16 + 96 * sin(.pi * t)) * s)
            let o = NSPoint(x: c.x + (R + w / 2) * cos(a), y: c.y + (R + w / 2) * sin(a))
            inner.append(NSPoint(x: c.x + (R - w / 2) * cos(a), y: c.y + (R - w / 2) * sin(a)))
            if i == 0 { band.move(to: o) } else { band.line(to: o) }
        }
        for p in inner.reversed() { band.line(to: p) }
        band.close()
        band.fill()

        // Hueco alrededor del sol.
        let sa: CGFloat = 58 * .pi / 180
        let sun = NSPoint(x: c.x + R * cos(sa), y: c.y + R * sin(sa))
        let gap = 108 * s
        NSGraphicsContext.current?.compositingOperation = .clear
        NSBezierPath(ovalIn: NSRect(x: sun.x - gap, y: sun.y - gap, width: gap * 2, height: gap * 2)).fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver

        let r = 74 * s
        if filled {
            NSBezierPath(ovalIn: NSRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2)).fill()
        } else {
            let rr = r - 0.6
            let ring = NSBezierPath(ovalIn: NSRect(x: sun.x - rr, y: sun.y - rr, width: rr * 2, height: rr * 2))
            ring.lineWidth = 1.2
            ring.stroke()
        }

        for k in 0..<5 {
            let a = (58 - 60 + 30 * CGFloat(k)) * .pi / 180
            let ray = NSBezierPath()
            ray.move(to: NSPoint(x: sun.x + 4.35 * cos(a), y: sun.y + 4.35 * sin(a)))
            ray.line(to: NSPoint(x: sun.x + 5.9 * cos(a), y: sun.y + 5.9 * sin(a)))
            ray.lineWidth = 1.25
            ray.lineCapStyle = .round
            ray.stroke()
        }
    }
}

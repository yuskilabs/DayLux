import AppKit

/// Icono de la barra de menús: arco solar con el sol un poco pasado el mediodía.
/// Plantilla monocroma (macOS lo pinta en blanco o negro según la barra).
enum MenuBarIcon {
    static let filled = make(filled: true)     // modo automático
    static let outline = make(filled: false)   // modo manual

    private static func make(filled: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let c = NSPoint(x: 11, y: 2.6), r: CGFloat = 6.25      // radio del trazo
            let sunAngle: CGFloat = 62, gap: CGFloat = 84            // grados

            for (a0, a1) in [(CGFloat(180), sunAngle + gap / 2), (sunAngle - gap / 2, CGFloat(0))] {
                let arc = NSBezierPath()
                arc.appendArc(withCenter: c, radius: r, startAngle: a0, endAngle: a1, clockwise: true)
                arc.lineWidth = 1.9
                arc.lineCapStyle = .round
                arc.stroke()
            }

            let rad = sunAngle * .pi / 180
            let s = NSPoint(x: c.x + r * cos(rad), y: c.y + r * sin(rad))
            let sun = NSBezierPath(ovalIn: NSRect(x: s.x - 3, y: s.y - 3, width: 6, height: 6))
            if filled {
                sun.fill()
            } else {
                let ring = NSBezierPath(ovalIn: NSRect(x: s.x - 2.25, y: s.y - 2.25, width: 4.5, height: 4.5))
                ring.lineWidth = 1.5
                ring.stroke()
            }

            for i in 0..<5 {
                let a = (sunAngle - 72 + 36 * CGFloat(i)) * .pi / 180
                let ray = NSBezierPath()
                ray.move(to: NSPoint(x: s.x + 4.6 * cos(a), y: s.y + 4.6 * sin(a)))
                ray.line(to: NSPoint(x: s.x + 6.2 * cos(a), y: s.y + 6.2 * sin(a)))
                ray.lineWidth = 1.5
                ray.lineCapStyle = .round
                ray.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "BrilloSolar"
        return image
    }
}

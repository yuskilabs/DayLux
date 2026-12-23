import AppKit
// Prueba temporal: simula avisos del HID y cuenta pulsaciones.
var hits: [(Bool, Bool)] = []
let k = MediaKeyTap.shared
k.active = true
k.handler = { hits.append(($0, $1)) }
func run(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func check(_ n: String, _ ok: Bool) { print(ok ? "OK" : "FALLO", n, hits.count); if !ok { exit(1) }; hits = [] }
let h = HIDKeys.shared
h.handle(page: 7, usage: 0x3B, value: 1); h.handle(page: 7, usage: 0x3B, value: 1); run(0.1)
h.handle(page: 7, usage: 0x3B, value: 0); h.handle(page: 7, usage: 0x3B, value: 0); run(1)
check("toque = 1 paso arriba", hits.count == 1 && hits[0].0)
h.handle(page: 7, usage: 0x3A, value: 1); run(1.5); h.handle(page: 7, usage: 0x3A, value: 0)
let n = hits.count; run(0.5)
check("mantener repite y para al soltar", n >= 8 && n <= 16 && hits.count == n && !hits[0].0)
h.handle(page: 7, usage: 0x3A, value: 1); run(0.2); h.handle(page: 7, usage: 0x3B, value: 1); run(0.1)
h.handle(page: 7, usage: 0x3A, value: 0); run(0.8); let m = hits.count; h.handle(page: 7, usage: 0x3B, value: 0); run(0.4)
check("cambiar de tecla", m > 4 && hits.count == m && hits.last!.0)
h.handle(page: 0xFF, usage: 3, value: 1); h.handle(page: 7, usage: 0x3B, value: 1); run(0.6)
check("fn + F2 no cambia el brillo", hits.isEmpty)
h.handle(page: 7, usage: 0x3B, value: 0); h.handle(page: 0xFF, usage: 3, value: 0)
h.handle(page: 7, usage: 0x3B, value: 1); run(12); let c = hits.count; run(0.5)
check("tope de 10 s", hits.count == c && c > 50)

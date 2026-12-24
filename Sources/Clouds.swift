import Metal
import CoreGraphics
import Foundation

/// Lo que hace falta para dibujar las nubes, redondeado: mientras no cambie, no se vuelven a calcular.
struct CloudRequest: Hashable {
    let elevation: Double, afternoon: Bool
    let low: Double, mid: Double, high: Double
    let wet: Bool, snow: Bool, fog: Bool, storm: Bool
    /// Por dónde va el sol (o la luna) en el arco, de 0 a 1.
    let spot: Double
    let night: Bool
    /// Cada día, unas nubes distintas.
    let seed: Int

    init(scene: SkyScene, progress: DayProgress, now: Date) {
        func round(_ v: Double, _ step: Double) -> Double { (v / step).rounded() * step }
        elevation = round(scene.elevation, abs(scene.elevation) < 14 ? 1 : 4)
        afternoon = scene.afternoon
        low = round(scene.low, 5)
        mid = round(scene.mid, 5)
        high = round(scene.high, 5)
        (wet, snow, fog, storm) = (scene.rain > 0, scene.snow > 0, scene.fog, scene.storm)
        spot = round(progress.fraction, 1.0 / 48)
        night = progress.night
        seed = [1, 3, 8, 2][Int(now.timeIntervalSince1970 / 86400) % 4]
    }

    var scene: SkyScene {
        SkyScene(elevation: elevation, afternoon: afternoon, low: low, mid: mid, high: high,
                 rain: wet ? 1 : 0, snow: snow ? 1 : 0, fog: fog, storm: storm)
    }
}

/// Nubes con volumen, calculadas por la tarjeta gráfica: la luz del sol atraviesa cada nube y deja sus sombras.
/// El resultado es una imagen fija y transparente que se pone sobre el color del cielo.
/// Todo el estado se usa solo dentro de su cola.
final class CloudRenderer: @unchecked Sendable {
    static let shared = CloudRenderer()

    static let size = (width: 680, height: 428)      // la cabecera del panel, a doble resolución
    private let queue = DispatchQueue(label: "daylux.nubes", qos: .userInitiated)
    private var gpu: GPU?
    private var failed = false
    private var last: (request: CloudRequest, image: CGImage)?

    private struct GPU {
        let commands: MTLCommandQueue, pipeline: MTLComputePipelineState, noise: MTLTexture, output: MTLBuffer
    }

    func image(for request: CloudRequest) async -> CGImage? {
        await withCheckedContinuation { done in
            queue.async { done.resume(returning: self.render(request)) }
        }
    }

    /// Prepara la tarjeta gráfica (cosa de un segundo) para que las nubes salgan ya al abrir el panel.
    func warmUp() {
        queue.async { self.start() }
    }

    private func start() {
        guard gpu == nil, !failed else { return }
        do { gpu = try Self.prepare() } catch {
            failed = true
            Log.write("Nubes: no se pueden dibujar (\(error.localizedDescription))")
        }
    }

    private func render(_ request: CloudRequest) -> CGImage? {
        if let last, last.request == request { return last.image }
        start()
        guard let gpu, let buffer = gpu.commands.makeCommandBuffer(), let encoder = buffer.makeComputeCommandEncoder() else { return nil }
        var values = Self.values(request)
        encoder.setComputePipelineState(gpu.pipeline)
        encoder.setTexture(gpu.noise, index: 0)
        encoder.setBytes(&values, length: MemoryLayout<SIMD4<Float>>.stride * values.count, index: 0)
        encoder.setBuffer(gpu.output, offset: 0, index: 1)
        encoder.dispatchThreadgroups(MTLSize(width: (Self.size.width + 7) / 8, height: (Self.size.height + 7) / 8, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else {
            Log.write("Nubes: \(buffer.error?.localizedDescription ?? "no se han podido calcular")")
            return nil
        }
        let data = Data(bytes: gpu.output.contents(), count: gpu.output.length)
        guard let provider = CGDataProvider(data: data as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: Self.size.width, height: Self.size.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: Self.size.width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        last = (request, image)
        return image
    }

    private struct Unavailable: LocalizedError { var errorDescription: String? { "sin tarjeta gráfica compatible" } }

    private static func prepare() throws -> GPU {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue(),
              let output = device.makeBuffer(length: size.width * size.height * 4, options: .storageModeShared) else { throw Unavailable() }
        // Se compila al usarlo por primera vez: así no hace falta Xcode para preparar la app.
        guard let function = try device.makeLibrary(source: shader, options: nil).makeFunction(name: "nubes") else { throw Unavailable() }
        let n = 64
        let description = MTLTextureDescriptor()
        description.textureType = .type3D
        description.pixelFormat = .rg8Unorm
        (description.width, description.height, description.depth) = (n, n, n)
        description.usage = .shaderRead
        guard let noise = device.makeTexture(descriptor: description) else { throw Unavailable() }
        noise.replace(region: MTLRegionMake3D(0, 0, 0, n, n, n), mipmapLevel: 0, slice: 0,
                      withBytes: CloudNoise.make(n), bytesPerRow: n * 2, bytesPerImage: n * n * 2)
        return GPU(commands: commands, pipeline: try device.makeComputePipelineState(function: function), noise: noise, output: output)
    }

    private static func values(_ r: CloudRequest) -> [SIMD4<Float>] {
        let scene = r.scene, sky = scene.skyColors, cloud = scene.cloudColors
        func pack(_ c: SIMD3<Double>) -> SIMD4<Float> { SIMD4(Float(c.x), Float(c.y), Float(c.z), 0) }
        func four(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
        let across = -cos(Double.pi * r.spot), up = sin(Double.pi * r.spot)
        var sun = SIMD3<Double>(across * 0.9, 0.28 + 0.75 * max(0.18, up), -0.35)
        sun /= (sun * sun).sum().squareRoot()
        let glow: Double = r.night ? 0.25 : scene.daylight * (1 - scene.gray)
        let rain: Double = r.storm ? 0.7 : (r.wet || r.snow ? 0.6 : 0)
        return [pack(sky[1]), pack(sky[2]), pack(cloud.light), pack(cloud.shade), pack(sun),
                four(r.low / 100, r.mid / 100, r.high / 100, r.storm ? 1 : 0),
                four(Double(r.seed), r.fog ? 0.8 : 0, rain, glow),
                // El centro del sol en la cabecera (el arco mide 113 puntos de radio).
                four(0.5 + 0.332 * across, 1 - (167 - 112.8 * up) / 214, Double(size.width), Double(size.height))]
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Cielo {
        float4 medio, horizonte, luz, sombra, sol;
        float4 capas;      // bajas, medias, altas (0-1) y tormenta
        float4 extra;      // semilla, niebla, lluvia y resplandor
        float4 marco;      // posición del sol y tamaño
    };

    static float remap(float v, float a, float b) { return saturate((v - a) / (b - a)); }

    /// Ruido: x = suave, y = bultos.
    static float2 ruido(texture3d<float> t, float3 p) {
        constexpr sampler s(coord::normalized, address::repeat, filter::linear);
        return t.sample(s, p, level(0)).xy;
    }

    /// Cuánta nube hay en un punto. h va de la base (0) a la cima (1) de la capa.
    static float densidad(texture3d<float> t, float3 p, float base, float grosor, float escala, float cubierto, bool copos, bool fino, float semilla) {
        float h = (p.y - base) / grosor;
        if (h < 0 || h > 1) return 0;
        float3 q = p * escala + float3(semilla * 0.37, 0, semilla * 0.71);
        float grande = ruido(t, float3(q.x * 0.11, 0.31 + semilla * 0.1, q.z * 0.11)).x * 0.68 + ruido(t, float3(q.x * 0.27, 0.77, q.z * 0.27)).x * 0.32;
        if (!copos) {
            float limite = mix(0.69, 0.20, pow(cubierto, 0.80));
            float d = (grande - limite) / 0.30 * 1.25 + (ruido(t, q * float3(0.34, 0.42, 0.34)).y - 0.5) * 1.15 - h * 1.15 - 0.12;
            d = min(d, 1.0) * smoothstep(0.0, 0.07, h);
            if (d <= 0) return 0;
            if (fino) {
                float e = ruido(t, q * 1.15 + 0.3).y * 0.65 + ruido(t, q * 2.7).y * 0.35;
                d -= (1 - e) * 0.52 * (1 - 0.55 * saturate(d)) * mix(0.7, 1.0, h);
            }
            return saturate(d * 2.6);
        }
        float2 w = (float2(ruido(t, float3(q.x * 0.2, q.z * 0.2, 0.4)).x, ruido(t, float3(q.z * 0.2, q.x * 0.2, 0.9)).x) - 0.5) * 0.9;
        float celda = ruido(t, float3((q.x + w.x) * 0.30, 0.2 + h * 0.06, (q.z + w.y) * 0.42)).y;
        float zona = remap(grande, mix(0.62, 0.12, cubierto), mix(0.78, 0.38, cubierto));
        float k = h * 2 - 1;
        float d = (celda - 0.34 + 0.12 * cubierto) * 2.4 * (1 - k * k) - (1 - zona) * 1.1;
        if (d <= 0) return 0;
        if (fino) d -= (1 - ruido(t, q * 1.3).y) * 0.40;
        return saturate(d * 1.3);
    }

    static float fase(float c, float g) { return (1 - g * g) / pow(1 + g * g - 2 * g * c, 1.5) * 0.25; }

    /// Recorre la capa a lo largo de la mirada y suma la luz que llega de cada punto.
    static float4 capa(texture3d<float> t, constant Cielo &c, float3 rd, float base, float grosor, float escala, float cubierto,
                       bool copos, float opaca, float jit, float3 bruma, float lejos) {
        float t0 = base / rd.y;
        if (t0 > lejos) return float4(0);
        float t1 = min((base + grosor) / rd.y, t0 + grosor * 7);
        const int pasos = 72;
        float dt = (t1 - t0) / float(pasos), s = t0 + dt * jit, T = 1, distancia = 0, w = 0;
        float3 L = float3(0);
        float3 sol = c.sol.xyz, luz = c.luz.xyz, sombra = c.sombra.xyz;
        float mu = dot(rd, sol), ph = mix(fase(mu, 0.55), fase(mu, -0.15), 0.55) * 2.6 + 0.42;
        float ambiente = mix(0.50, 0.86, copos ? 0.35 : saturate(cubierto * 1.6 - 0.7) * (1 - c.capas.w * 0.55));
        for (int i = 0; i < pasos; i++) {
            float3 p = rd * s;
            float d = densidad(t, p, base, grosor, escala, cubierto, copos, true, c.extra.x);
            if (d > 0.005) {
                float od = 0, ls = grosor * 0.055, lt = 0;
                for (int j = 0; j < 6; j++) {
                    lt += ls;
                    od += densidad(t, p + sol * lt, base, grosor, escala, cubierto, copos, j < 3, c.extra.x) * ls;
                    ls *= 1.55;
                }
                od *= opaca * 0.62;
                float beer = max(exp(-od), exp(-od * 0.22) * 0.42);
                float3 directa = luz * beer * (1 - 0.45 * exp(-d * 7)) * ph * 1.18;
                float3 cielo = mix(sombra * 0.80, mix(sombra, luz, 0.38), smoothstep(0.0, 0.9, (p.y - base) / grosor));
                float a = 1 - exp(-d * opaca * dt);
                L += T * a * (directa * 0.80 + cielo * ambiente);
                distancia += T * a * s;
                w += T * a;
                T *= 1 - a;
                if (T < 0.01) break;
            }
            s += dt;
        }
        if (w < 0.001) return float4(0);
        float f = 1 - exp(-max(0.0, distancia / w - 2) * 0.11);
        L = mix(L, bruma * w, f * 0.85);
        return float4(L, w) * (1 - smoothstep(lejos * 0.55, lejos, t0));
    }

    /// Nubes altas: velos finos peinados por el viento.
    static float cirros(texture3d<float> t, float2 p, float alta, float semilla) {
        float2 q = p * 0.16 + semilla * 0.13;
        q = float2(0.87758 * q.x + 0.47943 * q.y, -0.47943 * q.x + 0.87758 * q.y);
        q += (float2(ruido(t, float3(q * 0.7, 0.13)).x, ruido(t, float3(q * 0.7 + 0.37, 0.61)).x) - 0.5) * 0.20;
        float n = 0, peso = 0.5;
        float2 k = float2(0.42, 2.3);
        for (int i = 0; i < 5; i++) {
            n += peso * ruido(t, float3(q * k, 0.4 + float(i) * 0.17)).x;
            k *= float2(1.7, 2.05);
            peso *= 0.55;
        }
        n /= 0.93;
        float m = ruido(t, float3(q * 0.55 + 0.2, 0.83)).x;
        return pow(remap(n * 0.62 + m * 0.5, mix(0.66, 0.38, alta), mix(0.98, 0.86, alta)), 1.35);
    }

    static float4 poner(float4 abajo, float3 color, float a) { return abajo * (1 - a) + float4(color, 1) * a; }

    kernel void nubes(texture3d<float> t [[texture(0)]], constant Cielo &c [[buffer(0)]], device uchar4 *salida [[buffer(1)]],
                      uint2 g [[thread_position_in_grid]]) {
        uint2 tam = uint2(c.marco.zw);
        if (g.x >= tam.x || g.y >= tam.y) return;
        float2 px = float2(g) + 0.5;
        float2 uv = float2(px.x / c.marco.z, 1 - px.y / c.marco.w);
        float asp = c.marco.z / c.marco.w, low = c.capas.x, mid = c.capas.y, high = c.capas.z, tormenta = c.capas.w;
        float niebla = c.extra.y, lluvia = c.extra.z;
        float3 luz = c.luz.xyz, sombra = c.sombra.xyz, horizonte = c.horizonte.xyz, bruma = mix(horizonte, c.medio.xyz, 0.25);
        float jit = fract(52.9829189 * fract(dot(px, float2(0.06711056, 0.00583715))));
        float3 rd = normalize(float3((uv.x - 0.5) * asp * 0.92, 0.09 + uv.y * 0.50, 1));

        // Resplandor del sol o de la luna
        float2 ds = (uv - c.marco.xy) * float2(asp, 1);
        float r2 = dot(ds, ds);
        float4 o = poner(float4(0), mix(luz, float3(1), 0.35), c.extra.w * (0.22 * exp(-r2 * 14) + 0.20 * exp(-r2 * 2.5)));

        if (high > 0.04) {
            float a = cirros(t, rd.xz / rd.y * 2.4, high, c.extra.x) * smoothstep(0.12, 0.34, rd.y);
            float velo = max(0.0, high - 0.6) / 0.4 * 0.28;
            o = poner(o, mix(luz, float3(1), 0.12), (1 - (1 - a * 0.88) * (1 - velo)) * 0.86);
        }
        if (mid > 0.04) {
            float4 m = capa(t, c, rd, 2.0, 0.16, 1.9, mid, true, 13, jit, bruma, 13) * 0.94;
            o = o * (1 - m.a) + m;
        }
        if (low > 0.04) {
            float4 m = capa(t, c, rd, 1.0, mix(0.40, 0.85, low), mix(1.15, 1.7, low), low, false, mix(13.0, 20.0, tormenta), jit, bruma, 10);
            o = o * (1 - m.a) + m;
        }
        if (niebla > 0) {
            float n = ruido(t, float3(uv * float2(0.55, 0.9), 0.4)).x * 0.6 + ruido(t, float3(uv * float2(1.2, 2.0), 0.7)).x * 0.4;
            o = poner(o, mix(sombra, luz, 0.55), niebla * saturate(0.35 + 0.9 * (1 - uv.y) * (0.45 + n)));
        }
        if (lluvia > 0) {
            float n = ruido(t, float3(uv.x * 1.1 + uv.y * 0.25, uv.y * 0.12, 0.5)).x;
            o = poner(o, horizonte * 0.86, lluvia * saturate((1 - uv.y) * 1.25 - 0.15) * (0.35 + 0.6 * n));
        }
        o.rgb = min(o.rgb, o.a);
        salida[g.y * tam.x + g.x] = uchar4(saturate(o) * 255 + jit * 0.98);
    }
    """
}

/// Textura de ruido que se repite sin costuras: una parte suave y otra con bultos de coliflor.
private enum CloudNoise {
    static func make(_ n: Int) -> [UInt8] {
        var state = 1_234_567
        func random() -> Double {
            state = Int(Double(state) * 1_103_515_245 + 12345) & 0x7FFF_FFFF
            return Double(state) / 2_147_483_647
        }
        let sizes = [4, 8, 16]
        let slopes: [[SIMD3<Double>]] = sizes.map { f in
            (0..<f * f * f).map { _ in
                let z = random() * 2 - 1, a = random() * 6.2832, r = (1 - z * z).squareRoot()
                return SIMD3(r * cos(a), r * sin(a), z)
            }
        }
        let points: [[SIMD3<Double>]] = sizes.map { f in
            (0..<f * f * f).map { _ in let x = random(), y = random(); return SIMD3(x, y, random()) }
        }
        var out = [UInt8](repeating: 0, count: n * n * n * 2)
        for z in 0..<n { for y in 0..<n { for x in 0..<n {
            let at = SIMD3(Double(x), Double(y), Double(z)) / Double(n)
            var smooth = 0.0, weight = 0.6
            for (f, grid) in zip(sizes, slopes) {
                smooth += weight * perlin(at * Double(f), f, grid)
                weight *= 0.5
            }
            var lumps = 0.0
            weight = 0.625
            for (f, grid) in zip(sizes, points) {
                lumps += weight * (1 - min(1, nearest(at * Double(f), f, grid)))
                weight *= 0.42
            }
            let i = 2 * (x + n * (y + n * z))
            out[i] = UInt8(255 * min(1, max(0, smooth * 0.95 + 0.5)))
            out[i + 1] = UInt8(255 * min(1, max(0, (lumps - 0.25) / 0.7)))
        } } }
        return out
    }

    private static func perlin(_ u: SIMD3<Double>, _ f: Int, _ grid: [SIMD3<Double>]) -> Double {
        let i = u.rounded(.down), d = u - i
        let a: SIMD3<Double> = d * 6 - 15, b: SIMD3<Double> = d * a + 10
        let w: SIMD3<Double> = d * d * d * b
        var v = 0.0
        for c in 0..<8 {
            let ox = c & 1, oy = c >> 1 & 1, oz = c >> 2 & 1
            let g = grid[(Int(i.x) + ox) % f + f * ((Int(i.y) + oy) % f + f * ((Int(i.z) + oz) % f))]
            let e = d - SIMD3(Double(ox), Double(oy), Double(oz))
            let k: Double = (ox == 1 ? w.x : 1 - w.x) * (oy == 1 ? w.y : 1 - w.y) * (oz == 1 ? w.z : 1 - w.z)
            v += (g * e).sum() * k
        }
        return v
    }

    /// Distancia al punto más cercano.
    private static func nearest(_ u: SIMD3<Double>, _ f: Int, _ grid: [SIMD3<Double>]) -> Double {
        let i = u.rounded(.down)
        var best = 9.0
        for oz in -1...1 { for oy in -1...1 { for ox in -1...1 {
            let g = grid[(Int(i.x) + ox + f) % f + f * ((Int(i.y) + oy + f) % f + f * ((Int(i.z) + oz + f) % f))]
            let e: SIMD3<Double> = i + SIMD3(Double(ox), Double(oy), Double(oz)) + g - u
            best = min(best, (e * e).sum())
        } } }
        return best.squareRoot()
    }
}

import SwiftUI
import ImageIO
import Metal
enum Log { static func write(_ s: String) { print("LOG", s) } }
@main struct Bench {
    static func main() async {
        print("GPU:", MTLCreateSystemDefaultDevice()?.name ?? "ninguna")
        let list: [(String, SkyScene, Double)] = [("pocas", SkyScene(elevation: 30, low: 28), 12), ("claros", SkyScene(elevation: 28, afternoon: true, low: 55), 15), ("medias", SkyScene(elevation: 30, mid: 60), 13),
            ("altas", SkyScene(elevation: 16, high: 60), 10), ("cubierto", SkyScene(elevation: 25, low: 95), 14), ("todas", SkyScene(elevation: 25, low: 60, mid: 60, high: 60), 14)]
        for (n, s, h) in list {
            var p = DayProgress(now: Date(), day: Solar.dayInfo(for: Date(), latitude: 36.7, longitude: -4.4), elevation: 10)
            p.night = false; p.fraction = (h - 8.5) / 9.6
            let r = CloudRequest(scene: s, progress: p, now: Date(timeIntervalSince1970: 0))
            let t = Date(), c = clock()
            let i = await CloudRenderer.shared.image(for: r)
            print(n, i == nil ? "SIN IMAGEN" : "ok", Int(Date().timeIntervalSince(t) * 1000), "ms; CPU", (clock() - c) / 1000, "ms")
            if let i, let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1] + "/b-\(n).png") as CFURL, "public.png" as CFString, 1, nil) { CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) }
        }
    }
}

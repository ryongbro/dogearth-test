import DogEarthCore
import SwiftUI

/// 강아지와 함께 사는 곳. 하늘은 실제 시각과 날씨를 따르고, 땅에는 최근에 걸은 길이 쌓인다.
struct PlaceScene<Dog: View>: View {
    var date: Date
    var weather: WeatherSnapshot?
    var trails: [[[RouteShape.Point]]]
    @ViewBuilder var dog: Dog

    var body: some View {
        let sky = PlaceSky(date: date, weather: weather, calendar: .current)
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let horizon = h * 0.6
            ZStack(alignment: .topLeading) {
                Canvas { c, size in
                    c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [sky.top, sky.bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
                    if let light = sky.light {
                        let r = w * 0.09
                        let center = CGPoint(x: w * light.x, y: h * light.y)
                        c.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)), with: .color(sky.lightColor))
                    }
                    c.fill(Path.hill(size, y: horizon - h * 0.055, rise: h * 0.05, peak: 0.26), with: .color(sky.far))
                    c.fill(Path.hill(size, y: horizon - h * 0.01, rise: h * 0.045, peak: 0.78), with: .color(sky.middle))
                }
                dog
                    .frame(width: w * 1.1, height: w * 1.16)
                    // 발이 가운데 언덕 마루에 닿는 높이.
                    .position(x: w * 0.5, y: horizon - h * 0.078)
                Canvas { c, size in
                    let near = Path.hill(size, y: horizon + h * 0.02, rise: h * 0.022, peak: 0.5)
                    c.fill(near, with: .color(sky.near))
                    c.clip(to: near)
                    draw(trails, in: &c, size: size, top: horizon + h * 0.05, color: sky.trail)
                }
                .allowsHitTesting(false)
                if sky.isRaining || sky.isSnowing { Falling(isSnow: sky.isSnowing).allowsHitTesting(false) }
            }
        }
        .ignoresSafeArea()
    }

    /// 위에서 본 길을 앞쪽으로 눕혀 그린다. 최근 길일수록 가깝고 또렷하다.
    private func draw(_ trails: [[[RouteShape.Point]]], in c: inout GraphicsContext, size: CGSize, top: CGFloat, color: Color) {
        let depth = size.height * 0.2
        for (i, trail) in trails.prefix(8).enumerated().reversed() {
            // 겹쳐서 엉키지 않도록 좌우로 번갈아 놓는다.
            let side: CGFloat = i == 0 ? 0 : (i % 2 == 0 ? 1 : -1) * CGFloat((i + 1) / 2) * 0.17
            var path = Path()
            for seg in trail where seg.count > 1 {
                path.addSmoothLine(seg.map { p in
                    let near = 0.45 + 0.55 * p.y
                    return CGPoint(x: size.width * (0.5 + side + (p.x - 0.5) * 0.7 * near), y: top + depth * p.y * near)
                })
            }
            c.stroke(path, with: .color(color.opacity(i == 0 ? 0.95 : max(0.12, 0.45 - Double(i) * 0.05))), style: StrokeStyle(lineWidth: i == 0 ? 3 : 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

extension Path {
    nonisolated static func hill(_ s: CGSize, y: CGFloat, rise: CGFloat, peak: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: y + rise))
            p.addCurve(to: CGPoint(x: s.width, y: y + rise * 0.8), control1: CGPoint(x: s.width * peak * 0.8, y: y - rise), control2: CGPoint(x: s.width * (peak + (1 - peak) * 0.4), y: y - rise))
            p.addLine(to: CGPoint(x: s.width, y: s.height))
            p.addLine(to: CGPoint(x: 0, y: s.height))
            p.closeSubpath()
        }
    }
}

/// 내리는 비와 눈. 동작 줄이기를 켜면 멈춘 그림으로 둔다.
private struct Falling: View {
    var isSnow: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { t in
            Canvas { c, s in
                let time = isStill ? 0 : t.date.timeIntervalSinceReferenceDate
                for i in 0..<(isSnow ? 80 : 60) {
                    // 앞에 있는 것일수록 크고 빠르다.
                    let near = Double((i * 29) % 17) / 16
                    let speed = isSnow ? 0.035 + 0.05 * near : 0.8 + 0.5 * near
                    let y = (Double((i * 37) % 97) / 96 + time * speed).truncatingRemainder(dividingBy: 1) * (s.height + 40) - 20
                    let x = Double((i * 73) % 101) / 100 * s.width
                    if isSnow {
                        let r = 1.2 + 2 * near, sway = sin(time * (0.4 + near * 0.4) + Double(i)) * 10
                        c.fill(Path(ellipseIn: CGRect(x: x + sway - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.45 + 0.45 * near)))
                    } else {
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: y))
                        p.addLine(to: CGPoint(x: x - 3, y: y + 14 + 8 * near))
                        c.stroke(p, with: .color(Theme.ivory.opacity(0.14 + 0.16 * near)), lineWidth: 1)
                    }
                }
            }
        }
    }
}

struct PlaceSky {
    let top, bottom, far, middle, near, trail, lightColor, text: Color
    let light: CGPoint?
    let isRaining: Bool
    let isSnowing: Bool
    /// 하늘이 어두워 밝은 글자를 써야 하는지.
    let isDark: Bool

    init(date: Date, weather: WeatherSnapshot?, calendar: Calendar) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(c.hour ?? 12) + Double(c.minute ?? 0) / 60
        // (시각, 위 하늘, 아래 하늘, 먼 산, 중간 산, 앞 땅)
        let keys: [(Double, [String])] = [
            (0, ["#0B1519", "#1D3A3A", "#19302E", "#152825", "#233A32"]),
            (5, ["#142329", "#41595A", "#2C4643", "#21372F", "#2B463B"]),
            (6.8, ["#86A3AB", "#EBCDA6", "#8FA39B", "#5F7C6F", "#547363"]),
            (9, ["#A9C4C9", "#DDE7E0", "#A2B8AE", "#7C9A88", "#668A74"]),
            (16, ["#A5BFC4", "#E1E4D6", "#A0B4A8", "#7A9583", "#648670"]),
            (18.3, ["#5F7F8D", "#E2AE79", "#6E857F", "#48645A", "#466255"]),
            (20, ["#152630", "#3E5557", "#29413F", "#1F352F", "#2A4438"]),
            (24, ["#0B1519", "#1D3A3A", "#19302E", "#152825", "#233A32"]),
        ]
        let i = keys.lastIndex { $0.0 <= hour }.map { min($0, keys.count - 2) } ?? 0
        let t = (hour - keys[i].0) / (keys[i + 1].0 - keys[i].0)
        let raining = weather?.isRaining ?? false, snowing = weather?.isSnowing ?? false
        let dark = hour < 6 || hour >= 17.6
        // 눈이 오면 하늘은 흐려지고 언덕은 하얗게 덮인다. 앞 땅이 가장 희고, 밤에는 푸르스름하게 가라앉는다.
        let snow = dark ? ["#2B3A44", "#56666F", "#55676F", "#64777F", "#74888F"] : ["#94A6AF", "#DCE3E5", "#C3D0D5", "#D3DDE0", "#E4EAEB"]
        let colors = zip(zip(keys[i].1, keys[i + 1].1), snow).map { pair, white in
            let (a, b) = pair
            let mixed = Color(hex: a).mixed(Color(hex: b), t)
            if snowing { return mixed.mixed(Color(hex: white), 0.95) }
            return raining ? mixed.mixed(Color(hex: "#4C5E5F"), 0.45) : mixed
        }
        (top, bottom, far, middle, near) = (colors[0], colors[1], colors[2], colors[3], colors[4])
        isRaining = raining && !snowing
        isSnowing = snowing
        isDark = dark || (raining && !snowing)
        text = isDark ? Theme.ivory : Theme.pine
        // 흰 눈 위에서는 짙은 황동색이라야 길이 보인다.
        trail = snowing && !dark ? Color(hex: "#A87B22") : isDark ? Theme.brass : Color(hex: "#F3DDA4")
        let isDay = hour >= 6 && hour < 19
        // 해는 아침에 왼쪽, 저녁에 오른쪽에 있다. 인사말과 겹치지 않게 낮은 곳을 지난다.
        let along = isDay ? (hour - 6) / 13 : (hour >= 19 ? (hour - 19) : hour + 5) / 11
        light = raining || snowing ? nil : CGPoint(x: 0.12 + 0.76 * along, y: 0.36 - 0.08 * sin(.pi * along))
        lightColor = isDay ? Color(hex: "#F6E3B4") : Color(hex: "#DDE3DC").opacity(0.85)
    }
}

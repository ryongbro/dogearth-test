import DogEarthCore
import SwiftUI
import WidgetKit

/// 홈 화면에 사는 강아지. 첫 화면의 하늘과 언덕을 그대로 줄였다.
struct DogWidgetView: View {
    var dog: WidgetDog?
    var picture: UIImage?
    var date: Date
    var isWide: Bool

    var body: some View {
        let sky = PlaceSky(date: date, weather: nil, calendar: .current)
        let g = dog?.greeting(at: date, calendar: .current)
        GeometryReader { box in
            let w = box.size.width, h = box.size.height
            ZStack(alignment: .topLeading) {
                if let picture {
                    // 그림 둘레에 여백이 있어 칸보다 크게 그린다.
                    let side = h * 1.22
                    Image(uiImage: picture).resizable().widgetAccentedRenderingMode(.fullColor)
                        .frame(width: side, height: side)
                        .position(x: isWide ? w * 0.76 : w * 0.58, y: h * 0.63)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(g?.hello ?? "반가워요").font(isWide ? .headline : .subheadline.weight(.semibold)).lineLimit(isWide ? 3 : 2)
                    if isWide || g == nil { Text(g?.next ?? "앱을 열어 강아지를 소개해 주세요.").font(.subheadline).lineLimit(3) }
                }
                .minimumScaleFactor(0.8)
                .foregroundStyle(sky.text)
                .frame(maxWidth: isWide ? w * 0.52 : w - 28, alignment: .leading)
                .padding(14)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 배경은 따로 두어 아이폰이 색을 바꾸거나 지울 수 있게 한다.
    struct Background: View {
        var dog: WidgetDog?
        var date: Date
        var isWide: Bool

        var body: some View {
            let sky = PlaceSky(date: date, weather: nil, calendar: .current)
            Canvas { c, s in
                c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [sky.top, sky.bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height * 0.8)))
                c.fill(.hill(s, y: s.height * 0.68, rise: s.height * 0.09, peak: 0.3), with: .color(sky.far))
                c.fill(.hill(s, y: s.height * 0.78, rise: s.height * 0.07, peak: 0.7), with: .color(sky.near))
                guard isWide, let trail = dog?.trail else { return }
                var path = Path()
                for seg in trail where seg.count > 1 {
                    path.addSmoothLine(seg.map { CGPoint(x: s.width * (0.07 + 0.25 * $0.x), y: s.height * (0.77 + 0.19 * $0.y)) })
                }
                c.stroke(path, with: .color(sky.trail), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

import DogEarthCore
import SwiftUI

/// 로고와 같은 강아지 옆모습. 직접 그린 곡선이다.
struct HoundShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        // 원본 좌표: x 130...846, y 290...1040
        let k = min(rect.width / 716, rect.height / 750)
        let ox = rect.midX - 716 * k / 2, oy = rect.maxY - 750 * k
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + (x - 130) * k, y: oy + (y - 290) * k) }
        var path = Path()
        path.move(to: p(130, 1040))
        path.addCurve(to: p(280, 660), control1: p(190, 900), control2: p(246, 780))
        path.addCurve(to: p(336, 402), control1: p(306, 560), control2: p(300, 474))
        path.addCurve(to: p(510, 294), control1: p(372, 330), control2: p(436, 290))
        path.addCurve(to: p(622, 354), control1: p(562, 297), control2: p(596, 322))
        path.addCurve(to: p(700, 397), control1: p(640, 376), control2: p(664, 388))
        path.addLine(to: p(806, 424))
        path.addCurve(to: p(843, 466), control1: p(834, 431), control2: p(846, 446))
        path.addCurve(to: p(827, 500), control1: p(841, 480), control2: p(832, 488))
        path.addCurve(to: p(764, 545), control1: p(818, 528), control2: p(796, 540))
        path.addCurve(to: p(658, 586), control1: p(722, 552), control2: p(686, 562))
        path.addCurve(to: p(618, 716), control1: p(620, 616), control2: p(610, 660))
        path.addCurve(to: p(720, 1040), control1: p(632, 820), control2: p(668, 920))
        path.closeSubpath()
        // 귀와 눈은 뒤가 비치도록 파낸다.
        path.move(to: p(448, 366))
        path.addCurve(to: p(500, 500), control1: p(506, 372), control2: p(520, 430))
        path.addCurve(to: p(404, 652), control1: p(482, 566), control2: p(446, 624))
        path.addCurve(to: p(476, 500), control1: p(440, 610), control2: p(464, 556))
        path.addCurve(to: p(448, 366), control1: p(488, 442), control2: p(482, 392))
        path.closeSubpath()
        path.move(to: p(592, 400))
        path.addCurve(to: p(634, 407), control1: p(606, 392), control2: p(624, 395))
        path.addCurve(to: p(592, 400), control1: p(618, 415), control2: p(602, 412))
        path.closeSubpath()
        return path
    }
}

/// 화면에 나타나는 강아지. 3D 움직임(ios/DogMotion)이 준비되면 이 안만 바꾼다.
struct DogFigure: View {
    var look: DogLook

    var body: some View {
        GeometryReader { g in
            let s = 0.62 + 0.38 * Growth.lengthRatio(months: look.months, size: look.breed.size)
            HoundShape()
                .fill(Theme.pine, style: FillStyle(eoFill: true))
                .frame(width: g.size.width * s, height: g.size.height * s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityElement()
        .accessibilityLabel("\(look.name), \(Age.text(months: look.months)) 모습")
    }
}

/// 강아지를 그리는 데 필요한 값만 모은 것.
struct DogLook: Hashable {
    var name: String
    var breed: Breed
    var months: Double
    var coatIndex: Int
    var isMale: Bool
    var tailRest: Double?

    var coat: [String] { breed.coats[min(max(0, coatIndex), breed.coats.count - 1)].colors }
}

import DogEarthCore
import DogMotion
import DogMotionUI
import SwiftUI

/// 화면에 나타나는 강아지. 움직임과 겉모습은 ios/DogMotion이 그린다.
struct DogFigure: View {
    var look: DogLook
    var move = DogMove.stand
    var mood = DogMood.calm
    var camera = DogCamera()
    var heading: Double?
    var turnable = false

    var body: some View {
        DogView(breed: look.breed.id, months: Int(look.months), sex: look.isMale ? .male : .female, coat: look.coat, tailRest: look.tailRest,
                move: move, mood: mood, camera: camera, heading: heading, turnable: turnable)
            .accessibilityLabel("\(look.name), \(Age.text(months: look.months)) 모습")
    }
}

/// 멈춘 그림. 성장 앨범처럼 여러 마리가 한꺼번에 보이는 곳에서 배터리를 아낀다.
struct DogStill: View {
    var look: DogLook
    var move = DogMove.sit
    /// 그림 둘레의 여백이 넓어 작은 칸에서는 키워서 보인다.
    private static let zoom = 1.6
    private struct Request: Equatable { var look: DogLook, size: CGSize }
    @State private var image: CGImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let image { Image(decorative: image, scale: scale).resizable().scaledToFit().frame(width: g.size.width * Self.zoom, height: g.size.height * Self.zoom) }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
            .task(id: Request(look: look, size: g.size)) {
                guard g.size.width > 0, g.size.height > 0 else { return }
                image = await DogSnapshot.image(breed: look.breed.id, months: Int(look.months), sex: look.isMale ? .male : .female, coat: look.coat, tailRest: look.tailRest,
                                                move: move, width: Int(g.size.width * Self.zoom * scale), height: Int(g.size.height * Self.zoom * scale))
            }
        }
        .accessibilityHidden(true)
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

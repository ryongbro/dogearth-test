import ActivityKit
import Foundation

/// 잠금화면과 다이내믹 아일랜드에 보이는 산책 상태.
struct WalkActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// 멈춘 시간을 뺀 가상의 시작 시각. 이 값으로 화면이 스스로 시간을 센다.
        var clockStart: Date
        /// 일시정지 중이면 그때까지의 산책 시간.
        var pausedElapsed: TimeInterval?
        var distance: Double
        var isSharing: Bool
    }

    var dogName: String
}

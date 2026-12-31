import Foundation

/// 산책이 끝나면 받는 엽서의 글. 같은 산책은 언제 열어도 같은 글이 나온다.
public struct Postcard: Hashable, Sendable {
    public let title: String
    public let body: String

    public struct Facts: Sendable {
        public var walkID: UUID
        public var dogName: String
        public var startedAt: Date
        public var distance: Double
        public var elapsed: TimeInterval
        /// 이번을 포함해 함께 걸은 횟수.
        public var walkNumber: Int
        public var isRaining: Bool
        public var isSnowing: Bool
        public var temperature: Double?
        public var friendDogName: String?

        public init(walkID: UUID, dogName: String, startedAt: Date, distance: Double, elapsed: TimeInterval, walkNumber: Int, isRaining: Bool = false, isSnowing: Bool = false, temperature: Double? = nil, friendDogName: String? = nil) {
            self.walkID = walkID
            self.dogName = dogName
            self.startedAt = startedAt
            self.distance = distance
            self.elapsed = elapsed
            self.walkNumber = walkNumber
            self.isRaining = isRaining
            self.isSnowing = isSnowing
            self.temperature = temperature
            self.friendDogName = friendDogName
        }
    }

    public init(_ f: Facts, calendar: Calendar) {
        let name = f.dogName
        let hour = calendar.component(.hour, from: f.startedAt)
        let when = switch hour {
        case 5..<9: "아침"
        case 9..<12: "오전"
        case 12..<17: "오후"
        case 17..<21: "저녁"
        default: "밤"
        }

        if let friend = f.friendDogName {
            title = "\(name.with(.with)) \(friend)"
            body = "둘이 나란히 걸은 \(when.with(.be))."
        } else if f.walkNumber == 1 {
            title = "첫 산책"
            body = "\(name.with(.with)) 남긴 첫 번째 길이에요."
        } else if f.walkNumber % 50 == 0 {
            title = "\(f.walkNumber)번째 산책"
            body = "어느새 \(name.with(.with)) \(f.walkNumber)번을 걸었어요."
        } else if calendar.component(.month, from: f.startedAt) == 1, calendar.component(.day, from: f.startedAt) == 1 {
            title = "새해 첫날 산책"
            body = "\(calendar.component(.year, from: f.startedAt))년도 \(name.with(.with)) 걸으며 시작했어요."
        } else if f.isSnowing {
            title = "눈 내린 \(when)"
            body = "하얀 길에 \(name.with(.with)) 발자국을 남겼어요."
        } else if f.isRaining {
            title = "비 오는 \(when)"
            body = "비가 와도 \(name.with(.topic)) 나가고 싶었어요."
        } else if let t = f.temperature, t <= 0 {
            title = "차가운 \(when)"
            body = "입김이 나는 길을 함께 걸었어요."
        } else if f.elapsed < 600 {
            title = "짧은 \(when) 산책"
            body = "잠깐이어도 \(name)에게는 좋은 바깥바람이었어요."
        } else {
            let lines = [
                "\(name.with(.subject)) 고른 길로 걸었어요.",
                "\(name.with(.with)) 같은 속도로 걸었어요.",
                "\(name)의 코가 바쁜 하루였어요.",
                "오늘 길도 \(name.with(.with)) 함께였어요.",
            ]
            title = "\(when) 산책"
            body = lines[Int(f.walkID.uuid.0) % lines.count]
        }
    }
}

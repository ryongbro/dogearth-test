import Foundation

/// 앱을 열 때 강아지가 직접 건네는 두 줄. 오래 못 왔어도 서운해하거나 탓하지 않는다.
public struct Greeting: Hashable, Sendable {
    public let hello: String
    public let next: String

    public struct Context: Sendable {
        public var dogName: String
        /// 강아지가 보호자를 부르는 말. 비어 있으면 부르지 않는다.
        public var ownerCall: String
        public var isFirstDay = false
        public var isBirthday = false
        public var weather: WeatherSnapshot?
        public var suitability: Suitability?
        /// 지금은 나쁘지만 오늘 안에 걷기 좋아지는 때.
        public var betterAt: Date?
        public var lastWalkEndedAt: Date?
        /// 오늘 함께 걸은 거리(m).
        public var distanceToday = 0.0
        /// 바로 전에 앱을 연 때.
        public var lastVisit: Date?
        /// 아픈 날 등으로 산책 권유를 멈춘 상태.
        public var isResting = false
        /// 이별한 강아지. 강아지 목소리로 말하거나 산책을 권하지 않는다.
        public var isFarewell = false
        /// 앱 없이 다녀왔다고 오늘 적은 경우.
        public var walkedWithoutApp = false

        public init(dogName: String, ownerCall: String) {
            self.dogName = dogName
            self.ownerCall = ownerCall
        }
    }

    public init(_ c: Context, now: Date, calendar: Calendar) {
        let hour = calendar.component(.hour, from: now)
        let isNight = hour >= 22 || hour < 5
        let name = c.ownerCall.trimmingCharacters(in: .whitespaces)
        let call = name.isEmpty ? "" : "\(name), "
        let degrees = c.weather.map { "\(Int($0.temperature.rounded()))도" }
        let walkedToday = c.walkedWithoutApp || (c.lastWalkEndedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
        let daysAway = c.lastVisit.map { calendar.dateComponents([.day], from: $0, to: now).day ?? 0 } ?? 0

        let time = switch hour {
        case 5..<11: "\(call)잘 잤어요?"
        case 11..<17: "\(call)왔어요?"
        case 17..<22: "\(call)오늘도 고생 많았어요."
        default: "\(call)아직 안 잤어요?"
        }

        if c.isFarewell {
            (hello, next) = ("\(c.dogName.with(.with)) 걸은 길, 여기 그대로 있어요.", "보고 싶을 때 언제든 들러요.")
        } else if c.isFirstDay, !walkedToday {
            (hello, next) = ("\(call)반가워요. 저 \(c.dogName.with(.be)).", "오늘부터 우리 이야기를 여기 모아 봐요.")
        } else if c.isResting {
            (hello, next) = (time, "오늘은 옆에서 푹 쉴래요.")
        } else if c.isBirthday {
            (hello, next) = ("오늘 제 생일이에요.", walkedToday ? "같이 걸어서 더 좋았어요." : "좋아하는 길로 가 볼까요?")
        } else if !walkedToday, calendar.component(.month, from: now) == 1, calendar.component(.day, from: now) == 1 {
            (hello, next) = ("\(call)새해 복 많이 받아요.", isNight ? "올해도 옆에 있을게요." : "올해 첫 산책은 어디로 갈까요?")
        } else if walkedToday {
            (hello, next) = ("오늘 산책, 참 좋았어요.", c.distanceToday >= 50 ? "\(Format.distanceText(c.distanceToday))를 같이 걸었어요." : "이제 같이 쉬어요.")
        } else if isNight {
            (hello, next) = (time, "오늘은 옆에 있을게요. 푹 쉬어요.")
        } else if daysAway >= 7 {
            (hello, next) = ("\(call)왔어요? 보고 싶었어요.", "지난 이야기는 그대로 있어요.")
        } else if let s = c.suitability, let d = degrees {
            // 눈은 추위보다 먼저 말한다. 나가면 안 될 만큼 추우면 추위를 말한다.
            let first: Suitability.Reason? = s.level != .avoid && s.reasons.contains(.snow) ? .snow : s.reasons.first
            let better = c.betterAt.map { BetterTime.name($0, calendar: calendar) }
            switch (first, s.level) {
            case (.heat, .avoid): (hello, next) = ("바깥이 \(d)예요. 저한테는 너무 더워요.", better.map { "\($0)쯤 나가요. 물도 챙겨 주세요." } ?? (hour < 17 ? "해가 진 뒤에 만나요. 물도 챙겨 주세요." : "오늘은 집에서 놀아요. 물도 챙겨 주세요."))
            case (.heat, _), (.hotGround, _): (hello, next) = ("바깥이 \(d)예요. 바닥이 뜨거울 수 있어요.", better.map { "\($0)쯤이면 한결 나을 거예요." } ?? "손을 10초 대 보고, 뜨거우면 조금 있다 가요.")
            case (.freezing, .avoid): (hello, next) = ("바깥이 \(d)예요. 저한테는 너무 추워요.", "오늘은 집에서 간식 찾기 놀이 어때요?")
            case (.freezing, _): (hello, next) = ("바깥이 \(d)예요. 코끝이 시린 날이에요.", "옷 입고 10분만 다녀와요.")
            case (.cold, _): (hello, next) = ("바깥이 \(d)예요. 조금 쌀쌀해요.", "옷 입고 짧게 다녀와요.")
            case (.rain, _): (hello, next) = (c.weather?.isRaining == true ? "빗소리 들려요?" : "곧 비가 올 것 같아요.", better.map { c.weather?.isRaining == true ? "\($0)쯤이면 비가 그칠 것 같아요." : "\($0)쯤이면 걱정 없이 걸을 수 있어요." } ?? "비가 그치면 나가도 좋고, 집에서 놀아도 좋아요.")
            case (.snow, _): (hello, next) = ("밖이 하얘졌어요.", "다녀오면 발을 닦아 주세요.")
            case (.wind, _): (hello, next) = ("바람이 많이 불어요.", better.map { "\($0)쯤이면 잦아들 것 같아요." } ?? "오늘은 집에서 놀아요.")
            case (nil, _): (hello, next) = (time, hour >= 17 ? "바깥이 \(d)예요. 천천히 한 바퀴 어때요?" : "지금 \(d)예요. 동네 냄새 맡으러 가기 좋아요.")
            }
        } else {
            (hello, next) = (time, "오늘은 어떤 길로 갈까요?")
        }
    }
}

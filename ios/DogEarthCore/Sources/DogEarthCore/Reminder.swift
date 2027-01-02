import Foundation

public struct ReminderSettings: Codable, Hashable, Sendable {
    public enum Timing: Codable, Hashable, Sendable {
        /// 평소 산책하던 시각에 맞춘다.
        case usual
        /// 자정부터 센 분.
        case fixed(minuteOfDay: Int)
    }

    public var isOn: Bool
    public var timing: Timing

    public init(isOn: Bool = false, timing: Timing = .usual) {
        self.isOn = isOn
        self.timing = timing
    }
}

public struct Reminder: Hashable, Sendable {
    public let fireAt: Date
    public let title: String
    public let body: String
}

/// 산책 알림 계획. 강아지가 직접 말하는 투로 하루 한 번만 보낸다.
/// 앱을 열거나 알림에 답하면 계획을 새로 세우므로, 그러지 않은 채 사흘이 지나면 주 1회로 줄고 두 번 뒤에 멈춘다.
/// 예약한 알림은 그때의 날씨를 알 수 없어 날씨를 말하지 않는다.
public enum ReminderPlan {
    /// 평소 시각을 따를 때는 밤 9시부터 아침 8시까지 쉰다. 보호자가 직접 정한 시각은 그대로 따른다.
    public static let quietAwareMinutes = (8 * 60)...(21 * 60 - 1)
    static let fallbackMinute = 19 * 60

    /// 근거: 냄새 맡기 https://caninewelfare.centers.purdue.edu/resource/let-me-sniff-nosework-induces-positive-judgment-bias-in-pet-dogs
    /// 근육과 몸무게 https://www.akc.org/expert-advice/health/how-often-should-you-walk-your-dog/
    static let later = [
        "요즘 바빴죠? 집 앞 한 바퀴도 저한테는 큰 나들이예요.",
        "멀리 안 가도 괜찮아요. 천천히 냄새 맡는 시간도 좋은 산책이에요.",
        "같이 걸으면 근육과 몸무게를 지키는 데 도움이 된대요. 조금만 걸을까요?",
    ]

    /// 최근 산책의 시작 시각에서 가운데 값을 고른다. 다섯 번이 안 되면 저녁 7시로 한다.
    public static func usualMinute(starts: [Date], calendar: Calendar) -> Int {
        let recent = starts.sorted().suffix(14).map {
            calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0)
        }.sorted()
        guard recent.count >= 5 else { return fallbackMinute }
        return min(max(recent[recent.count / 2], quietAwareMinutes.lowerBound), quietAwareMinutes.upperBound)
    }

    /// doneDays는 앱 없이 다녀왔거나 쉬기로 한 날이다.
    public static func make(
        settings: ReminderSettings, dogName: String, walkStarts: [Date], lastWalkEndedAt: Date?, doneDays: [Date] = [],
        now: Date, calendar: Calendar
    ) -> [Reminder] {
        guard settings.isOn else { return [] }
        let minute = switch settings.timing {
        case .usual: usualMinute(starts: walkStarts, calendar: calendar)
        case .fixed(let m): min(max(m, 0), 24 * 60 - 1)
        }
        let done = doneDays + (lastWalkEndedAt.map { [$0] } ?? [])
        let today = calendar.startOfDay(for: now)
        let days = (0..<30).compactMap { offset -> Date? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let at = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day),
                  at > now, !done.contains(where: { calendar.isDate($0, inSameDayAs: at) }) else { return nil }
            return at
        }
        return [0, 1, 2, 9, 16].enumerated().compactMap { i, n in
            guard n < days.count else { return nil }
            return Reminder(fireAt: days[n], title: dogName, body: body(i, at: days[n], settings: settings, last: lastWalkEndedAt))
        }
    }

    private static func body(_ i: Int, at date: Date, settings: ReminderSettings, last: Date?) -> String {
        if i == 2 { return later[0] + " 당분간 알림은 줄일게요." }
        // 이틀이 넘으면 시간을 세지 않는다. 숫자가 커질수록 재촉으로 느껴지기 때문이다.
        if let last, date.timeIntervalSince(last) < 48 * 3600 {
            return "마지막 산책에서 \(Int(date.timeIntervalSince(last) / 3600))시간이 지났어요. 저랑 10분만 걸을까요?"
        }
        if i == 0 {
            return settings.timing == .usual ? "우리 산책하던 시간이에요. 한 바퀴 돌까요?" : "산책할 시간이에요. 저랑 10분만 걸을까요?"
        }
        return i == 1 ? later[1] : later[i % later.count]
    }
}

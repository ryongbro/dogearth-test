import Foundation

public enum LifeStage: String, Codable, CaseIterable, Sendable {
    case infant, teething, adolescent, adult, senior

    public var title: String {
        switch self {
        case .infant: "아기 강아지"
        case .teething: "이갈이 무렵"
        case .adolescent: "쑥쑥 크는 시기"
        case .adult: "다 자란 모습"
        case .senior: "느긋한 나이"
        }
    }

    public static func at(months: Double, size: DogSize) -> LifeStage {
        switch months {
        case ..<4: .infant
        case ..<7: .teething
        case ..<Double(size.adultMonths): .adolescent
        case ..<Double(size.seniorMonths): .adult
        default: .senior
        }
    }
}

public enum Growth {
    /// 다 자란 몸무게를 1로 본 비율. 곡선 값은 움직임 엔진(dog-profiles.json의 growth)과 같게 유지한다.
    public static func massRatio(months: Double, size: DogSize) -> Double {
        let (c, b): (Double, Double) = switch size {
        case .small: (8.5, 7.5)
        case .medium: (11.1, 9.18)
        case .large: (13.5, 10)
        }
        func curve(_ weeks: Double) -> Double { exp(-exp(-(weeks - c) / b)) }
        return min(1, curve(max(0, months) * 4.345) / curve(104))
    }

    /// 몸길이 비율. 몸무게는 길이의 세제곱에 비례한다고 본다.
    public static func lengthRatio(months: Double, size: DogSize) -> Double {
        cbrt(massRatio(months: months, size: size))
    }
}

public enum Age {
    /// 생일부터 지금까지의 개월 수. 한 달이 다 차지 않은 부분은 소수로 준다.
    public static func months(from birthday: Date, to now: Date, calendar: Calendar) -> Double {
        guard now > birthday else { return 0 }
        let whole = calendar.dateComponents([.month], from: birthday, to: now).month ?? 0
        guard let a = calendar.date(byAdding: .month, value: whole, to: birthday),
              let b = calendar.date(byAdding: .month, value: whole + 1, to: birthday), b > a else { return Double(whole) }
        return Double(whole) + min(1, max(0, now.timeIntervalSince(a) / b.timeIntervalSince(a)))
    }

    /// 생일을 모르고 개월 수만 아는 경우의 추정 생일.
    public static func birthday(months: Int, now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: -months, to: now) ?? now
    }

    public static func text(months: Double) -> String {
        let m = Int(months)
        if m < 24 { return "\(m)개월" }
        return m % 12 == 0 ? "\(m / 12)살" : "\(m / 12)살 \(m % 12)개월"
    }
}

/// 어린 시절 되짚기. 다 자란 강아지가 2개월 모습에서 다시 시작해, 함께한 날마다 조금씩 자란다.
/// 거리가 아니라 날수로 자라며, 쉬어 간 날도 센다. 빠진 날이 있어도 줄어들지 않는다.
public struct Recall: Hashable, Sendable {
    public static let daysPerStop = 3
    static let checkpoints: [Double] = [2, 3, 4, 6, 9, 12, 18, 24, 36, 60, 84, 108, 132, 156, 180]

    /// 사진을 묻는 시기들. 마지막은 지금 나이다.
    public let stops: [Double]
    public let days: Int

    public static func isAvailable(months: Double, size: DogSize) -> Bool { months >= Double(size.adultMonths) }

    public init(currentMonths: Double, daysTogether: Int) {
        // 마지막 시기와 지금 나이가 거의 같으면 하나로 합친다.
        stops = Self.checkpoints.filter { $0 < currentMonths * 0.95 } + [max(2, currentMonths)]
        days = max(0, daysTogether)
    }

    public var totalDays: Int { (stops.count - 1) * Self.daysPerStop }
    public var isFinished: Bool { days >= totalDays }
    public var progress: Double { totalDays == 0 ? 1 : min(1, Double(days) / Double(totalDays)) }
    /// 지금까지 지나온 시기의 번호.
    public var stopIndex: Int { min(stops.count - 1, days / Self.daysPerStop) }

    /// 화면에 보여 줄 개월 수.
    public var months: Double {
        guard !isFinished else { return stops[stops.count - 1] }
        let t = Double(days % Self.daysPerStop) / Double(Self.daysPerStop)
        return stops[stopIndex] + (stops[stopIndex + 1] - stops[stopIndex]) * t
    }

    public var daysToNextStop: Int? { isFinished ? nil : Self.daysPerStop - days % Self.daysPerStop }
}

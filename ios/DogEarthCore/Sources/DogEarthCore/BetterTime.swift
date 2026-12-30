import Foundation

/// 지금은 덥거나 비가 오지만 오늘 안에 걷기 좋아지는 때를 찾는다.
public enum BetterTime {
    public static func find(_ hours: [(date: Date, weather: WeatherSnapshot)], breed: Breed, months: Double, now: Date, calendar: Calendar) -> Date? {
        let later = hours.filter { $0.date > now && calendar.isDate($0.date, inSameDayAs: now) }.sorted { $0.date < $1.date }
        func isGood(_ w: WeatherSnapshot) -> Bool { w.rainChance < 0.4 && Suitability(w, breed: breed, months: months).level == .good }
        return later.enumerated().first { i, h in
            // 밤 10시 이후로 미루게 하지 않고, 잠깐 갰다가 다시 나빠지는 때는 고르지 않는다.
            calendar.component(.hour, from: h.date) < 22 && isGood(h.weather) && (i + 1 >= later.count || isGood(later[i + 1].weather))
        }?.element.date
    }

    /// "저녁 7시"처럼 하루의 때와 함께 부른다.
    public static func name(_ date: Date, calendar: Calendar) -> String {
        let h = calendar.component(.hour, from: date)
        let part = switch h {
        case 12: "낮"
        case 5..<12: "오전"
        case 12..<18: "오후"
        case 18..<21: "저녁"
        default: "밤"
        }
        return "\(part) \((h + 11) % 12 + 1)시"
    }
}

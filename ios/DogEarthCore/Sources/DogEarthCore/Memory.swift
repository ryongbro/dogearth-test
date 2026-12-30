import Foundation

/// 오늘과 같은 날에 걸었던 지난 산책. 오래된 것부터 떠올린다.
public enum Memory {
    public static func pick(_ dates: [Date], now: Date, calendar: Calendar) -> (index: Int, label: String)? {
        let day = calendar.dateComponents([.month, .day], from: now)
        let year = calendar.component(.year, from: now)
        let sameDay = dates.enumerated().filter {
            calendar.dateComponents([.month, .day], from: $1) == day && calendar.component(.year, from: $1) < year
        }
        if let oldest = sameDay.min(by: { $0.element < $1.element }) {
            return (oldest.offset, "\(year - calendar.component(.year, from: oldest.element))년 전 오늘")
        }
        // 아직 한 해가 안 된 사람도 돌아볼 것이 있게 한다. 지난달에 없는 날(31일 등)은 건너뛴다.
        guard let last = calendar.date(byAdding: .month, value: -1, to: now), calendar.component(.day, from: last) == day.day,
              let i = dates.firstIndex(where: { calendar.isDate($0, inSameDayAs: last) }) else { return nil }
        return (i, "한 달 전 오늘")
    }
}

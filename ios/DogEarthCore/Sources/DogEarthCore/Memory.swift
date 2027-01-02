import Foundation

/// 오늘과 같은 날에 걸었던 지난 산책. 오래된 것부터 떠올린다.
public enum Memory {
    /// 돌아볼 날을 먼저 보일 것부터 준다. 이 날들만 찾아보면 되므로 기록이 몇 년 치여도 모두 읽지 않는다.
    public static func days(since first: Date, now: Date, calendar: Calendar) -> [(day: DateInterval, label: String)] {
        let today = calendar.dateComponents([.month, .day], from: now)
        func same(_ unit: Calendar.Component, _ n: Int) -> DateInterval? {
            // 2월 29일이나 31일처럼 그때 없던 날은 건너뛴다.
            guard let d = calendar.date(byAdding: unit, value: -n, to: now), calendar.component(.day, from: d) == today.day else { return nil }
            return calendar.dateInterval(of: .day, for: d)
        }
        let years = max(0, calendar.component(.year, from: now) - calendar.component(.year, from: first))
        var out = (0..<years).map { years - $0 }.compactMap { n in same(.year, n).map { ($0, "\(n)년 전 오늘") } }
        // 아직 한 해가 안 된 사람도 돌아볼 것이 있게 한다.
        if let d = same(.month, 1) { out.append((d, "한 달 전 오늘")) }
        return out
    }
}

import Foundation

public struct MonthGrid: Hashable, Sendable {
    public let first: Date
    /// 일요일(또는 달력 설정의 첫 요일)부터 시작한다. 다른 달의 칸은 비운다.
    public let weeks: [[Date?]]

    public init(containing date: Date, calendar: Calendar) {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
        self.first = first
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        cells += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first) }
        while cells.count % 7 != 0 { cells.append(nil) }
        weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}

public enum DDay {
    /// 오늘이면 0, 앞으로 남았으면 양수, 지났으면 음수.
    public static func days(until date: Date, from now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// 매년 돌아오는 날의 다음 날짜. 2월 29일생은 평년에 2월 28일로 본다.
    public static func nextYearly(_ date: Date, after now: Date, calendar: Calendar) -> Date {
        let years = max(0, calendar.component(.year, from: now) - calendar.component(.year, from: date))
        let today = calendar.startOfDay(for: now)
        for y in years...(years + 1) {
            if let d = calendar.date(byAdding: .year, value: y, to: date), calendar.startOfDay(for: d) >= today { return d }
        }
        return date
    }

    public static func text(_ days: Int) -> String {
        days == 0 ? "오늘" : days > 0 ? "D-\(days)" : "D+\(-days)"
    }
}

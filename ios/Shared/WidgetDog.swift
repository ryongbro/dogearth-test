import DogEarthCore
import Foundation

/// 앱이 홈 화면 위젯에 건네는 것. 위치나 사진은 넣지 않는다.
nonisolated struct WidgetDog: Codable, Hashable, Sendable {
    var name: String
    var ownerCall: String
    var birthday: Date?
    var lastWalkEndedAt: Date?
    var lastWalkDistance: Double
    var isResting: Bool
    /// 하루만 쉬기로 한 날.
    var restDay: Date?
    var isFarewell: Bool
    /// 가장 최근에 걸은 길의 모양. 0...1로 줄인 그림이라 장소를 알 수 없다.
    var trail: [[RouteShape.Point]]

    private static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.kr.dogearth.app") }
    static var isAvailable: Bool { folder != nil }
    private static var file: URL? { folder?.appendingPathComponent("widget.json") }
    static func picture(lying: Bool) -> URL? { folder?.appendingPathComponent(lying ? "dog-down.png" : "dog-sit.png") }

    static func load() -> WidgetDog? { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetDog.self, from: $0) } }

    /// 달라졌을 때만 쓰고 참을 돌려준다.
    func save() -> Bool {
        guard let file = Self.file, self != Self.load(), let d = try? JSONEncoder().encode(self) else { return false }
        return (try? d.write(to: file, options: .atomic)) != nil
    }

    static func clear() { if let f = file { try? FileManager.default.removeItem(at: f) } }

    /// 위젯은 날씨를 바로바로 알 수 없으므로 날씨를 말하지 않는다.
    func greeting(at now: Date, calendar: Calendar) -> Greeting {
        var c = Greeting.Context(dogName: name, ownerCall: ownerCall)
        c.isBirthday = birthday.map { DDay.days(until: DDay.nextYearly($0, after: now, calendar: calendar), from: now, calendar: calendar) == 0 } ?? false
        c.lastWalkEndedAt = lastWalkEndedAt
        c.distanceToday = lastWalkDistance
        c.isResting = rests(at: now, calendar)
        c.isFarewell = isFarewell
        return Greeting(c, now: now, calendar: calendar)
    }

    private func rests(at now: Date, _ calendar: Calendar) -> Bool { isResting || (restDay.map { calendar.isDate($0, inSameDayAs: now) } ?? false) }

    func isLying(at now: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return isFarewell || rests(at: now, calendar) || hour >= 22 || hour < 6 || (lastWalkEndedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
    }
}

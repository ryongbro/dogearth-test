import DogEarthCore
import Foundation
import SwiftData
import Synchronization

// iCloud 동기화 조건에 맞춰 모든 값에 기본값을 두고, 관계는 비어 있을 수 있게 한다.

@Model final class Dog {
    var id: UUID = UUID()
    var name: String = ""
    var breedID: String = "mix"
    var birthday: Date = Date()
    /// 생일을 몰라 개월 수로 어림한 경우.
    var isBirthdayEstimated: Bool = false
    var isMale: Bool = true
    var coatIndex: Int = 0
    /// 평소 꼬리 높이(도). 비어 있으면 견종 기본값을 쓴다.
    var tailRest: Double?
    /// 어린 시절 되짚기를 시작한 날. 비어 있으면 지금 나이로 보인다.
    var recallStartedAt: Date?
    /// 아픈 날이나 여행 중. 산책 권유와 알림을 멈춘다.
    var restingSince: Date?
    /// 이별한 날. 알림, 생일 인사, 성장을 멈추고 기록은 그대로 둔다.
    var farewellAt: Date?
    var createdAt: Date = Date()

    init(name: String, breedID: String, birthday: Date, isBirthdayEstimated: Bool, isMale: Bool, coatIndex: Int) {
        self.name = name
        self.breedID = breedID
        self.birthday = birthday
        self.isBirthdayEstimated = isBirthdayEstimated
        self.isMale = isMale
        self.coatIndex = coatIndex
    }

    var breed: Breed { .find(breedID) }
    func months(at now: Date = .now) -> Double { Age.months(from: birthday, to: min(now, farewellAt ?? now), calendar: .current) }

    /// 되짚기를 하고 있으면 지금까지의 진행 상황.
    func recall(walks: [Walk], notes: [CareNote], now: Date = .now) -> Recall? {
        guard farewellAt == nil, let since = recallStartedAt else { return nil }
        let cal = Calendar.current
        let start = cal.startOfDay(for: since)
        let days = Set(
            // 강아지 목록은 읽는 데 오래 걸리므로 날짜부터 거른다.
            walks.filter { $0.startedAt >= start && $0.dogIDs.contains(id) }.map { cal.startOfDay(for: $0.startedAt) }
                + notes.filter { $0.kind.countsAsTogether && $0.date >= start && ($0.dogID == nil || $0.dogID == id) }.map { cal.startOfDay(for: $0.date) }
        )
        return Recall(currentMonths: months(at: now), daysTogether: days.count)
    }

    func look(walks: [Walk], notes: [CareNote], now: Date = .now) -> DogLook {
        DogLook(name: name, breed: breed, months: recall(walks: walks, notes: notes, now: now)?.months ?? months(at: now), coatIndex: coatIndex, isMale: isMale, tailRest: tailRest)
    }
}

extension Dog {
    /// 평소 꼬리를 내리고 다니는 아이의 꼬리 높이(도).
    static let lowTail = -64.0
}

@Model final class Walk {
    var id: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date = Date()
    /// 멈춘 시간을 뺀 산책 시간.
    var elapsed: Double = 0
    var distance: Double = 0
    var dogIDs: [UUID] = []
    @Attribute(.externalStorage) var routeData: Data = Data()
    /// 작은 그림용으로 줄인 경로. 달력을 열 때마다 전체 경로를 읽지 않기 위해 따로 둔다.
    var glyphData: Data = Data()
    var marksData: Data = Data()
    var mood: String?
    var memo: String = ""
    var temperature: Double?
    var wasRaining: Bool = false
    var wasSnowing: Bool = false
    /// 저장할 때 정한 순번. 앞의 산책을 지워도 엽서의 글이 바뀌지 않는다.
    var number: Int = 1
    /// 함께 걸은 친구 강아지의 이름.
    var friendDog: String?
    /// 빠뜨려서 직접 적은 산책.
    var isManual: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \Photo.walk) var photos: [Photo]? = []

    init(_ s: WalkState, number: Int, weather: WeatherSnapshot?) {
        let end = s.endedAt ?? s.lastEventAt
        id = s.id
        startedAt = s.startedAt
        endedAt = end
        elapsed = s.elapsed(at: end)
        distance = s.distance
        dogIDs = s.dogIDs
        self.number = number
        temperature = weather?.temperature
        wasRaining = weather?.isRaining ?? false
        wasSnowing = weather?.isSnowing ?? false
        routeData = Self.pack(s.segments)
        marksData = Self.pack(s.marks)
        // 점 하나 크기보다 자세한 굴곡은 작은 그림에서 보이지 않는다.
        let all = s.route.flatMap { $0 }
        let span = all.first.map { a in all.map { a.distance(to: $0) }.max() ?? 0 } ?? 0
        glyphData = Self.pack(s.route.map { RouteShape.simplified($0, tolerance: max(3, span / 60)) })
    }

    /// 앱 없이 다녀온 산책을 직접 적는다.
    init(manualStart: Date, elapsed: Double, distance: Double, dogIDs: [UUID], number: Int) {
        startedAt = manualStart
        endedAt = manualStart.addingTimeInterval(elapsed)
        self.elapsed = elapsed
        self.distance = distance
        self.dogIDs = dogIDs
        self.number = number
        isManual = true
    }

    var segments: [[TrackPoint]] { Self.unpack(routeData) ?? [] }
    var marks: [WalkMark] { Self.unpack(marksData) ?? [] }
    /// 한 번 푼 그림은 기억해 둔다. 저장한 뒤에는 바뀌지 않는다.
    var glyph: [[RouteShape.Point]] {
        if let g = Self.glyphs.withLock({ $0[id] }) { return g }
        let g = RouteShape.normalized(Self.unpack(glyphData) ?? [])
        Self.glyphs.withLock { $0[id] = g }
        return g
    }
    private static let glyphs = Mutex<[UUID: [[RouteShape.Point]]]>([:])
    var hasRoute: Bool { glyph.contains { $0.count > 1 } }
    var sortedPhotos: [Photo] { (photos ?? []).sorted { $0.takenAt < $1.takenAt } }

    func postcard(dogs: [Dog]) -> Postcard {
        let names = dogs.filter { dogIDs.contains($0.id) }.map(\.name)
        return Postcard(.init(walkID: id, dogName: Self.together(names), startedAt: startedAt, distance: distance, elapsed: elapsed, walkNumber: number, isRaining: wasRaining, isSnowing: wasSnowing, temperature: temperature, friendDogName: friendDog), calendar: .current)
    }

    /// 둘이면 함께 부르고, 셋부터는 첫 아이와 나머지로 줄인다.
    private static func together(_ names: [String]) -> String {
        guard let first = names.first else { return "강아지" }
        return names.count == 1 ? first : "\(first.with(.with)) \(names.count == 2 ? names[1] : "아이들")"
    }

    static func pack<T: Encodable>(_ v: T) -> Data {
        guard let json = try? JSONEncoder().encode(v) else { return Data() }
        return (try? (json as NSData).compressed(using: .zlib) as Data) ?? Data()
    }

    static func unpack<T: Decodable>(_ d: Data) -> T? {
        guard !d.isEmpty, let json = try? (d as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: json)
    }
}

@Model final class Photo {
    var id: UUID = UUID()
    var takenAt: Date = Date()
    @Attribute(.externalStorage) var data: Data = Data()
    var walk: Walk?
    var dogID: UUID?
    /// 성장 앨범의 시기(개월). 산책 사진이면 비어 있다.
    var growthMonths: Double?

    init(data: Data, takenAt: Date = .now, walk: Walk? = nil, dogID: UUID? = nil, growthMonths: Double? = nil) {
        self.data = data
        self.takenAt = takenAt
        self.walk = walk
        self.dogID = dogID
        self.growthMonths = growthMonths
    }
}

@Model final class CareNote {
    enum Kind: String, CaseIterable {
        case diary, weight, vaccine, hospital, rest, walkedWithoutApp

        var title: String {
            switch self {
            case .diary: "일기"
            case .weight: "몸무게"
            case .vaccine: "예방접종"
            case .hospital: "병원"
            case .rest: "쉬어 간 날"
            case .walkedWithoutApp: "기록 없이 다녀온 산책"
            }
        }

        /// 되짚기에서 함께한 날로 세는지.
        var countsAsTogether: Bool { self == .rest || self == .walkedWithoutApp }
        static let writable: [Kind] = [.diary, .weight, .vaccine, .hospital]
    }

    var id: UUID = UUID()
    var date: Date = Date()
    var kindRaw: String = Kind.diary.rawValue
    var text: String = ""
    /// 몸무게(kg).
    var value: Double?
    /// 비어 있으면 모든 강아지의 기록이다.
    var dogID: UUID?

    var kind: Kind { Kind(rawValue: kindRaw) ?? .diary }

    init(kind: Kind, date: Date = .now, text: String = "", value: Double? = nil, dogID: UUID? = nil) {
        kindRaw = kind.rawValue
        self.date = date
        self.text = text
        self.value = value
        self.dogID = dogID
    }
}

@Model final class SpecialDay {
    var id: UUID = UUID()
    var title: String = ""
    var date: Date = Date()
    var isYearly: Bool = true
    var dogID: UUID?

    init(title: String, date: Date, isYearly: Bool, dogID: UUID?) {
        self.title = title
        self.date = date
        self.isYearly = isYearly
        self.dogID = dogID
    }

    var next: Date { isYearly ? DDay.nextYearly(date, after: .now, calendar: .current) : date }
    var countdown: Int { DDay.days(until: next, from: .now, calendar: .current) }
}

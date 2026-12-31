import Foundation
import Testing
@testable import DogEarthCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite struct GreetingTests {
    let noon = utc.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
    func greet(_ call: String = "", at: Date? = nil, _ edit: (inout Greeting.Context) -> Void = { _ in }) -> Greeting {
        var c = Greeting.Context(dogName: "위스키", ownerCall: call)
        edit(&c)
        return Greeting(c, now: at ?? noon, calendar: utc)
    }

    @Test func snowComesBeforeColdUnlessTooCold() {
        func hello(_ t: Double) -> String {
            let w = WeatherSnapshot(temperature: t, apparentTemperature: t, humidity: 0.5, windSpeed: 2, rainChance: 0.9, isRaining: false, isSnowing: true, uvIndex: 1, isDaylight: true)
            return greet {
                $0.weather = w
                $0.suitability = Suitability(w, breed: .find("beagle"), months: 40)
            }.hello
        }
        #expect(hello(-1) == "밖이 하얘졌어요.")
        #expect(hello(-15).contains("너무 추워요"))
    }

    @Test func newYear() {
        let day = utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 10))!
        #expect(greet("아빠", at: day).hello == "아빠, 새해 복 많이 받아요.")
        #expect(greet(at: day) { $0.lastWalkEndedAt = day - 600 }.hello == "오늘 산책, 참 좋았어요.")
        #expect(greet(at: day) { $0.isResting = true }.next.contains("쉴래요"))
        #expect(!greet(at: day) { $0.isFarewell = true }.hello.contains("새해"))
        let card = Postcard(.init(walkID: UUID(), dogName: "위스키", startedAt: day, distance: 900, elapsed: 1200, walkNumber: 9, isSnowing: true), calendar: utc)
        #expect(card.title == "새해 첫날 산책" && card.body == "2027년도 위스키와 걸으며 시작했어요.")
    }

    @Test func staysQuietAfterFarewell() {
        let g = greet("아빠") { $0.isFarewell = true; $0.isBirthday = true; $0.isFirstDay = true }
        #expect(g.hello == "위스키와 걸은 길, 여기 그대로 있어요." && !g.next.contains("갈까요"))
        #expect(greet { $0.walkedWithoutApp = true }.next == "이제 같이 쉬어요.")
    }

    @Test func speaksWithoutWeather() {
        #expect(greet("아빠").hello == "아빠, 왔어요?" && greet("아빠").next == "오늘은 어떤 길로 갈까요?")
        #expect(greet(" ").hello == "왔어요?")
        #expect(greet { $0.isFirstDay = true }.hello == "반가워요. 저 위스키예요.")
    }

    @Test func doesNotUrgeWhenItShouldNot() {
        let hot = WeatherSnapshot(temperature: 33, apparentTemperature: 36, humidity: 0.7, windSpeed: 1, rainChance: 0, isRaining: false, uvIndex: 8, isDaylight: true)
        let s = Suitability(hot, breed: .find("maltese"), months: 30)
        #expect(greet { $0.weather = hot; $0.suitability = s }.next.contains("해가 진 뒤"))
        #expect(greet { $0.lastWalkEndedAt = noon - 3600; $0.distanceToday = 1240 }.next == "1.24km를 같이 걸었어요.")
        #expect(greet { $0.isResting = true; $0.isBirthday = true }.next.contains("쉴래요"))
        #expect(greet(at: noon + 11 * 3600).next.contains("푹 쉬어요"))
    }

    @Test func welcomesBackWithoutCounting() {
        let g = greet("엄마") { $0.lastVisit = noon - 20 * 86400 }
        #expect(g.hello == "엄마, 왔어요? 보고 싶었어요." && !g.next.contains("20"))
    }
}

@Suite struct ReminderTests {
    let now = utc.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10))!
    func plan(_ timing: ReminderSettings.Timing, last: Date? = nil, starts: [Date] = [], done: [Date] = []) -> [Reminder] {
        ReminderPlan.make(settings: .init(isOn: true, timing: timing), dogName: "위스키", walkStarts: starts, lastWalkEndedAt: last, doneDays: done, now: now, calendar: utc)
    }

    @Test func fadesOutWhenIgnored() {
        let r = plan(.fixed(minuteOfDay: 1140))
        #expect(r.map { utc.dateComponents([.day], from: r[0].fireAt, to: $0.fireAt).day! } == [0, 1, 2, 9, 16])
        #expect(r[2].body.contains("줄일게요"))
        #expect(ReminderPlan.make(settings: .init(), dogName: "", walkStarts: [], lastWalkEndedAt: nil, now: now, calendar: utc).isEmpty)
    }

    @Test func skipsDaysAlreadyDone() {
        let day = { (r: [Reminder]) in utc.component(.day, from: r[0].fireAt) }
        #expect(day(plan(.fixed(minuteOfDay: 1140))) == 29)
        #expect(day(plan(.fixed(minuteOfDay: 1140), last: now - 600)) == 30)
        #expect(day(plan(.fixed(minuteOfDay: 1140), done: [now])) == 30)
        #expect(day(plan(.fixed(minuteOfDay: 300))) == 30)
    }

    @Test func usesUsualTimeAndRestsAtNight() {
        let starts = (1...6).map { now - Double($0) * 86400 + 5400 } // 매일 11시 30분
        let r = plan(.usual, last: now - 86400 + 7200, starts: starts)
        #expect(utc.component(.hour, from: r[0].fireAt) == 11 && utc.component(.minute, from: r[0].fireAt) == 30)
        #expect(r[0].body.contains("23시간") && !r[2].body.contains("지났"))
        #expect(ReminderPlan.usualMinute(starts: [now], calendar: utc) == 19 * 60)
        #expect(ReminderPlan.usualMinute(starts: starts.map { $0 + 12 * 3600 }, calendar: utc) == 21 * 60 - 1)
        #expect(utc.component(.hour, from: plan(.fixed(minuteOfDay: 22 * 60))[0].fireAt) == 22)
    }
}

final class FakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(Int, String)]
    private(set) var requests: [URLRequest] = []
    var saved: [AuthTokens?] = []
    init(_ replies: [(Int, String)]) { self.replies = replies }
    func answer(_ r: URLRequest) throws -> (Data, Int) {
        try lock.withLock {
            requests.append(r)
            guard !replies.isEmpty else { throw URLError(.notConnectedToInternet) }
            let x = replies.removeFirst()
            return (Data(x.1.utf8), x.0)
        }
    }
    func body(_ i: Int) -> [String: Any] { (try? JSONSerialization.jsonObject(with: requests[i].httpBody ?? Data())) as? [String: Any] ?? [:] }
    func client(expiresIn: Double = 3600) -> SupabaseSharing {
        SupabaseSharing(base: URL(string: "https://example.test")!, key: "k", tokens: AuthTokens(accessToken: "old", refreshToken: "r1", expiresAt: t0 + expiresIn),
                        transport: { try self.answer($0) }, now: { t0 }, save: { t in self.lock.withLock { self.saved.append(t) } })
    }
}

let freshToken = #"{"access_token":"new","refresh_token":"r2","expires_in":3600,"user":{"id":"x"}}"#

@Suite struct SharingAPITests {
    @Test func decodesFriendsAndSendsHeaders() async throws {
        let s = FakeServer([(200, #"[{"id":"0b9f6c1e-0000-4000-8000-000000000001","nickname":"보리네","since":"2026-12-29T01:02:03.123456+00:00","dogs":[{"id":"0b9f6c1e-0000-4000-8000-000000000002","name":"보리","breed":"corgi","coat":"0","outfit":{},"age_months":38}],"share":{"id":"0b9f6c1e-0000-4000-8000-000000000003","started_at":"2026-12-29T01:02:03Z","expires_at":"2026-12-29T02:02:03+00:00"}}]"#)])
        let f = try await s.client().friends()
        #expect(f[0].dogs[0].ageMonths == 38 && f[0].share!.expiresAt.timeIntervalSince(f[0].share!.startedAt) == 3600)
        #expect(s.requests[0].url!.absoluteString == "https://example.test/rest/v1/rpc/friends")
        #expect(s.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer old" && s.requests[0].value(forHTTPHeaderField: "apikey") == "k")
    }

    @Test func hiddenSignalHasNoCoordinate() async throws {
        let s = FakeServer([(200, #"{"expires_at":"2026-12-29T02:02:03Z"}"#), (200, #"{"expires_at":"2026-12-29T02:02:03Z"}"#)])
        let c = s.client()
        _ = try await c.send(.heartbeat(at: t0), accuracy: 5, share: UUID())
        _ = try await c.send(.position(seoul, at: t0), accuracy: 5, share: UUID())
        #expect(s.body(0)["p_position"] is NSNull)
        #expect((s.body(1)["p_position"] as? [String: Any])?["lat"] as? Double == seoul.lat)
    }

    @Test func refreshesOnceOn401() async throws {
        let s = FakeServer([(401, "{}"), (200, freshToken), (200, #"{"ok":true}"#)])
        try await s.client().stopShare()
        #expect(s.requests.count == 3 && s.requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer new")
        #expect(s.requests[1].url!.query == "grant_type=refresh_token")
        #expect(s.saved.last??.refreshToken == "r2")
    }

    @Test func offlineDoesNotSignOut() async {
        let s = FakeServer([])
        await #expect(throws: SharingError.offline) { try await s.client(expiresIn: 0).stopShare() }
        #expect(s.saved.isEmpty)
    }

    @Test func rejectedRefreshSignsOut() async {
        let s = FakeServer([(400, "{}")])
        await #expect(throws: SharingError.unauthorized) { try await s.client(expiresIn: 0).stopShare() }
        #expect(s.saved.count == 1 && s.saved[0] == nil)
    }

    @Test func serverHintIsKept() async {
        let s = FakeServer([(410, #"{"code":"PT410","message":"share_ended","details":null,"hint":"공유가 끝났어요."}"#)])
        await #expect(throws: SharingError(code: "share_ended", hint: "공유가 끝났어요.")) { try await s.client().stopShare() }
    }

    @Test func inviteLinkRoundTrips() {
        let i = Invite(token: "Ab-9_x", kind: .qr, expiresAt: t0)
        #expect(Invite.token(from: i.url) == "Ab-9_x")
        #expect(Invite.token(from: URL(string: "https://invite/abc")!) == nil && Invite.token(from: URL(string: "dogearth://invite/a/b")!) == nil && Invite.token(from: URL(string: "dogearth://invite/")!) == nil)
    }
}

@Suite struct MemoryTests {
    func d(_ y: Int, _ m: Int, _ day: Int) -> Date { utc.date(from: DateComponents(year: y, month: m, day: day, hour: 18))! }

    @Test func recallsTheOldestSameDay() {
        let now = d(2028, 12, 30)
        let found = Memory.pick([d(2028, 12, 30), d(2028, 11, 30), d(2027, 12, 30), d(2026, 12, 30)], now: now, calendar: utc)
        #expect(found?.index == 3 && found?.label == "2년 전 오늘")
        #expect(Memory.pick([d(2028, 12, 30), d(2028, 11, 30)], now: now, calendar: utc)?.label == "한 달 전 오늘")
        #expect(Memory.pick([d(2028, 12, 30)], now: now, calendar: utc) == nil)
        #expect(Memory.pick([d(2028, 11, 30)], now: d(2028, 12, 31), calendar: utc) == nil)
    }
}

@Suite struct BetterTimeTests {
    let now = utc.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: 13))!
    func w(_ t: Double, rain: Double = 0) -> WeatherSnapshot { WeatherSnapshot(temperature: t, apparentTemperature: t, humidity: 0.5, windSpeed: 2, rainChance: rain, isRaining: rain > 0.9, uvIndex: 1, isDaylight: true) }
    func find(_ list: [WeatherSnapshot]) -> Date? { BetterTime.find(list.enumerated().map { (now + Double($0 + 1) * 3600, $1) }, breed: .find("beagle"), months: 40, now: now, calendar: utc) }

    @Test func waitsForTheHeatToPass() {
        #expect(find([w(31), w(30), w(28), w(24), w(23)]) == now + 4 * 3600)
        #expect(find([w(20, rain: 1), w(20), w(20, rain: 0.8), w(20), w(20)]) == now + 4 * 3600)
        #expect(find([w(31), w(31)]) == nil)
        #expect(find(Array(repeating: w(31), count: 8) + [w(22), w(22)]) == nil)
        #expect(BetterTime.name(now + 6 * 3600, calendar: utc) == "저녁 7시" && BetterTime.name(now - 3600, calendar: utc) == "낮 12시")
    }

    @Test func greetingNamesTheTime() {
        var c = Greeting.Context(dogName: "위스키", ownerCall: "")
        c.weather = w(20, rain: 1)
        c.suitability = Suitability(c.weather!, breed: .find("beagle"), months: 40)
        c.betterAt = now + 3 * 3600
        #expect(Greeting(c, now: now, calendar: utc).next == "오후 4시쯤이면 비가 그칠 것 같아요.")
        // 아직 오지 않는 비에는 그친다는 말을 하지 않는다.
        c.weather = w(20, rain: 0.7)
        c.suitability = Suitability(c.weather!, breed: .find("beagle"), months: 40)
        #expect(!Greeting(c, now: now, calendar: utc).next.contains("그칠"))
    }
}

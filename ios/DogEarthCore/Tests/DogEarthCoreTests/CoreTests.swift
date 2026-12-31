import Foundation
import Testing
@testable import DogEarthCore

let seoul = Coordinate(lat: 37.5926, lng: 127.0164)
let t0 = Date(timeIntervalSince1970: 1_798_000_000)
var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

func pt(_ s: Double, east: Double, acc: Double = 5) -> TrackPoint {
    TrackPoint(at: t0 + s, coordinate: seoul.moved(bearing: 90, meters: east), accuracy: acc)
}

func walk(_ events: [WalkEvent]) -> WalkState { WalkState(events: [.started(id: UUID(), at: t0, dogIDs: [])] + events)! }
func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

@Suite struct WalkTests {
    @Test func sumsDistanceAndTime() {
        let s = walk((0...60).map { .point(pt(Double($0) * 10, east: Double($0) * 12)) })
        #expect(near(s.distance, 720, 2))
        #expect(s.elapsed(at: t0 + 600) == 600)
        #expect(s.segments.count == 1)
    }

    @Test func pausedMovementIsNotCounted() {
        let s = walk([.point(pt(0, east: 0)), .point(pt(10, east: 12)), .paused(at: t0 + 20),
                      .point(pt(30, east: 300)), .resumed(at: t0 + 320), .point(pt(321, east: 900)), .point(pt(331, east: 912)), .ended(at: t0 + 400)])
        #expect(near(s.distance, 24, 1))
        #expect(s.elapsed(at: t0 + 9999) == 100)
        #expect(s.segments.count == 2)
    }

    @Test func staleFixAfterResumeIsIgnored() {
        let s = walk([.point(pt(0, east: 0)), .paused(at: t0 + 20), .resumed(at: t0 + 100), .point(pt(50, east: 300)), .point(pt(101, east: 310)), .point(pt(111, east: 320))])
        #expect(s.segments.count == 2)
        #expect(near(s.distance, 10, 1))
    }

    @Test func endingWhilePausedExcludesPause() {
        let s = walk([.paused(at: t0 + 60), .ended(at: t0 + 600)])
        #expect(s.elapsed(at: t0 + 700) == 60)
    }

    @Test func forgottenWalkCanEndWhereItStopped() {
        let moving = (0...10).map { WalkEvent.point(pt(Double($0) * 10, east: Double($0) * 12)) }
        let still = (1...300).map { WalkEvent.point(pt(100 + Double($0) * 10, east: $0 % 2 == 0 ? 120 : 122, acc: 8)) }
        let s = walk(moving + still + [.paused(at: t0 + 3500)])
        #expect(s.lastMovedAt == t0 + 100)
        var ended = s
        ended.apply(.ended(at: s.lastMovedAt!))
        #expect(ended.elapsed(at: t0 + 9999) == 100 && near(ended.distance, 120, 1))
    }

    @Test func standingStillDoesNotDrift() {
        let s = walk((0..<200).map { .point(pt(Double($0) * 5, east: $0 % 2 == 0 ? 0 : 3, acc: 8)) })
        #expect(s.distance == 0)
    }

    @Test func singleJumpIsDropped() {
        let s = walk([.point(pt(0, east: 0)), .point(pt(5, east: 10)), .point(pt(6, east: 800)), .point(pt(10, east: 20))])
        #expect(near(s.distance, 20, 1))
        #expect(s.segments.count == 1)
    }

    @Test func realRelocationStartsNewSegment() {
        let s = walk([.point(pt(0, east: 0)), .point(pt(5, east: 10)), .point(pt(6, east: 800)), .point(pt(11, east: 810)), .point(pt(16, east: 820)), .point(pt(21, east: 830))])
        #expect(s.segments.count == 2)
        #expect(near(s.distance, 40, 1))
    }

    @Test func longGapIsNotBridged() {
        let s = walk([.point(pt(0, east: 0)), .point(pt(5, east: 10)), .point(pt(900, east: 700)), .point(pt(910, east: 712))])
        #expect(s.segments.count == 2)
        #expect(near(s.distance, 22, 1))
    }

    @Test func badAccuracyIsIgnored() {
        #expect(walk([.point(pt(0, east: 0, acc: 100)), .point(pt(1, east: 0, acc: -1))]).segments.isEmpty)
    }

    @Test func marksCanBeUndone() {
        let m = WalkMark(kind: .poop, at: t0, coordinate: nil)
        #expect(walk([.marked(m)]).marks == [m])
        #expect(walk([.marked(m), .unmarked(id: m.id, at: t0)]).marks.isEmpty)
    }

    @Test func journalSurvivesTornWrite() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("walk.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let events: [WalkEvent] = [.started(id: UUID(), at: t0, dogIDs: [UUID()]), .point(pt(1, east: 0)), .point(pt(11, east: 12))]
        let j = WalkJournal(url: url)
        try j.begin(events[0])
        try j.append(events[1])
        try j.append(events[2])
        #expect(j.load() == events)

        // 앱이 쓰다가 꺼진 상황
        let h = try FileHandle(forWritingTo: url)
        try h.seekToEnd()
        try h.write(contentsOf: Data("{\"point\":{\"_0\":{\"at\"".utf8))
        try h.close()
        let again = WalkJournal(url: url)
        #expect(again.load() == events)
        try again.append(.paused(at: t0 + 20))
        #expect(again.load() == events + [.paused(at: t0 + 20)])
        try again.clear()
        #expect(again.load().isEmpty)
    }
}

@Suite struct GeoTests {
    @Test func knownDistance() {
        // 서울시청–부산시청 약 325km
        #expect(near(Coordinate(lat: 37.5663, lng: 126.9779).distance(to: Coordinate(lat: 35.1798, lng: 129.0750)), 325_000, 3_000))
    }

    @Test func movedRoundTrips() {
        for b in stride(from: 0.0, to: 360, by: 45) {
            let c = seoul.moved(bearing: b, meters: 200)
            #expect(near(seoul.distance(to: c), 200, 0.5))
            #expect(near(seoul.bearing(to: c), b, 0.5) || near(seoul.bearing(to: c), b + 360, 0.5))
        }
    }

    @Test func simplifyKeepsCorners() {
        let corner = seoul.moved(bearing: 90, meters: 100)
        let line = (0...10).map { seoul.moved(bearing: 90, meters: Double($0) * 10) } + (1...10).map { corner.moved(bearing: 0, meters: Double($0) * 10) }
        #expect(RouteShape.simplified(line, tolerance: 2).count == 3)
    }

    @Test func normalizedFitsAndCenters() {
        let p = RouteShape.normalized([[seoul, seoul.moved(bearing: 90, meters: 100)]])[0]
        #expect(near(p[0].x, 0, 1e-6) && near(p[1].x, 1, 1e-6) && near(p[0].y, 0.5, 1e-6))
        #expect(RouteShape.normalized([[seoul]]) == [[.init(x: 0.5, y: 0.5)]])
        #expect(RouteShape.normalized([]).isEmpty)
    }
}

@Suite struct GrowthTests {
    @Test func curveGrowsToAdult() {
        for size in DogSize.allCases {
            let v = (1...40).map { Growth.massRatio(months: Double($0), size: size) }
            #expect(zip(v, v.dropFirst()).allSatisfy { $0 <= $1 })
            #expect(v.last == 1)
        }
        #expect(Growth.massRatio(months: 6, size: .small) > Growth.massRatio(months: 6, size: .large))
    }

    @Test func recallWalksFromPuppyToNow() {
        #expect(Recall(currentMonths: 60, daysTogether: 0).months == 2)
        let all = (0...40).map { Recall(currentMonths: 60, daysTogether: $0).months }
        #expect(zip(all, all.dropFirst()).allSatisfy { $0 <= $1 })
        let r = Recall(currentMonths: 60, daysTogether: 27)
        #expect(r.stops == [2, 3, 4, 6, 9, 12, 18, 24, 36, 60])
        #expect(r.isFinished && r.months == 60 && r.progress == 1 && r.daysToNextStop == nil)
        #expect(Recall(currentMonths: 60, daysTogether: 26).daysToNextStop == 1)
        #expect(!Recall.isAvailable(months: 10, size: .small))
    }

    @Test func ageCountsMonths() {
        let b = utc.date(from: DateComponents(year: 2026, month: 1, day: 31))!
        #expect(Int(Age.months(from: b, to: utc.date(from: DateComponents(year: 2026, month: 12, day: 30))!, calendar: utc)) == 10)
        #expect(Age.months(from: b, to: b - 100, calendar: utc) == 0)
        #expect(Age.text(months: 13) == "13개월" && Age.text(months: 36.5) == "3살" && Age.text(months: 40) == "3살 4개월")
    }

    @Test func breedIDsAreUnique() { #expect(Set(Breed.all.map(\.id)).count == Breed.all.count) }
}

@Suite struct PrivacyTests {
    @Test func homeIsAlwaysHiddenWithinRadius() {
        for _ in 0..<200 {
            let z = HomeZone(home: seoul)
            #expect(z.center != z.home)
            for b in stride(from: 0.0, to: 360, by: 15) { #expect(z.hides(seoul.moved(bearing: b, meters: 200))) }
            #expect(!z.hides(seoul.moved(bearing: 0, meters: 401.5)))
        }
    }

    @Test func signalNeverCarriesHomeCoordinates() {
        let z = HomeZone(home: seoul)
        #expect(ShareSignal.make(pt(0, east: 150), home: z) == .heartbeat(at: t0))
        guard case .position = ShareSignal.make(pt(0, east: 600), home: z) else { Issue.record("집 밖에서는 좌표를 보내야 함"); return }
    }

    @Test func throttleHidesAtOnceAndKeepsAlive() {
        var t = ShareThrottle()
        let a = ShareSignal.position(seoul, at: t0), h = ShareSignal.heartbeat(at: t0)
        let sent = [(a, 0.0), (a, 30), (a, 60), (h, 61), (h, 100), (a, 65), (a, 72)].map { t.shouldSend($0.0, at: t0 + $0.1) }
        #expect(sent == [true, false, true, true, false, false, true])
    }

    /// 집 근처에 들어섰다는 신호를 못 보냈으면 1분을 기다리지 않고 곧 다시 보낸다.
    @Test func throttleRetriesAfterFailure() {
        var t = ShareThrottle()
        let h = ShareSignal.heartbeat(at: t0)
        #expect(t.shouldSend(.position(seoul, at: t0), at: t0) && t.shouldSend(h, at: t0 + 1))
        t.failed(at: t0 + 2)
        #expect(!t.shouldSend(h, at: t0 + 5) && t.shouldSend(h, at: t0 + 12) && !t.shouldSend(h, at: t0 + 20))
    }
}

@Suite struct DailyTests {
    func weather(_ t: Double, uv: Int = 2, rain: Bool = false) -> WeatherSnapshot {
        WeatherSnapshot(temperature: t, apparentTemperature: t, humidity: 0.5, windSpeed: 2, rainChance: 0, isRaining: rain, uvIndex: uv, isDaylight: true)
    }

    @Test func suitabilityDependsOnDog() {
        func level(_ t: Double, _ breed: String, months: Double = 40) -> Suitability.Level { Suitability(weather(t), breed: .find(breed), months: months).level }
        #expect(level(18, "beagle") == .good && level(27.5, "beagle") == .care && level(29, "beagle") == .avoid)
        #expect(level(27.5, "frenchie") == .avoid && level(27.5, "beagle", months: 3) == .avoid)
        #expect(level(3, "maltese") == .care && level(3, "lab") == .good && level(-3, "lab") == .care && level(-3, "husky") == .good)
        let hot = Suitability(weather(33, uv: 8, rain: true), breed: .find("lab"), months: 40)
        #expect(hot.reasons == [.heat, .hotGround, .rain])
    }

    @Test func monthGridHasEveryDay() {
        let g = MonthGrid(containing: utc.date(from: DateComponents(year: 2027, month: 2, day: 14))!, calendar: utc)
        #expect(g.weeks.flatMap { $0 }.compactMap { $0 }.count == 28)
        #expect(g.weeks.allSatisfy { $0.count == 7 })
        #expect(g.weeks[0].firstIndex { $0 != nil } == 1) // 2027-02-01은 월요일
    }

    @Test func ddayAndYearly() {
        let d = { (y: Int, m: Int, day: Int) in utc.date(from: DateComponents(year: y, month: m, day: day, hour: 15))! }
        #expect(DDay.days(until: d(2027, 1, 1), from: d(2026, 12, 29), calendar: utc) == 3)
        #expect(DDay.text(0) == "오늘" && DDay.text(3) == "D-3" && DDay.text(-3) == "D+3")
        #expect(DDay.nextYearly(d(2020, 12, 29), after: d(2026, 12, 29), calendar: utc) == d(2026, 12, 29))
        #expect(DDay.nextYearly(d(2020, 2, 29), after: d(2026, 12, 29), calendar: utc) == d(2027, 2, 28))
        #expect(DDay.nextYearly(d(2027, 5, 1), after: d(2026, 12, 29), calendar: utc) == d(2027, 5, 1))
    }

    @Test func josa() {
        #expect("위스키".with(.with) == "위스키와" && "보름".with(.subject) == "보름이" && "Max".with(.topic) == "Max는" && "콩2".with(.topic) == "콩2는")
    }

    @Test func formats() {
        #expect(Format.distanceText(999.6) == "1.00km" && Format.distanceText(420) == "420m")
        #expect(Format.clock(3725) == "1:02:05" && Format.clock(65) == "01:05")
        #expect(Format.duration(30) == "1분 미만" && Format.duration(3600) == "1시간" && Format.duration(3900) == "1시간 5분")
    }

    @Test func postcardIsStable() {
        var f = Postcard.Facts(walkID: UUID(), dogName: "위스키", startedAt: t0, distance: 1200, elapsed: 1500, walkNumber: 7)
        #expect(Postcard(f, calendar: utc) == Postcard(f, calendar: utc))
        f.walkNumber = 1
        #expect(Postcard(f, calendar: utc).title == "첫 산책")
        f.friendDogName = "보리"
        f.startedAt = utc.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 15))!
        #expect(Postcard(f, calendar: utc).body == "둘이 나란히 걸은 오후예요.")
    }

    @Test func gpxEscapes() { #expect(GPX.document(name: "A&B", segments: [[pt(0, east: 0)]]).contains("A&amp;B")) }
}

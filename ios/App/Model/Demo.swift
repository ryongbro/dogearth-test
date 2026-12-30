#if DEBUG
import DogEarthCore
import Foundation
import SwiftData

/// 화면 시험용 예시. 배포용 앱에는 들어가지 않는다. 위치는 서울숲 둘레이고 사람과 강아지는 지어낸 것이다.
enum Demo {
    static func model() -> AppModel {
        let args = ProcessInfo.processInfo.arguments
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        defaults.set("아빠", forKey: "ownerCall")
        let container = try! ModelContainer(for: DogEarthApp.schema, configurations: ModelConfiguration(schema: DogEarthApp.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        if !args.contains("-empty") { fill(context) }
        if args.contains("-farewell") { (try? context.fetch(FetchDescriptor<Dog>()))?.forEach { $0.farewellAt = .now - 86400 } }
        // 앞 시험에서 끝내지 않은 산책이 이어지지 않게 한다.
        let folder = URL.temporaryDirectory.appendingPathComponent("demo", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let recorder = WalkRecorder(journalURL: folder.appendingPathComponent("walk.jsonl"))
        let model = AppModel(container: container, preferences: Preferences(defaults: defaults, directory: .temporaryDirectory), sharing: SharingStore(service: DemoSharing()), recorder: recorder)
        let raining = args.contains("-rain")
        let snowing = args.contains("-snow")
        model.weather.useDemo(WeatherSnapshot(temperature: snowing ? -1 : 9, apparentTemperature: snowing ? -3 : 8, humidity: 0.5, windSpeed: 2, rainChance: raining ? 1 : 0, isRaining: raining, isSnowing: snowing, uvIndex: 2, isDaylight: true))
        return model
    }

    private static func fill(_ context: ModelContext) {
        let cal = Calendar.current, now = Date.now
        let dog = Dog(name: "위스키", breedID: "husky", birthday: cal.date(byAdding: .month, value: -52, to: now)!, isBirthdayEstimated: false, isMale: true, coatIndex: 1)
        dog.tailRest = Dog.lowTail
        dog.recallStartedAt = cal.date(byAdding: .day, value: -12, to: now)
        dog.createdAt = cal.date(byAdding: .day, value: -40, to: now)!
        context.insert(dog)
        let center = Coordinate(lat: 37.5444, lng: 127.0374)
        var number = 0
        for ago in [38, 36, 33, 31, 30, 27, 25, 24, 21, 19, 17, 16, 13, 11, 10, 8, 6, 5, 3, 2, 1] {
            number += 1
            let start = cal.date(bySettingHour: 18, minute: number * 7 % 60, second: 0, of: cal.date(byAdding: .day, value: -ago, to: now)!)!
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
            var s = WalkState(.started(id: id, at: start, dogIDs: [dog.id]))!
            let turns = 60 + number * 13 % 70
            for i in 0...turns {
                // 고리 모양에 굴곡을 더해 실제 산책처럼 보이게 한다.
                let a = Double(i) / Double(turns) * 2 * .pi, k = Double(number)
                let r = 160 + 60 * sin(a * 2 + k) + 35 * sin(a * 3 + k * 2.1) + Double(number % 5) * 25
                s.apply(.point(TrackPoint(at: start + Double(i) * 18, coordinate: center.moved(bearing: a * 180 / .pi + k * 40, meters: r), accuracy: 5)))
            }
            s.apply(.marked(WalkMark(kind: .pee, at: start + 200, coordinate: s.latest?.coordinate)))
            s.apply(.ended(at: start + Double(turns) * 18))
            context.insert(Walk(s, number: number, weather: nil))
        }
        context.insert(CareNote(kind: .weight, date: now - 86400 * 9, value: 24.3, dogID: dog.id))
        context.insert(CareNote(kind: .diary, date: now - 86400 * 4, text: "마당에서 눈을 처음 봤다.", dogID: dog.id))
        context.insert(SpecialDay(title: "처음 만난 날", date: cal.date(byAdding: .day, value: 23, to: now)!, isYearly: true, dogID: dog.id))
        try? context.save()
    }
}

/// 서버 없이 친구 화면을 확인하기 위한 가짜 응답.
actor DemoSharing: SharingService {
    private let bori = UUID(), kong = UUID()
    private var share: ActiveShare?
    private var consent = false
    private var cut: Set<UUID> = []

    func policies() -> Policies { Policies(terms: "demo", privacy: "demo", location: "demo", locationNotice: "demo") }
    func signIn(appleIDToken _: String, nonce _: String) {}
    func register(nickname _: String, policies _: Policies) throws -> Me { me() }
    func me() -> Me { Me(member: Member(id: UUID(), nickname: "위스키네", createdAt: .now), locationConsent: consent, dogs: [], share: share) }
    func updateNickname(_: String) -> Me { me() }
    func saveDog(_: PublicDog) {}
    func deleteDog(_: UUID) {}
    func setLocationConsent(_ agreed: Bool, policies _: Policies) -> Me {
        consent = agreed
        return me()
    }

    func friends() -> [Friend] {
        [
            Friend(id: bori, nickname: "보리네", since: .now - 86400 * 30, dogs: [PublicDog(id: UUID(), name: "보리", breed: "corgi", coat: "0", ageMonths: 38)], share: .init(id: UUID(), startedAt: .now - 600, expiresAt: .now + 3000)),
            Friend(id: kong, nickname: "콩이 언니", since: .now - 86400 * 12, dogs: [PublicDog(id: UUID(), name: "콩이", breed: "poodle", coat: "0", ageMonths: 20)]),
        ].filter { !cut.contains($0.id) }
    }

    func createInvite(_ kind: Invite.Kind) -> Invite { Invite(token: "demo-token", kind: kind, expiresAt: .now + 600) }
    func previewInvite(token _: String) -> InvitePreview { InvitePreview(nickname: "두부네", dogs: [], expiresAt: .now + 600) }
    func acceptInvite(token _: String) -> Friend { friends()[0] }
    func removeFriend(_ id: UUID) { cut.insert(id) }
    func block(_ id: UUID) { cut.insert(id) }
    func unblock(_ id: UUID) { cut.remove(id) }
    func blocked() -> [BlockedMember] { cut.map { BlockedMember(id: $0, nickname: "보리네", blockedAt: .now) } }
    func report(_: UUID, reason _: ReportReason, detail _: String) {}
    func startShare(viewers: [UUID], mode: ActiveShare.Mode) -> ActiveShare {
        let s = ActiveShare(id: UUID(), mode: mode, startedAt: .now, expiresAt: .now + 3600, viewers: viewers)
        share = s
        return s
    }

    func send(_: ShareSignal, accuracy _: Double?, share _: UUID) -> Date { .now + 3600 }
    func stopShare() { share = nil }
    func friendLocations() -> [FriendLocation] {
        [FriendLocation(friendId: bori, shareId: UUID(), expiresAt: .now + 3000, position: SharedPosition(lat: 37.5450, lng: 127.0390, accuracy: 8, recordedAt: .now))].filter { !cut.contains($0.friendId) }
    }

    func locationViews(days _: Int) -> [LocationView] { [LocationView(viewerId: bori, nickname: "보리네", shareId: UUID(), firstViewedAt: .now - 7200, lastViewedAt: .now - 5400, count: 12)] }
    func exportData() -> Data { Data("{}".utf8) }
    func deleteAccount(authorizationCode _: String?) -> Bool { true }
}
#endif

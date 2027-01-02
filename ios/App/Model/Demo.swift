#if DEBUG
import DogEarthCore
import Foundation
import SwiftData
import SwiftUI

/// 화면 시험용 예시. 배포용 앱에는 들어가지 않는다. 위치는 서울숲 둘레이고 사람과 강아지는 지어낸 것이다.
enum Demo {
    /// 산책을 끝낼 때와 처음 다시 저장할 때 저장 공간이 모자란 것처럼 실패한다.
    private static var savesToFail = ProcessInfo.processInfo.arguments.contains("-full-disk") ? 2 : 0
    static func failSaveIfAsked() throws {
        guard savesToFail > 0 else { return }
        savesToFail -= 1
        throw CocoaError(.fileWriteOutOfSpace)
    }

    static func model() -> AppModel {
        let args = ProcessInfo.processInfo.arguments
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        defaults.set("아빠", forKey: "ownerCall")
        // 3년 치 기록은 실제처럼 파일에 두고 잰다. 처음 한 번 만들어 두고 다시 켤 때 읽는다.
        let heavy = URL.temporaryDirectory.appendingPathComponent("heavy.store")
        let isHeavy = args.contains("-heavy"), isFilled = isHeavy && FileManager.default.fileExists(atPath: heavy.path)
        let config = isHeavy ? ModelConfiguration(schema: DogEarthApp.schema, url: heavy, cloudKitDatabase: .none)
            : ModelConfiguration(schema: DogEarthApp.schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try! ModelContainer(for: DogEarthApp.schema, configurations: config)
        let context = container.mainContext
        if !args.contains("-empty"), !isFilled { fill(context, days: isHeavy ? Array((1...1000).reversed()) : [38, 36, 33, 31, 30, 27, 25, 24, 21, 19, 17, 16, 13, 11, 10, 8, 6, 5, 3, 2, 1]) }
        if args.contains("-farewell") { (try? context.fetch(FetchDescriptor<Dog>()))?.forEach { $0.farewellAt = .now - 86400 } }
        // 앞 시험에서 끝내지 않은 산책이 이어지지 않게 한다.
        let folder = URL.temporaryDirectory.appendingPathComponent("demo", isDirectory: true)
        if !args.contains("-keep") { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("walk.jsonl")
        if args.contains("-stale") {
            // 두 시간 전에 끊긴 산책.
            let start = Date.now - 7200, journal = WalkJournal(url: file)
            let dogs = ((try? context.fetch(FetchDescriptor<Dog>())) ?? []).map(\.id)
            try? journal.begin(.started(id: UUID(), at: start, dogIDs: dogs))
            for i in 0..<60 { try? journal.append(.point(TrackPoint(at: start + Double(i) * 10, coordinate: Coordinate(lat: 37.5444, lng: 127.0374).moved(bearing: Double(i) * 3, meters: 200), accuracy: 5))) }
        }
        let recorder = WalkRecorder(journalURL: file)
        let model = AppModel(container: container, preferences: Preferences(defaults: defaults, directory: .temporaryDirectory), sharing: SharingStore(service: DemoSharing()), recorder: recorder)
        let raining = args.contains("-rain")
        let snowing = args.contains("-snow")
        func weather(_ raining: Bool) -> WeatherSnapshot {
            WeatherSnapshot(temperature: snowing ? -1 : 9, apparentTemperature: snowing ? -3 : 8, humidity: 0.5, windSpeed: 2, rainChance: raining ? 1 : 0, isRaining: raining, isSnowing: snowing, uvIndex: 2, isDaylight: true)
        }
        model.weather.useDemo(weather(raining), later: weather(false))
        return model
    }

    private static func fill(_ context: ModelContext, days: [Int]) {
        let cal = Calendar.current, now = Date.now
        let dog = Dog(name: "위스키", breedID: "husky", birthday: cal.date(byAdding: .month, value: -52, to: now)!, isBirthdayEstimated: false, isMale: true, coatIndex: 1)
        dog.tailRest = Dog.lowTail
        dog.recallStartedAt = cal.date(byAdding: .day, value: -12, to: now)
        dog.createdAt = cal.date(byAdding: .day, value: -40, to: now)!
        context.insert(dog)
        // 둘이 함께 사는 집.
        var second: Dog?
        if ProcessInfo.processInfo.arguments.contains("-two") {
            let d = Dog(name: "두부", breedID: "maltese", birthday: cal.date(byAdding: .month, value: -14, to: now)!, isBirthdayEstimated: true, isMale: false, coatIndex: 0)
            d.createdAt = cal.date(byAdding: .day, value: -30, to: now)!
            context.insert(d)
            second = d
        }
        let center = Coordinate(lat: 37.5444, lng: 127.0374)
        var number = 0
        for ago in days {
            number += 1
            let start = cal.date(bySettingHour: 18, minute: number * 7 % 60, second: 0, of: cal.date(byAdding: .day, value: -ago, to: now)!)!
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", number))!
            var s = WalkState(.started(id: id, at: start, dogIDs: number % 2 == 0 ? [dog.id, second?.id].compactMap { $0 } : [dog.id]))!
            let turns = 60 + number * 13 % 70
            for i in 0...turns {
                // 고리 모양에 굴곡을 더해 실제 산책처럼 보이게 한다.
                let a = Double(i) / Double(turns) * 2 * .pi, k = Double(number)
                let r = 160 + 60 * sin(a * 2 + k) + 35 * sin(a * 3 + k * 2.1) + Double(number % 5) * 25
                s.apply(.point(TrackPoint(at: start + Double(i) * 18, coordinate: center.moved(bearing: a * 180 / .pi + k * 40, meters: r), accuracy: 5)))
            }
            s.apply(.marked(WalkMark(kind: .pee, at: start + 200, coordinate: s.latest?.coordinate)))
            s.apply(.ended(at: start + Double(turns) * 18))
            let walk = Walk(s, number: number, weather: nil)
            context.insert(walk)
            if number % 3 == 2 { context.insert(Photo(data: picture(number), takenAt: start, walk: walk)) }
        }
        for (ago, kg) in [(96.0, 23.4), (64, 23.9), (33, 24.5), (9, 24.3)] { context.insert(CareNote(kind: .weight, date: now - 86400 * ago, value: kg, dogID: dog.id)) }
        context.insert(CareNote(kind: .diary, date: now - 86400 * 4, text: "마당에서 눈을 처음 봤다.", dogID: dog.id))
        context.insert(SpecialDay(title: "처음 만난 날", date: cal.date(byAdding: .day, value: 23, to: now)!, isYearly: true, dogID: dog.id))
        try? context.save()
    }
}

extension Demo {
    /// 사진 칸을 확인하기 위한 풍경 그림.
    private static func picture(_ n: Int) -> Data {
        let size = CGSize(width: 900, height: 1200), hue = Double(n % 7) * 0.03
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { c in
            for (i, y) in [0, 640, 780, 960].enumerated() {
                UIColor(hue: (i == 0 ? 0.08 : 0.4) + hue, saturation: 0.18 + Double(i) * 0.1, brightness: 0.86 - Double(i) * 0.17, alpha: 1).setFill()
                if i == 0 { c.fill(CGRect(origin: .zero, size: size)) } else { c.cgContext.fillEllipse(in: CGRect(x: -500 + (n * 97 + i * 260) % 500, y: y, width: 1900, height: 1400)) }
            }
        }
    }
}

/// 화면이 가장 오래 멈춘 시간을 잰다. 누르면 그때까지의 값을 보여 주고 새로 잰다. 스스로 화면을 바꾸지 않아 시험을 늦추지 않는다.
struct HangMeter: View {
    private final class Clock: NSObject {
        var worst = 0.0
        private var last: CFTimeInterval?
        override init() {
            super.init()
            CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
        }

        @objc func tick(_ l: CADisplayLink) {
            let now = CACurrentMediaTime()
            if let last { worst = max(worst, now - last) }
            last = now
        }
    }

    @State private var clock = Clock()
    @State private var shown = 0

    var body: some View {
        Button("멈춤 \(shown)") {
            shown = Int(clock.worst * 1000)
            clock.worst = 0
        }
        .font(.caption2)
        .accessibilityIdentifier("hang")
    }
}

/// 서버 없이 친구 화면을 확인하기 위한 가짜 응답.
actor DemoSharing: SharingService {
    private let bori = UUID(), kong = UUID()
    private var share: ActiveShare?
    private var consent = false
    private var cut: Set<UUID> = []
    /// 공유를 끄라는 말만 서버에 닿지 않는 때. 앱을 다시 켜도 서버에는 공유가 남아 있다.
    private let isStopLost = ProcessInfo.processInfo.arguments.contains("-stop-lost")
    private static let kept = URL.temporaryDirectory.appendingPathComponent("demo-share.json")

    init() {
        guard isStopLost else { return }
        consent = true
        if ProcessInfo.processInfo.arguments.contains("-keep") { share = (try? Data(contentsOf: Self.kept)).flatMap { try? JSONDecoder().decode(ActiveShare.self, from: $0) } }
    }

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
        if isStopLost { try? JSONEncoder().encode(s).write(to: Self.kept) }
        return s
    }

    func send(_: ShareSignal, accuracy _: Double?, share _: UUID) -> Date { .now + 3600 }
    func stopShare() throws {
        if isStopLost { throw SharingError.offline }
        share = nil
    }
    func friendLocations() -> [FriendLocation] {
        [FriendLocation(friendId: bori, shareId: UUID(), expiresAt: .now + 3000, position: SharedPosition(lat: 37.5450, lng: 127.0390, accuracy: 8, recordedAt: .now))].filter { !cut.contains($0.friendId) }
    }

    func locationViews(days _: Int) -> [LocationView] { [LocationView(viewerId: bori, nickname: "보리네", shareId: UUID(), firstViewedAt: .now - 7200, lastViewedAt: .now - 5400, count: 12)] }
    func exportData() -> Data { Data("{}".utf8) }
    func deleteAccount(authorizationCode _: String?) -> Bool { true }
}
#endif

import AuthenticationServices
import CryptoKit
import DogEarthCore
import Foundation
import Observation
import Security

/// 친구와 위치 공유의 현재 상태. 서버 주소가 없으면 `isAvailable`이 거짓이고 화면은 준비 중이라고 알린다.
@Observable final class SharingStore {
    /// `connecting`과 `offline`은 로그인은 되어 있지만 아직 서버에 닿지 못한 때다.
    enum Phase: Hashable { case unavailable, signedOut, connecting, offline, needsRegistration, ready }

    private(set) var phase: Phase
    private(set) var me: Me?
    private(set) var friends: [Friend] = []
    private(set) var share: ActiveShare? { didSet { onShareChange?(share != nil) } }
    private(set) var locations: [UUID: FriendLocation] = [:]
    var error: SharingError?
    /// 초대 링크로 앱을 열었을 때의 토큰.
    var pendingInvite: String?

    @ObservationIgnored var onShareChange: ((Bool) -> Void)?
    @ObservationIgnored var homeZone: () -> HomeZone? = { nil }
    @ObservationIgnored private(set) var service: (any SharingService)?
    @ObservationIgnored private var throttle = ShareThrottle()
    @ObservationIgnored private var lastPoint: TrackPoint?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var nonce = ""
    @ObservationIgnored private var isSending = false
    @ObservationIgnored private var isStopping = false
    /// 마지막으로 끈 공유. 끄라는 말이 서버에 닿기 전에 앱이 다시 켜져도 되살아나지 않게 기기에 남긴다.
    @ObservationIgnored private var stoppedShare: UUID? {
        get { UserDefaults.standard.string(forKey: "stoppedShare").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "stoppedShare") }
    }

    init(service: (any SharingService)? = SharingStore.configuredService()) {
        self.service = service
        phase = service == nil ? .unavailable : TokenVault.load() == nil ? .signedOut : .connecting
    }

    static func configuredService() -> (any SharingService)? {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let url = (info["SharingServerURL"] as? String).flatMap(URL.init(string:)), url.scheme != nil,
              let key = info["SharingServerKey"] as? String, !key.isEmpty else { return nil }
        return SupabaseSharing(base: url, key: key, tokens: TokenVault.load(), transport: { r in
            let (data, response) = try await URLSession.shared.data(for: r)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }, save: { TokenVault.save($0) })
    }

    // MARK: 로그인과 가입

    func load() async {
        guard let service, phase != .unavailable else { return }
        do {
            apply(try await service.me())
            if phase == .ready { friends = try await service.friends() }
        } catch let e as SharingError {
            // 앱을 열 때마다 부르므로 연결이 없다고 알림창을 띄우지 않는다.
            if e == .unauthorized { phase = .signedOut } else if phase != .ready { phase = .offline }
        } catch {}
    }

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        nonce = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        // 이메일과 이름은 쓰지 않으므로 요청하지 않는다.
        request.requestedScopes = []
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func finishSignIn(_ result: Result<ASAuthorization, any Error>) async {
        guard let service else { return }
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { error = SharingError(code: "apple", hint: "애플 로그인을 마치지 못했어요. 다시 시도해 주세요.") }
        case .success(let auth):
            guard let data = (auth.credential as? ASAuthorizationAppleIDCredential)?.identityToken, let token = String(data: data, encoding: .utf8) else {
                error = .unexpected
                return
            }
            if await attempt({ try await service.signIn(appleIDToken: token, nonce: self.nonce) }) {
                phase = .connecting
                await load()
            }
        }
    }

    func register(nickname: String, dogs: [PublicDog]) async {
        guard let service else { return }
        await attempt {
            let policies = try await service.policies()
            self.apply(try await service.register(nickname: nickname, policies: policies))
            for d in dogs { try await service.saveDog(d) }
        }
    }

    /// 강아지 정보를 고치거나 달이 바뀌면 친구가 보는 정보도 맞춘다. 실패하면 다음에 앱을 열 때 다시 맞춘다.
    func syncDogs(_ dogs: [PublicDog]) async {
        guard let service, phase == .ready, let known = me?.dogs, known != dogs else { return }
        do {
            for d in dogs where !known.contains(d) { try await service.saveDog(d) }
            for d in known where !dogs.contains(where: { $0.id == d.id }) { try await service.deleteDog(d.id) }
            me?.dogs = dogs
        } catch {}
    }

    /// 서버가 다듬은 이름을 그대로 보여 준다.
    func rename(_ nickname: String) async { await attempt { if let service = self.service { self.apply(try await service.updateNickname(nickname)) } } }

    private func apply(_ me: Me) {
        self.me = me
        phase = me.member == nil ? .needsRegistration : .ready
        if let s = me.share, s.id == stoppedShare {
            share = nil
            Task { await sendStop() }
        } else { share = me.share }
    }

    // MARK: 친구

    func reloadFriends() async {
        guard let service, phase == .ready else { return }
        await attempt { self.friends = try await service.friends() }
    }

    func invite(_ kind: Invite.Kind) async -> Invite? { await value { try await $0.createInvite(kind) } }
    func preview(_ token: String) async -> InvitePreview? { await value { try await $0.previewInvite(token: token) } }

    func accept(_ token: String) async -> Bool {
        guard await value({ try await $0.acceptInvite(token: token) }) != nil else { return false }
        await reloadFriends()
        return true
    }

    func remove(_ id: UUID) async { await cut(id) { try await $0.removeFriend(id) } }
    func block(_ id: UUID) async { await cut(id) { try await $0.block(id) } }

    /// 관계를 끊으면 응답을 기다리지 않고 화면에서 먼저 지운다. 실패하면 다시 불러와 되돌린다.
    private func cut(_ id: UUID, _ work: (any SharingService) async throws -> Void) async {
        guard let service else { return }
        friends.removeAll { $0.id == id }
        locations[id] = nil
        if await attempt({ try await work(service) }), share?.viewers.contains(id) == true {
            share?.viewers.removeAll { $0 == id }
            if share?.viewers.isEmpty == true { await stopSharing() }
        }
        await reloadFriends()
    }

    // MARK: 위치 공유

    func giveLocationConsent(_ agreed: Bool) async -> Bool {
        await value { s in
            let me = try await s.setLocationConsent(agreed, policies: try await s.policies())
            self.apply(me)
            return me
        } != nil
    }

    func startSharing(viewers: [UUID], mode: ActiveShare.Mode) async -> Bool {
        guard let s = await value({ try await $0.startShare(viewers: viewers, mode: mode) }) else { return false }
        share = s
        throttle = ShareThrottle()
        if let p = lastPoint { deliver(p) }
        keepAlive()
        return true
    }

    /// 화면에서는 바로 끈 것으로 보인다. 연결이 없어 서버에 못 알렸으면 될 때까지 다시 보낸다.
    func stopSharing() async {
        guard let share else { return }
        stoppedShare = share.id
        self.share = nil
        heartbeat?.cancel()
        heartbeat = nil
        await sendStop()
    }

    private func sendStop() async {
        guard let service, !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        for wait in [0.0, 2, 5, 15, 30, 60, 120, 300] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            // 그사이 새로 공유를 시작했으면 그 공유까지 끄지 않는다.
            if share != nil { return }
            do {
                try await service.stopShare()
                return
            } catch let e as SharingError where e == .unauthorized { return } catch {}
        }
        error = SharingError(code: "stop", hint: "서버에 공유 종료를 알리지 못했어요. 새 위치는 보내지 않고, 10분 안에 저절로 끝나요.")
    }

    func walkMoved(_ p: TrackPoint) {
        lastPoint = p
        if share != nil { deliver(p) }
    }

    func walkEnded() async {
        lastPoint = nil
        await stopSharing()
    }

    private func deliver(_ p: TrackPoint, at now: Date = .now) {
        guard let service, let share else { return }
        guard now < share.expiresAt else {
            self.share = nil
            heartbeat?.cancel()
            heartbeat = nil
            return
        }
        let signal = ShareSignal.make(p, home: homeZone())
        // 한 번에 하나만 보낸다. 늦게 도착한 옛 위치가 새 신호를 덮지 않게 한다.
        guard !isSending, throttle.shouldSend(signal, at: now) else { return }
        isSending = true
        Task {
            do {
                let until = try await service.send(signal, accuracy: p.accuracy, share: share.id)
                if self.share?.id == share.id { self.share?.expiresAt = until }
            } catch {
                if (error as? SharingError)?.code != "share_ended" { throttle.failed(at: .now) } else if self.share?.id == share.id {
                    self.share = nil
                    heartbeat?.cancel()
                    heartbeat = nil
                }
            }
            isSending = false
            if let latest = lastPoint, latest != p || self.share?.id != share.id { deliver(latest) }
        }
    }

    /// 앱이 꺼졌다 켜진 뒤 서버에 공유가 남아 있을 때. 걷는 중이면 이어 가고, 산책이 끝났으면 끈다.
    func settle(isWalking: Bool) async {
        guard share != nil else { return }
        if !isWalking { await stopSharing() } else if heartbeat == nil { keepAlive() }
    }

    /// 가만히 서 있어도 공유가 끊기지 않게 한다.
    private func keepAlive() {
        heartbeat?.cancel()
        heartbeat = nil
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, !Task.isCancelled, self.share != nil else { return }
                if let p = self.lastPoint { self.deliver(p) }
            }
        }
    }

    /// 친구 지도가 보이는 동안만 부른다. 부를 때마다 상대에게 열람 기록이 남는다.
    func watchFriends() async {
        guard let service else { return }
        while !Task.isCancelled {
            if let found = try? await service.friendLocations() { locations = Dictionary(found.map { ($0.friendId, $0) }, uniquingKeysWith: { $1 }) }
            // 연결이 끊긴 동안에도 끝난 공유의 위치는 지도에 남기지 않는다.
            locations = locations.filter { $0.value.expiresAt > .now }
            try? await Task.sleep(for: .seconds(10))
        }
        locations = [:]
    }

    // MARK: 그 밖

    func value<T>(_ work: (any SharingService) async throws -> T) async -> T? {
        guard let service else { return nil }
        do { return try await work(service) } catch let e as SharingError { error = e } catch { self.error = .unexpected }
        return nil
    }

    func deleteAccount(code: String?) async -> Bool? {
        let revoked = await value { try await $0.deleteAccount(authorizationCode: code) }
        if revoked != nil {
            share = nil
            me = nil
            friends = []
            phase = .signedOut
        }
        return revoked
    }

    @discardableResult private func attempt(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            return true
        } catch let e as SharingError { error = e } catch { self.error = .unexpected }
        return false
    }
}

/// 로그인 토큰은 이 기기의 키체인에만 둔다.
nonisolated enum TokenVault {
    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "kr.dogearth.sharing", kSecAttrAccount as String: "tokens"] }

    static func load() -> AuthTokens? {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(AuthTokens.self, from: d)
    }

    static func save(_ t: AuthTokens?) {
        SecItemDelete(query as CFDictionary)
        guard let t, let d = try? JSONEncoder().encode(t) else { return }
        var q = query
        q[kSecValueData as String] = d
        // 화면이 잠긴 산책 중에도 위치를 보내야 한다.
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

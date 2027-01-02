import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// server/API.md와 짝을 이룬다. 문서가 바뀌면 이 파일도 함께 고친다.

public struct PublicDog: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var breed: String
    public var coat: String
    public var outfit: [String: String]
    public var ageMonths: Int

    public init(id: UUID, name: String, breed: String, coat: String, outfit: [String: String] = [:], ageMonths: Int) {
        self.id = id
        self.name = name
        self.breed = breed
        self.coat = coat
        self.outfit = outfit
        self.ageMonths = ageMonths
    }
}

public struct Member: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var nickname: String
    public var createdAt: Date

    public init(id: UUID, nickname: String, createdAt: Date) {
        self.id = id
        self.nickname = nickname
        self.createdAt = createdAt
    }
}

public struct ActiveShare: Codable, Hashable, Sendable, Identifiable {
    public enum Mode: String, Codable, Sendable { case walk, hour }
    public var id: UUID
    public var mode: Mode
    public var startedAt: Date
    public var expiresAt: Date
    public var viewers: [UUID]

    public init(id: UUID, mode: Mode, startedAt: Date, expiresAt: Date, viewers: [UUID]) {
        self.id = id
        self.mode = mode
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.viewers = viewers
    }
}

public struct Me: Codable, Hashable, Sendable {
    public var member: Member?
    public var locationConsent: Bool
    public var dogs: [PublicDog]
    public var share: ActiveShare?

    public init(member: Member?, locationConsent: Bool, dogs: [PublicDog], share: ActiveShare?) {
        self.member = member
        self.locationConsent = locationConsent
        self.dogs = dogs
        self.share = share
    }
}

public struct Friend: Codable, Hashable, Sendable, Identifiable {
    public struct IncomingShare: Codable, Hashable, Sendable {
        public var id: UUID
        public var startedAt: Date
        public var expiresAt: Date

        public init(id: UUID, startedAt: Date, expiresAt: Date) {
            self.id = id
            self.startedAt = startedAt
            self.expiresAt = expiresAt
        }
    }

    public var id: UUID
    public var nickname: String
    public var since: Date
    public var dogs: [PublicDog]
    /// 이 친구가 지금 나에게 공유 중일 때만 있다.
    public var share: IncomingShare?

    public init(id: UUID, nickname: String, since: Date, dogs: [PublicDog], share: IncomingShare? = nil) {
        self.id = id
        self.nickname = nickname
        self.since = since
        self.dogs = dogs
        self.share = share
    }
}

public struct Invite: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case qr, link }
    public var token: String
    public var kind: Kind
    public var expiresAt: Date

    public init(token: String, kind: Kind, expiresAt: Date) {
        self.token = token
        self.kind = kind
        self.expiresAt = expiresAt
    }

    /// QR과 초대 링크에 담는 주소.
    public var url: URL { URL(string: "dogearth://invite/\(token)")! }

    /// 초대 주소에서 토큰만 꺼낸다. 다른 QR을 읽었을 때는 nil이다.
    public static func token(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "dogearth", url.host == "invite", url.pathComponents.count == 2 else { return nil }
        let t = url.pathComponents[1]
        let ok = !t.isEmpty && t.count <= 200 && t.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "-_").union(.alphanumerics).contains($0) && $0.isASCII }
        return ok ? t : nil
    }
}

public struct InvitePreview: Codable, Hashable, Sendable {
    public var nickname: String
    public var dogs: [PublicDog]
    public var expiresAt: Date

    public init(nickname: String, dogs: [PublicDog], expiresAt: Date) {
        self.nickname = nickname
        self.dogs = dogs
        self.expiresAt = expiresAt
    }
}

public struct SharedPosition: Codable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double
    public var accuracy: Double?
    public var recordedAt: Date

    public init(lat: Double, lng: Double, accuracy: Double?, recordedAt: Date) {
        self.lat = lat
        self.lng = lng
        self.accuracy = accuracy
        self.recordedAt = recordedAt
    }

    public var coordinate: Coordinate { Coordinate(lat: lat, lng: lng) }
}

public struct FriendLocation: Codable, Hashable, Sendable {
    public var friendId: UUID
    public var shareId: UUID
    public var expiresAt: Date
    /// 비어 있으면 숨김 중이다. 집 근처라는 뜻이므로 이유를 화면에 쓰지 않는다.
    public var position: SharedPosition?

    public init(friendId: UUID, shareId: UUID, expiresAt: Date, position: SharedPosition?) {
        self.friendId = friendId
        self.shareId = shareId
        self.expiresAt = expiresAt
        self.position = position
    }
}

public struct LocationView: Codable, Hashable, Sendable {
    public var viewerId: UUID
    public var nickname: String
    public var shareId: UUID
    public var firstViewedAt: Date
    public var lastViewedAt: Date
    public var count: Int

    public init(viewerId: UUID, nickname: String, shareId: UUID, firstViewedAt: Date, lastViewedAt: Date, count: Int) {
        self.viewerId = viewerId
        self.nickname = nickname
        self.shareId = shareId
        self.firstViewedAt = firstViewedAt
        self.lastViewedAt = lastViewedAt
        self.count = count
    }
}

public struct BlockedMember: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var nickname: String
    public var blockedAt: Date

    public init(id: UUID, nickname: String, blockedAt: Date) {
        self.id = id
        self.nickname = nickname
        self.blockedAt = blockedAt
    }
}

public struct Policies: Codable, Hashable, Sendable {
    public var terms: String
    public var privacy: String
    public var location: String
    public var locationNotice: String

    public init(terms: String, privacy: String, location: String, locationNotice: String) {
        self.terms = terms
        self.privacy = privacy
        self.location = location
        self.locationNotice = locationNotice
    }
}

public enum ReportReason: String, CaseIterable, Sendable {
    case harassment, unwantedTracking = "unwanted_tracking", impersonation, other

    public var title: String {
        switch self {
        case .harassment: "괴롭히거나 불쾌하게 해요"
        case .unwantedTracking: "내 위치를 원하지 않게 확인해요"
        case .impersonation: "다른 사람인 척해요"
        case .other: "다른 이유가 있어요"
        }
    }
}

public struct SharingError: Error, Hashable, Sendable {
    /// API.md의 message 값. 앱이 스스로 만든 것은 offline, unauthorized, unexpected다.
    public var code: String
    /// 화면에 그대로 보여 줄 수 있는 문장.
    public var hint: String

    public init(code: String, hint: String) {
        self.code = code
        self.hint = hint
    }

    public static let offline = SharingError(code: "offline", hint: "인터넷에 연결되지 않았어요. 연결을 확인하고 다시 시도해 주세요.")
    public static let unauthorized = SharingError(code: "unauthorized", hint: "로그인이 끝났어요. 다시 로그인해 주세요.")
    public static let unexpected = SharingError(code: "unexpected", hint: "서버 응답을 읽지 못했어요. 잠시 뒤 다시 시도해 주세요.")
}

public struct AuthTokens: Codable, Hashable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }
}

/// 친구와 위치 공유 서버를 부른다. 화면은 이 프로토콜만 안다.
public protocol SharingService: Sendable {
    func policies() async throws -> Policies
    func signIn(appleIDToken: String, nonce: String) async throws
    func register(nickname: String, policies: Policies) async throws -> Me
    func me() async throws -> Me
    func updateNickname(_ nickname: String) async throws -> Me
    func saveDog(_ dog: PublicDog) async throws
    func deleteDog(_ id: UUID) async throws
    func setLocationConsent(_ agreed: Bool, policies: Policies) async throws -> Me
    func friends() async throws -> [Friend]
    func createInvite(_ kind: Invite.Kind) async throws -> Invite
    func previewInvite(token: String) async throws -> InvitePreview
    func acceptInvite(token: String) async throws -> Friend
    func removeFriend(_ id: UUID) async throws
    func block(_ id: UUID) async throws
    func unblock(_ id: UUID) async throws
    func blocked() async throws -> [BlockedMember]
    func report(_ id: UUID, reason: ReportReason, detail: String) async throws
    func startShare(viewers: [UUID], mode: ActiveShare.Mode) async throws -> ActiveShare
    /// 공유가 끝나는 시각을 돌려준다.
    func send(_ signal: ShareSignal, accuracy: Double?, share: UUID) async throws -> Date
    func stopShare() async throws
    func friendLocations() async throws -> [FriendLocation]
    func locationViews(days: Int) async throws -> [LocationView]
    func exportData() async throws -> Data
    /// 애플 로그인 연결까지 끊었으면 true.
    func deleteAccount(authorizationCode: String?) async throws -> Bool
}

public actor SupabaseSharing: SharingService {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let base: URL
    private let key: String
    private let transport: Transport
    private let save: @Sendable (AuthTokens?) -> Void
    private let now: @Sendable () -> Date
    private var tokens: AuthTokens?
    private var refreshing: Task<AuthTokens, Error>?

    /// save는 토큰이 바뀔 때마다 불린다. 앱은 키체인에 저장한다.
    public init(base: URL, key: String, tokens: AuthTokens?, transport: @escaping Transport,
                now: @escaping @Sendable () -> Date = { Date() }, save: @escaping @Sendable (AuthTokens?) -> Void) {
        self.base = base
        self.key = key
        self.tokens = tokens
        self.transport = transport
        self.now = now
        self.save = save
    }

    // MARK: 로그인

    private struct TokenResponse: Decodable {
        var accessToken: String
        var refreshToken: String
        var expiresIn: Double
    }

    public func signIn(appleIDToken: String, nonce: String) async throws {
        let body: [String: Any] = ["provider": "apple", "id_token": appleIDToken, "nonce": nonce]
        store(try await grant("id_token", body))
    }

    private func grant(_ type: String, _ body: [String: Any]) async throws -> AuthTokens {
        let (data, status) = try await perform("auth/v1/token", query: "grant_type=\(type)", body: body, token: nil)
        guard status == 200 else { throw (400..<500).contains(status) ? SharingError.unauthorized : .unexpected }
        let r: TokenResponse = try Self.decode(data)
        return AuthTokens(accessToken: r.accessToken, refreshToken: r.refreshToken, expiresAt: now().addingTimeInterval(r.expiresIn))
    }

    private func store(_ t: AuthTokens?) {
        tokens = t
        save(t)
    }

    /// 여러 요청이 동시에 와도 갱신은 한 번만 한다. 갱신 토큰은 한 번 쓰면 바뀌기 때문이다.
    private func refresh() async throws -> AuthTokens {
        if let refreshing { return try await refreshing.value }
        guard let tokens else { throw SharingError.unauthorized }
        let task = Task { try await self.grant("refresh_token", ["refresh_token": tokens.refreshToken]) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let fresh = try await task.value
            store(fresh)
            return fresh
        } catch let error as SharingError {
            // 연결이 끊긴 것과 로그인이 끝난 것을 구분한다. 전자에서는 토큰을 지우지 않는다.
            if error == .unauthorized { store(nil) }
            throw error
        }
    }

    // MARK: 요청

    private func perform(_ path: String, query: String? = nil, body: Any, token: String?) async throws -> (Data, Int) {
        var url = base.appendingPathComponent(path)
        if let query { url = URL(string: url.absoluteString + "?" + query) ?? url }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 15
        r.setValue(key, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        do { return try await transport(r) } catch { throw SharingError.offline }
    }

    private func call(_ path: String, _ body: [String: Any]) async throws -> Data {
        guard var token = tokens else { throw SharingError.unauthorized }
        if token.expiresAt.timeIntervalSince(now()) < 60 { token = try await refresh() }
        var (data, status) = try await perform(path, body: body, token: token.accessToken)
        if status == 401 {
            token = try await refresh()
            (data, status) = try await perform(path, body: body, token: token.accessToken)
        }
        guard status == 200 else {
            struct Failure: Decodable { var message: String?; var hint: String? }
            guard let f: Failure = try? Self.decode(data), let code = f.message else { throw SharingError.unexpected }
            throw SharingError(code: code, hint: f.hint ?? SharingError.unexpected.hint)
        }
        return data
    }

    private func rpc<T: Decodable>(_ name: String, _ body: [String: Any] = [:]) async throws -> T {
        try Self.decode(try await call("rest/v1/rpc/\(name)", body))
    }

    private struct OK: Decodable {}
    private func run(_ name: String, _ body: [String: Any] = [:]) async throws { let _: OK = try await rpc(name, body) }

    static func decode<T: Decodable>(_ data: Data) throws -> T {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .custom { decoder in
            let s = try decoder.singleValueContainer().decode(String.self)
            guard let date = ServerDate.parse(s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: s))
            }
            return date
        }
        do { return try d.decode(T.self, from: data) } catch { throw SharingError.unexpected }
    }

    private static func id(_ u: UUID) -> String { u.uuidString.lowercased() }

    // MARK: 기능

    public func policies() async throws -> Policies { try await rpc("current_policies") }
    public func me() async throws -> Me { try await rpc("me") }

    public func register(nickname: String, policies: Policies) async throws -> Me {
        try await rpc("register", ["p_nickname": nickname, "p_terms": policies.terms, "p_privacy": policies.privacy, "p_over_14": true])
    }

    public func updateNickname(_ nickname: String) async throws -> Me { try await rpc("update_nickname", ["p_nickname": nickname]) }

    public func saveDog(_ dog: PublicDog) async throws {
        try await run("save_dog", ["p_dog": ["id": Self.id(dog.id), "name": dog.name, "breed": dog.breed, "coat": dog.coat, "outfit": dog.outfit, "age_months": dog.ageMonths] as [String: Any]])
    }

    public func deleteDog(_ id: UUID) async throws { try await run("delete_dog", ["p_dog": Self.id(id)]) }

    public func setLocationConsent(_ agreed: Bool, policies: Policies) async throws -> Me {
        try await rpc("set_location_consent", agreed ? ["p_agreed": true, "p_location": policies.location, "p_location_notice": policies.locationNotice] : ["p_agreed": false])
    }

    public func friends() async throws -> [Friend] { try await rpc("friends") }
    public func createInvite(_ kind: Invite.Kind) async throws -> Invite { try await rpc("create_invite", ["p_kind": kind.rawValue]) }
    public func previewInvite(token: String) async throws -> InvitePreview { try await rpc("preview_invite", ["p_token": token]) }
    public func acceptInvite(token: String) async throws -> Friend { try await rpc("accept_invite", ["p_token": token]) }
    public func removeFriend(_ id: UUID) async throws { try await run("remove_friend", ["p_member": Self.id(id)]) }
    public func block(_ id: UUID) async throws { try await run("block_member", ["p_member": Self.id(id)]) }
    public func unblock(_ id: UUID) async throws { try await run("unblock_member", ["p_member": Self.id(id)]) }
    public func blocked() async throws -> [BlockedMember] { try await rpc("blocked_members") }

    public func report(_ id: UUID, reason: ReportReason, detail: String) async throws {
        var body: [String: Any] = ["p_member": Self.id(id), "p_reason": reason.rawValue]
        if !detail.isEmpty { body["p_detail"] = String(detail.prefix(1000)) }
        try await run("report_member", body)
    }

    public func startShare(viewers: [UUID], mode: ActiveShare.Mode) async throws -> ActiveShare {
        try await rpc("start_share", ["p_viewers": viewers.map(Self.id), "p_mode": mode.rawValue])
    }

    public func send(_ signal: ShareSignal, accuracy: Double?, share: UUID) async throws -> Date {
        struct Reply: Decodable { var expiresAt: Date }
        let position: Any = switch signal {
        case .heartbeat: NSNull()
        case .position(let c, let at):
            ["lat": c.lat, "lng": c.lng, "accuracy": accuracy.map { $0 as Any } ?? NSNull(), "recorded_at": ServerDate.text(at)] as [String: Any]
        }
        let r: Reply = try await rpc("send_signal", ["p_share": Self.id(share), "p_position": position])
        return r.expiresAt
    }

    public func stopShare() async throws { try await run("stop_share") }
    public func friendLocations() async throws -> [FriendLocation] { try await rpc("friend_locations") }
    public func locationViews(days: Int) async throws -> [LocationView] { try await rpc("location_views", ["p_days": days]) }
    public func exportData() async throws -> Data { try await call("rest/v1/rpc/export_my_data", [:]) }

    public func deleteAccount(authorizationCode: String?) async throws -> Bool {
        struct Reply: Decodable { var appleRevoked: Bool? }
        let r: Reply = try Self.decode(try await call("functions/v1/delete-account", authorizationCode.map { ["apple_authorization_code": $0] } ?? [:]))
        store(nil)
        return r.appleRevoked ?? false
    }
}

enum ServerDate {
    /// Postgres는 소수점 아래 자릿수가 들쭉날쭉한 시각을 준다. 소수부를 떼어 따로 더한다.
    static func parse(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        guard let dot = s.firstIndex(of: ".") else { return f.date(from: s) }
        let tail = s[s.index(after: dot)...]
        let digits = tail.prefix { $0.isASCII && $0.isNumber }
        guard let whole = f.date(from: String(s[..<dot]) + String(tail[digits.endIndex...])), let fraction = Double("0.\(digits)") else { return nil }
        return whole.addingTimeInterval(fraction)
    }

    static func text(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: d)
    }
}

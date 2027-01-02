import Foundation

/// 집 둘레 숨김 구역. 집을 원의 정중앙에 두면 위치가 사라지는 지점들로 집을 짐작할 수 있어,
/// 중심을 임의로 비켜 놓되 집에서 `radius`까지는 반드시 가려지게 원을 키운다.
/// 이 값은 기기에만 저장하고 서버로 보내지 않는다.
public struct HomeZone: Codable, Hashable, Sendable {
    public static let defaultRadius = 200.0

    public let home: Coordinate
    public let radius: Double
    public let center: Coordinate
    public let hiddenRadius: Double

    public init(home: Coordinate, radius: Double = Self.defaultRadius) {
        var rng = SystemRandomNumberGenerator()
        self.init(home: home, radius: radius, using: &rng)
    }

    public init(home: Coordinate, radius: Double, using rng: inout some RandomNumberGenerator) {
        self.home = home
        self.radius = radius
        let offset = radius * Double.random(in: 0.2...0.5, using: &rng)
        center = home.moved(bearing: Double.random(in: 0..<360, using: &rng), meters: offset)
        // 좌표 계산 오차로 가장자리가 드러나지 않게 1m를 더한다.
        hiddenRadius = radius + offset + 1
    }

    /// 위치 오차가 크면 실제로는 구역 안일 수 있으므로 오차만큼 더 가린다.
    public func hides(_ c: Coordinate, accuracy: Double = 0) -> Bool {
        center.distance(to: c) <= hiddenRadius + max(0, accuracy)
    }
}

/// 서버로 보내는 값. 숨김 구역 안에서는 좌표 없이 살아 있다는 신호만 보낸다.
public enum ShareSignal: Hashable, Sendable {
    case position(Coordinate, at: Date)
    case heartbeat(at: Date)

    public static func make(_ p: TrackPoint, home: HomeZone?) -> ShareSignal {
        if let home, home.hides(p.coordinate, accuracy: p.accuracy) { return .heartbeat(at: p.at) }
        return .position(p.coordinate, at: p.at)
    }
}

/// 위치를 너무 자주 보내지 않게 조절한다. 멈춰 있어도 신호가 10분 끊기면 서버가 공유를 끝내므로 간격의 위쪽도 둔다.
public struct ShareThrottle: Sendable {
    public var minInterval: TimeInterval = 10
    public var maxInterval: TimeInterval = 60
    public var minMove = 15.0
    private var last: (signal: ShareSignal, at: Date)?
    private var retryAt = Date.distantPast

    public init() {}

    /// 보내지 못했으면 보낸 셈 치지 않고, 조금 뒤 지금 위치를 다시 보낸다.
    public mutating func failed(at now: Date) {
        last = nil
        retryAt = now + minInterval
    }

    public mutating func shouldSend(_ signal: ShareSignal, at now: Date) -> Bool {
        guard now >= retryAt else { return false }
        guard let last else {
            self.last = (signal, now)
            return true
        }
        let dt = now.timeIntervalSince(last.at)
        let send = switch (last.signal, signal) {
        // 집 근처에 들어서면 마지막 좌표가 남지 않도록 곧바로 알린다.
        case (.position, .heartbeat): true
        case (.heartbeat, .position): dt >= minInterval
        case (.heartbeat, .heartbeat): dt >= maxInterval
        case (.position(let a, _), .position(let b, _)): dt >= maxInterval || (dt >= minInterval && a.distance(to: b) >= minMove)
        }
        if send { self.last = (signal, now) }
        return send
    }
}

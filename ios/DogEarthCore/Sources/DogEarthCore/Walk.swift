import Foundation

public struct TrackPoint: Codable, Hashable, Sendable {
    public var at: Date
    public var coordinate: Coordinate
    /// 수평 오차(m). 음수면 잘못된 측정이다.
    public var accuracy: Double

    public init(at: Date, coordinate: Coordinate, accuracy: Double) {
        self.at = at
        self.coordinate = coordinate
        self.accuracy = accuracy
    }
}

public struct WalkMark: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case pee, poop, water, photo }
    public var id: UUID
    public var kind: Kind
    public var at: Date
    public var coordinate: Coordinate?

    public init(id: UUID = UUID(), kind: Kind, at: Date, coordinate: Coordinate?) {
        self.id = id
        self.kind = kind
        self.at = at
        self.coordinate = coordinate
    }
}

/// 산책 중 일어난 일. 이 순서만 저장해 두면 앱이 꺼져도 산책을 그대로 되살릴 수 있다.
public enum WalkEvent: Codable, Hashable, Sendable {
    case started(id: UUID, at: Date, dogIDs: [UUID])
    case point(TrackPoint)
    case paused(at: Date)
    case resumed(at: Date)
    case marked(WalkMark)
    case unmarked(id: UUID, at: Date)
    case ended(at: Date)

    public var at: Date {
        switch self {
        case .started(_, let at, _), .paused(let at), .resumed(let at), .unmarked(_, let at), .ended(let at): at
        case .point(let p): p.at
        case .marked(let m): m.at
        }
    }
}

/// 이벤트를 차례로 적용해 얻는 산책의 현재 상태.
public struct WalkState: Hashable, Sendable {
    public struct Tuning: Hashable, Sendable {
        /// 이보다 부정확한 점은 버린다(m).
        public var maxAccuracy = 40.0
        /// 가만히 있을 때 GPS가 떨리는 거리를 더하지 않도록, 이만큼 벗어나야 움직인 것으로 본다(m).
        public var minStep = 5.0
        /// 개와 함께 낼 수 있는 속도의 위쪽(m/s). 넘으면 튄 점으로 본다.
        public var maxSpeed = 10.0
        /// 기록이 이보다 오래 끊기고 멀리 떨어졌으면 직선으로 잇지 않는다(초, m).
        public var gapSeconds = 180.0
        public var gapMeters = 100.0
        public init() {}
    }

    public private(set) var id: UUID
    public private(set) var dogIDs: [UUID]
    public private(set) var startedAt: Date
    public private(set) var endedAt: Date?
    public private(set) var pausedAt: Date?
    public private(set) var pausedSeconds: TimeInterval = 0
    public private(set) var distance: Double = 0
    /// 일시정지나 기록 끊김마다 나뉜 경로.
    public private(set) var segments: [[TrackPoint]] = []
    public private(set) var marks: [WalkMark] = []
    public private(set) var lastEventAt: Date
    /// 지도에 지금 위치를 찍을 때 쓴다. 떨림 제거로 경로에 안 들어간 점도 반영된다.
    public private(set) var latest: TrackPoint?

    private var needsNewSegment = true
    private var suspicious: [TrackPoint] = []
    private let tuning: Tuning

    public init?(_ event: WalkEvent, tuning: Tuning = Tuning()) {
        guard case .started(let id, let at, let dogIDs) = event else { return nil }
        self.id = id
        self.dogIDs = dogIDs
        startedAt = at
        lastEventAt = at
        self.tuning = tuning
    }

    public init?(events: [WalkEvent], tuning: Tuning = Tuning()) {
        guard let first = events.first, var state = WalkState(first, tuning: tuning) else { return nil }
        for event in events.dropFirst() { state.apply(event) }
        self = state
    }

    public var isPaused: Bool { pausedAt != nil }
    public var isEnded: Bool { endedAt != nil }
    public var route: [[Coordinate]] { segments.map { $0.map(\.coordinate) } }

    /// 마지막으로 자리를 옮긴 때. 제자리에서 떨리는 위치는 세지 않는다.
    public var lastMovedAt: Date? { segments.last?.last?.at }

    /// 멈춘 시간을 뺀 산책 시간. 시각으로만 계산하므로 앱이 다시 켜져도 이어진다.
    public func elapsed(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? pausedAt ?? now).timeIntervalSince(startedAt) - pausedSeconds)
    }

    /// 1km를 걷는 데 걸린 초. 너무 짧은 산책은 의미가 없어 비운다.
    public func pace(at now: Date) -> TimeInterval? {
        distance >= 100 ? elapsed(at: now) / (distance / 1000) : nil
    }

    public mutating func apply(_ event: WalkEvent) {
        guard endedAt == nil else { return }
        switch event {
        case .started:
            return
        case .point(let p):
            guard pausedAt == nil else { return }
            add(p)
        case .paused(let at):
            guard pausedAt == nil else { return }
            pausedAt = max(at, startedAt)
        case .resumed(let at):
            guard let since = pausedAt else { return }
            pausedSeconds += max(0, at.timeIntervalSince(since))
            pausedAt = nil
            needsNewSegment = true
            suspicious = []
        case .marked(let mark):
            marks.append(mark)
        case .unmarked(let id, _):
            marks.removeAll { $0.id == id }
        case .ended(let at):
            if let since = pausedAt {
                pausedSeconds += max(0, at.timeIntervalSince(since))
                pausedAt = nil
            }
            endedAt = max(at, startedAt)
        }
        lastEventAt = max(lastEventAt, event.at)
    }

    private mutating func add(_ p: TrackPoint) {
        guard p.accuracy >= 0, p.accuracy <= tuning.maxAccuracy, p.at >= startedAt else { return }
        guard !needsNewSegment, let last = segments.last?.last else {
            // 재개 직전에 측정된 낡은 점이 새 구간의 시작이 되지 않게 한다.
            guard p.at >= lastEventAt else { return }
            startSegment(with: [p])
            return
        }
        guard p.at > last.at else { return }
        let step = last.coordinate.distance(to: p.coordinate)
        let dt = p.at.timeIntervalSince(last.at)

        if dt > tuning.gapSeconds, step > tuning.gapMeters {
            startSegment(with: [p])
            return
        }
        // 오차 범위만큼은 여유를 준다. 첫 측정이 크게 빗나간 뒤 제자리를 찾는 일이 흔하다.
        if (step - last.accuracy - p.accuracy) / dt > tuning.maxSpeed {
            suspicious.append(p)
            // 튄 줄 알았던 점이 서로 이어지면 실제로 그곳에 있는 것이다. 그 사이는 잇지 않는다.
            if suspicious.count >= 3 {
                if isPlausible(suspicious) { startSegment(with: suspicious) } else { suspicious.removeFirst() }
            }
            return
        }
        suspicious = []
        latest = p
        guard step >= max(tuning.minStep, p.accuracy * 0.4) else { return }
        distance += step
        segments[segments.count - 1].append(p)
    }

    private func isPlausible(_ points: [TrackPoint]) -> Bool {
        zip(points, points.dropFirst()).allSatisfy { a, b in
            let dt = b.at.timeIntervalSince(a.at)
            return dt > 0 && a.coordinate.distance(to: b.coordinate) / dt <= tuning.maxSpeed
        }
    }

    private mutating func startSegment(with points: [TrackPoint]) {
        segments.append(points)
        distance += zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.coordinate.distance(to: $1.1.coordinate) }
        latest = points.last
        needsNewSegment = false
        suspicious = []
    }
}

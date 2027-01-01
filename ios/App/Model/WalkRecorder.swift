import ActivityKit
import CoreLocation
import DogEarthCore
import Foundation
import Observation

/// 산책을 기록한다. 모든 일을 먼저 파일에 남기므로 앱이 꺼졌다 켜져도 이어진다.
@Observable final class WalkRecorder: NSObject, CLLocationManagerDelegate {
    private(set) var state: WalkState?
    private(set) var authorization: CLAuthorizationStatus
    private(set) var isPrecise = true
    /// 산책 중이 아닐 때도 날씨와 집 위치 설정에 쓰는 최근 위치.
    private(set) var lastLocation: CLLocation?
    /// 저장 공간이 없는 등 기록 파일을 쓰지 못할 때 알린다.
    private(set) var writeFailed = false
    var isSharing = false { didSet { if oldValue != isSharing { updateActivity(force: true) } } }

    @ObservationIgnored var onPoint: ((TrackPoint) -> Void)?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let journal: WalkJournal
    @ObservationIgnored private let photoFolder: URL
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var activity: Activity<WalkActivityAttributes>?
    @ObservationIgnored private var activityUpdatedAt = Date.distantPast
    @ObservationIgnored private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    init(journalURL: URL = .applicationSupportDirectory.appendingPathComponent("walk.jsonl")) {
        journal = WalkJournal(url: journalURL)
        photoFolder = journalURL.deletingLastPathComponent().appendingPathComponent("walk-photos", isDirectory: true)
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        isPrecise = manager.accuracyAuthorization == .fullAccuracy
    }

    var isAllowed: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }

    // MARK: 산책

    func requestPermission() { manager.requestWhenInUseAuthorization() }

    func start(dogs: [Dog]) throws {
        guard state == nil else { return }
        let event = WalkEvent.started(id: UUID(), at: .now, dogIDs: dogs.map(\.id))
        try journal.begin(event)
        writeFailed = false
        state = WalkState(event)
        beginTracking()
        beginActivity(name: Walk.together(dogs.map(\.name)))
    }

    /// 끝나지 않은 산책이 남아 있으면 되살린다. 오래된 것은 그대로 이어 가지 않고 사용자에게 묻는다.
    func unfinished() -> WalkState? {
        guard state == nil, let s = WalkState(events: journal.load()) else { return nil }
        if s.isEnded { return s }
        guard Date.now.timeIntervalSince(s.lastEventAt) < 30 * 60 else { return s }
        resumeUnfinished(s)
        return nil
    }

    func resumeUnfinished(_ s: WalkState) {
        state = s
        activity = Activity<WalkActivityAttributes>.activities.first
        if !s.isPaused { beginTracking() }
        updateActivity(force: true)
    }

    /// 오래 끊긴 산책을 이어 걸을 때. 앱이 꺼져 있던 시간은 걸은 시간에 넣지 않는다.
    func continueAfterBreak(_ s: WalkState) {
        guard !s.isPaused else { return resumeUnfinished(s) }
        state = s
        record(.paused(at: s.lastEventAt))
        record(.resumed(at: .now))
        resumeUnfinished(state ?? s)
    }

    /// 마지막 기록이 남은 시각에 끝난 것으로 본다.
    func closeUnfinished(_ s: WalkState) -> WalkState {
        var s = s
        if !s.isEnded {
            let event = WalkEvent.ended(at: s.lastEventAt)
            s.apply(event)
            write(event)
        }
        return s
    }

    func pause() {
        guard state?.isPaused == false else { return }
        record(.paused(at: .now))
        // 일시정지 중에는 배터리를 아끼려고 GPS를 끈다.
        manager.stopUpdatingLocation()
        updateActivity(force: true)
    }

    func resume() {
        guard state?.isPaused == true else { return }
        record(.resumed(at: .now))
        beginTracking()
        updateActivity(force: true)
    }

    func mark(_ kind: WalkMark.Kind) -> WalkMark {
        let m = WalkMark(kind: kind, at: .now, coordinate: state?.latest?.coordinate)
        record(.marked(m))
        return m
    }

    func undo(_ mark: WalkMark) {
        record(.unmarked(id: mark.id, at: .now))
        if mark.kind == .photo { try? FileManager.default.removeItem(at: photoURL(mark.id)) }
    }

    /// 걷는 동안 찍은 사진은 산책을 보관할 때까지 파일로 둔다. 앱이 꺼져도 남는다.
    func addPhoto(_ data: Data) -> WalkMark? {
        guard state != nil else { return nil }
        let m = WalkMark(kind: .photo, at: .now, coordinate: state?.latest?.coordinate)
        do {
            try FileManager.default.createDirectory(at: photoFolder, withIntermediateDirectories: true)
            try data.write(to: photoURL(m.id), options: .atomic)
        } catch { return nil }
        record(.marked(m))
        return m
    }

    func photoData(_ mark: WalkMark) -> Data? { mark.kind == .photo ? try? Data(contentsOf: photoURL(mark.id)) : nil }
    private func photoURL(_ id: UUID) -> URL { photoFolder.appendingPathComponent("\(id.uuidString).jpg") }

    /// 산책을 끝낸 상태를 돌려준다. 보관함에 저장한 뒤 `discard`를 불러야 기록 파일이 지워진다.
    func finish(at end: Date = .now) -> WalkState? {
        record(.ended(at: end))
        let done = state
        state = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        background?.invalidate()
        background = nil
        endActivity()
        return done
    }

    func discard() {
        try? journal.clear()
        try? FileManager.default.removeItem(at: photoFolder)
    }

    private func record(_ event: WalkEvent) {
        guard state != nil else { return }
        state?.apply(event)
        write(event)
    }

    private func write(_ event: WalkEvent) {
        do {
            try journal.append(event)
            writeFailed = false
        } catch { writeFailed = true }
    }

    private func beginTracking() {
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 4
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        if background == nil { background = CLBackgroundActivitySession() }
        manager.startUpdatingLocation()
    }

    // MARK: 한 번만 위치 받기

    func currentLocation() async -> CLLocation? {
        guard isAllowed else { return nil }
        // 걷는 중에 한 번만 받기를 부르면 이어지던 위치 기록이 멈출 수 있다.
        if state?.isPaused == false { return lastLocation }
        if let l = lastLocation, Date.now.timeIntervalSince(l.timestamp) < 300 { return l }
        return await withCheckedContinuation { c in
            waiting.append(c)
            guard waiting.count == 1 else { return }
            if state == nil { manager.desiredAccuracy = kCLLocationAccuracyHundredMeters }
            manager.requestLocation()
        }
    }

    private func answer(_ l: CLLocation?) {
        let w = waiting
        waiting = []
        w.forEach { $0.resume(returning: l) }
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        authorization = m.authorizationStatus
        isPrecise = m.accuracyAuthorization == .fullAccuracy
        if state != nil, state?.isPaused == false, isAllowed { m.startUpdatingLocation() }
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for l in locations {
            lastLocation = l
            guard state != nil, state?.isPaused == false else { continue }
            let p = TrackPoint(at: l.timestamp, coordinate: Coordinate(lat: l.coordinate.latitude, lng: l.coordinate.longitude), accuracy: l.horizontalAccuracy)
            let before = state?.latest
            record(.point(p))
            if state?.latest != before { onPoint?(p) }
        }
        if let l = locations.last { answer(l) }
        updateActivity(force: false)
    }

    func locationManager(_: CLLocationManager, didFailWithError error: Error) {
        // 잠깐 신호를 못 잡은 것은 곧 다시 시도된다.
        answer(nil)
    }

    // MARK: 잠금화면

    private var content: WalkActivityAttributes.ContentState? {
        guard let s = state else { return nil }
        let now = Date.now, elapsed = s.elapsed(at: now)
        return .init(clockStart: now.addingTimeInterval(-elapsed), pausedElapsed: s.isPaused ? elapsed : nil, distance: s.distance, isSharing: isSharing)
    }

    private func beginActivity(name: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled, let content else { return }
        activity = try? Activity.request(attributes: WalkActivityAttributes(dogName: name), content: .init(state: content, staleDate: nil))
        activityUpdatedAt = .now
    }

    private func updateActivity(force: Bool) {
        guard let activity, let content, force || Date.now.timeIntervalSince(activityUpdatedAt) >= 15 else { return }
        activityUpdatedAt = .now
        Task { await activity.update(.init(state: content, staleDate: nil)) }
    }

    private func endActivity() {
        activity = nil
        Task { for a in Activity<WalkActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}

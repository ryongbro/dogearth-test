import DogEarthCore
import DogMotionUI
import Foundation
import Observation
import SwiftData
import SwiftUI

/// 화면들이 함께 쓰는 것을 묶고, 산책의 시작과 끝을 잇는다.
@Observable final class AppModel {
    /// 시리와 단축어가 부를 때 쓴다. 앱에는 하나만 있다.
    private(set) static weak var current: AppModel?

    enum Tab: Hashable { case place, records, dog, friends }

    let preferences: Preferences
    let recorder: WalkRecorder
    let weather = WeatherStore()
    let sharing: SharingStore
    @ObservationIgnored let reminders = ReminderCenter()
    @ObservationIgnored let container: ModelContainer

    var tab = Tab.place
    /// 방금 끝낸 산책. 엽서 화면을 띄운다.
    var finished: Walk?
    var unfinished: WalkState? { didSet { isAskingUnfinished = unfinished != nil } }
    /// 지난 산책을 어떻게 할지 묻는 창. 닫히는 화면과 겹치면 뜨지 않으므로 잠시 뒤에 연다.
    private(set) var isAskingUnfinished = false
    var notice: String?
    @ObservationIgnored private(set) var lastVisit: Date?

    @ObservationIgnored private var endReminderFrom = Date.distantPast

    private var context: ModelContext { container.mainContext }

    init(container: ModelContainer, preferences: Preferences? = nil, sharing: SharingStore? = nil, recorder: WalkRecorder? = nil) {
        let preferences = preferences ?? Preferences()
        let sharing = sharing ?? SharingStore()
        self.container = container
        self.preferences = preferences
        self.sharing = sharing
        let recorder = recorder ?? WalkRecorder()
        self.recorder = recorder
        lastVisit = UserDefaults.standard.object(forKey: "lastVisit") as? Date
        sharing.homeZone = { preferences.homeZone }
        sharing.onShareChange = { [recorder] in recorder.isSharing = $0 }
        recorder.onPoint = { [weak self] in
            sharing.walkMoved($0)
            self?.postponeEndReminder()
        }
        reminders.onAnswer = { [weak self] in self?.answer($0) }
        if let u = recorder.unfinished() {
            if u.isEnded { save(u) } else { unfinished = u }
        }
        Self.current = self
        DogView.prepare()
    }

    // MARK: 산책

    /// 이별한 강아지는 함께 걸을 강아지 목록에 나오지 않는다.
    var walkingDogs: [Dog] {
        let dogs = fetch(FetchDescriptor<Dog>(sortBy: [SortDescriptor(\.createdAt)])).filter { $0.farewellAt == nil }
        let chosen = dogs.filter { preferences.selectedDogIDs.contains($0.id) }
        return chosen.isEmpty ? Array(dogs.prefix(1)) : chosen
    }

    func startWalk() {
        guard recorder.state == nil else { return }
        // 새 산책은 기록 파일을 새로 쓰므로, 답하지 않은 지난 산책을 먼저 보관한다.
        if let u = unfinished {
            unfinished = nil
            guard save(recorder.closeUnfinished(u)) != nil else { return }
        }
        if recorder.authorization == .notDetermined { recorder.requestPermission() }
        do { try recorder.start(dogs: walkingDogs) } catch {
            notice = "산책 기록 파일을 만들지 못했어요. 아이폰 저장 공간을 확인해 주세요."
            return
        }
        postponeEndReminder()
    }

    /// 알림이나 시리로 시작할 때. 강아지를 아직 소개하지 않았거나 이별한 강아지뿐이면 시작하지 않는다.
    func startFromOutside() {
        tab = .place
        guard !walkingDogs.isEmpty else { return }
        startWalk()
    }

    /// 걷는 동안 계속 부르므로 1분에 한 번만 다시 맞춘다.
    private func postponeEndReminder() {
        let moved = recorder.state?.lastMovedAt ?? recorder.state?.startedAt ?? .now
        guard moved.timeIntervalSince(endReminderFrom) > 60 else { return }
        endReminderFrom = moved
        reminders.remindToEnd(dogName: walkingDogs.first?.name ?? "강아지")
    }

    private func stopEndReminder() {
        endReminderFrom = .distantPast
        reminders.cancelRemindToEnd()
    }

    func endWalk(at end: Date = .now) {
        guard let done = recorder.finish(at: end) else { return }
        stopEndReminder()
        Task { await sharing.walkEnded() }
        finished = save(done)
    }

    /// 잘못 눌러 시작한 산책은 남기지 않는다.
    func cancelWalk() {
        guard recorder.finish() != nil else { return }
        stopEndReminder()
        recorder.discard()
        Task { await sharing.walkEnded() }
    }

    @discardableResult func save(_ s: WalkState) -> Walk? {
        // 저장하고 기록 파일을 지우기 직전에 앱이 꺼졌으면 같은 산책이 두 번 들어올 수 있다.
        let id = s.id
        if let old = fetch(FetchDescriptor<Walk>(predicate: #Predicate { $0.id == id })).first {
            recorder.discard()
            return old
        }
        let count = (try? context.fetchCount(FetchDescriptor<Walk>())) ?? 0
        // 한참 전에 끝난 산책을 뒤늦게 저장할 때는 지금 날씨를 붙이지 않는다.
        let isRecent = Date.now.timeIntervalSince(s.endedAt ?? s.lastEventAt) < 3600
        let walk = Walk(s, number: count + 1, weather: isRecent ? weather.now : nil)
        context.insert(walk)
        let photos = s.marks.compactMap { m in recorder.photoData(m).map { Photo(data: $0, takenAt: m.at, walk: walk) } }
        photos.forEach(context.insert)
        guard commit(quietly: true) else {
            // 기록 파일은 그대로 있다. 새 산책이 덮어쓰지 않게 붙들고, 저장 공간을 비운 뒤 다시 저장하게 한다.
            photos.forEach(context.delete)
            context.delete(walk)
            unfinished = s
            isAskingUnfinished = false
            Task {
                try? await Task.sleep(for: .seconds(0.8))
                isAskingUnfinished = unfinished != nil
            }
            return nil
        }
        recorder.discard()
        planReminders()
        return walk
    }

    func settleUnfinished(keep: Bool) {
        guard let u = unfinished else { return }
        unfinished = nil
        stopEndReminder()
        if keep { finished = save(recorder.closeUnfinished(u)) } else { recorder.discard() }
    }

    func postponeUnfinished() { isAskingUnfinished = false }

    func continueUnfinished() {
        guard let u = unfinished else { return }
        unfinished = nil
        recorder.continueAfterBreak(u)
    }

    // MARK: 하루 기록과 알림

    func noteToday(_ kind: CareNote.Kind) {
        let start = Calendar.current.startOfDay(for: .now)
        let already = fetch(FetchDescriptor<CareNote>(predicate: #Predicate { $0.date >= start })).contains { $0.kind == kind }
        if !already { context.insert(CareNote(kind: kind)) }
        commit()
        planReminders()
    }

    func unnoteToday(_ kind: CareNote.Kind) {
        let start = Calendar.current.startOfDay(for: .now)
        fetch(FetchDescriptor<CareNote>(predicate: #Predicate { $0.date >= start })).filter { $0.kind == kind }.forEach(context.delete)
        commit()
        planReminders()
    }

    private func answer(_ a: ReminderCenter.Answer) {
        switch a {
        case .start: startFromOutside()
        case .walked: noteToday(.walkedWithoutApp)
        case .rest: noteToday(.rest)
        }
    }

    func planReminders() {
        // 쉬는 중이거나 이별한 강아지의 이름으로는 알리지 않는다.
        guard let dog = walkingDogs.first(where: { $0.restingSince == nil }) else {
            reminders.schedule([])
            return
        }
        var recent = FetchDescriptor<Walk>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        recent.fetchLimit = 14
        let walks = fetch(recent)
        let today = Calendar.current.startOfDay(for: .now)
        let done = fetch(FetchDescriptor<CareNote>(predicate: #Predicate { $0.date >= today })).filter(\.kind.countsAsTogether).map(\.date)
        reminders.schedule(ReminderPlan.make(settings: preferences.reminders, dogName: dog.name, walkStarts: walks.map(\.startedAt), lastWalkEndedAt: walks.first?.endedAt, doneDays: done, now: .now, calendar: .current))
    }

    /// 앱이 앞으로 나올 때마다.
    func becameActive() async {
        // 나중에 답하기로 한 산책은 앱으로 돌아올 때 다시 묻는다.
        if unfinished != nil { isAskingUnfinished = true }
        UserDefaults.standard.set(Date.now, forKey: "lastVisit")
        planReminders()
        await updateWidget()
        if let l = await recorder.currentLocation() { await weather.refresh(at: l) }
        await sharing.load()
        Task { await sharing.settle(isWalking: recorder.state != nil) }
        await shareDogs()
    }

    /// 친구에게는 지금 함께 사는 강아지만 보인다.
    func shareDogs() async {
        await sharing.syncDogs(fetch(FetchDescriptor<Dog>(sortBy: [SortDescriptor(\.createdAt)])).filter { $0.farewellAt == nil }.map(\.shared))
    }

    // MARK: 저장소

    func fetch<T: PersistentModel>(_ d: FetchDescriptor<T>) -> [T] { (try? context.fetch(d)) ?? [] }

    /// quietly는 부른 쪽에서 실패를 따로 알릴 때 쓴다.
    @discardableResult func commit(quietly: Bool = false) -> Bool {
        do {
            #if DEBUG
            try Demo.failSaveIfAsked()
            #endif
            try context.save()
            return true
        } catch {
            if !quietly { notice = "저장하지 못했어요. 아이폰 저장 공간을 확인해 주세요." }
            return false
        }
    }
}

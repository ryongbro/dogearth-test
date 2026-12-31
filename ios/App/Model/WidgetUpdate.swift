import DogEarthCore
import DogMotion
import DogMotionUI
import SwiftData
import SwiftUI
import WidgetKit

extension AppModel {
    /// 홈 화면 위젯에 보일 강아지와 최근 산책을 새로 적는다. 모습이 바뀌었을 때만 그림을 다시 그린다.
    func updateWidget() async {
        guard WidgetDog.isAvailable else { return }
        guard let (dog, look) = widgetDog() else {
            WidgetDog.clear()
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        let key = "\(look.breed.id) \(Int(look.months)) \(look.coatIndex) \(look.isMale) \(look.tailRest ?? 0)"
        var isChanged = dog.save()
        if UserDefaults.standard.string(forKey: "widgetLook") != key {
            for lying in [false, true] {
                guard let url = WidgetDog.picture(lying: lying), let data = await Self.widgetPicture(look, lying: lying)?.pngData(), (try? data.write(to: url, options: .atomic)) != nil else { return }
            }
            UserDefaults.standard.set(key, forKey: "widgetLook")
            isChanged = true
        }
        if isChanged { WidgetCenter.shared.reloadAllTimelines() }
    }

    func widgetDog() -> (WidgetDog, DogLook)? {
        let dogs = fetch(FetchDescriptor<Dog>(sortBy: [SortDescriptor(\.createdAt)]))
        guard let dog = walkingDogs.first ?? dogs.first else { return nil }
        let walks = fetch(FetchDescriptor<Walk>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])), notes = fetch(FetchDescriptor<CareNote>())
        let mine = walks.lazy.filter { $0.dogIDs.contains(dog.id) }, cal = Calendar.current
        let latest = mine.first
        let sameDay = latest.map { last in Array(mine.prefix { cal.isDate($0.startedAt, inSameDayAs: last.startedAt) }) } ?? []
        let restDay = notes.filter { $0.kind == .rest }.map(\.date).max()
        // 앱 없이 다녀온 산책도 다녀온 것으로 인사한다. 거리는 모르므로 말하지 않는다.
        let unrecorded = notes.filter { $0.kind == .walkedWithoutApp }.map(\.date).max()
        let last = [latest?.endedAt, unrecorded].compactMap { $0 }.max()
        let isRecorded = last.map { l in latest.map { cal.isDate($0.startedAt, inSameDayAs: l) } ?? false } ?? false
        return (
            WidgetDog(name: dog.name, ownerCall: preferences.ownerCall, birthday: dog.isBirthdayEstimated ? nil : dog.birthday, lastWalkEndedAt: last,
                      lastWalkDistance: isRecorded ? sameDay.reduce(0) { $0 + $1.distance } : 0, isResting: dog.restingSince != nil, restDay: restDay, isFarewell: dog.farewellAt != nil,
                      trail: mine.first(where: \.hasRoute)?.glyph ?? []),
            dog.look(walks: walks, notes: notes)
        )
    }

    static func widgetPicture(_ look: DogLook, lying: Bool) async -> UIImage? {
        await DogSnapshot.image(breed: look.breed.id, months: Int(look.months), sex: look.isMale ? .male : .female, coat: look.coat, tailRest: look.tailRest,
                                move: lying ? .down : .sit, width: 640, height: 640).map(UIImage.init(cgImage:))
    }
}

#if DEBUG
/// 홈 화면에 올리지 않고 위젯의 모습을 확인하는 화면. 배포용 앱에는 들어가지 않는다.
struct WidgetGallery: View {
    @Environment(AppModel.self) private var app
    @State private var pictures: [UIImage] = []

    var body: some View {
        VStack(spacing: 20) {
            if let dog = app.widgetDog()?.0, pictures.count == 2 {
                HStack(spacing: 20) {
                    card(dog, hour: 8, isWide: false)
                    card(dog, hour: 23, isWide: false)
                }
                card(dog, hour: 15, isWide: true)
                card(dog, hour: 18, isWide: true)
                card(nil, hour: 12, isWide: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: "#5B7A8C"))
        .task {
            guard let look = app.widgetDog()?.1 else { return }
            for lying in [false, true] { if let p = await AppModel.widgetPicture(look, lying: lying) { pictures.append(p) } }
        }
    }

    private func card(_ dog: WidgetDog?, hour: Int, isWide: Bool) -> some View {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return DogWidgetView(dog: dog, picture: dog.map { pictures[$0.isLying(at: date, calendar: .current) ? 1 : 0] }, date: date, isWide: isWide)
            .background { DogWidgetView.Background(dog: dog, date: date, isWide: isWide) }
            .frame(width: isWide ? 360 : 170, height: 170)
            .clipShape(.rect(cornerRadius: 24))
    }
}
#endif

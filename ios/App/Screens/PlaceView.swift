import DogEarthCore
import DogMotion
import SwiftData
import SwiftUI

/// 첫 화면. 강아지가 맞아 주고, 산책 시작은 언제나 한 번에 누를 수 있다.
struct PlaceView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    @Query private var walks: [Walk]
    @Query private var notes: [CareNote]
    @State private var showSettings = false
    @State private var showFood = false
    /// 반기는 동작이 끝나면 앉거나 엎드려 산책을 기다린다.
    @State private var hasSettled = false

    init() {
        // 되짚기 날수를 세려면 모든 산책이 필요하지만, 큰 경로 데이터는 읽을 때만 불러온다.
        _walks = Query(sort: \Walk.startedAt, order: .reverse)
    }

    private var dog: Dog? { shown.first }
    /// 함께 갈 강아지들. 모두 이별했다면 처음 만난 아이가 자리를 지킨다.
    private var shown: [Dog] {
        let chosen = app.walkingDogs
        return chosen.isEmpty ? Array(dogs.prefix(1)) : chosen
    }

    var body: some View {
        TimelineView(.everyMinute) { t in
            let sky = PlaceSky(date: t.date, weather: app.weather.now, calendar: .current)
            ZStack(alignment: .topLeading) {
                PlaceScene(date: t.date, weather: app.weather.now, trails: walks.prefix(12).filter(\.hasRoute).prefix(6).map(\.glyph)) {
                    // 좁은 화면에서는 둘까지 나란히 보인다. 발이 닿는 높이를 기준으로 줄여 같은 땅에 선다.
                    let pair = Array(shown.prefix(2))
                    GeometryReader { g in
                        ZStack {
                            ForEach(Array(pair.enumerated()), id: \.element.id) { i, d in
                                DogFigure(look: d.look(walks: walks, notes: notes, now: t.date), move: move(d, now: t.date), mood: hasSettled || d.farewellAt != nil ? .calm : .greet)
                                    .scaleEffect(pair.count > 1 ? 0.86 : 1, anchor: UnitPoint(x: 0.5, y: 0.63))
                                    .offset(x: pair.count > 1 ? g.size.width * (i == 0 ? -0.19 : 0.19) : 0)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if let dog { header(dog, sky: sky, now: t.date) }
                    Spacer()
                    footer(sky)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }
            .environment(\.colorScheme, sky.isDark ? .dark : .light)
        }
        .task {
            try? await Task.sleep(for: .seconds(3))
            hasSettled = true
        }
        .solidTabBar()
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showFood) { FoodView() }
    }

    private func header(_ dog: Dog, sky: PlaceSky, now: Date) -> some View {
        let g = greeting(dog, now: now)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text(g.hello).font(.title2.weight(.semibold))
                Text(g.next).font(.title3)
                if let a = app.weather.attribution { WeatherCredit(attribution: a) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("설정")
        }
        .foregroundStyle(sky.text)
    }

    private func footer(_ sky: PlaceSky) -> some View {
        let living = dogs.filter { $0.farewellAt == nil }
        return HStack(spacing: 12) {
            if living.isEmpty {
                Button("함께한 날 보기") { app.tab = .records }.buttonStyle(.lead)
            } else {
                Button("산책 시작") { app.startWalk() }
                    .buttonStyle(.lead)
                    .accessibilityIdentifier("start-walk")
                more(living, sky)
            }
        }
    }

    private func more(_ living: [Dog], _ sky: PlaceSky) -> some View {
        Menu {
            if living.count > 1 {
                Section("함께 갈 강아지") {
                    ForEach(living) { d in
                        Toggle(d.name, isOn: .init(get: { app.walkingDogs.contains { $0.id == d.id } }, set: { on in choose(d, on) }))
                    }
                }
            }
            Button("이거 먹어도 돼요?", systemImage: "fork.knife") { showFood = true }
            // 다시 누르면 되돌린다.
            Toggle("오늘은 쉬어 갈래요", isOn: today(.rest))
            Toggle("기록 없이 다녀왔어요", isOn: today(.walkedWithoutApp))
        } label: {
            Image(systemName: "ellipsis")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ivory)
                .frame(width: 60, height: 60)
                .background(sky.isDark ? Theme.ivory.opacity(0.2) : Theme.pine.opacity(0.75), in: .circle)
        }
        .accessibilityLabel("다른 선택")
    }

    private func isNoted(_ kind: CareNote.Kind, _ now: Date = .now) -> Bool { notes.contains { $0.kind == kind && Calendar.current.isDate($0.date, inSameDayAs: now) } }
    private func today(_ kind: CareNote.Kind) -> Binding<Bool> {
        .init(get: { isNoted(kind) }, set: { if $0 { app.noteToday(kind) } else { app.unnoteToday(kind) } })
    }

    /// 밤이나 쉬는 날, 산책을 다녀온 뒤에는 엎드려 쉬고, 그 밖에는 앉아서 기다린다.
    private func move(_ dog: Dog, now: Date) -> DogMove {
        guard hasSettled else { return .stand }
        let hour = Calendar.current.component(.hour, from: now)
        let walkedToday = walks.prefix { Calendar.current.isDate($0.startedAt, inSameDayAs: now) }.contains { $0.dogIDs.contains(dog.id) }
        return dog.farewellAt != nil || dog.restingSince != nil || walkedToday || isNoted(.rest, now) || isNoted(.walkedWithoutApp, now) || hour >= 22 || hour < 6 ? .down : .sit
    }

    private func choose(_ d: Dog, _ on: Bool) {
        var ids = app.walkingDogs.map(\.id).filter { $0 != d.id }
        if on { ids.append(d.id) }
        app.preferences.selectedDogIDs = ids
    }

    private func greeting(_ dog: Dog, now: Date) -> Greeting {
        let cal = Calendar.current
        var c = Greeting.Context(dogName: dog.name, ownerCall: app.preferences.ownerCall)
        // 산책은 최근 것부터 있으므로 앞쪽만 읽는다.
        let last = walks.first { $0.dogIDs.contains(dog.id) }
        c.isFirstDay = last == nil && cal.isDate(dog.createdAt, inSameDayAs: now)
        c.isBirthday = !dog.isBirthdayEstimated && DDay.days(until: DDay.nextYearly(dog.birthday, after: now, calendar: cal), from: now, calendar: cal) == 0
        c.weather = app.weather.now
        c.suitability = app.weather.now.map { Suitability($0, breed: dog.breed, months: dog.months(at: now)) }
        if let s = c.suitability, s.level != .good {
            c.betterAt = BetterTime.find(app.weather.hourly, breed: dog.breed, months: dog.months(at: now), now: now, calendar: cal)
        }
        c.lastWalkEndedAt = last?.endedAt
        c.distanceToday = walks.prefix { cal.isDate($0.startedAt, inSameDayAs: now) }.filter { $0.dogIDs.contains(dog.id) }.reduce(0) { $0 + $1.distance }
        c.lastVisit = app.lastVisit
        c.isResting = dog.restingSince != nil || isNoted(.rest, now)
        c.walkedWithoutApp = isNoted(.walkedWithoutApp, now)
        c.isFarewell = dog.farewellAt != nil
        return Greeting(c, now: now, calendar: cal)
    }
}

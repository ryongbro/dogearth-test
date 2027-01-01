import Charts
import DogEarthCore
import PhotosUI
import SwiftData
import SwiftUI

struct DogScreen: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    @Query private var walks: [Walk]
    @Query(sort: \CareNote.date, order: .reverse) private var notes: [CareNote]
    @State private var chosen: UUID?
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            if let dog = dogs.first(where: { $0.id == chosen }) ?? dogs.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        DogFigure(look: dog.look(walks: walks, notes: notes), mood: .happy, turnable: true)
                            .frame(height: 260)
                            .frame(maxWidth: .infinity)
                            .background(Color(hex: "#A9C4C9"), in: .rect(cornerRadius: 28))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dog.name).font(.largeTitle.weight(.semibold))
                            Text(facts(dog)).foregroundStyle(Theme.muted)
                        }
                        GrowthSection(dog: dog, recall: dog.recall(walks: walks, notes: notes))
                        SpecialDaysSection(dog: dog)
                        HealthSection(dog: dog, notes: notes.filter { $0.dogID == dog.id && [.weight, .vaccine, .hospital].contains($0.kind) })
                        CareSection(dog: dog)
                    }
                    .padding(20)
                }
                .background(Theme.ground)
                .groundBars()
                .navigationTitle(dog.name)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    Menu {
                        if dogs.count > 1 {
                            Picker("강아지", selection: .init(get: { dog.id }, set: { chosen = $0 })) { ForEach(dogs) { Text($0.name).tag($0.id) } }
                        }
                        Button("강아지 더하기", systemImage: "plus") { isAdding = true }
                    } label: { Label("강아지 고르기", systemImage: "chevron.up.chevron.down") }
                }
                .sheet(isPresented: $isAdding) { NavigationStack { DogEditor(dog: nil) } }
            }
        }
    }

    private func facts(_ d: Dog) -> String {
        let count = walks.filter { $0.dogIDs.contains(d.id) }.count
        let base = "\(d.breed.name), \(d.isBirthdayEstimated ? "약 " : "")\(Age.text(months: d.months()))"
        return count > 0 ? "\(base). 함께 걸은 산책 \(count)번." : base
    }
}

/// 시기별 사진이 이어지는 성장 앨범. 되짚기를 켜면 지나온 시기가 하나씩 열린다.
private struct GrowthSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var photos: [Photo]
    var dog: Dog
    var recall: Recall?
    @State private var pickingFor: Double?
    @State private var isPicking = false
    @State private var item: PhotosPickerItem?

    init(dog: Dog, recall: Recall?) {
        self.dog = dog
        self.recall = recall
        let id = dog.id
        _photos = Query(filter: #Predicate<Photo> { $0.dogID == id && $0.growthMonths != nil })
    }

    var body: some View {
        let plan = recall ?? Recall(currentMonths: dog.months(), daysTogether: .max)
        VStack(alignment: .leading, spacing: 12) {
            Text("자라 온 모습").font(.title3.weight(.semibold))
            if let recall {
                Text(recall.isFinished ? "지금 나이까지 다 자랐어요. 이제 실제 나이로 살아가요." : "\(Age.text(months: recall.months)) 모습이에요. \(recall.daysToNextStop ?? 0)일 더 함께하면 다음 시기로 자라요.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            } else if dog.farewellAt == nil, Recall.isAvailable(months: dog.months(), size: dog.breed.size) {
                Text("\(dog.name.with(.with)) 다시 아기 때부터 걸어 볼 수 있어요. 함께한 날마다 조금씩 자라고, 빠진 날이 있어도 작아지지 않아요.").font(.subheadline).foregroundStyle(Theme.muted)
                Button("어린 시절 되짚기 시작") {
                    dog.recallStartedAt = .now
                    app.commit()
                }
                .buttonStyle(.quiet)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(plan.stops.enumerated()), id: \.offset) { i, m in
                        stop(m, isOpen: i <= plan.stopIndex, isLast: i == plan.stops.count - 1)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .photosPicker(isPresented: $isPicking, selection: $item, matching: .images)
        .onChange(of: item) {
            guard let item, let months = pickingFor else { return }
            self.item = nil
            Task {
                guard let d = try? await item.loadTransferable(type: Data.self), let small = await Task.detached(operation: { PhotoData.shrink(d) }).value else {
                    app.notice = "사진을 읽지 못했어요."
                    return
                }
                photo(at: months).map(context.delete)
                context.insert(Photo(data: small, dogID: dog.id, growthMonths: months))
                app.commit()
            }
        }
    }

    /// 지금 나이의 칸은 날마다 숫자가 바뀌므로 가장 가까운 시기로 찾는다.
    private func photo(at m: Double) -> Photo? {
        photos.filter { abs(($0.growthMonths ?? -99) - m) < max(0.4, m * 0.05) }.max { $0.takenAt < $1.takenAt }
    }

    private func stop(_ m: Double, isOpen: Bool, isLast: Bool) -> some View {
        Button {
            pickingFor = m
            isPicking = true
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if let p = photo(at: m), isOpen {
                        Color.clear.overlay { StoredPhoto(photo: p, side: 480) }.clipped()
                    } else {
                        Theme.surface
                        DogStill(look: DogLook(name: dog.name, breed: dog.breed, months: m, coatIndex: dog.coatIndex, isMale: dog.isMale, tailRest: dog.tailRest))
                            .opacity(isOpen ? 0.9 : 0.15)
                    }
                }
                .frame(width: 92, height: 116)
                .clipShape(.rect(cornerRadius: 14))
                Text(isLast ? "지금" : Age.text(months: m)).font(.footnote)
                Text(isOpen ? (photo(at: m) == nil ? "사진 넣기" : " ") : "곧 만나요").font(.caption).foregroundStyle(isOpen ? Theme.trail : Theme.muted)
            }
        }
        .buttonStyle(.plain)
        .disabled(!isOpen)
        .accessibilityLabel("\(Age.text(months: m)) 시기" + (photo(at: m) == nil ? ", 사진 없음" : ", 사진 있음"))
    }
}

private struct SpecialDaysSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var days: [SpecialDay]
    var dog: Dog
    @State private var isAdding = false
    @State private var title = ""
    @State private var date = Date.now
    @State private var isYearly = true

    init(dog: Dog) {
        self.dog = dog
        let id = dog.id
        _days = Query(filter: #Predicate<SpecialDay> { $0.dogID == id })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("기다리는 날").font(.title3.weight(.semibold))
                Spacer()
                Button { isAdding = true } label: { Image(systemName: "plus").frame(width: 44, height: 44) }.accessibilityLabel("기다리는 날 더하기")
            }
            if !dog.isBirthdayEstimated, dog.farewellAt == nil {
                row("생일", DDay.days(until: DDay.nextYearly(dog.birthday, after: .now, calendar: .current), from: .now, calendar: .current))
            }
            ForEach(days.sorted { $0.countdown < $1.countdown }) { d in
                row(d.title, d.countdown).contextMenu {
                    Button("지우기", role: .destructive) {
                        context.delete(d)
                        app.commit()
                    }
                }
            }
            if days.isEmpty, dog.isBirthdayEstimated { EmptyNote(title: "아직 정한 날이 없어요", text: "처음 만난 날이나 접종일을 적어 두면 며칠 남았는지 보여 드려요.") }
        }
        .sheet(isPresented: $isAdding) {
            NavigationStack {
                PineForm {
                    TextField("처음 만난 날", text: $title)
                    DatePicker("날짜", selection: $date, displayedComponents: .date)
                    Toggle("해마다 돌아와요", isOn: $isYearly)
                }
                .navigationTitle("기다리는 날")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("취소") { isAdding = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("저장") {
                            context.insert(SpecialDay(title: title, date: date, isYearly: isYearly, dogID: dog.id))
                            app.commit()
                            title = ""
                            isAdding = false
                        }
                        .disabled(title.isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func row(_ title: String, _ days: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(DDay.text(days)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

private struct HealthSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    var dog: Dog
    var notes: [CareNote]
    @State private var isAdding = false

    /// 몸무게를 두 번 이상 적었으면 변화를 선으로 보여 준다. 좋고 나쁨은 판단하지 않는다.
    @ViewBuilder private var weights: some View {
        let points = notes.filter { $0.kind == .weight && $0.value != nil }.sorted { $0.date < $1.date }
        if points.count >= 2, let low = points.compactMap(\.value).min(), let high = points.compactMap(\.value).max() {
            let room = max(0.5, (high - low) * 0.3)
            Chart(points) { n in
                LineMark(x: .value("날짜", n.date), y: .value("kg", n.value ?? 0)).interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                PointMark(x: .value("날짜", n.date), y: .value("kg", n.value ?? 0)).symbolSize(36)
            }
            .foregroundStyle(Theme.ink)
            .chartYScale(domain: max(0, low - room)...(high + room))
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(Theme.line)
                AxisValueLabel { if let kg = v.as(Double.self) { Text("\(kg.formatted(.number.precision(.fractionLength(0...1))))kg") } }
            } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.month().day()) } }
            .frame(height: 140)
            .padding(16)
            .background(Theme.surface, in: .rect(cornerRadius: 20))
            .accessibilityLabel("몸무게 변화")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("건강 메모").font(.title3.weight(.semibold))
                Spacer()
                Button { isAdding = true } label: { Image(systemName: "plus").frame(width: 44, height: 44) }.accessibilityLabel("건강 메모 더하기")
            }
            if notes.isEmpty { EmptyNote(title: "아직 메모가 없어요", text: "몸무게, 예방접종, 병원 기록을 적어 두면 병원에서 바로 보여 줄 수 있어요.") }
            weights
            ForEach(notes.prefix(8)) { n in
                HStack(alignment: .firstTextBaseline) {
                    Text(n.date.formatted(.dateTime.year(.twoDigits).month(.twoDigits).day(.twoDigits))).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
                    Text(n.kind.title).font(.subheadline.weight(.semibold))
                    Text([n.value.map { "\($0.formatted(.number.precision(.fractionLength(0...2))))kg" }, n.text.isEmpty ? nil : n.text].compactMap { $0 }.joined(separator: " ")).lineLimit(2)
                    Spacer()
                }
                .frame(minHeight: 36)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
                .contextMenu {
                    Button("지우기", role: .destructive) {
                        context.delete(n)
                        app.commit()
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) { NoteEditor(day: .now, kind: .weight, canPickDay: true, dogID: dog.id) }
    }
}

private struct CareSection: View {
    @Environment(AppModel.self) private var app
    @Bindable var dog: Dog
    @State private var isEditing = false
    @State private var isSayingFarewell = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("강아지 정보 고치기") { isEditing = true }.buttonStyle(.quiet)
            if dog.farewellAt == nil {
                Toggle(isOn: .init(get: { dog.restingSince != nil }, set: { on in
                    dog.restingSince = on ? .now : nil
                    app.commit()
                    app.planReminders()
                })) {
                    VStack(alignment: .leading) {
                        Text("쉬어 가기")
                        Text("아픈 날이나 여행 중에 산책 권유와 알림을 멈춰요.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
                if dog.recallStartedAt != nil {
                    Button("지금 나이로 보기") {
                        dog.recallStartedAt = nil
                        app.commit()
                    }
                    .buttonStyle(.quiet)
                }
                Button("이별했어요") { isSayingFarewell = true }.font(.footnote).buttonStyle(PlainTextButtonStyle(color: Theme.muted))
            } else {
                Text("말해 줘서 고마워요. \(dog.name.with(.with))의 기록은 그대로 간직할게요. 알림은 모두 멈췄어요.").font(.subheadline)
                Button("잘못 눌렀어요") {
                    dog.farewellAt = nil
                    app.commit()
                    Task { await app.shareDogs() }
                    app.planReminders()
                }
                .font(.footnote).buttonStyle(.text)
            }
        }
        .sheet(isPresented: $isEditing) { NavigationStack { DogEditor(dog: dog) } }
        .confirmationDialog("\(dog.name.with(.with)) 이별했나요?", isPresented: $isSayingFarewell, titleVisibility: .visible) {
            Button("네, 기록을 간직할게요") {
                dog.farewellAt = .now
                app.commit()
                Task { await app.shareDogs() }
                app.planReminders()
            }
            Button("아니요", role: .cancel) {}
        } message: { Text("알림과 생일 인사, 성장이 멈추고 기록은 모두 남아요. 언제든 되돌릴 수 있어요.") }
    }
}

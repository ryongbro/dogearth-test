import DogEarthCore
import MapKit
import SwiftData
import SwiftUI

/// 걸은 길이 날짜마다 그려진 달력.
struct RecordsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var month = Date.now
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var isAddingWalk = false
    @State private var isAddingNote = false
    @State private var canUndoDelete = false
    @State private var memory: (walk: Walk, label: String)?
    /// 막 지나간 달이나 해. 새달의 달력이 비어 있는 첫 주에만 돌아보게 한다.
    @State private var past: (month: Date, isYear: Bool)?
    @State private var showPast = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let memory {
                        NavigationLink(value: memory.walk) { MemoryRow(walk: memory.walk, label: memory.label) }.buttonStyle(.plain)
                    }
                    if let past {
                        Button("\(past.month.formatted(past.isYear ? .dateTime.year() : .dateTime.month(.wide)))에 걸은 길 보기") { showPast = true }
                            .buttonStyle(.quiet)
                            .sheet(isPresented: $showPast) { PosterView(month: past.month, showsYear: past.isYear) }
                    }
                    MonthSection(month: $month, day: $day)
                }
                .padding(20)
            }
            .onAppear(perform: remember)
            .background(Theme.ground)
            .navigationTitle("기록")
            .toolbar {
                NavigationLink { AlbumView() } label: { Label("사진", systemImage: "photo.on.rectangle") }
                Menu {
                    Button("빠뜨린 산책 적기", systemImage: "figure.walk") { isAddingWalk = true }
                    Button("하루 기록 적기", systemImage: "square.and.pencil") { isAddingNote = true }
                } label: { Label("추가", systemImage: "plus") }
            }
            .navigationDestination(for: Walk.self) { WalkDetailView(walk: $0, onDelete: delete) }
            .sheet(isPresented: $isAddingWalk) { ManualWalkView(day: day) }
            .sheet(isPresented: $isAddingNote) { NoteEditor(day: day) }
            .safeAreaInset(edge: .bottom) { if canUndoDelete { undoBar } }
        }
    }

    private func delete(_ w: Walk) {
        if memory?.walk.id == w.id { memory = nil }
        context.undoManager = context.undoManager ?? UndoManager()
        context.undoManager?.beginUndoGrouping()
        context.delete(w)
        context.undoManager?.endUndoGrouping()
        canUndoDelete = true
    }

    /// 지운 산책은 이 줄이 사라질 때까지 되돌릴 수 있다.
    private var undoBar: some View {
        HStack {
            Text("산책을 지웠어요.")
            Spacer()
            Button("되돌리기") {
                context.undoManager?.undo()
                app.commit()
                remember()
                canUndoDelete = false
            }
            .fontWeight(.semibold)
            .buttonStyle(.text)
        }
        .padding(.horizontal, 20)
        .background(Theme.surface, in: .capsule)
        .padding()
        .task {
            try? await Task.sleep(for: .seconds(8))
            app.commit()
            app.planReminders()
            canUndoDelete = false
        }
    }

    /// 오늘과 같은 날의 지난 산책 가운데 가장 오래된 것.
    private func remember() {
        past = findPast()
        var earliest = FetchDescriptor<Walk>(sortBy: [SortDescriptor(\.startedAt)])
        earliest.fetchLimit = 1
        memory = app.fetch(earliest).first.flatMap { first in
            for (day, label) in Memory.days(since: first.startedAt, now: .now, calendar: .current) {
                let start = day.start, end = day.end
                var d = FetchDescriptor<Walk>(predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end }, sortBy: [SortDescriptor(\.startedAt)])
                d.fetchLimit = 1
                if let w = app.fetch(d).first { return (w, label) }
            }
            return nil
        }
    }
}

extension RecordsView {
    private func findPast() -> (month: Date, isYear: Bool)? {
        let cal = Calendar.current
        guard cal.component(.day, from: .now) <= 7, let last = cal.date(byAdding: .month, value: -1, to: .now) else { return nil }
        let isYear = cal.component(.month, from: .now) == 1
        guard let span = cal.dateInterval(of: isYear ? .year : .month, for: last) else { return nil }
        let start = span.start, end = span.end
        let count = try? context.fetchCount(FetchDescriptor<Walk>(predicate: #Predicate { $0.startedAt >= start && $0.startedAt < end && !$0.isManual }))
        return (count ?? 0) > 0 ? (last, isYear) : nil
    }
}

/// 한 달의 달력과 고른 날의 기록. 그 달의 기록만 읽으므로 몇 년 치가 쌓여도 느려지지 않는다.
private struct MonthSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query private var walks: [Walk]
    @Query private var notes: [CareNote]
    @Binding var month: Date
    @Binding var day: Date
    @State private var showPoster = false
    private let cal = Calendar.current

    init(month: Binding<Date>, day: Binding<Date>) {
        _month = month
        _day = day
        let span = Calendar.current.dateInterval(of: .month, for: month.wrappedValue) ?? DateInterval(start: month.wrappedValue, duration: 0)
        let start = span.start, end = span.end
        _walks = Query(filter: #Predicate<Walk> { $0.startedAt >= start && $0.startedAt < end }, sort: \.startedAt, order: .reverse)
        _notes = Query(filter: #Predicate<CareNote> { $0.date >= start && $0.date < end }, sort: \.date, order: .reverse)
    }

    var body: some View {
        let byDay = Dictionary(grouping: walks) { cal.startOfDay(for: $0.startedAt) }
        monthHeader
        MonthView(grid: MonthGrid(containing: month, calendar: cal), walks: byDay, notes: Set(notes.map { cal.startOfDay(for: $0.date) }), selected: $day)
        Divider()
        dayList(byDay[day] ?? [])
    }

    private var monthHeader: some View {
        let days = Set(walks.map { cal.startOfDay(for: $0.startedAt) }).count
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(month.formatted(.dateTime.year().month(.wide))).font(.title2.weight(.semibold))
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("이전 달")
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.accessibilityLabel("다음 달")
                    .disabled(cal.isDate(month, equalTo: .now, toGranularity: .month))
            }
            Text(days == 0 ? "이 달의 길은 아직 비어 있어요." : "\(days)일 함께 걸었어요. 모두 \(Format.distanceText(walks.reduce(0) { $0 + $1.distance }))예요.")
                .font(.subheadline).foregroundStyle(Theme.muted)
            if walks.contains(where: \.hasRoute) {
                Button("한 장으로 모아 보기") { showPoster = true }.font(.subheadline.weight(.semibold)).buttonStyle(.text)
            }
        }
        .sheet(isPresented: $showPoster) { PosterView(month: month) }
    }

    private func move(_ n: Int) {
        guard let m = cal.date(byAdding: .month, value: n, to: month) else { return }
        month = m
        let first = MonthGrid(containing: m, calendar: cal).first
        day = cal.isDate(m, equalTo: .now, toGranularity: .month) ? cal.startOfDay(for: .now) : first
    }

    private func dayList(_ walks: [Walk]) -> some View {
        let todays = notes.filter { cal.isDate($0.date, inSameDayAs: day) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(day.formatted(.dateTime.month().day().weekday(.wide))).font(.headline)
            if walks.isEmpty, todays.isEmpty { EmptyNote(title: "기록이 없는 날이에요", text: "오른쪽 위 더하기로 빠뜨린 산책이나 하루 기록을 적을 수 있어요.") }
            ForEach(walks) { w in
                NavigationLink(value: w) { WalkRow(walk: w) }.buttonStyle(.plain)
            }
            ForEach(todays) { n in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.kind.title).font(.subheadline.weight(.semibold))
                        if let v = n.value { Text("\(v.formatted(.number.precision(.fractionLength(0...2))))kg") }
                        if !n.text.isEmpty { Text(n.text) }
                    }
                    Spacer()
                    Menu { Button("지우기", role: .destructive) { deleteNote(n) } } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.accessibilityLabel("\(n.kind.title) 더 보기")
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func deleteNote(_ n: CareNote) {
        context.delete(n)
        app.commit()
    }
}

private struct MonthView: View {
    var grid: MonthGrid
    var walks: [Date: [Walk]]
    var notes: Set<Date>
    @Binding var selected: Date
    private let cal = Calendar.current

    var body: some View {
        Grid(horizontalSpacing: 2, verticalSpacing: 6) {
            GridRow {
                ForEach(0..<7, id: \.self) { i in
                    Text(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1 + i) % 7]).font(.caption).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(grid.weeks, id: \.self) { week in
                GridRow {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, d in
                        if let d { cell(d) } else { Color.clear.frame(height: 62) }
                    }
                }
            }
        }
    }

    private func cell(_ d: Date) -> some View {
        let mine = walks[d] ?? []
        let isSelected = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDateInToday(d)
        return Button { selected = d } label: {
            VStack(spacing: 2) {
                Text(cal.component(.day, from: d), format: .number.grouping(.never))
                    .font(.caption.weight(isToday ? .bold : .regular))
                    .underline(isToday)
                    .foregroundStyle(d > .now ? Theme.muted.opacity(0.6) : Theme.ink)
                Group {
                    if let longest = mine.max(by: { $0.distance < $1.distance }) {
                        RouteGlyph(segments: longest.glyph)
                    } else if notes.contains(d) {
                        Capsule().fill(Theme.muted).frame(width: 12, height: 2)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 32)
            }
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(isSelected ? Theme.surface : .clear, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(.dateTime.month().day()) + (mine.isEmpty ? "" : ", 산책 \(mine.count)번"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 오늘과 같은 날의 지난 산책 한 장.
private struct MemoryRow: View {
    var walk: Walk
    var label: String

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Theme.pine
                if let p = walk.sortedPhotos.first {
                    Color.clear.overlay { StoredPhoto(photo: p, side: 360) }
                } else {
                    RouteLine(segments: walk.glyph).stroke(Theme.brass, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).padding(16)
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(.rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.headline)
                Text(walk.memo.isEmpty ? "\(Format.distanceText(walk.distance))를 함께 걸었어요." : walk.memo).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct WalkRow: View {
    var walk: Walk
    var body: some View {
        HStack(spacing: 16) {
            RouteGlyph(segments: walk.glyph).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(walk.startedAt.formatted(date: .omitted, time: .shortened)).font(.body.weight(.semibold))
                Text("\(Format.distanceText(walk.distance)), \(Format.duration(walk.elapsed))").font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            if let p = walk.sortedPhotos.first {
                StoredPhoto(photo: p, side: 200).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
            }
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
    }
}

struct WalkDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Query private var dogs: [Dog]
    @Bindable var walk: Walk
    var onDelete: (Walk) -> Void
    @State private var showPostcard = false
    @State private var isEditing = false
    @State private var loaded: (segments: [[TrackPoint]], marks: [WalkMark])?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let loaded, !loaded.segments.isEmpty {
                    Map(interactionModes: [.pan, .zoom]) {
                        RouteOnMap(route: loaded.segments.map { $0.map(\.coordinate) })
                        MarksOnMap(marks: loaded.marks)
                    }
                    .frame(height: 320)
                    .clipShape(.rect(cornerRadius: 20))
                    .accessibilityLabel("걸은 길 지도")
                }
                HStack(alignment: .lastTextBaseline) {
                    Text(Format.distanceText(walk.distance)).font(.figure(44))
                    Spacer()
                    Text(Format.duration(walk.elapsed)).font(.title2)
                }
                if let loaded, loaded.segments.count > 1, !walk.isManual {
                    Text("중간에 쉬었거나 위치가 잠깐 끊긴 곳은 이어 그리지 않았어요. 거리는 고칠 수 있어요.").font(.subheadline).foregroundStyle(Theme.muted)
                }
                let who = dogs.filter { walk.dogIDs.contains($0.id) }.map(\.name)
                if !who.isEmpty { LabeledContent("함께 간 강아지", value: who.formatted(.list(type: .and))) }
                if let f = walk.friendDog { LabeledContent("함께 걸은 친구", value: f) }
                if let m = walk.mood { LabeledContent("기분", value: m) }
                if let t = walk.temperature { LabeledContent("기온", value: "\(Int(t.rounded()))도") }
                ForEach(WalkMark.Kind.allCases, id: \.self) { k in
                    let n = loaded?.marks.filter { $0.kind == k }.count ?? 0
                    if n > 0 { LabeledContent(k.title, value: "\(n)번") }
                }
                if !walk.memo.isEmpty { Text(walk.memo) }
                ForEach(walk.sortedPhotos) { p in
                    StoredPhoto(photo: p, side: 1400).clipShape(.rect(cornerRadius: 12)).accessibilityLabel("산책 사진")
                }
                Button("엽서 보기") { showPostcard = true }.buttonStyle(.quiet)
            }
            .padding(20)
        }
        .background(Theme.ground)
        .navigationTitle(walk.startedAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("거리와 시간 고치기", systemImage: "pencil") { isEditing = true }
                if let f = gpx { ShareLink("경로 파일 내보내기", item: f) }
                Button("산책 지우기", systemImage: "trash", role: .destructive) {
                    dismiss()
                    onDelete(walk)
                }
            } label: { Label("더 보기", systemImage: "ellipsis") }
        }
        .sheet(isPresented: $showPostcard) { PostcardView(walk: walk) }
        .sheet(isPresented: $isEditing) { ManualWalkView(day: walk.startedAt, walk: walk) }
        .task { if loaded == nil { loaded = (walk.segments, walk.marks) } }
    }

    private var gpx: URL? {
        guard let loaded, !loaded.segments.isEmpty else { return nil }
        let url = URL.temporaryDirectory.appendingPathComponent("DogEarth-\(walk.startedAt.formatted(.iso8601.year().month().day())).gpx")
        try? GPX.document(name: walk.postcard(dogs: dogs).title, segments: loaded.segments).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct ManualWalkView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var walks: [Walk]
    var day: Date
    var walk: Walk?
    @State private var start = Date.now
    @State private var minutes = 30
    @State private var km: Double? = 1.0

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("시작한 때", selection: $start, in: ...Date.now)
                Stepper("걸은 시간 \(Format.duration(Double(minutes) * 60))", value: $minutes, in: 1...600, step: minutes < 60 ? 1 : 5)
                LabeledContent("거리(km)") {
                    TextField("0", value: $km, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(walk == nil ? "빠뜨린 산책" : "산책 고치기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장") { save() } }
            }
            .onAppear {
                if let walk {
                    start = walk.startedAt
                    minutes = max(1, Int((walk.elapsed / 60).rounded()))
                    km = (walk.distance / 10).rounded() / 100
                } else {
                    let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
                    start = min(.now, Calendar.current.date(bySettingHour: now.hour ?? 12, minute: now.minute ?? 0, second: 0, of: day) ?? .now)
                }
            }
        }
        .noticeAlert(app)
        .presentationDetents([.medium])
    }

    private func save() {
        let meters = min(200_000, max(0, (km ?? 0) * 1000)), seconds = Double(minutes) * 60
        if let walk {
            // 건드리지 않은 값은 반올림으로 바뀌지 않게 둔다.
            if abs(walk.distance - meters) >= 10 { walk.distance = meters }
            if abs(walk.elapsed - seconds) >= 60 { walk.elapsed = seconds }
            walk.endedAt = start + walk.endedAt.timeIntervalSince(walk.startedAt)
            walk.startedAt = start
        } else {
            context.insert(Walk(manualStart: start, elapsed: seconds, distance: meters, dogIDs: app.walkingDogs.map(\.id), number: walks.count + 1))
        }
        if app.commit() {
            app.planReminders()
            dismiss()
        }
    }
}

struct NoteEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    @State var day: Date
    @State var kind = CareNote.Kind.diary
    /// 지난 접종이나 병원 날을 뒤늦게 적을 때.
    var canPickDay = false
    /// 정하지 않으면 함께 걷는 강아지로 시작한다.
    @State var dogID: UUID?
    @State private var text = ""
    @State private var kg: Double?

    var body: some View {
        NavigationStack {
            Form {
                Picker("종류", selection: $kind) { ForEach(CareNote.Kind.writable, id: \.self) { Text($0.title).tag($0) } }
                if canPickDay { DatePicker("날짜", selection: $day, in: ...Date.now, displayedComponents: .date) }
                if dogs.count > 1 { Picker("강아지", selection: $dogID) { ForEach(dogs) { Text($0.name).tag(Optional($0.id)) } } }
                if kind == .weight {
                    LabeledContent("몸무게(kg)") { TextField("0.0", value: $kg, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                }
                TextField(kind == .diary ? "오늘 있었던 일" : "메모", text: $text, axis: .vertical).lineLimit(3...10)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(day.formatted(.dateTime.month().day()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") {
                        context.insert(CareNote(kind: kind, date: day, text: text, value: kind == .weight ? kg : nil, dogID: dogID ?? dogs.first?.id))
                        if app.commit() { dismiss() }
                    }
                    .disabled(kind == .weight ? (kg ?? 0) <= 0 : text.isEmpty && kind == .diary)
                }
            }
            .onAppear { dogID = dogID ?? app.walkingDogs.first?.id }
        }
        .noticeAlert(app)
        .presentationDetents([.medium, .large])
    }
}

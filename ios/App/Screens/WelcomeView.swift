import DogEarthCore
import SwiftData
import SwiftUI

/// 처음 시작. 이름과 견종만 있으면 바로 만날 수 있다.
struct WelcomeView: View {
    @State private var hasBegun = false

    var body: some View {
        if hasBegun {
            NavigationStack { DogEditor(dog: nil) }
        } else {
            ZStack(alignment: .bottomLeading) {
                PlaceScene(date: Calendar.current.date(bySettingHour: 18, minute: 40, second: 0, of: .now) ?? .now, weather: nil, trails: []) {
                    DogFigure(look: DogLook(name: "강아지", breed: .find("mix"), months: 36, coatIndex: 0, isMale: true))
                }
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("같이 걸은 길이\n쌓이는 곳").font(.largeTitle.weight(.semibold))
                        Text("산책 기록은 가입 없이 바로 쓸 수 있고, 이\u{00A0}아이폰에만 저장돼요.").font(.body)
                    }
                    .foregroundStyle(Theme.ivory)
                    Button("우리 강아지 소개하기") { hasBegun = true }.buttonStyle(.lead)
                }
                .padding(24)
            }
        }
    }
}

struct DogEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.modelContext) private var context
    var dog: Dog?

    @State private var name = ""
    @State private var breedID = "mix"
    @State private var knowsBirthday = true
    @State private var birthday = Calendar.current.date(byAdding: .year, value: -3, to: .now) ?? .now
    @State private var months = 36
    @State private var isMale = true
    @State private var coatIndex = 0
    @State private var tailRest: Double?
    @State private var ownerCall = ""
    @State private var isLoaded = false

    private var breed: Breed { .find(breedID) }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var shownMonths: Double { knowsBirthday ? Age.months(from: birthday, to: .now, calendar: .current) : Double(months) }

    var body: some View {
        PineForm {
            Section {
                // 그림 둘레의 여백이 넓어 칸보다 크게 그리고 넘치는 곳을 자른다.
                Color.clear
                    .frame(height: 190)
                    .overlay {
                        DogFigure(look: DogLook(name: trimmed.isEmpty ? "강아지" : trimmed, breed: breed, months: shownMonths, coatIndex: coatIndex, isMale: isMale, tailRest: tailRest))
                            .frame(width: 440, height: 440)
                            .offset(y: 16)
                    }
                    .clipped()
                    .listRowBackground(Color(hex: "#A9C4C9"))
            }
            Section {
                TextField("이름", text: $name).accessibilityIdentifier("dog-name")
                Picker("견종", selection: $breedID) { ForEach(Breed.all) { Text($0.name).tag($0.id) } }
                Picker("털색", selection: $coatIndex) {
                    ForEach(Array(breed.coats.enumerated()), id: \.offset) { i, c in Text(c.name).tag(i) }
                }
                Picker("성별", selection: $isMale) {
                    Text("남자아이").tag(true)
                    Text("여자아이").tag(false)
                }
                // 첫 만남에서는 꼭 필요한 것만 묻는다.
                if dog != nil { Toggle("평소에 꼬리를 내리고 다녀요", isOn: .init(get: { tailRest != nil }, set: { tailRest = $0 ? Dog.lowTail : nil })) }
            }
            Section {
                Toggle("생일을 알아요", isOn: $knowsBirthday)
                if knowsBirthday {
                    DatePicker("생일", selection: $birthday, in: ...Date.now, displayedComponents: .date)
                } else {
                    Stepper("나이 \(Age.text(months: Double(months)))", value: $months, in: 1...300, step: months < 24 ? 1 : 6)
                }
            } footer: {
                Text("지금 \(Age.text(months: shownMonths)), \(LifeStage.at(months: shownMonths, size: breed.size).title)이에요.")
            }
            if dog == nil {
                Section {
                    TextField("엄마, 아빠, 누나", text: $ownerCall)
                } header: { Text("강아지가 나를 부르는 말") } footer: { Text("비워 두어도 괜찮아요. 설정에서 바꿀 수 있어요.") }
            }
        }
        .navigationTitle(dog == nil ? "우리 강아지" : "강아지 정보")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 처음 시작할 때는 돌아갈 곳이 없다.
            if isPresented { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
            if dog != nil { ToolbarItem(placement: .confirmationAction) { Button("저장") { save() }.disabled(trimmed.isEmpty).accessibilityIdentifier("dog-save") } }
        }
        .safeAreaInset(edge: .bottom) {
            if dog == nil {
                Button(trimmed.isEmpty ? "이름을 적어 주세요" : "\(trimmed.with(.with)) 시작하기") { save() }
                    .buttonStyle(.lead)
                    .disabled(trimmed.isEmpty)
                    .accessibilityIdentifier("dog-save")
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Theme.ground)
            }
        }
        .onChange(of: breedID) { if coatIndex >= breed.coats.count { coatIndex = 0 } }
        .onAppear(perform: load)
        .noticeAlert(app)
    }

    private func load() {
        guard !isLoaded else { return }
        isLoaded = true
        ownerCall = app.preferences.ownerCall
        guard let dog else { return }
        name = dog.name
        breedID = dog.breedID
        birthday = dog.birthday
        knowsBirthday = !dog.isBirthdayEstimated
        months = max(1, Int(dog.months()))
        isMale = dog.isMale
        coatIndex = dog.coatIndex
        tailRest = dog.tailRest
    }

    private func save() {
        let born: Date
        if knowsBirthday { born = birthday } else if let dog, dog.isBirthdayEstimated, months == max(1, Int(dog.months())) { born = dog.birthday } else {
            born = Age.birthday(months: months, now: .now, calendar: .current)
        }
        if let dog {
            dog.name = trimmed
            dog.breedID = breedID
            dog.birthday = born
            dog.isBirthdayEstimated = !knowsBirthday
            dog.isMale = isMale
            dog.coatIndex = coatIndex
            dog.tailRest = tailRest
        } else {
            let new = Dog(name: trimmed, breedID: breedID, birthday: born, isBirthdayEstimated: !knowsBirthday, isMale: isMale, coatIndex: coatIndex)
            new.tailRest = tailRest
            context.insert(new)
            app.preferences.ownerCall = ownerCall
        }
        if app.commit() {
            Task { await app.shareDogs() }
            dismiss()
        }
    }
}

import AuthenticationServices
import DogEarthCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var isSettingHome = false
    @State private var exported: URL?
    @State private var isExporting = false
    @State private var remindersDenied = false

    var body: some View {
        @Bindable var prefs = app.preferences
        NavigationStack {
            Form {
                Section {
                    LabeledContent("나를 부르는 말") { TextField("엄마, 아빠, 누나", text: $prefs.ownerCall).multilineTextAlignment(.trailing) }
                }
                Section {
                    Toggle("산책할 시간에 알리기", isOn: .init(get: { prefs.reminders.isOn }, set: { setReminders($0) }))
                    if prefs.reminders.isOn {
                        Picker("시간", selection: .init(get: { prefs.reminders.timing == .usual }, set: { usual in
                            prefs.reminders.timing = usual ? .usual : .fixed(minuteOfDay: 19 * 60)
                            app.planReminders()
                        })) {
                            Text("평소 산책 시간에").tag(true)
                            Text("직접 정하기").tag(false)
                        }
                        if case .fixed(let m) = prefs.reminders.timing {
                            DatePicker("알릴 시각", selection: .init(get: { Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now }, set: {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                                prefs.reminders.timing = .fixed(minuteOfDay: (c.hour ?? 19) * 60 + (c.minute ?? 0))
                                app.planReminders()
                            }), displayedComponents: .hourAndMinute)
                        }
                    }
                    if remindersDenied { Button("아이폰 설정에서 알림 허용하기") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) } }
                } footer: { Text("하루 한 번만 알려요. 이미 다녀온 날은 쉬고, 며칠 동안 답이 없으면 저절로 줄여요. 잠금화면에서 내용을 숨기려면 아이폰 설정의 알림에서 미리보기를 꺼 주세요.") }
                Section {
                    if prefs.homeZone == nil {
                        Button(isSettingHome ? "위치를 찾는 중" : "지금 있는 곳을 집으로 정하기") { setHome() }.disabled(isSettingHome)
                    } else {
                        LabeledContent("집 둘레 200m", value: "감추는 중")
                        Button("집 위치 지우기", role: .destructive) { try? prefs.setHome(nil) }
                    }
                } header: { Text("집 근처 감추기") } footer: { Text("위치를 공유할 때 집 근처의 좌표를 보내지 않아요. 집 위치는 이 아이폰에만 저장돼요.") }
                Section {
                    if let exported { ShareLink("내보낸 파일 보내기", item: exported) } else { Button(isExporting ? "모으는 중" : "모든 기록 내보내기") { export() }.disabled(isExporting) }
                } footer: { Text("강아지, 산책, 하루 기록과 사진을 파일 하나로 모아요.") }
                if app.sharing.phase == .ready { AccountSection() }
                Section {
                    NavigationLink("이용약관") { LegalView(document: .terms) }
                    NavigationLink("개인정보 처리방침") { LegalView(document: .privacy) }
                    NavigationLink("위치정보 이용약관") { LegalView(document: .location) }
                    NavigationLink("만든 재료와 출처") { LegalView(document: .credits) }
                    LabeledContent("버전", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
        }
        .noticeAlert(app)
        .sharingAlert(app.sharing)
    }

    private func export() {
        isExporting = true
        Task {
            // 사진이 많으면 몇 초 걸린다. 단추가 바뀐 뒤에 시작한다.
            try? await Task.sleep(for: .seconds(0.1))
            exported = app.exportAll()
            isExporting = false
        }
    }

    private func setReminders(_ on: Bool) {
        guard on else {
            app.preferences.reminders.isOn = false
            app.planReminders()
            return
        }
        Task {
            let allowed = await app.reminders.requestPermission()
            remindersDenied = !allowed
            app.preferences.reminders.isOn = allowed
            app.planReminders()
        }
    }

    private func setHome() {
        if app.recorder.authorization == .notDetermined {
            app.recorder.requestPermission()
            app.notice = "위치를 허용한 뒤 한 번 더 눌러 주세요."
            return
        }
        isSettingHome = true
        Task {
            // 오차가 큰 위치를 집으로 삼으면 진짜 집이 숨김 구역 밖에 놓일 수 있다.
            if let l = await app.recorder.currentLocation(), l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 100 {
                do { try app.preferences.setHome(Coordinate(lat: l.coordinate.latitude, lng: l.coordinate.longitude)) } catch { app.notice = "집 위치를 저장하지 못했어요." }
            } else {
                app.notice = "정확한 위치를 찾지 못했어요. 창가나 밖에서 다시 시도해 주세요."
            }
            isSettingHome = false
        }
    }
}

private struct AccountSection: View {
    @Environment(AppModel.self) private var app
    @State private var isDeleting = false
    @State private var blocked: [BlockedMember] = []
    @State private var data: URL?
    @State private var isRenaming = false
    @State private var nickname = ""

    var body: some View {
        Section {
            Button {
                nickname = app.sharing.me?.member?.nickname ?? ""
                isRenaming = true
            } label: { LabeledContent("친구에게 보이는 이름", value: app.sharing.me?.member?.nickname ?? "").foregroundStyle(Theme.ink) }
            .alert("친구에게 보이는 이름", isPresented: $isRenaming) {
                TextField("위스키네", text: $nickname)
                Button("취소", role: .cancel) {}
                Button("바꾸기") {
                    let new = nickname.trimmingCharacters(in: .whitespaces)
                    if (1...20).contains(new.count) { Task { await app.sharing.rename(new) } }
                }
            } message: { Text("20자까지 쓸 수 있어요.") }
            if app.sharing.me?.locationConsent == true { Button("위치 공유 동의 거두기") { Task { _ = await app.sharing.giveLocationConsent(false) } } }
            ForEach(blocked) { b in
                HStack {
                    Text("\(b.nickname) 차단됨")
                    Spacer()
                    Button("풀기") {
                        Task {
                            _ = await app.sharing.value { try await $0.unblock(b.id) }
                            await loadBlocked()
                        }
                    }
                }
            }
            if let data { ShareLink("서버에 있는 내 정보 보내기", item: data) } else {
                Button("서버에 있는 내 정보 받기") {
                    Task {
                        guard let d = await app.sharing.value({ try await $0.exportData() }) else { return }
                        let url = URL.temporaryDirectory.appendingPathComponent("DogEarth-server.json")
                        try? d.write(to: url)
                        data = url
                    }
                }
            }
            Button("회원 탈퇴", role: .destructive) { isDeleting = true }
        } header: { Text("친구 계정") }
        .task { await loadBlocked() }
        .sheet(isPresented: $isDeleting) { DeleteAccountView() }
    }

    private func loadBlocked() async { blocked = await app.sharing.value { try await $0.blocked() } ?? [] }
}

private struct DeleteAccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var result: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let result {
                Text("탈퇴했어요").font(.title2.weight(.semibold))
                Text(result ? "서버의 정보와 Apple 로그인 연결을 모두 지웠어요. 아이폰의 산책 기록은 그대로 있어요." : "서버의 정보는 지웠어요. Apple 로그인 연결은 아이폰 설정의 내 이름, 'Apple로 로그인'에서 끊어 주세요.")
                Button("닫기") { dismiss() }.buttonStyle(.lead)
            } else {
                Text("정말 탈퇴할까요?").font(.title2.weight(.semibold))
                Text("서버의 회원 정보, 강아지, 친구 관계, 위치 공유 기록이 바로 지워지고 되돌릴 수 없어요. 아이폰의 산책 기록은 남아요. 내가 친구의 위치를 본 기록에는 닉네임이 최대 6개월 남아요.")
                Text("본인 확인을 위해 한 번 더 로그인하면 탈퇴가 끝나요.").font(.subheadline).foregroundStyle(Theme.muted)
                SignInWithAppleButton(.continue) { app.sharing.prepare($0) } onCompletion: { r in
                    guard case .success(let a) = r else { return }
                    let code = (a.credential as? ASAuthorizationAppleIDCredential)?.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
                    Task { result = await app.sharing.deleteAccount(code: code) }
                }
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .frame(height: 54)
                Button("그만두기") { dismiss() }.buttonStyle(.quiet)
            }
        }
        .padding(24)
        .sharingAlert(app.sharing)
        .presentationDetents([.medium, .large])
    }
}

struct LegalView: View {
    enum Document { case terms, privacy, location, credits }
    var document: Document

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if document != .credits {
                    Text("출시 전에 전문가 검토를 거쳐 확정할 초안이에요.").font(.subheadline.weight(.semibold))
                }
                ForEach(paragraphs, id: \.self) { Text($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(Theme.ground)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        switch document {
        case .terms: "이용약관"
        case .privacy: "개인정보 처리방침"
        case .location: "위치정보 이용약관"
        case .credits: "만든 재료와 출처"
        }
    }

    private var paragraphs: [String] {
        switch document {
        case .terms: ["산책 기록은 로그인 없이 쓸 수 있습니다. 친구 기능은 만 14세 이상이 로그인해 씁니다.", "다른 사람을 괴롭히거나 동의 없이 위치를 확인하려는 목적으로 쓸 수 없습니다. 신고가 확인되면 친구 기능을 제한할 수 있습니다."]
        case .privacy: ["산책 경로, 사진, 일기, 건강 메모, 집 위치는 서버로 보내지 않습니다.", "친구 기능을 쓰면 Apple 로그인 식별값, 닉네임, 강아지의 이름·견종·털색·개월 수, 친구 관계, 동의 기록을 서버에 저장합니다. 탈퇴하면 바로 지웁니다."]
        case .location: ["직접 공유를 켠 동안에만, 고른 친구에게 지금 위치를 보여 줍니다. 서버에는 최근 위치 한 곳만 두고 공유가 끝나면 지웁니다.", "내 위치를 본 사람과 시각은 6개월 동안 보관하고 앱에서 확인할 수 있습니다. 동의는 언제든 거둘 수 있습니다."]
        case .credits: ["지도: Apple 지도", "날씨: Apple Weather. 산책 안내는 이 날씨를 바탕으로 DogEarth가 따로 만든 것입니다.", "강아지 그림, 풍경, 산책 선: DogEarth가 직접 그렸습니다.", "산책 날씨 기준은 수의사가 검토한 해외 안내를 참고한 것이며 진단이 아닙니다. 강아지가 아파 보이면 동물병원에 문의해 주세요."]
        }
    }
}

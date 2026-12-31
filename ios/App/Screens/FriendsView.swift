import AuthenticationServices
@preconcurrency import AVFoundation
import CoreImage.CIFilterBuiltins
import DogEarthCore
import MapKit
import SwiftData
import SwiftUI

struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @State private var showInvite = false
    @State private var showScanner = false
    @State private var showViews = false
    @State private var scanned: String?

    var body: some View {
        @Bindable var sharing = app.sharing
        NavigationStack {
            Group {
                switch app.sharing.phase {
                case .unavailable: Pitch(title: "친구 기능은 준비 중이에요", showsLogin: false)
                case .signedOut: Pitch(title: app.sharing.pendingInvite == nil ? "아는 사람과만 만나요" : "초대를 받았어요. 로그인하면 이어서 볼 수 있어요.", showsLogin: true)
                case .connecting: ProgressView("친구를 불러오고 있어요").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .offline: offline
                case .needsRegistration: RegisterView()
                case .ready: list
                }
            }
            .background(Theme.ground)
            .navigationTitle("친구")
        }
        .sheet(item: .init(get: { app.sharing.phase == .ready ? sharing.pendingInvite.map(InviteToken.init) : nil }, set: { sharing.pendingInvite = $0?.id })) { AcceptInviteView(token: $0.id).sharingAlert(app.sharing) }
    }

    private var offline: some View {
        VStack(alignment: .leading, spacing: 16) {
            EmptyNote(title: "지금은 연결할 수 없어요", text: "인터넷 연결을 확인해 주세요. 산책 기록은 연결이 없어도 그대로 쓸 수 있어요.")
            Button("다시 연결하기") { Task { await app.sharing.load() } }.buttonStyle(.quiet)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var list: some View {
        List {
            if app.sharing.friends.contains(where: { $0.share != nil }) {
                Section { FriendMap().frame(height: 280).listRowInsets(EdgeInsets()) }
            }
            Section {
                ForEach(app.sharing.friends) { f in
                    NavigationLink { FriendDetail(friend: f) } label: { FriendRow(friend: f) }
                }
                if app.sharing.friends.isEmpty { EmptyNote(title: "아직 친구가 없어요", text: "산책길에서 만나면 서로 QR을 비추고, 멀리 있으면 초대 링크를 보내요.") }
            }
            Section {
                Button("내 초대 보여 주기") { showInvite = true }
                Button("친구 QR 읽기") { showScanner = true }
                Button("내 위치를 본 사람") { showViews = true }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await app.sharing.reloadFriends() }
        .task { await app.sharing.reloadFriends() }
        // 초대를 보여 주는 동안 맺은 친구가 바로 보이게 한다.
        .sheet(isPresented: $showInvite, onDismiss: { Task { await app.sharing.reloadFriends() } }) { InviteView() }
        // 읽기 화면이 다 내려간 뒤에 초대 화면을 올려야 겹치지 않는다.
        .sheet(isPresented: $showScanner, onDismiss: {
            app.sharing.pendingInvite = scanned
            scanned = nil
        }) { ScannerView { scanned = $0 } }
        .sheet(isPresented: $showViews) { ViewersView() }
    }
}

private struct InviteToken: Identifiable { var id: String }

private struct Pitch: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var title: String
    var showsLogin: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(title).font(.title2.weight(.semibold))
                promise("location.slash", "늘 꺼진 채로 시작해요", "산책할 때 내가 켜야만 보이고, 산책이 끝나면 저절로 꺼져요.")
                promise("person.crop.circle.badge.checkmark", "고른 친구에게만 보여요", "모르는 사람에게는 보이지 않아요. 누가 언제 봤는지도 알 수 있어요.")
                promise("house", "집 근처는 감춰요", "설정한 집 둘레 200m 안에서는 좌표를 보내지 않아요.")
                if showsLogin {
                    SignInWithAppleButton(.continue) { app.sharing.prepare($0) } onCompletion: { r in Task { await app.sharing.finishSignIn(r) } }
                        .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                        .frame(height: 54)
                        .clipShape(.capsule)
                    Text("산책 기록과 사진은 서버에 올리지 않아요. 로그인하지 않아도 산책 기록은 모두 쓸 수 있어요.").font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .padding(20)
        }
    }

    private func promise(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title3).frame(width: 28).foregroundStyle(Theme.trail).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RegisterView: View {
    @Environment(AppModel.self) private var app
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    @State private var nickname = ""
    @State private var isAdult = false
    @State private var agreesTerms = false
    @State private var agreesPrivacy = false
    @State private var isBusy = false

    var body: some View {
        Form {
            Section("친구에게 보일 이름") { TextField("위스키네", text: $nickname) }
            Section {
                Toggle("만 14세 이상이에요", isOn: $isAdult)
                Toggle("이용약관에 동의해요", isOn: $agreesTerms)
                NavigationLink("이용약관 읽기") { LegalView(document: .terms) }
                Toggle("개인정보 처리방침에 동의해요", isOn: $agreesPrivacy)
                NavigationLink("개인정보 처리방침 읽기") { LegalView(document: .privacy) }
            } footer: { Text("위치 공유 동의는 처음 공유를 켤 때 따로 여쭤봐요.") }
            Button(isBusy ? "만드는 중" : "시작하기") {
                isBusy = true
                Task {
                    await app.sharing.register(nickname: nickname.trimmingCharacters(in: .whitespaces), dogs: dogs.filter { $0.farewellAt == nil }.map(\.shared))
                    isBusy = false
                }
            }
            .disabled(isBusy || !isAdult || !agreesTerms || !agreesPrivacy || !(1...20).contains(nickname.trimmingCharacters(in: .whitespaces).count))
        }
        .scrollContentBackground(.hidden)
    }
}

extension Dog {
    /// 서버에 보내는 정보. 생일은 보내지 않는다.
    var shared: PublicDog { PublicDog(id: id, name: String(name.prefix(20)), breed: breedID, coat: String(coatIndex), ageMonths: min(360, Int(months()))) }
}

private struct FriendRow: View {
    var friend: Friend
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.nickname).font(.headline)
                if !friend.dogs.isEmpty { Text(friend.dogs.map(\.name).formatted(.list(type: .and))).font(.subheadline).foregroundStyle(Theme.muted) }
            }
            Spacer()
            if let s = friend.share { Text("산책 중, \(s.expiresAt.formatted(date: .omitted, time: .shortened))까지").font(.footnote).foregroundStyle(Theme.trail) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// 이 지도가 보이는 동안에만 친구 위치를 묻는다.
private struct FriendMap: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let shown = app.sharing.friends.compactMap { f in app.sharing.locations[f.id].map { (f, $0) } }
        Map(bounds: MapCameraBounds(minimumDistance: 900)) {
            UserAnnotation()
            ForEach(shown, id: \.0.id) { f, l in
                if let p = l.position {
                    Annotation(f.dogs.first?.name ?? f.nickname, coordinate: p.coordinate.cl) {
                        Image(systemName: "pawprint.fill").foregroundStyle(Theme.pine).frame(width: 36, height: 36).background(Theme.brass, in: .circle).overlay { Circle().stroke(Theme.pine, lineWidth: 2) }
                    }
                }
            }
        }
        .overlay(alignment: .top) {
            let hidden = shown.filter { $0.1.position == nil }.map(\.0.nickname)
            if !hidden.isEmpty {
                Text("\(hidden.formatted(.list(type: .and))): 잠시 숨김").font(.footnote).padding(.horizontal, 14).padding(.vertical, 8).background(Theme.surface, in: .capsule).padding(10)
            }
        }
        .task(id: phase) { if phase == .active { await app.sharing.watchFriends() } }
    }
}

private struct FriendDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var friend: Friend
    @State private var isRemoving = false
    @State private var isBlocking = false
    @State private var isReporting = false

    var body: some View {
        List {
            Section {
                ForEach(friend.dogs) { d in LabeledContent(d.name, value: "\(Breed.find(d.breed).name), \(Age.text(months: Double(d.ageMonths)))") }
                LabeledContent("친구가 된 날", value: friend.since.formatted(date: .long, time: .omitted))
            }
            Section {
                Button("친구 끊기") { isRemoving = true }
                Button("차단하기", role: .destructive) { isBlocking = true }
                Button("신고하기", role: .destructive) { isReporting = true }
            } footer: { Text("끊거나 차단하면 서로의 위치가 바로 보이지 않아요. 상대에게 알리지 않아요.") }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .navigationTitle(friend.nickname)
        .confirmationDialog("\(friend.nickname)님과 친구를 끊을까요?", isPresented: $isRemoving, titleVisibility: .visible) {
            Button("친구 끊기", role: .destructive) { leave { await app.sharing.remove(friend.id) } }
        }
        .confirmationDialog("\(friend.nickname)님을 차단할까요?", isPresented: $isBlocking, titleVisibility: .visible) {
            Button("차단하기", role: .destructive) { leave { await app.sharing.block(friend.id) } }
        } message: { Text("친구 관계가 끊기고 다시 초대할 수 없어요. 설정에서 풀 수 있어요.") }
        .sheet(isPresented: $isReporting) { ReportView(friend: friend) { dismiss() }.sharingAlert(app.sharing) }
    }

    private func leave(_ work: @escaping () async -> Void) {
        dismiss()
        Task { await work() }
    }
}

private struct ReportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var friend: Friend
    var onBlocked: () -> Void
    @State private var reason = ReportReason.harassment
    @State private var detail = ""
    @State private var alsoBlock = true

    var body: some View {
        NavigationStack {
            Form {
                Picker("이유", selection: $reason) { ForEach(ReportReason.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline)
                TextField("더 알려 줄 내용", text: $detail, axis: .vertical).lineLimit(3...8)
                Toggle("함께 차단하기", isOn: $alsoBlock)
            }
            .navigationTitle("신고하기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("보내기") {
                        Task {
                            guard await app.sharing.value({ try await $0.report(friend.id, reason: reason, detail: detail) }) != nil else { return }
                            dismiss()
                            if alsoBlock {
                                onBlocked()
                                await app.sharing.block(friend.id)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct InviteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var qr: Invite?
    @State private var link: Invite?
    @State private var hasFailed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let qr, let image = Self.image(qr.url.absoluteString) {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 260).padding(20).background(.white, in: .rect(cornerRadius: 20)).accessibilityLabel("내 초대 QR")
                    Text("친구가 DogEarth의 '친구 QR 읽기'로 비추면 돼요. 한 번만 쓸 수 있고 \(qr.expiresAt.formatted(date: .omitted, time: .shortened))까지 열려 있어요.").font(.subheadline).foregroundStyle(Theme.muted)
                } else if hasFailed {
                    VStack(spacing: 16) {
                        Text("초대를 만들지 못했어요.").foregroundStyle(Theme.muted)
                        Button("다시 만들기") { Task { await makeQR() } }.buttonStyle(.quiet)
                    }
                    .frame(height: 260)
                } else {
                    ProgressView().frame(height: 260)
                }
                if let link {
                    ShareLink("초대 링크 보내기", item: link.url, message: Text("DogEarth에서 같이 산책해요. 24시간 안에 열어 주세요.")).buttonStyle(.quiet)
                } else {
                    Button("멀리 있는 친구에게 링크 만들기") { Task { link = await app.sharing.invite(.link) } }.buttonStyle(.quiet)
                }
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Theme.ground)
            .navigationTitle("내 초대")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .task {
                await makeQR()
                // 화면을 켜 둔 채 시간이 지나면 새 QR로 바꾼다.
                while let until = qr?.expiresAt, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(max(5, until.timeIntervalSinceNow)))
                    if !Task.isCancelled { await makeQR() }
                }
            }
        }
        .sharingAlert(app.sharing)
    }

    private func makeQR() async {
        hasFailed = false
        qr = await app.sharing.invite(.qr)
        hasFailed = qr == nil
    }

    static func image(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        f.correctionLevel = "M"
        guard let o = f.outputImage, let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return UIImage(cgImage: c)
    }
}

private struct AcceptInviteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var token: String
    @State private var preview: InvitePreview?
    @State private var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let preview {
                Text("\(preview.nickname)님의 초대").font(.title2.weight(.semibold))
                ForEach(preview.dogs) { Text("\($0.name), \(Breed.find($0.breed).name)") }
                Text("아는 사람이 맞는지 확인해 주세요. 친구가 되어도 위치는 서로 켜기 전까지 보이지 않아요.").font(.subheadline).foregroundStyle(Theme.muted)
                Button("친구 맺기") {
                    isBusy = true
                    Task {
                        _ = await app.sharing.accept(token)
                        dismiss()
                    }
                }
                .buttonStyle(.lead).disabled(isBusy)
                Button("그만두기") { dismiss() }.buttonStyle(.quiet)
            } else {
                ProgressView("초대를 확인하고 있어요").frame(maxWidth: .infinity)
            }
        }
        .padding(24)
        .presentationDetents([.medium])
        .task {
            preview = await app.sharing.preview(token)
            if preview == nil { dismiss() }
        }
    }
}

private struct ViewersView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var views: [LocationView]?

    var body: some View {
        NavigationStack {
            List {
                if let views {
                    if views.isEmpty { EmptyNote(title: "아직 본 사람이 없어요", text: "위치를 공유하면 누가 언제 봤는지 여기에 남아요.") }
                    ForEach(views, id: \.self) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.nickname).font(.headline)
                            Text("\(v.firstViewedAt.formatted(date: .abbreviated, time: .shortened))부터 \(v.lastViewedAt.formatted(date: .omitted, time: .shortened))까지 \(v.count)번").font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                } else { ProgressView() }
            }
            .navigationTitle("내 위치를 본 사람")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .task { views = await app.sharing.value { try await $0.locationViews(days: 30) } ?? [] }
        }
        .sharingAlert(app.sharing)
    }
}

/// 산책 중 위치 공유를 켜고 끄는 화면.
struct ShareLocationView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var viewers: Set<UUID> = []
    @State private var mode = ActiveShare.Mode.walk
    @State private var isBusy = false

    var body: some View {
        let sharing = app.sharing
        let isOffline = sharing.phase == .offline || sharing.phase == .connecting
        NavigationStack {
            Group {
                if sharing.phase != .ready {
                    EmptyNote(title: sharing.phase == .unavailable ? "친구 기능은 준비 중이에요" : isOffline ? "지금은 연결할 수 없어요" : "먼저 친구를 맺어 주세요", text: sharing.phase == .unavailable ? "서버가 열리면 고른 친구에게만 위치를 보여 줄 수 있어요." : isOffline ? "인터넷 연결을 확인해 주세요. 산책은 그대로 기록되고 있어요." : "친구 탭에서 로그인하고 친구를 맺으면 위치를 보여 줄 수 있어요.").padding(20)
                    Spacer()
                } else if let s = sharing.share {
                    active(s)
                } else if sharing.me?.locationConsent != true {
                    ConsentView()
                } else {
                    chooser
                }
            }
            .background(Theme.ground)
            .navigationTitle("위치 공유")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.ground)
        .sharingAlert(app.sharing)
    }

    private func active(_ s: ActiveShare) -> some View {
        let names = app.sharing.friends.filter { s.viewers.contains($0.id) }.map(\.nickname)
        return VStack(alignment: .leading, spacing: 16) {
            Text("\(names.formatted(.list(type: .and)))에게 보이는 중").font(.title3.weight(.semibold))
            Text(s.mode == .walk ? "산책이 끝나면 저절로 꺼져요." : "\(s.expiresAt.formatted(date: .omitted, time: .shortened))에 꺼지고, 산책이 먼저 끝나면 그때 꺼져요.").foregroundStyle(Theme.muted)
            Button("지금 끄기") {
                Task { await app.sharing.stopSharing() }
                dismiss()
            }
            .buttonStyle(.lead)
            Spacer()
        }
        .padding(20)
    }

    private var chooser: some View {
        List {
            Section("보여 줄 친구") {
                ForEach(app.sharing.friends) { f in
                    Toggle(f.nickname, isOn: .init(get: { viewers.contains(f.id) }, set: { if $0 { viewers.insert(f.id) } else { viewers.remove(f.id) } }))
                }
                if app.sharing.friends.isEmpty { EmptyNote(title: "아직 친구가 없어요", text: "친구 탭에서 친구를 먼저 맺어 주세요.") }
            }
            Section("언제까지") {
                Picker("언제까지", selection: $mode) {
                    Text("이번 산책").tag(ActiveShare.Mode.walk)
                    Text("1시간").tag(ActiveShare.Mode.hour)
                }
                .pickerStyle(.segmented)
            }
            Section {
                Button("공유 시작") {
                    isBusy = true
                    Task {
                        if await app.sharing.startSharing(viewers: Array(viewers), mode: mode) { dismiss() }
                        isBusy = false
                    }
                }
                .buttonStyle(.lead)
                .disabled(viewers.isEmpty || isBusy)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: { if app.preferences.homeZone == nil { Text("집 위치를 정하지 않아 집 근처도 보여요. 설정에서 집을 정하면 둘레 200m를 감춰요.") } }
        }
        .scrollContentBackground(.hidden)
    }
}

private struct ConsentView: View {
    @Environment(AppModel.self) private var app
    @State private var agreesLocation = false
    @State private var agreesNotice = false

    var body: some View {
        Form {
            Section {
                Toggle("고른 친구에게 내 위치를 보여 주는 데 동의해요", isOn: $agreesLocation)
                Toggle("누가 봤는지를 앱에 모아서 알려 주는 데 동의해요", isOn: $agreesNotice)
                NavigationLink("위치정보 이용약관 읽기") { LegalView(document: .location) }
            } footer: { Text("서버에는 지금 위치 한 곳만 두고, 공유가 끝나면 지워요. 동의는 설정에서 언제든 거둘 수 있어요.") }
            Button("동의하고 계속") { Task { _ = await app.sharing.giveLocationConsent(true) } }
                .buttonStyle(.lead)
                .disabled(!agreesLocation || !agreesNotice)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: QR 읽기

private struct ScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var onToken: (String) -> Void
    @State private var isDenied = false
    @State private var isWrong = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if isDenied {
                    VStack(alignment: .leading, spacing: 16) {
                        EmptyNote(title: "카메라를 쓸 수 없어요", text: "QR을 읽으려면 설정에서 카메라를 허용해 주세요. 초대 링크를 받아도 친구를 맺을 수 있어요.")
                        Button("설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(.quiet)
                        Spacer()
                    }
                    .padding(20)
                } else {
                    QRCamera { text in
                        if let t = URL(string: text).flatMap(Invite.token(from:)) {
                            onToken(t)
                            dismiss()
                        } else { isWrong = true }
                    }
                    .ignoresSafeArea()
                    Text(isWrong ? "DogEarth 초대 QR이 아니에요." : "친구의 초대 QR을 비춰 주세요.").padding(.horizontal, 18).padding(.vertical, 12).background(Theme.surface, in: .capsule).padding(30)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .task { isDenied = !(await AVCaptureDevice.requestAccess(for: .video)) }
        }
    }
}

private struct QRCamera: UIViewRepresentable {
    var onText: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var video: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        nonisolated(unsafe) let session = AVCaptureSession()
        let queue = DispatchQueue(label: "qr")
        var onText: (String) -> Void
        init(_ f: @escaping (String) -> Void) { onText = f }

        func metadataOutput(_: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from _: AVCaptureConnection) {
            if let s = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue { onText(s) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onText) }

    func makeUIView(context: Context) -> Preview {
        let v = Preview(), c = context.coordinator
        v.video.session = c.session
        v.video.videoGravity = .resizeAspectFill
        if let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), c.session.canAddInput(input) {
            c.session.addInput(input)
            let out = AVCaptureMetadataOutput()
            if c.session.canAddOutput(out) {
                c.session.addOutput(out)
                out.setMetadataObjectsDelegate(c, queue: .main)
                out.metadataObjectTypes = [.qr]
            }
            let session = c.session
            c.queue.async { session.startRunning() }
        }
        return v
    }

    func updateUIView(_: Preview, context: Context) { context.coordinator.onText = onText }

    static func dismantleUIView(_: Preview, coordinator: Coordinator) {
        let session = coordinator.session
        coordinator.queue.async { session.stopRunning() }
    }
}

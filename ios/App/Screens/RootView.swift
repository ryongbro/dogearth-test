import DogEarthCore
import SwiftData
import SwiftUI

extension View {
    func noticeAlert(_ app: AppModel) -> some View {
        alert("알려 드려요", isPresented: .init(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("확인") {}
        } message: { Text(app.notice ?? "") }
    }

    /// 시트가 떠 있으면 뒤 화면의 알림창은 보이지 않으므로, 서버를 부르는 시트마다 붙인다.
    func sharingAlert(_ sharing: SharingStore) -> some View {
        alert("연결하지 못했어요", isPresented: .init(get: { sharing.error != nil }, set: { if !$0 { sharing.error = nil } })) {
            Button("확인") {}
        } message: { Text(sharing.error?.hint ?? "") }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @Query private var dogs: [Dog]

    var body: some View {
        @Bindable var app = app
        let sharing = app.sharing
        Group {
            if dogs.isEmpty {
                WelcomeView()
            } else {
                TabView(selection: $app.tab) {
                    Tab("산책", systemImage: "figure.walk", value: AppModel.Tab.place) { PlaceView() }
                    Tab("기록", systemImage: "calendar", value: AppModel.Tab.records) { RecordsView() }
                    Tab("강아지", systemImage: "pawprint", value: AppModel.Tab.dog) { DogScreen() }
                    Tab("친구", systemImage: "person.2", value: AppModel.Tab.friends) { FriendsView() }
                }
                .fullScreenCover(isPresented: .constant(app.recorder.state != nil)) { WalkingView() }
                .sheet(item: $app.finished) { PostcardView(walk: $0, isFresh: true) }
            }
        }
        .foregroundStyle(Theme.ink)
        .onChange(of: phase, initial: true) {
            // 화면을 떠날 때 방금 한 일을 위젯에 옮긴다.
            if phase == .active { Task { await app.becameActive() } } else if phase == .inactive { Task { await app.updateWidget() } }
        }
        .onOpenURL { url in
            guard let token = Invite.token(from: url) else { return }
            app.sharing.pendingInvite = token
            app.tab = .friends
        }
        // iOS 26에서는 고르는 창이 말풍선으로 떠 취소 단추가 숨으므로, 묻는 창은 모두 가운데에 띄운다.
        .alert(app.unfinished?.isEnded == true ? "아직 저장하지 못한 산책이 있어요" : "끝나지 않은 산책이 있어요", isPresented: .init(get: { app.isAskingUnfinished }, set: { _ in }), presenting: app.unfinished) { s in
            if !s.isEnded { Button("이어서 걷기") { app.continueUnfinished() } }
            Button(s.isEnded ? "다시 저장" : "여기까지 저장") { app.settleUnfinished(keep: true) }
            Button("지우기", role: .destructive) { app.settleUnfinished(keep: false) }
            Button("나중에", role: .cancel) { app.postponeUnfinished() }
        } message: { s in
            Text("\(s.startedAt.formatted(date: .abbreviated, time: .shortened))에 시작해 \(Format.distanceText(s.distance)) 걸었어요.\(s.isEnded ? " 아이폰 저장 공간을 조금 비우고 다시 저장해 주세요. 그때까지 기록은 그대로 있어요." : "")")
        }
        .noticeAlert(app)
        .sharingAlert(sharing)
    }
}

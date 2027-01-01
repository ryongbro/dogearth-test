import CoreLocation
import DogEarthCore
import DogMotion
import DogMotionUI
import MapKit
import PhotosUI
import SwiftData
import SwiftUI

extension Coordinate { var cl: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) } }

/// 산책 중. 걸으면서 한눈에 읽고 한 손으로 누를 수 있게 큰 숫자와 큰 단추만 둔다.
struct WalkingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Query private var walks: [Walk]
    @Query private var notes: [CareNote]
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    /// 함께 걷는 강아지. 지도에는 둘까지 나란히 보인다.
    @State private var looks: [DogLook] = []
    @State private var camera = MapCameraPosition.userLocation(fallback: .automatic)
    /// 사용자가 지도를 직접 움직이면 따라가기를 멈춘다.
    @State private var isFollowing = true
    @State private var isConfirmingEnd = false
    @State private var showShare = false
    @State private var showCamera = false
    @State private var photoFailed = false
    @State private var undoable: WalkMark?

    var body: some View {
        if let s = app.recorder.state {
            Map(position: $camera) {
                RouteOnMap(route: s.route)
                MarksOnMap(marks: s.marks)
                if let here = s.latest, !looks.isEmpty {
                    Annotation(looks.map(\.name).joined(separator: ", "), coordinate: here.coordinate.cl, anchor: .center) {
                        TimelineView(.periodic(from: .now, by: 3)) { t in
                            ZStack {
                                ForEach(Array(looks.enumerated()), id: \.offset) { i, look in
                                    DogFigure(look: look, move: isMoving(s, at: t.date) ? .walk : .stand, camera: .map, heading: heading(s))
                                        .frame(width: 96, height: 96)
                                        .offset(x: looks.count > 1 ? (i == 0 ? -24 : 24) : 0, y: i == 0 ? 0 : 8)
                                }
                            }
                        }
                        .frame(width: 144, height: 112)
                        .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                } else {
                    UserAnnotation()
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .including([.park, .animalService]), showsTraffic: false))
            .mapControls { MapCompass() }
            .overlay(alignment: .topTrailing) {
                if !isFollowing {
                    Button("내 위치로", systemImage: "location") {
                        isFollowing = true
                        follow(s.latest)
                    }
                    .labelStyle(RoundIconStyle())
                    .buttonStyle(.plain)
                    .padding(12)
                }
            }
            .onChange(of: s.latest) { if isFollowing { follow(s.latest) } }
            .task {
                // 이어서 걷거나 다시 열었을 때도 새 위치를 기다리지 않고 바로 다가간다. 지도가 처음 자리를 잡은 뒤라야 움직인다.
                try? await Task.sleep(for: .seconds(0.6))
                if isFollowing { follow(app.recorder.state?.latest) }
            }
            .onChange(of: camera.positionedByUser) { if camera.positionedByUser { isFollowing = false } }
            .safeAreaInset(edge: .top) { banner }
            .safeAreaInset(edge: .bottom) { panel(s) }
            .sheet(isPresented: $showShare) { ShareLocationView() }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker(onPhoto: keep).ignoresSafeArea() }
            .alert("사진을 저장하지 못했어요", isPresented: $photoFailed) { Button("확인") {} } message: { Text("아이폰 저장 공간을 확인한 뒤 다시 찍어 주세요.") }
            .onAppear {
                // 이어서 걷는 산책은 지금 고른 강아지가 아니라 그때 함께 나선 강아지를 보인다.
                looks = dogs.filter { s.dogIDs.contains($0.id) }.prefix(2).map { $0.look(walks: walks, notes: notes) }
            }
            .sensoryFeedback(.success, trigger: s.marks.count)
        }
    }

    /// 걸은 길의 모양이 보일 만큼 가까이 본다.
    private func follow(_ p: TrackPoint?) {
        guard let p else { return }
        withAnimation(.easeInOut(duration: 0.8)) { camera = .camera(MapCamera(centerCoordinate: p.coordinate.cl, distance: 700)) }
    }

    /// 최근 몇 초 안에 새 위치가 왔으면 걷는 것으로 본다. 서 있을 때는 위치가 오지 않는다.
    private func isMoving(_ s: WalkState, at now: Date) -> Bool { !s.isPaused && (s.latest.map { now.timeIntervalSince($0.at) < 12 } ?? false) }

    private func heading(_ s: WalkState) -> Double? {
        guard let seg = s.segments.last, seg.count > 1 else { return nil }
        return seg[max(0, seg.count - 3)].coordinate.bearing(to: seg[seg.count - 1].coordinate)
    }

    @ViewBuilder private var banner: some View {
        let r = app.recorder
        if r.authorization == .denied || r.authorization == .restricted {
            note("위치를 허용하지 않아 시간만 기록하고 있어요.", "설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        } else if r.isAllowed, !r.isPrecise {
            note("대략적인 위치만 허용돼 길을 그릴 수 없어요.", "설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        } else if r.writeFailed {
            note("저장 공간이 부족해 기록을 저장하지 못하고 있어요.", nil) {}
        }
    }

    private func note(_ text: String, _ action: String?, _ run: @escaping () -> Void) -> some View {
        HStack {
            Text(text).font(.subheadline)
            Spacer()
            if let action { Button(action, action: run).font(.subheadline.weight(.semibold)).buttonStyle(.text) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.surface, in: .rect(cornerRadius: 16))
        .padding(.horizontal, 12)
    }

    private func panel(_ s: WalkState) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline) { clock(s); Spacer(); distance(s) }
                VStack(alignment: .leading) { clock(s); distance(s) }
            }
            HStack(spacing: 8) {
                markButton(.pee, "소변", "drop")
                markButton(.poop, "대변", "leaf")
                markButton(.water, "물", "waterbottle")
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { PanelIcon(title: "사진", icon: "camera", isOn: false) }.buttonStyle(.plain)
                }
                shareButton
            }
            if let m = undoable {
                HStack {
                    Text("\(m.kind.title) 기록했어요.").font(.subheadline)
                    Spacer()
                    Button("되돌리기") {
                        app.recorder.undo(m)
                        undoable = nil
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.text)
                }
                .task(id: m.id) {
                    try? await Task.sleep(for: .seconds(6))
                    if !Task.isCancelled { undoable = nil }
                }
            }
            HStack(spacing: 12) {
                if s.isPaused {
                    Button("다시 걷기") { app.recorder.resume() }.buttonStyle(.lead)
                } else {
                    Button("잠시 멈춤") { app.recorder.pause() }.buttonStyle(.lead)
                }
                Button("끝내기") { isConfirmingEnd = true }
                    .buttonStyle(.quiet)
                    .accessibilityIdentifier("end-walk")
            }
        }
        .padding(20)
        .background(Theme.surface, in: .rect(topLeadingRadius: 28, topTrailingRadius: 28))
        .background(alignment: .bottom) { Theme.surface.frame(height: 60).offset(y: 50) }
        .confirmationDialog("산책을 끝낼까요?", isPresented: $isConfirmingEnd, titleVisibility: .visible) {
            Button("산책 끝내기") { app.endWalk() }
            // 집에 와서 끝내기를 잊었을 때.
            if let moved = s.lastMovedAt, Date.now.timeIntervalSince(moved) > 10 * 60 {
                Button("\(moved.formatted(date: .omitted, time: .shortened))까지만 저장하고 끝내기") { app.endWalk(at: moved) }
            }
            if s.elapsed(at: .now) < 60, s.distance < 30 { Button("남기지 않고 끝내기", role: .destructive) { app.cancelWalk() } }
            Button("계속 걷기", role: .cancel) {}
        }
    }

    private func clock(_ s: WalkState) -> some View {
        TimelineView(.periodic(from: s.startedAt, by: 1)) { t in
            VStack(alignment: .leading, spacing: 0) {
                Text(s.isPaused ? "쉬는 중" : "함께 걷는 중").font(.subheadline).foregroundStyle(Theme.muted)
                Text(Format.clock(s.elapsed(at: t.date))).font(.figure(54)).contentTransition(.identity)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func distance(_ s: WalkState) -> some View {
        let d = Format.distance(s.distance)
        return HStack(alignment: .lastTextBaseline, spacing: 3) {
            Text(d.value).font(.figure(34))
            Text(d.unit).font(.title3).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func markButton(_ kind: WalkMark.Kind, _ title: String, _ icon: String) -> some View {
        Button { undoable = app.recorder.mark(kind) } label: { PanelIcon(title: title, icon: icon, isOn: false) }.buttonStyle(.plain)
    }

    private func keep(_ image: UIImage) {
        guard let small = image.jpegData(compressionQuality: 0.95).flatMap(PhotoData.shrink), let m = app.recorder.addPhoto(small) else {
            photoFailed = true
            return
        }
        undoable = m
    }

    private var shareButton: some View {
        let isOn = app.sharing.share != nil
        return Button { showShare = true } label: { PanelIcon(title: isOn ? "공유 중" : "위치 공유", icon: isOn ? "location.fill" : "location", isOn: isOn) }.buttonStyle(.plain)
    }
}

private struct RoundIconStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon.font(.title3).foregroundStyle(Theme.ink).frame(width: 48, height: 48).background(Theme.surface, in: .circle).contentShape(.circle)
    }
}

private struct PanelIcon: View {
    var title: String
    var icon: String
    var isOn: Bool
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).frame(height: 24)
            Text(title).font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(isOn ? Theme.pine : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(isOn ? Theme.brass : Theme.ground, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
    }
}

extension WalkMark.Kind {
    var title: String {
        switch self {
        case .pee: "소변"
        case .poop: "대변"
        case .water: "물 마신 곳"
        case .photo: "사진"
        }
    }

    var icon: String {
        switch self {
        case .pee: "drop.fill"
        case .poop: "leaf.fill"
        case .water: "waterbottle.fill"
        case .photo: "camera.fill"
        }
    }
}

struct RouteOnMap: MapContent {
    var route: [[Coordinate]]
    var body: some MapContent {
        ForEach(Array(route.enumerated()), id: \.offset) { _, seg in
            if seg.count > 1 {
                MapPolyline(coordinates: seg.map(\.cl)).stroke(Theme.pine, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: seg.map(\.cl)).stroke(Theme.brass, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct MarksOnMap: MapContent {
    var marks: [WalkMark]
    var body: some MapContent {
        ForEach(marks) { m in
            if let c = m.coordinate {
                Annotation(m.kind.title, coordinate: c.cl) {
                    Image(systemName: m.kind.icon).font(.caption2).foregroundStyle(Theme.ivory).frame(width: 24, height: 24).background(Theme.pine, in: .circle)
                }
                .annotationTitles(.hidden)
            }
        }
    }
}

import DogEarthCore
import PhotosUI
import SwiftData
import SwiftUI

/// 엽서 한 장. 걸은 길을 한 줄로 그리고, 사진이 있으면 그 위에 길을 얹는다.
struct PostcardCard: View {
    var walk: Walk
    var dogs: [Dog]
    var photo: UIImage?

    var body: some View {
        let card = walk.postcard(dogs: dogs)
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let photo {
                    Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }.clipped()
                    Theme.pine.opacity(0.35)
                } else {
                    Theme.pine
                }
                let line = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                if walk.hasRoute {
                    RouteLine(segments: walk.glyph).stroke(Theme.brass, style: line).padding(44)
                } else if photo == nil {
                    HorizonLine().stroke(Theme.brass, style: line)
                }
            }
            .frame(height: 300)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title).font(.system(size: 24, weight: .semibold))
                    Text(card.body).font(.system(size: 15))
                    Text(walk.startedAt.formatted(.dateTime.year().month().day().weekday())).font(.system(size: 13)).opacity(0.75).padding(.top, 6)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    if walk.distance >= 10 { Text(Format.distanceText(walk.distance)) }
                    Text(Format.duration(walk.elapsed))
                }
                .font(.system(size: 17, weight: .medium))
            }
            .foregroundStyle(Theme.pine)
            .padding(20)
        }
        .frame(width: 340)
        .background(Theme.ivory)
        .clipShape(.rect(cornerRadius: 6))
    }
}

struct PostcardView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.displayScale) private var scale
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    @Query private var walks: [Walk]
    @Bindable var walk: Walk
    var isFresh = false

    @State private var picked: [PhotosPickerItem] = []
    @State private var showCamera = false
    @State private var photoFailed = false
    @State private var askReminders = false

    private static let moods = ["신났어요", "편안했어요", "피곤해했어요", "겁먹었어요"]
    /// 글을 쓸 때마다 사진을 다시 읽고 엽서를 다시 그리지 않도록 만들어 둔다.
    @State private var photo: UIImage?
    @State private var rendered: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PostcardCard(walk: walk, dogs: dogs, photo: photo)
                        .shadow(color: Theme.pine.opacity(0.25), radius: 18, y: 10)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    HStack(spacing: 12) {
                        PhotosPicker(selection: $picked, maxSelectionCount: 10, matching: .images) { Text("사진 넣기") }.buttonStyle(.quiet)
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button("사진 찍기") { showCamera = true }.buttonStyle(.quiet)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("오늘 어땠나요?").font(.headline)
                        Choices(all: Self.moods, chosen: $walk.mood)
                        TextField("기억하고 싶은 일", text: $walk.memo, axis: .vertical)
                            .lineLimit(2...6)
                            .padding(14)
                            .background(Theme.surface, in: .rect(cornerRadius: 14))
                    }
                    if !friendDogs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("같이 걸은 친구가 있나요?").font(.headline)
                            Choices(all: friendDogs, chosen: $walk.friendDog)
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.ground)
            .navigationTitle(isFresh ? "잘 다녀왔어요" : "산책 엽서")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let image = rendered { ShareLink(item: image, preview: SharePreview(walk.postcard(dogs: dogs).title, image: image)) { Label("엽서 보내기", systemImage: "square.and.arrow.up") } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("보관하기") { close() }.accessibilityIdentifier("keep-postcard") }
            }
            .onChange(of: picked) { addPicked() }
            .task(id: "\(walk.sortedPhotos.first?.id.uuidString ?? "")\(walk.friendDog ?? "")") {
                photo = if let p = walk.sortedPhotos.first { await PhotoData.load(p.data, side: 1400) } else { nil }
                rendered = render()
            }
            .alert("사진을 읽지 못했어요", isPresented: $photoFailed) { Button("확인") {} } message: { Text("다른 사진을 골라 주세요.") }
            .fullScreenCover(isPresented: $showCamera) { CameraPicker { add($0.jpegData(compressionQuality: 0.95)) }.ignoresSafeArea() }
            .confirmationDialog("산책할 시간에 알려 드릴까요?", isPresented: $askReminders, titleVisibility: .visible) {
                Button("평소 산책 시간에 알리기") { turnOnReminders() }
                Button("괜찮아요", role: .cancel) { dismiss() }
            } message: { Text("하루 한 번만, 밤에는 쉬어요. 시간은 설정에서 바꿀 수 있어요.") }
        }
        .noticeAlert(app)
        .interactiveDismissDisabled(isFresh)
    }

    /// 친구를 끊은 뒤에도 이미 고른 이름은 남는다.
    private var friendDogs: [String] {
        var names = app.sharing.friends.flatMap(\.dogs).map(\.name)
        if let n = walk.friendDog, !names.contains(n) { names.append(n) }
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func render() -> Image? {
        let r = ImageRenderer(content: PostcardCard(walk: walk, dogs: dogs, photo: photo))
        r.scale = max(3, scale)
        return r.uiImage.map(Image.init(uiImage:))
    }

    private func close() {
        app.commit()
        // 첫 산책을 마친 뒤 한 번만 묻는다.
        if isFresh, walks.count == 1, !UserDefaults.standard.bool(forKey: "askedReminders") {
            UserDefaults.standard.set(true, forKey: "askedReminders")
            askReminders = true
        } else {
            dismiss()
        }
    }

    private func turnOnReminders() {
        Task {
            if await app.reminders.requestPermission() {
                app.preferences.reminders.isOn = true
                app.planReminders()
            }
            dismiss()
        }
    }

    private func addPicked() {
        let items = picked
        guard !items.isEmpty else { return }
        picked = []
        Task { for i in items { add(try? await i.loadTransferable(type: Data.self)) } }
    }

    private func add(_ data: Data?) {
        guard let small = data.flatMap(PhotoData.shrink) else {
            photoFailed = true
            return
        }
        context.insert(Photo(data: small, takenAt: walk.endedAt, walk: walk))
        app.commit()
    }
}

/// 하나만 고르는 단추 줄. 고른 것을 다시 누르면 비운다.
private struct Choices: View {
    var all: [String]
    @Binding var chosen: String?

    var body: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(all, id: \.self) { m in
                    let isOn = chosen == m
                    Button(m) { chosen = isOn ? nil : m }
                        .font(.subheadline.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? Theme.pine : Theme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(isOn ? Theme.brass : Theme.surface, in: .capsule)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

/// 사진은 화면과 엽서에 충분한 크기로 줄이고, 촬영 위치 같은 숨은 정보는 버린다.
enum PhotoData {
    /// 큰 사진을 푸는 동안 화면이 멈추지 않게 뒤에서 작게 읽는다.
    static func load(_ d: Data, side: CGFloat) async -> UIImage? {
        await Task.detached { thumbnail(d, side: side).map(UIImage.init(cgImage:)) }.value
    }

    nonisolated private static func thumbnail(_ d: Data, side: CGFloat) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }

    static func shrink(_ d: Data) -> Data? {
        thumbnail(d, side: 2048).flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.82) }
    }
}

/// 보관한 사진. 다 읽기 전에는 바탕색으로 자리를 지킨다.
struct StoredPhoto: View {
    var photo: Photo
    /// 화면에 필요한 크기(픽셀).
    var side: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable() } else { Theme.surface }
        }
        .aspectRatio(image.map { $0.size.width / $0.size.height } ?? 0.75, contentMode: .fill)
        .task(id: photo.id) { image = await PhotoData.load(photo.data, side: side) }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    var onPhoto: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { parent.onPhoto(i) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_: UIImagePickerController) { parent.dismiss() }
    }
}

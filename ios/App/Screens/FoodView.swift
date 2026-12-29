import AVFoundation
import DogEarthCore
import SwiftUI
import Vision

/// 먹어도 되는지 찾아보기. 이름으로 찾는 것이 기본이고, 카메라는 이름을 모를 때 돕는다.
struct FoodView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showCamera = true } label: { Label("카메라로 비춰 보기(시험판)", systemImage: "camera.viewfinder") }
                    HospitalLink()
                }
                let found = Food.search(query)
                ForEach(Food.Level.allCases, id: \.self) { level in
                    let foods = found.filter { $0.level == level }
                    if !foods.isEmpty { Section(level.title) { ForEach(foods) { f in NavigationLink(f.name) { FoodDetail(food: f) } } } }
                }
                if found.isEmpty { EmptyNote(title: "목록에 없는 음식이에요", text: "없다고 안전한 것은 아니에요. 주기 전에 동물병원에 물어봐 주세요.") }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "음식 이름")
            .navigationTitle("이거 먹어도 돼요?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } } }
            .fullScreenCover(isPresented: $showCamera) { FoodCameraView() }
        }
    }
}

/// 이미 먹었을 때 가장 먼저 필요한 것.
struct HospitalLink: View {
    var body: some View {
        Link(destination: URL(string: "maps://?q=24%EC%8B%9C%20%EB%8F%99%EB%AC%BC%EB%B3%91%EC%9B%90")!) { Label("이미 먹었다면, 가까운 24시 동물병원 찾기", systemImage: "cross.case") }
            .foregroundStyle(Theme.danger)
    }
}

struct FoodDetail: View {
    var food: Food
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Label(food.level.title, systemImage: food.level.icon).font(.title3.weight(.semibold)).foregroundStyle(food.level == .danger ? Theme.danger : Theme.ink)
                    Text(food.text)
                }
                .padding(.vertical, 6)
            }
            Section {
                if food.level != .prepare { HospitalLink() }
                Link("출처: \(food.source.title)", destination: URL(string: food.source.rawValue)!)
            } footer: { Text("먹은 양, 먹은 시각, 포장지를 챙겨 전화하면 도움이 돼요. 이 안내는 진단이 아니고, 강아지의 병이나 약에 따라 다를 수 있어요.") }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .navigationTitle(food.name)
    }
}

extension Food.Level {
    var icon: String {
        switch self {
        case .danger: "exclamationmark.octagon.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .prepare: "scissors"
        }
    }
}

struct FoodCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var watcher = FoodWatcher()
    @State private var isDenied = false
    @State private var detail: Food?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Theme.pine.ignoresSafeArea()
                if isDenied {
                    VStack(alignment: .leading, spacing: 16) {
                        EmptyNote(title: "카메라를 쓸 수 없어요", text: "설정에서 카메라를 허용하거나, 음식 이름으로 찾아 주세요.")
                        Button("설정 열기") { openURL(URL(string: UIApplication.openSettingsURLString)!) }.buttonStyle(.quiet)
                    }
                    .padding(20)
                    .background(Theme.surface, in: .rect(cornerRadius: 20))
                    .padding(20)
                } else {
                    CameraPreview(session: watcher.session).ignoresSafeArea()
                    result.padding(16)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } } }
            .sheet(item: $detail) { f in NavigationStack { FoodDetail(food: f) }.presentationDetents([.medium, .large]) }
            .task {
                guard await AVCaptureDevice.requestAccess(for: .video) else {
                    isDenied = true
                    return
                }
                await watcher.run()
            }
            .sensoryFeedback(.warning, trigger: watcher.foods.first?.level == .danger) { $1 }
        }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 10) {
            if watcher.foods.isEmpty {
                Text("확인이 필요해요").font(.headline)
                Text("아는 위험 음식은 보이지 않지만, 먹어도 된다는 뜻은 아니에요. 음식이나 성분표를 가까이 비춰 주세요.").font(.subheadline)
            } else {
                ForEach(watcher.foods.prefix(3)) { f in
                    Button { detail = f } label: {
                        HStack {
                            Image(systemName: f.level == .prepare ? "questionmark.circle.fill" : f.level.icon).foregroundStyle(f.level == .danger ? Theme.danger : Theme.trail)
                            VStack(alignment: .leading) {
                                Text("\(f.name)일 수 있어요").font(.headline)
                                Text(f.level == .prepare ? "확인이 필요해요. 눌러서 살펴봐 주세요." : "\(f.level.title). 눌러서 살펴봐 주세요.").font(.subheadline)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 48)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("카메라는 틀릴 수 있어요. 영상은 아이폰 안에서만 살펴보고 저장하지 않아요.").font(.caption).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.surface, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain)
    }
}

/// 카메라 장면을 1초에 두 번쯤 기기 안에서 살펴본다. 아이폰에 들어 있는 분류기를 쓰므로 앱이 무거워지지 않는다.
@Observable final class FoodWatcher {
    private(set) var foods: [Food] = []
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let grabber = FrameGrabber()
    @ObservationIgnored private var spotter = FoodSpotter()

    func run() async {
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        session.addInput(input)
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(grabber, queue: grabber.queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        session.commitConfiguration()
        grabber.start(session)
        for await seen in grabber.results {
            var found = spotter.see(seen.labels)
            // 성분표의 글자는 장면 분류보다 믿을 만하므로 한 번 읽혀도 바로 알린다.
            for f in IngredientScan.dangers(in: seen.text) where !found.contains(f) { found.insert(f, at: 0) }
            if found != foods { foods = found }
        }
        grabber.stop(session)
    }
}

nonisolated struct SeenFrame: Sendable {
    var labels: [(label: String, confidence: Double)]
    var text: String
}

nonisolated final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "food-camera", qos: .userInitiated)
    let results: AsyncStream<SeenFrame>
    private let send: AsyncStream<SeenFrame>.Continuation
    private var last = Date.distantPast
    private var count = 0

    override init() {
        (results, send) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
    }

    func start(_ s: AVCaptureSession) {
        nonisolated(unsafe) let s = s
        queue.async { s.startRunning() }
    }

    func stop(_ s: AVCaptureSession) {
        nonisolated(unsafe) let s = s
        queue.async { s.stopRunning() }
    }

    func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        guard Date.now.timeIntervalSince(last) > 0.45, let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        last = .now
        count += 1
        let classify = VNClassifyImageRequest()
        var requests: [VNRequest] = [classify]
        let read = VNRecognizeTextRequest()
        read.recognitionLanguages = ["ko-KR", "en-US"]
        read.recognitionLevel = .accurate
        // 글자 읽기는 무거워 두 번에 한 번만 한다.
        if count % 2 == 0 { requests.append(read) }
        try? VNImageRequestHandler(cvPixelBuffer: image, orientation: .right).perform(requests)
        let labels = (classify.results ?? []).filter { $0.confidence > 0.1 }.map { (label: $0.identifier, confidence: Double($0.confidence)) }
        let text = (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        send.yield(SeenFrame(labels: labels, text: text))
    }
}

struct CameraPreview: UIViewRepresentable {
    var session: AVCaptureSession
    final class Preview: UIView { override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self } }

    func makeUIView(context _: Context) -> Preview {
        let v = Preview()
        let l = v.layer as! AVCaptureVideoPreviewLayer
        l.session = session
        l.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_: Preview, context _: Context) {}
}

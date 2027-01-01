#if canImport(Metal) && canImport(SwiftUI)
import DogMotion
import MetalKit
import SwiftUI

/// 견종·나이·색이 같은 겉모습은 한 번만 만든다
actor DogMeshStore {
    struct Key: Hashable { let breed: String, months: Double, colors: [String]?, detail: Double }
    static let shared = DogMeshStore()
    private var made: [Key: Task<DogMesh, Never>] = [:], order: [Key] = []
    func mesh(_ k: Key) async -> DogMesh {
        if let t = made[k] { return await t.value }
        let t = Task.detached(priority: .userInitiated) { DogMesh.build(breed: k.breed, months: k.months, colors: k.colors, detail: k.detail) }
        made[k] = t; order.append(k); if order.count > 6 { made[order.removeFirst()] = nil }
        return await t.value
    }
}

/// 움직이는 강아지. 배경은 투명하고, 화면에 보이지 않으면 계산을 멈춘다.
///
///     DogView(breed: "husky", months: 4, sex: .female, move: .sit, mood: .happy)
///     DogView(breed: "jindo", months: 36, move: .walk, camera: .map, heading: 90)   // 지도 위
public struct DogView: View {
    let look: DogLook, move: DogMove, mood: DogMood, tailRest: Double?, heading: Double?, camera: DogCamera, turnable: Bool, onEvent: ((DogEvent) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - coat: 털색 16진수 세 가지(바탕, 밝은 부분, 어두운 부분). 없으면 견종 기본색
    /// - tailRest: 이 아이의 평소 꼬리 높이(도, 아래로 내리면 음수). 없으면 견종 기본값
    /// - heading: 걸어갈 방향(도). 화면 위쪽이 0, 시계 방향. 지도에서 쓴다
    /// - turnable: 손가락으로 좌우로 밀어 돌려 볼 수 있게 한다
    /// - onEvent: .done 이 오면 move 를 .stand 로 바꿔야 같은 동작(쉬·응가·털기)을 다시 시킬 수 있다
    public init(breed: String, months: Int, sex: DogSex = .male, coat: [String]? = nil, collar: String? = "#c8202b", tailRest: Double? = nil, move: DogMove = .stand, mood: DogMood = .calm,
                camera: DogCamera = DogCamera(), heading: Double? = nil, turnable: Bool = false, onEvent: ((DogEvent) -> Void)? = nil) {
        look = DogLook(breed: breed, months: max(1, Double(months)), sex: sex, coat: coat, collar: collar)
        self.move = move; self.mood = mood; self.tailRest = tailRest; self.heading = heading; self.camera = camera; self.turnable = turnable; self.onEvent = onEvent
    }
    /// 앱이 켜질 때 불러 두면 첫 강아지가 바로 나타난다. 기다리지 않고 돌아오며 여러 번 불러도 한 번만 준비한다.
    /// - breed: 곧 보여 줄 강아지. 주면 그 겉모습도 미리 만든다(months, coat 는 DogView 에 줄 값과 같게)
    public nonisolated static func prepare(breed: String? = nil, months: Int = 36, coat: [String]? = nil) {
        Task.detached(priority: .userInitiated) { _ = await DogKit.load() }
        if let breed { Task.detached(priority: .userInitiated) { _ = await DogMeshStore.shared.mesh(.init(breed: breed, months: max(1, Double(months)), colors: coat, detail: 1)) } }
    }
    public var body: some View {
        DogCanvas(view: self, still: reduceMotion)
            .accessibilityElement().accessibilityLabel(Text(verbatim: "\(DogCatalog.breeds.first { $0.id == look.breed }?.name ?? "강아지"), \(move.koreanName)")).accessibilityAddTraits(.isImage)
    }
}

struct DogLook: Equatable { var breed: String, months: Double, sex: DogSex, coat: [String]?, collar: String? }

public extension DogMove {
    var koreanName: String { switch self { case .stand: "서 있음"; case .walk: "걷는 중"; case .trot: "빠르게 걷는 중"; case .gallop: "달리는 중"; case .sniff: "냄새 맡는 중"; case .sit: "앉아 있음"; case .down: "엎드려 있음"; case .bow: "놀자고 인사하는 중"; case .pee: "쉬하는 중"; case .poop: "응가하는 중"; case .shake: "몸 터는 중" } }
}

@MainActor final class DogDriver: NSObject, MTKViewDelegate {
    var renderer: DogRenderer?, look: DogLook?, move: DogMove?, mood: DogMood?, still = false, dragYaw = 0.0
    private var last: CFTimeInterval = 0, quietFrom = 0.0, loading: Task<Void, Never>?, base = DogCamera(), waiting: (DogView, Bool)?

    func apply(_ v: DogView, to view: MTKView, still: Bool) {
        guard let r = renderer else { return prepare(v, view, still) }
        var changed = still != self.still || base != v.camera
        self.still = still; base = v.camera; r.collar = v.look.collar; r.onEvent = v.onEvent; if r.dog.tailRest != v.tailRest { r.dog.tailRest = v.tailRest; changed = true }
        if let h = v.heading { let g = (90 - h) * .pi / 180; if r.dog.goal == nil { r.dog.face(g) }; r.dog.goal = g } else if r.dog.goal == nil { r.dog.goal = 0 }
        if look != v.look {
            let old = look; look = v.look; changed = true; if old?.sex != v.look.sex { r.dog.set(sex: v.look.sex) }
            if old?.breed != v.look.breed || old?.months != v.look.months || old?.coat != v.look.coat {
                loading?.cancel(); let l = v.look
                loading = Task { [weak self] in
                    let m = await DogMeshStore.shared.mesh(.init(breed: l.breed, months: l.months, colors: l.coat, detail: 1)); guard !Task.isCancelled, let self, let r = self.renderer else { return }
                    if r.dog.breedID != l.breed || r.dog.body.age != l.months { r.dog.reshape(breed: l.breed, months: l.months) }
                    r.use(m); self.quietFrom = CACurrentMediaTime(); view.isPaused = view.window == nil
                }
            }
        }
        if move != v.move || mood != v.mood { r.dog.set(move: move != v.move ? v.move : nil, mood: v.mood); move = v.move; mood = v.mood; changed = true }
        if changed { quietFrom = CACurrentMediaTime(); view.isPaused = view.window == nil }
        let busy = [.walk, .trot, .gallop, .shake, .poop].contains(v.move) || v.mood == .greet || v.mood == .happy; view.preferredFramesPerSecond = busy ? 60 : 30
    }
    /// 그리기 준비가 끝나면 그 사이 마지막으로 받은 모습으로 시작한다. 겉모습은 기다리는 동안 함께 만든다
    private func prepare(_ v: DogView, _ view: MTKView, _ still: Bool) {
        let first = waiting == nil; waiting = (v, still); guard first else { return }
        DogView.prepare(breed: v.look.breed, months: Int(v.look.months), coat: v.look.coat)
        Task { [weak self, weak view] in
            let kit = await DogKit.load(); guard let kit, let self, let view, let (v, still) = self.waiting else { return }
            self.renderer = DogRenderer(kit: kit, dog: Dog(breed: v.look.breed, months: v.look.months, sex: v.look.sex)); self.waiting = nil; self.apply(v, to: view, still: still)
        }
    }
    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { render(view) } }
    private func render(_ view: MTKView) {
        let now = CACurrentMediaTime(), dt = last == 0 ? 0 : min(now - last, 0.05); last = now
        guard let r = renderer, r.isReady, let p = view.currentRenderPassDescriptor, let d = view.currentDrawable, let cb = r.queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: p) else { return }
        r.camera = base; r.camera.yaw += dragYaw; r.advance(dt); r.encode(enc, size: view.drawableSize, dt: dt); enc.endEncoding(); cb.present(d); cb.commit()
        // 동작 줄이기를 켠 사람에게는 자세를 잡은 뒤 멈춘 모습으로 보여 준다
        if still, r.dog.move == .stand || r.dog.move == .sit || r.dog.move == .down || r.dog.move == .walk, now - quietFrom > 1.6 { view.isPaused = true }
    }
}

/// 창에서 빠지면 스스로 멈추는 화면
final class DogMetalView: MTKView {
    var driver: DogDriver?
    #if canImport(UIKit)
    override func didMoveToWindow() { super.didMoveToWindow(); isPaused = window == nil }
    @objc func pan(_ g: UIPanGestureRecognizer) { let x = g.translation(in: self).x; g.setTranslation(.zero, in: self); driver?.dragYaw += Double(x) * 0.01; isPaused = false }
    #else
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); isPaused = window == nil }
    #endif
}

@MainActor private func makeDogView(_ driver: DogDriver) -> DogMetalView {
    let v = DogMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice()); v.driver = driver; v.delegate = driver
    v.colorPixelFormat = DogRenderer.format; v.depthStencilPixelFormat = DogRenderer.depth; v.sampleCount = DogRenderer.samples; v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); v.isPaused = true
    return v
}

#if canImport(UIKit)
struct DogCanvas: UIViewRepresentable {
    let view: DogView, still: Bool
    func makeCoordinator() -> DogDriver { DogDriver() }
    func makeUIView(context: Context) -> DogMetalView {
        let v = makeDogView(context.coordinator); v.isOpaque = false; v.backgroundColor = .clear; v.isUserInteractionEnabled = view.turnable
        if view.turnable { v.addGestureRecognizer(UIPanGestureRecognizer(target: v, action: #selector(DogMetalView.pan))) }
        return v
    }
    func updateUIView(_ v: DogMetalView, context: Context) { context.coordinator.apply(view, to: v, still: still) }
    static func dismantleUIView(_ v: DogMetalView, coordinator: DogDriver) { v.isPaused = true; v.delegate = nil }
}
#else
struct DogCanvas: NSViewRepresentable {
    let view: DogView, still: Bool
    func makeCoordinator() -> DogDriver { DogDriver() }
    func makeNSView(context: Context) -> DogMetalView { let v = makeDogView(context.coordinator); v.layer?.isOpaque = false; return v }
    func updateNSView(_ v: DogMetalView, context: Context) { context.coordinator.apply(view, to: v, still: still) }
    static func dismantleNSView(_ v: DogMetalView, coordinator: DogDriver) { v.isPaused = true; v.delegate = nil }
}
#endif

/// 움직이지 않는 강아지 그림. 위젯, 라이브 액티비티, 산책 기록 카드에 쓴다
public enum DogSnapshot {
    /// after: 그 동작을 시작하고 몇 초 뒤의 모습인지
    public static func image(breed: String, months: Int, sex: DogSex = .male, coat: [String]? = nil, collar: String? = "#c8202b", tailRest: Double? = nil, move: DogMove = .stand, mood: DogMood = .calm,
                             after: Double = 2.5, camera: DogCamera = DogCamera(), width: Int, height: Int) async -> CGImage? {
        let m = await DogMeshStore.shared.mesh(.init(breed: breed, months: max(1, Double(months)), colors: coat, detail: 1))
        let dog = Dog(breed: breed, months: max(1, Double(months)), sex: sex); dog.tailRest = tailRest; dog.goal = 0; dog.set(move: move, mood: mood)
        guard let kit = await DogKit.load() else { return nil }
        let r = DogRenderer(kit: kit, dog: dog)
        r.camera = camera; r.collar = collar; var t = 0.0; while t < after { r.advance(1.0 / 60); t += 1.0 / 60 }
        r.settle(); r.use(m); return r.image(width: width, height: height)
    }
}
#endif

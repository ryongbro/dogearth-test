#if canImport(Metal)
import CoreGraphics
import DogMotion
import Foundation
import Metal
import simd

/// 강아지를 보는 자리
public struct DogCamera: Equatable, Sendable {
    /// 좌우로 돌린 각도와 내려다보는 각도(라디안), 멀리 보기(1이 기본, 클수록 작게 보임)
    public var yaw: Double, pitch: Double, zoom: Double
    public init(yaw: Double = -0.62, pitch: Double = 0.16, zoom: Double = 1) { self.yaw = yaw; self.pitch = pitch; self.zoom = zoom }
    /// 지도 위에서 비스듬히 내려다보기. 화면 위쪽이 heading 0
    public static let map = DogCamera(yaw: 0, pitch: 0.85, zoom: 0.8)
}

/// 셰이더와 공용 도형. 만드는 데 시간이 걸려 앱에서 한 번만 만들고 모든 강아지가 나눠 쓴다.
/// 만든 뒤에는 바뀌지 않아 여러 스레드에서 함께 써도 된다.
final class DogKit: @unchecked Sendable {
    let device: MTLDevice, queue: MTLCommandQueue, fur, hair, part, ground: MTLRenderPipelineState, solidDepth, softDepth, noDepth: MTLDepthStencilState, ball, lid: GPUShape
    /// 처음 부를 때 메인 스레드 밖에서 시작한다. 견종 수치도 이때 함께 읽어 둔다
    private static let making = Task.detached(priority: .userInitiated) { () -> DogKit? in
        _ = DogCatalog.breeds; guard let d = MTLCreateSystemDefaultDevice() else { return nil }; return DogKit(device: d)
    }
    static func load() async -> DogKit? { await making.value }

    private init?(device: MTLDevice) {
        guard let q = device.makeCommandQueue(), let lib = try? device.makeLibrary(source: dogShaderSource, options: nil), let b = GPUShape(device, .sphere()), let l = GPUShape(device, .cap()) else { return nil }
        func pipe(_ v: String, _ f: String, blend: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f); d.rasterSampleCount = DogRenderer.samples; d.depthAttachmentPixelFormat = DogRenderer.depth
            let c = d.colorAttachments[0]!; c.pixelFormat = DogRenderer.format
            if blend { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        func depthState(_ test: Bool, write: Bool) -> MTLDepthStencilState? { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = test ? .less : .always; d.isDepthWriteEnabled = write; return device.makeDepthStencilState(descriptor: d) }
        guard let f = pipe("furVertex", "furFragment"), let h = pipe("furVertex", "furFragment", blend: true), let p = pipe("partVertex", "partFragment"), let g = pipe("groundVertex", "groundFragment", blend: true), let on = depthState(true, write: true), let half = depthState(true, write: false), let off = depthState(false, write: false) else { return nil }
        self.device = device; queue = q; fur = f; hair = h; part = p; ground = g; solidDepth = on; softDepth = half; noDepth = off; ball = b; lid = l
    }
}

/// 강아지 한 마리의 계산과 그리기를 맡는다. 화면 밖 그림(위젯, 기록 카드)에도 같은 코드를 쓴다.
final class DogRenderer {
    static let format = MTLPixelFormat.bgra8Unorm_srgb, depth = MTLPixelFormat.depth32Float, samples = 4
    private struct Frame { var vp: simd_float4x4, eye: SIMD4<Float>, fur: SIMD4<Float> }
    private struct Part { var m: simd_float4x4, n0: SIMD4<Float>, n1: SIMD4<Float>, n2: SIMD4<Float>, color: SIMD4<Float> }
    private struct Fur { let pos, nor, col, ji, jw, idx: MTLBuffer, count: Int }
    private struct Skin { let body: Fur, band: Fur?, ears: [Fur], unbind: [simd_float4x4], look: DogMesh.Look }

    private let kit: DogKit
    var device: MTLDevice { kit.device }
    var queue: MTLCommandQueue { kit.queue }
    private var ball: GPUShape { kit.ball }
    private var lid: GPUShape { kit.lid }
    private var skin: Skin?, strap: (color: String, buffer: MTLBuffer)?, wide = 0.0, target: V3?, blink = 2.0, deep = 0.5, drops: [(p: V3, v: Double, age: Double, a: Float)] = [], colors: [String: SIMD3<Float>] = [:]
    let dog: Dog
    var camera = DogCamera(), collar: String? = "#c8202b", onEvent: ((DogEvent) -> Void)?
    var isReady: Bool { skin != nil }

    init(kit: DogKit, dog: Dog) { self.kit = kit; self.dog = dog }

    /// 새 겉모습으로 바꾼다. 하던 동작은 이어진다
    func use(_ m: DogMesh) {
        func load(_ p: [SIMD3<Float>], _ n: [SIMD3<Float>], _ c: [SIMD4<Float>], _ j: [SIMD4<UInt16>], _ w: [SIMD4<Float>], _ i: [UInt32]) -> Fur? {
            guard let p = device.make(p), let n = device.make(n), let c = device.make(c), let j = device.make(j), let w = device.make(w), let b = device.make(i) else { return nil }
            return Fur(pos: p, nor: n, col: c, ji: j, jw: w, idx: b, count: i.count)
        }
        guard let body = load(m.positions, m.normals, m.colors, m.joints, m.weights, m.indices) else { return }
        let ears = m.look.ears.compactMap { e in load(e.positions, e.normals, e.colors, Array(repeating: .zero, count: e.positions.count), Array(repeating: SIMD4(1, 0, 0, 0), count: e.positions.count), e.indices) }
        let w = m.look.band, band = load(w.positions, w.normals, Array(repeating: .zero, count: w.positions.count), w.joints, w.weights, w.indices); strap = nil
        skin = Skin(body: body, band: band, ears: ears, unbind: m.bind.map { simd_float4x4($0.B, $0.p, .zero).inverse }, look: m.look); target = nil
    }

    func advance(_ dt: Double) {
        guard dt > 0 else { return }
        dog.step(dt); blink -= dt; if blink < -0.17 {                      // 개는 대부분 눈을 다 감지 않고 살짝만 깜빡인다
            blink = Double.random(in: 0...1) < 0.15 ? 0.25 : Double.random(in: 2.5...8.5); deep = Double.random(in: 0...1) < 0.25 ? 1 : Double.random(in: 0.35...0.65)
        }
        for i in drops.indices { drops[i].age += dt; drops[i].v -= 9.8 * dt; drops[i].p.y = max(0.018 * dog.body.H, drops[i].p.y + drops[i].v * dt); if drops[i].p.y <= 0.0181 * dog.body.H { drops[i].v = 0 } }
        drops.removeAll { $0.age > 25 || abs($0.p.x - dog.pos.x) + abs($0.p.z - dog.pos.z) > 4 }
        for e in dog.events { if case .poop(let at) = e { drops.append((V3(at.x, at.y - 0.06 * dog.body.H, at.z), 0, 0, Float.random(in: 0...3))) }; onEvent?(e) }
        dog.events = []
    }

    /// 그림으로 남길 때 눈을 뜬 모습으로 둔다
    func settle() { blink = 1 }

    private func color(_ h: String) -> SIMD3<Float> { if let c = colors[h] { return c }; let c = DogMesh.color(h).float; colors[h] = c; return c }

    func encode(_ enc: MTLRenderCommandEncoder, size: CGSize, dt: Double) {
        guard let s = skin, size.width > 0, size.height > 0 else { return }
        let o = dog.frame, H = dog.body.H, mid = o.hip.mix(o.pivot, 0.5), wantY = (o.hip.y + o.pivot.y) * 0.26 + H * 0.06
        var t = target ?? V3(mid.x, wantY, mid.z); let k = 1 - exp(-dt * 14)
        t.x += (mid.x - t.x) * k; t.z += (mid.z - t.z) * k; t.y += (wantY - t.y) * k * 0.4; target = t
        let O = V3(t.x, 0, t.z), aspect = Double(size.width / size.height), fov = Double.pi / 6, dist = camera.zoom * max(dog.framing / (2 * tan(fov / 2)) / min(aspect * 0.62, 1), fit(o, t, aspect: aspect, slope: tan(fov / 2), dt: dt))
        let cp = cos(camera.pitch), eye = SIMD3<Float>(Float(-dist * sin(camera.yaw) * cp), Float(t.y + dist * sin(camera.pitch)), Float(dist * cos(camera.yaw) * cp))
        let vp = simd_float4x4.perspective(fov: Float(fov), aspect: Float(aspect), near: Float(dist * 0.2), far: Float(dist * 3)) * .look(from: eye, to: SIMD3(0, Float(t.y), 0))
        // 작게 보일수록 털 겹을 줄이고 무늬를 키워 자글거림을 막는다
        let perMeter = Double(size.height) / (2 * tan(fov / 2) * dist), layers = H * perMeter > 260 ? 13 : H * perMeter > 110 ? 9 : 5, cell = max(0.0062 * pow(H / 0.56, -0.35) * H, 1.8 / perMeter)
        var f = Frame(vp: vp, eye: SIMD4(eye, 1), fur: SIMD4(Float(layers), Float(1 / cell), Float(o.breath), Float(0.0022 * H)))
        enc.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 5); enc.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)

        // 그림자
        var blob = o.toes.map { p in SIMD4<Float>(Float(p.x - O.x - 0.03 * H), Float(p.z - O.z), Float(H * 0.075), Float(0.42 * exp(-p.y / (0.09 * H)))) }
        let low = Float(min(1, 0.42 * H / max(min(o.hip.y, o.pivot.y), 0.1 * H)))
        blob.append(SIMD4(Float(o.hip.x - O.x), Float(o.hip.z - O.z), Float(H) * 0.2, 0.16 + 0.24 * low)); blob.append(SIMD4(Float(o.pivot.x - O.x), Float(o.pivot.z - O.z), 0, 0)); blob.append(SIMD4(Float(H) * 2.2, 0, 0, 0))
        enc.setRenderPipelineState(kit.ground); enc.setDepthStencilState(kit.noDepth); enc.setVertexBytes(blob, length: 112, index: 6); enc.setFragmentBytes(blob, length: 112, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        // 몸과 털
        var bones = zip(o.bones, s.unbind).map { simd_float4x4($0.B, $0.p, O) * $1 }
        if bones.count > 2 { let c = SIMD3<Float>(1, 1 + Float(o.breath) * 0.006, 1 + Float(o.breath) * 0.014); bones[2] = simd_float4x4(o.bones[2].B, o.bones[2].p, O) * .scale(c.x, c.y, c.z) * s.unbind[2] }
        enc.setRenderPipelineState(kit.fur); enc.setDepthStencilState(kit.solidDepth); enc.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
        var coats: [(Fur, [simd_float4x4], Int)] = [(s.body, bones, layers)]
        let head = o.bones.first { $0.name == "head" }.map { simd_float4x4($0.B, $0.p, O) } ?? matrix_identity_float4x4
        for (i, e) in s.ears.enumerated() where i < o.ears.count {
            let sd = Float(s.look.ears[i].side), t = Float(o.ears[i].turn), fl = Float(o.ears[i].flap), back = max(0, -t), up = max(0, t), at = s.look.ears[i].at.float
            let rx: Float, ry: Float, rz: Float
            if s.look.flop { rx = -sd * (0.16 + up * 0.22 + fl * 0.012); ry = -sd * (0.25 + t * 0.3); rz = -t * 0.22 + 0.08 }
            else { rx = sd * (0.2 + back * 0.28); ry = -sd * (0.5 - t * 0.28 + back * 0.55); rz = 0.16 + back * 0.8 - up * 0.12 + fl * 0.01 }
            let place = head * .move(at.x, at.y, at.z) * .turn(SIMD3(0, 1, 0), ry), m = place * .turn(SIMD3(1, 0, 0), rx) * .turn(SIMD3(0, 0, 1), rz)
            coats.append((e, [m], min(layers, 7)))
        }
        for c in coats { coat(enc, c.0, c.1, 0..<1) }
        if let c = collar, let b = s.band {
            if strap?.color != c { strap = device.make([SIMD4<Float>](repeating: SIMD4(color(c), 0), count: s.look.band.positions.count)).map { (color: c, buffer: $0) } }
            if let k = strap { coat(enc, Fur(pos: b.pos, nor: b.nor, col: k.buffer, ji: b.ji, jw: b.jw, idx: b.idx, count: b.count), bones, 0..<1) }
        }
        enc.setRenderPipelineState(kit.part); face(enc, s, o, O); extras(enc, o, O)
        // 털은 불투명한 것을 모두 그린 뒤 안쪽 겹부터 반투명하게 덧칠한다
        enc.setRenderPipelineState(kit.hair); enc.setDepthStencilState(kit.softDepth); for c in coats { coat(enc, c.0, c.1, 1..<(c.2 + 1)) }
    }

    /// 코끝부터 꼬리 끝까지 화면 안에 들어오는 거리. 달리며 몸이 늘어나면 바로 물러나고 천천히 돌아온다
    private func fit(_ o: DogFrame, _ t: V3, aspect: Double, slope: Double, dt: Double) -> Double {
        let H = dog.body.H, cy = cos(camera.yaw), sy = sin(camera.yaw), cp = cos(camera.pitch), sp = sin(camera.pitch); var need = 0.0
        func see(_ p: V3, _ r: Double) {
            let x = p.x - t.x, y = p.y - t.y, z = p.z - t.z, f = -x * sy + z * cy, u = abs(x * cy + z * sy) + r * H, v = abs(y * cp - f * sp) + r * H
            need = max(need, max(u / aspect, v) * 1.06 / slope + y * sp + f * cp)
        }
        see(o.nose, 0.06); if let h = o.bones.first(where: { $0.name == "head" }) { see(V3(h.p.x + h.B.y.x * 0.24 * H, h.p.y + h.B.y.y * 0.24 * H, h.p.z + h.B.y.z * 0.24 * H), 0.06) }
        for p in o.tail { see(p, 0.09) }; see(o.hip, 0.22); see(o.pivot, 0.22); for p in o.toes { see(p, 0.06) }
        wide = wide == 0 || dt == 0 ? need : wide + (need - wide) * (1 - exp(-dt * (need > wide ? 8 : 0.5))); return wide
    }

    /// 털이 난 겉면 하나에서 정한 겹들을 그린다(0은 바탕)
    private func coat(_ enc: MTLRenderCommandEncoder, _ s: Fur, _ bones: [simd_float4x4], _ layers: Range<Int>) {
        for (i, b) in [s.pos, s.nor, s.col, s.ji, s.jw].enumerated() { enc.setVertexBuffer(b, offset: 0, index: i) }
        enc.setVertexBytes(bones, length: bones.count * 64, index: 6)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: s.count, indexType: .uint32, indexBuffer: s.idx, indexBufferOffset: 0, instanceCount: layers.count, baseVertex: 0, baseInstance: layers.lowerBound)
    }

    private func draw(_ enc: MTLRenderCommandEncoder, _ g: GPUShape, _ m: simd_float4x4, _ c: SIMD3<Float>, gloss: Float = 0) {
        let n = m.inverse.transpose; var p = Part(m: m, n0: n.columns.0, n1: n.columns.1, n2: n.columns.2, color: SIMD4(c, gloss))
        enc.setVertexBuffer(g.pos, offset: 0, index: 0); enc.setVertexBuffer(g.nor, offset: 0, index: 1); enc.setVertexBytes(&p, length: MemoryLayout<Part>.stride, index: 6)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: g.count, indexType: .uint16, indexBuffer: g.idx, indexBufferOffset: 0)
    }

    private func face(_ enc: MTLRenderCommandEncoder, _ s: Skin, _ o: DogFrame, _ O: V3) {
        func bone(_ n: String) -> simd_float4x4 { o.bones.first { $0.name == n }.map { simd_float4x4($0.B, $0.p, O) } ?? matrix_identity_float4x4 }
        func at(_ m: simd_float4x4, _ p: SIMD3<Float>, _ z: SIMD3<Float>) -> simd_float4x4 { m * .move(p.x, p.y, p.z) * .scale(z.x, z.y, z.z) }
        let L = s.look, head = bone("head"), jaw = bone("jaw"), hs = Float(L.headSize), H = Float(L.H), nx = Float(L.noseX), Y = SIMD3<Float>(0, 1, 0), Z = SIMD3<Float>(0, 0, 1), dark = color("#1b1512")
        // 눈: 눈꺼풀이 위아래에서 덮는다. 웃을 때는 아래 눈꺼풀이 살짝 올라온다
        let shut = blink < 0 ? Float(deep * (blink > -0.055 ? -blink / 0.055 : pow(1 - min(1, (-blink - 0.055) / 0.115), 1.5))) : 0, smile = Float(min(1, o.mouth * 1.6))
        for e in L.eyes {
            let r = Float(e.r), sd = Float(e.side), p = e.p.float, E = head * .move(p.x, p.y, p.z) * .turn(Y, -sd * Float(e.yaw))
            draw(enc, ball, at(E, .zero, SIMD3(repeating: r)), color("#3a2a20"), gloss: 0.2); draw(enc, ball, at(E, SIMD3(r * 0.14, 0, 0), SIMD3(0.89, 0.86, 0.86) * r), color(L.eye), gloss: 0.5)
            draw(enc, ball, at(E, SIMD3(r * 0.50, 0, 0), SIMD3(0.56, 0.46, 0.46) * r), color("#050403"), gloss: 0.6); draw(enc, ball, at(E, SIMD3(r * 0.97, r * 0.30, -sd * r * 0.22), SIMD3(0.1, 0.12, 0.12) * r), SIMD3(repeating: 1.6))
            draw(enc, lid, E * .turn(Z, (0.56 - 0.10 * smile) * (1 - shut)) * .scale(r * 1.09, r * 1.09, r * 1.12), dark); draw(enc, lid, E * .turn(Z, -(0.62 - 0.26 * smile) * (1 - shut * 0.8)) * .scale(r * 1.08, -r * 1.08, r * 1.11), dark)
        }
        let N = L.nose.float, wide = Float(L.noseWide), ns = hs * Float(L.noseScale), black = color("#1a1412")
        draw(enc, ball, at(head, SIMD3(N.x, N.y + 0.012 * hs, 0), SIMD3(0.075, 0.062, 0.080 * wide) * ns), black, gloss: 0.12); draw(enc, ball, at(head, SIMD3(N.x - 0.012 * hs, N.y - 0.022 * hs, 0), SIMD3(0.064, 0.048, 0.058 * wide) * ns), black, gloss: 0.12)
        for sd: Float in [-1, 1] { draw(enc, ball, at(head, SIMD3(N.x + 0.052 * ns, N.y - 0.004 * hs, sd * 0.038 * wide * ns), SIMD3(0.020, 0.017, 0.022) * ns), color("#050303")) }
        if o.mouth > 0.15, let q = L.tongue {                                 // 털에 덮인 입은 안쪽을 어둡게 두고 혀끝을 아래로 늘어뜨린다
            let x = nx - hs * Float(q[0]), y = hs * Float(q[1])
            draw(enc, ball, at(jaw, SIMD3(x - 0.02 * hs, y + 0.022 * hs, 0), SIMD3(0.15, 0.055, 0.15) * hs), color("#2a1210"))
            draw(enc, ball, jaw * .move(x + 0.055 * hs, y - 0.012 * hs, 0) * .turn(Z, -0.42) * .scale(0.165 * hs, 0.030 * hs, 0.088 * hs), color("#d9707e"), gloss: 0.1)
        } else if o.mouth > 0.15 { draw(enc, ball, at(jaw, SIMD3((nx - hs * 0.12) * 0.48, hs * 0.085, 0), SIMD3((nx - hs * 0.13) * 0.42, hs * 0.024, hs * 0.08)), color("#d9787f"), gloss: 0.1) }
        if collar != nil {
            let neck = bone("neck1"), c = L.collar, a = Float(c.x), b = Float(c.y), ry = Float(c.ry)
            draw(enc, ball, at(neck, SIMD3(a + 0.01 * H, b - ry - 0.012 * H, 0), SIMD3(0.006, 0.022, 0.022) * H), color("#f0c243"), gloss: 0.5)
        }
    }

    private func extras(_ enc: MTLRenderCommandEncoder, _ o: DogFrame, _ O: V3) {
        let H = dog.body.H
        for d in drops { let m = simd_float4x4.move(Float(d.p.x - O.x), Float(d.p.y), Float(d.p.z - O.z)) * .turn(SIMD3(0, 1, 0), d.a); draw(enc, ball, m * .scale(Float(H) * 0.04, Float(H) * 0.017, Float(H) * 0.018), color("#6b4527")) }
        guard let flow = dog.flow, let B = o.bones.first?.B else { return }
        let root = (H / 0.56).squareRoot(), from: V3, v: V3
        switch flow { case .lift: from = V3(0.12, -0.17, 0.03); v = V3(0.05, 0.1, 1.1)
        case .squat: from = V3(-0.13, -0.17, 0); v = V3(-0.05, -0.3, 0)
        case .lean: from = V3(0.12, -0.17, 0); v = V3(0.25, -0.2, 0) }
        for i in 0..<26 {
            let t = (dog.time * 2.2 + Double(i) / 26).truncatingRemainder(dividingBy: 1) * 0.42, k = t * root, off = V3(from.x * H + v.x * k, from.y * H + v.y * k, from.z * H + v.z * k)
            var p = B.world(o.hip, off); p.y -= 4.9 * t * t; if p.y < 0.004 { continue }
            draw(enc, ball, .move(Float(p.x - O.x), Float(p.y), Float(p.z - O.z)) * .scale(Float(H) * 0.01, Float(H) * 0.01, Float(H) * 0.01), color("#f3d95c"))
        }
    }

    /// 지금 모습을 투명 배경 그림으로 만든다
    func image(width: Int, height: Int) -> CGImage? {
        func tex(_ f: MTLPixelFormat, _ n: Int, _ m: MTLStorageMode) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: width, height: height, mipmapped: false); d.usage = .renderTarget; d.storageMode = m; if n > 1 { d.textureType = .type2DMultisample; d.sampleCount = n }; return device.makeTexture(descriptor: d) }
        let row = (width * 4 + 255) / 256 * 256
        guard let ms = tex(Self.format, Self.samples, .private), let dz = tex(Self.depth, Self.samples, .private), let out = tex(Self.format, 1, .private), let buf = device.makeBuffer(length: row * height, options: .storageModeShared), let cb = queue.makeCommandBuffer() else { return nil }
        let p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!; c.texture = ms; c.resolveTexture = out; c.loadAction = .clear; c.storeAction = .multisampleResolve; c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        p.depthAttachment.texture = dz; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .dontCare
        guard let enc = cb.makeRenderCommandEncoder(descriptor: p) else { return nil }
        encode(enc, size: CGSize(width: width, height: height), dt: 0); enc.endEncoding()
        guard let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: out, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0), sourceSize: MTLSize(width: width, height: height, depth: 1), to: buf, destinationOffset: 0, destinationBytesPerRow: row, destinationBytesPerImage: row * height)
        blit.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        guard cb.status == .completed, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        // GPU 버퍼는 이 함수가 끝나면 사라지므로 그림이 가질 메모리에 옮겨 담는다. 줄 끝의 빈칸(값이 정해지지 않은 자리)은 뺀다
        let line = width * 4; var bytes = Data(capacity: line * height)
        withExtendedLifetime(buf) { for y in 0..<height { bytes.append(buf.contents().advanced(by: y * row).assumingMemoryBound(to: UInt8.self), count: line) } }
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: line, space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
#endif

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

/// 강아지 한 마리의 계산과 그리기를 맡는다. 화면 밖 그림(위젯, 기록 카드)에도 같은 코드를 쓴다.
final class DogRenderer {
    static let format = MTLPixelFormat.bgra8Unorm_srgb, depth = MTLPixelFormat.depth32Float, samples = 4
    private struct Frame { var vp: simd_float4x4, eye: SIMD4<Float>, fur: SIMD4<Float> }
    private struct Part { var m: simd_float4x4, n0: SIMD4<Float>, n1: SIMD4<Float>, n2: SIMD4<Float>, color: SIMD4<Float> }
    private struct Skin { let pos, nor, col, ji, jw, idx: MTLBuffer, count: Int, unbind: [simd_float4x4], look: DogMesh.Look, ear: GPUShape }

    let device: MTLDevice, queue: MTLCommandQueue
    private let fur, part, ground: MTLRenderPipelineState, solidDepth, noDepth: MTLDepthStencilState, ball, ring: GPUShape
    private var skin: Skin?, target: V3?, blink = 2.0, drops: [(p: V3, v: Double, age: Double, a: Float)] = [], colors: [String: SIMD3<Float>] = [:]
    let dog: Dog
    var camera = DogCamera(), collar: String? = "#c8202b", onEvent: ((DogEvent) -> Void)?
    var isReady: Bool { skin != nil }

    init?(device: MTLDevice, dog: Dog) {
        guard let q = device.makeCommandQueue(), let lib = try? device.makeLibrary(source: dogShaderSource, options: nil), let b = GPUShape(device, .sphere()), let r = GPUShape(device, .ring()) else { return nil }
        func pipe(_ v: String, _ f: String, blend: Bool = false) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f); d.rasterSampleCount = Self.samples; d.depthAttachmentPixelFormat = Self.depth
            let c = d.colorAttachments[0]!; c.pixelFormat = Self.format
            if blend { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha }
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        func depthState(_ on: Bool) -> MTLDepthStencilState? { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = on ? .less : .always; d.isDepthWriteEnabled = on; return device.makeDepthStencilState(descriptor: d) }
        guard let f = pipe("furVertex", "furFragment"), let p = pipe("partVertex", "partFragment"), let g = pipe("groundVertex", "groundFragment", blend: true), let on = depthState(true), let off = depthState(false) else { return nil }
        self.device = device; queue = q; fur = f; part = p; ground = g; solidDepth = on; noDepth = off; ball = b; ring = r; self.dog = dog
    }

    /// 새 겉모습으로 바꾼다. 하던 동작은 이어진다
    func use(_ m: DogMesh) {
        let e = Solid.ear(flop: m.look.flop, length: Float(m.look.earL))
        guard let p = device.make(m.positions), let n = device.make(m.normals), let c = device.make(m.colors), let j = device.make(m.joints), let w = device.make(m.weights), let i = device.make(m.indices), let ear = GPUShape(device, e) else { return }
        skin = Skin(pos: p, nor: n, col: c, ji: j, jw: w, idx: i, count: m.indices.count, unbind: m.bind.map { simd_float4x4($0.B, $0.p, .zero).inverse }, look: m.look, ear: ear); target = nil
    }

    func advance(_ dt: Double) {
        guard dt > 0 else { return }
        dog.step(dt); blink -= dt; if blink < -0.13 { blink = Double.random(in: 1.6...5) }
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
        let O = V3(t.x, 0, t.z), aspect = Double(size.width / size.height), fov = Double.pi / 6, dist = camera.zoom * dog.framing / (2 * tan(fov / 2)) / min(aspect * 0.62, 1)
        let cp = cos(camera.pitch), eye = SIMD3<Float>(Float(-dist * sin(camera.yaw) * cp), Float(t.y + dist * sin(camera.pitch)), Float(dist * cos(camera.yaw) * cp))
        let vp = simd_float4x4.perspective(fov: Float(fov), aspect: Float(aspect), near: Float(dist * 0.2), far: Float(dist * 3)) * .look(from: eye, to: SIMD3(0, Float(t.y), 0))
        // 작게 보일수록 털 겹을 줄이고 무늬를 키워 자글거림을 막는다
        let perMeter = Double(size.height) / (2 * tan(fov / 2) * dist), layers = H * perMeter > 260 ? 13 : H * perMeter > 110 ? 9 : 5, cell = max(0.0105 * H, 2.2 / perMeter)
        var f = Frame(vp: vp, eye: SIMD4(eye, 1), fur: SIMD4(Float(layers), Float(1 / cell), Float(o.breath), 0))
        enc.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 5); enc.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)

        // 그림자
        var blob = o.toes.map { p in SIMD4<Float>(Float(p.x - O.x - 0.03 * H), Float(p.z - O.z), Float(H * 0.075), Float(0.42 * exp(-p.y / (0.09 * H)))) }
        let low = Float(min(1, 0.42 * H / max(min(o.hip.y, o.pivot.y), 0.1 * H)))
        blob.append(SIMD4(Float(o.hip.x - O.x), Float(o.hip.z - O.z), Float(H) * 0.2, 0.16 + 0.24 * low)); blob.append(SIMD4(Float(o.pivot.x - O.x), Float(o.pivot.z - O.z), 0, 0)); blob.append(SIMD4(Float(H) * 2.2, 0, 0, 0))
        enc.setRenderPipelineState(ground); enc.setDepthStencilState(noDepth); enc.setVertexBytes(blob, length: 112, index: 6); enc.setFragmentBytes(blob, length: 112, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        // 몸과 털
        var bones = zip(o.bones, s.unbind).map { simd_float4x4($0.B, $0.p, O) * $1 }
        if bones.count > 2 { let c = SIMD3<Float>(1, 1 + Float(o.breath) * 0.006, 1 + Float(o.breath) * 0.014); bones[2] = simd_float4x4(o.bones[2].B, o.bones[2].p, O) * .scale(c.x, c.y, c.z) * s.unbind[2] }
        enc.setRenderPipelineState(fur); enc.setDepthStencilState(solidDepth); enc.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 0)
        for (i, b) in [s.pos, s.nor, s.col, s.ji, s.jw].enumerated() { enc.setVertexBuffer(b, offset: 0, index: i) }
        enc.setVertexBytes(bones, length: bones.count * 64, index: 6)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: s.count, indexType: .uint32, indexBuffer: s.idx, indexBufferOffset: 0, instanceCount: layers + 1)

        enc.setRenderPipelineState(part); face(enc, s, o, O); extras(enc, o, O)
    }

    private func draw(_ enc: MTLRenderCommandEncoder, _ g: GPUShape, _ m: simd_float4x4, _ c: SIMD3<Float>, gloss: Float = 0) {
        let n = m.inverse.transpose; var p = Part(m: m, n0: n.columns.0, n1: n.columns.1, n2: n.columns.2, color: SIMD4(c, gloss))
        enc.setVertexBuffer(g.pos, offset: 0, index: 0); enc.setVertexBuffer(g.nor, offset: 0, index: 1); enc.setVertexBytes(&p, length: MemoryLayout<Part>.stride, index: 6)
        enc.drawIndexedPrimitives(type: .triangle, indexCount: g.count, indexType: .uint16, indexBuffer: g.idx, indexBufferOffset: 0)
    }

    private func face(_ enc: MTLRenderCommandEncoder, _ s: Skin, _ o: DogFrame, _ O: V3) {
        func bone(_ n: String) -> simd_float4x4 { o.bones.first { $0.name == n }.map { simd_float4x4($0.B, $0.p, O) } ?? matrix_identity_float4x4 }
        func at(_ m: simd_float4x4, _ p: SIMD3<Float>, _ z: SIMD3<Float>) -> simd_float4x4 { m * .move(p.x, p.y, p.z) * .scale(z.x, z.y, z.z) }
        let L = s.look, head = bone("head"), jaw = bone("jaw"), hs = Float(L.headSize), H = Float(L.H), er = Float(L.eyeR), nx = Float(L.noseX), Y = SIMD3<Float>(0, 1, 0)
        for sd: Float in [-1, 1] {
            let E = head * .move(hs * 0.585, hs * 0.115, sd * hs * 0.268) * .turn(Y, -sd * 0.62)
            if blink < 0 { draw(enc, ball, at(E, .zero, SIMD3(1.12, 1.12, 1.24) * er), color("#1c1613")); continue }
            draw(enc, ball, at(E, SIMD3(-er * 0.1, 0, 0), SIMD3(1, 0.98, 1.12) * er), color("#15100d"), gloss: 0.2); draw(enc, ball, at(E, SIMD3(er * 0.28, 0, 0), SIMD3(0.72, 0.74, 0.8) * er), color(L.eye), gloss: 0.4)
            draw(enc, ball, at(E, SIMD3(er * 0.56, 0, 0), SIMD3(0.5, 0.5, 0.5) * er), color("#070504"), gloss: 0.6); draw(enc, ball, at(E, SIMD3(er * 0.95, er * 0.32, -sd * er * 0.15), SIMD3(repeating: 0.17 * er)), SIMD3(repeating: 1.6))
        }
        draw(enc, ball, at(head, SIMD3(nx - 0.012 * H, -0.018 * H, 0), SIMD3(hs * 0.075, hs * 0.068, Float(L.noseWide))), color("#17120f"), gloss: 0.25)
        if o.mouth > 0.15 { draw(enc, ball, at(jaw, SIMD3((nx - hs * 0.12) * 0.52, hs * 0.07, 0), SIMD3((nx - hs * 0.1) * 0.5, hs * 0.03, hs * 0.1)), color("#e27d86"), gloss: 0.1) }
        for (i, sd) in [Float(-1), 1].enumerated() where i < o.ears.count {
            let t = Float(o.ears[i].turn), fl = Float(o.ears[i].flap), back = max(0, -t), up = max(0, t); var r = SIMD3<Float>.zero
            if L.flop { r = SIMD3(-sd * (0.16 + up * 0.22 + fl * 0.012), -sd * (0.25 + t * 0.3), -t * 0.22 + 0.08) } else { r = SIMD3(sd * (0.2 + back * 0.5), -sd * (0.5 - t * 0.28 + back * 0.55), 0.16 + back * 1.15 - up * 0.12 + fl * 0.01) }
            let place = head * .move(Float(L.earX), Float(L.earY), sd * Float(L.earZ)), E = place * .turn(Y, r.y) * .turn(SIMD3(1, 0, 0), r.x) * .turn(SIMD3(0, 0, 1), r.z)
            draw(enc, s.ear, E, L.earColor.float); if !L.flop { let e = Float(L.earL); draw(enc, s.ear, at(E, SIMD3(e * 0.075, e * 0.02, 0), SIMD3(0.68, 0.8, 0.55)), color("#d9a596")) }
        }
        if let collar {
            let neck = bone("neck1"), a = Float(L.neckL) * 0.4, R = Float(L.neckR)
            draw(enc, ring, neck * .move(a, 0, 0) * .turn(Y, .pi / 2) * .scale(R, R * 1.05, 0.1 * H), color(collar), gloss: 0.05); draw(enc, ball, at(neck, SIMD3(a, -R * 1.05 - 0.024 * H, 0), SIMD3(0.006, 0.022, 0.022) * H), color("#f0c243"), gloss: 0.5)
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
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGContext(data: buf.contents(), width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: space, bitmapInfo: info)?.makeImage()
    }
}
#endif

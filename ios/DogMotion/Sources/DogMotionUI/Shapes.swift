#if canImport(Metal)
import DogMotion
import Metal
import simd

/// 눈·코·귀·목줄 같은 작은 부품의 모양
struct Solid {
    var pos: [SIMD3<Float>] = [], nor: [SIMD3<Float>] = [], idx: [UInt16] = []

    static func sphere(_ w: Int = 20, _ h: Int = 14, shape: ((SIMD3<Float>) -> SIMD3<Float>)? = nil) -> Solid {
        var s = Solid()
        for j in 0...h { for i in 0...w {
            let a = Float(i) / Float(w) * 2 * .pi, b = Float(j) / Float(h) * .pi, p = SIMD3<Float>(-cos(a) * sin(b), cos(b), sin(a) * sin(b))
            s.pos.append(shape?(p) ?? p); s.nor.append(p)
        } }
        s.grid(w, h); if shape != nil { s.recomputeNormals(w, h) }
        return s
    }
    static func ring(tube: Float = 0.13) -> Solid {
        var s = Solid(); let w = 36, h = 8
        for j in 0...h { for i in 0...w {
            let a = Float(i) / Float(w) * 2 * .pi, b = -Float(j) / Float(h) * 2 * .pi, c = SIMD3<Float>(cos(a), sin(a), 0), n = c * cos(b) + SIMD3(0, 0, sin(b))
            s.pos.append(c + n * tube); s.nor.append(n)
        } }
        s.grid(w, h); return s
    }
    static func ear(flop: Bool, length L: Float) -> Solid {
        sphere(18, 14) { p in
            let t = (p.y + 1) / 2, r = max((p.x * p.x + p.z * p.z).squareRoot(), 1e-5)
            let wide: Float = flop ? 0.34 + 0.25 * sin(.pi * pow(1 - t, 0.8)) + 0.1 * t : 0.52 * pow(max(1 - t, 0), 0.72) + 0.03
            let tip: Float = p.y > -0.98 ? 1 : 0.5, on: Float = r > 1e-4 ? 1 : 0, x = p.x / r * wide * tip * on, z = p.z / r * (flop ? 0.09 : 0.16 * (1 - t * 0.7)) * on
            return SIMD3(x, flop ? t - 1 : t - 0.08, z) * L
        }
    }
    private mutating func grid(_ w: Int, _ h: Int) {
        for j in 0..<h { for i in 0..<w { let a = UInt16(j * (w + 1) + i), b = a + 1, c = a + UInt16(w + 1), d = c + 1; idx += [a, c, b, b, c, d] } }
    }
    private mutating func recomputeNormals(_ w: Int, _ h: Int) {
        var n = [SIMD3<Float>](repeating: .zero, count: pos.count)
        for t in stride(from: 0, to: idx.count, by: 3) { let a = Int(idx[t]), b = Int(idx[t + 1]), c = Int(idx[t + 2]), f = cross(pos[b] - pos[a], pos[c] - pos[a]); n[a] += f; n[b] += f; n[c] += f }
        for j in 0...h { let a = j * (w + 1), b = a + w, s = n[a] + n[b]; n[a] = s; n[b] = s }      // 이음매
        nor = zip(n, nor).map { length($0) > 1e-9 ? normalize($0) : $1 }
    }
}

struct GPUShape { let pos: MTLBuffer, nor: MTLBuffer, idx: MTLBuffer, count: Int
    init?(_ d: MTLDevice, _ s: Solid) {
        guard let p = d.make(s.pos), let n = d.make(s.nor), let i = d.make(s.idx) else { return nil }
        pos = p; nor = n; idx = i; count = s.idx.count
    }
}
extension MTLDevice { func make<T>(_ a: [T]) -> MTLBuffer? { a.isEmpty ? nil : a.withUnsafeBytes { makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) } } }

extension simd_float4x4 {
    /// 큰 좌표에서도 떨리지 않도록 기준점 o 를 뺀 자리로 만든다
    init(_ b: Basis, _ p: V3, _ o: V3) { self.init(columns: (SIMD4(b.x.float, 0), SIMD4(b.y.float, 0), SIMD4(b.z.float, 0), SIMD4(Float(p.x - o.x), Float(p.y - o.y), Float(p.z - o.z), 1))) }
    static func move(_ x: Float, _ y: Float, _ z: Float) -> Self { var m = matrix_identity_float4x4; m.columns.3 = SIMD4(x, y, z, 1); return m }
    static func scale(_ x: Float, _ y: Float, _ z: Float) -> Self { Self(diagonal: SIMD4(x, y, z, 1)) }
    static func turn(_ axis: SIMD3<Float>, _ a: Float) -> Self { Self(simd_quatf(angle: a, axis: axis)) }
    static func perspective(fov: Float, aspect: Float, near: Float, far: Float) -> Self {
        let y = 1 / tan(fov / 2), z = far / (near - far); return Self(columns: (SIMD4(y / aspect, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, z, -1), SIMD4(0, 0, z * near, 0)))
    }
    static func look(from e: SIMD3<Float>, to t: SIMD3<Float>) -> Self {
        let z = normalize(e - t), x = normalize(cross(SIMD3(0, 1, 0), z)), y = cross(z, x)
        return Self(columns: (SIMD4(x.x, y.x, z.x, 0), SIMD4(x.y, y.y, z.y, 0), SIMD4(x.z, y.z, z.z, 0), SIMD4(-dot(x, e), -dot(y, e), -dot(z, e), 1)))
    }
}
#endif

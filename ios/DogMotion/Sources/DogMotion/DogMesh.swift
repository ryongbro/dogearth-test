import Foundation

/// 뼈대에서 강아지 겉모습을 계산해 만든다(외부 3D 모델 없음).
/// 둥근 원뿔들을 부드럽게 이어 붙인 거리 함수 → 표면 추출 → 뼈별 가중치.
public struct DogMesh: Sendable {
    public var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
    /// rgb는 선형 색, w는 털 길이(미터)
    public var colors: [SIMD4<Float>] = [], joints: [SIMD4<UInt16>] = [], weights: [SIMD4<Float>] = [], indices: [UInt32] = []
    /// 겉모습을 만들 때의 뼈 자세
    public var bind: [Bone] = [], look = Look()

    /// 눈·코·귀·목줄을 붙일 때 쓰는 치수(미터)
    public struct Look: Sendable {
        public var H = 0.5, headSize = 0.1, noseX = 0.1, noseWide = 0.1, eyeR = 0.01, eye = "#4a2f1c", flop = false, earL = 0.05, earX = 0.0, earY = 0.0, earZ = 0.0
        public var earColor = V3.zero, neckL = 0.1, neckR = 0.12
    }

    /// 16진수 색 → 선형 색
    public static func color(_ h: String) -> V3 { hex(h) }
    static func hex(_ h: String) -> V3 {
        let v = UInt32(h.dropFirst(), radix: 16) ?? 0x888888
        func f(_ s: UInt32) -> Double { pow(Double((v >> s) & 255) / 255, 2.2) }
        return V3(f(16), f(8), f(0))
    }

    private enum Tag { case body, chest, neck, skull, cheek, muzzle, jaw, up, low, paw, tail
        var face: Bool { self == .skull || self == .cheek || self == .muzzle || self == .jaw } }
    private struct Cone {
        let a: V3, b: V3, ra: Double, rb: Double, j0: Int, j1: Int, k: Double, zs: Double, tag: Tag, fur: Double, leg: Int
        /// 표면까지의 거리와, 축을 따라간 위치(0~1)
        @inline(__always) func dist(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) {
            let bx = b.x - a.x, by = b.y - a.y, bz = b.z - a.z, dx = x - a.x, dy = y - a.y, dz = z - a.z
            var l = bx * bx + by * by + bz * bz; if l == 0 { l = 1e-9 }
            let t = clamp((dx * bx + dy * by + dz * bz) / l, 0, 1), ex = dx - bx * t, ey = dy - by * t, ez = (dz - bz * t) / zs
            return (((ex * ex + ey * ey + ez * ez).squareRoot() - (ra + (rb - ra) * t)) * min(1, zs * 1.15), t)
        }
    }
    private static func h3(_ x: Double, _ y: Double, _ z: Double) -> Double { frac(sin(x * 127.1 + y * 311.7 + z * 74.7) * 43758.5453) }
    private static func noise(_ x: Double, _ y: Double, _ z: Double) -> Double {
        let X = x.rounded(.down), Y = y.rounded(.down), Z = z.rounded(.down), u = smooth(0, 1, x - X), v = smooth(0, 1, y - Y), w = smooth(0, 1, z - Z)
        func row(_ yy: Double, _ zz: Double) -> Double { lerp(h3(X, yy, zz), h3(X + 1, yy, zz), u) }
        return lerp(lerp(row(Y, Z), row(Y + 1, Z), v), lerp(row(Y, Z + 1), row(Y + 1, Z + 1), v), w)
    }

    /// colors: 털색 세 가지(바탕, 밝은 부분, 어두운 부분). 없으면 견종 기본색. detail 1이 기본, 작게 보일 때는 0.7이면 충분
    public static func build(breed: String, months: Double, colors: [String]? = nil, detail: Double = 1) -> DogMesh {
        let d = Dog(breed: breed, months: months); d.bind = true; d.p[.wA] = 0; d.solve(0)
        if let colors { for (i, c) in colors.prefix(3).enumerated() { d.br.colors[i] = c } }
        let cones = shape(d); var m = surface(cones, H: d.body.H, detail: detail); m.bind = d.frame.bones
        m.paint(cones, d); m.look = looks(d); return m
    }

    // MARK: 몸을 이루는 원뿔들

    private static func shape(_ d: Dog) -> [Cone] {
        let o = d.frame, b = d.body, H = b.H, br = d.br, y = b.y; var P: [Cone] = []
        func idx(_ n: String) -> Int { o.bones.firstIndex { $0.name == n }! }
        func cap(_ a: V3, _ e: V3, _ ra: Double, _ rb: Double, _ j: (String, String), _ k: Double, _ zs: Double, _ tag: Tag, _ fur: Double = 1) {
            P.append(Cone(a: a, b: e, ra: ra * H, rb: rb * H, j0: idx(j.0), j1: idx(j.1), k: k * H, zs: zs, tag: tag, fur: fur, leg: 0)) }
        func at(_ x: Double, _ yy: Double, _ z: Double = 0) -> V3 { V3(x * H, yy * H, z * H) }
        let w = b.w, dep = br.depth * (1 + 0.06 * y), th = (1 + 0.38 * y) * (0.75 + 0.25 * w), belly = 1 + 0.14 * y
        let tx = o.bones[2].p.x / H, px = o.pivot.x / H, hx = o.hip.x / H, top = 0.985
        cap(at(px + 0.05, top - dep * 0.52), at(tx + 0.02, top - dep * 0.48), dep * 0.455, dep * 0.46, ("thorax", "thorax"), 0.05, 0.62 * w, .body)
        cap(at(tx + 0.02, top - dep * 0.48), at(hx + 0.06, top - 0.185), dep * 0.43 * belly, 0.152, ("thorax", "lumbar"), 0.05, 0.72 * w, .body)
        cap(at(hx + 0.1, top - 0.17), at(hx - 0.045 * br.len, top - 0.19), 0.15, 0.142, ("lumbar", "pelvis"), 0.05, 0.82 * w, .body)
        cap(at(px + 0.12, top - dep * 0.66), at(px + 0.14, top - dep * 0.42), 0.105, 0.11, ("thorax", "thorax"), 0.06, 0.95 * w, .chest)
        // 목·머리
        let hs = b.head, headBone = o.bones[idx("head")], mid = o.bones[idx("neck2")].p, HH = ("head", "head")
        func hd(_ x: Double, _ yy: Double, _ z: Double) -> V3 { headBone.B.world(headBone.p, V3(x * H, yy * H, z * H)) }
        cap(o.c7, mid, 0.125, 0.108, ("thorax", "neck1"), 0.06, 0.9, .neck, 1.35); cap(mid, o.head, 0.108, hs * 0.44, ("neck1", "neck2"), 0.05, 0.92, .neck, 1.35)
        cap(at(px + 0.01, top - 0.085), mid, 0.075, 0.085, ("thorax", "neck1"), 0.07, 0.95, .neck, 1.2)
        cap(hd(hs * 0.12, hs * 0.02, 0), hd(hs * 0.3, hs * 0.05, 0), hs * 0.47, hs * 0.43, HH, 0.03, 1.02, .skull, 0.55)
        for s in [-1.0, 1] { cap(hd(hs * 0.22, -hs * 0.16, s * hs * 0.24), hd(hs * 0.4, -hs * 0.17, s * hs * 0.13), hs * 0.25, hs * 0.19, HH, 0.035, 1, .cheek, 0.7) }
        let nx = b.snout + hs * 0.5, mr = br.mark == "mask" ? 1.5 : 1.0
        cap(hd(hs * 0.42, -hs * 0.1, 0), hd(nx - 0.034, -0.036, 0), hs * 0.27 * mr, max(0.028, hs * 0.165) * mr, HH, 0.035, 1, .muzzle, 0.25)
        cap(hd(hs * 0.34, -hs * 0.27, 0), hd(nx - 0.05, -0.072 * (hs / 0.2).squareRoot(), 0), hs * 0.15, 0.022 * mr, ("jaw", "jaw"), 0.012, 1.1, .jaw, 0.25)
        // 다리
        for i in 0..<4 {
            let L = o.legs[i], q = L.pts, n = d.feet[i].name, f = i < 2, side = String(n.prefix(1)), N = (f ? ["scap", "hum", "rad", "mc"] : ["fem", "tib", "mt"]).map { idx($0 + side) }, paw = idx("paw" + n)
            func C(_ a: V3, _ e: V3, _ ra: Double, _ rb: Double, _ j0: Int, _ j1: Int, _ k: Double, _ zs: Double, _ tag: Tag, _ fur: Double) {
                P.append(Cone(a: a, b: e, ra: ra * H, rb: rb * H, j0: j0, j1: j1, k: k * H, zs: zs, tag: tag, fur: fur, leg: i + 1)) }
            if f {
                C(q[0].mixed(q[1], 0.25), q[1], 0.075, 0.078, N[0], N[0], 0.06, 0.7 * w, .up, 0.9); C(q[1], q[2], 0.078 * th, 0.05 * th, N[1], N[1], 0.045, 0.85, .up, 0.7)
                C(q[2], q[3], 0.046 * th, 0.031 * th, N[2], N[2], 0.022, 1, .low, 0.35); C(q[3], q[4], 0.031 * th, 0.03 * th, N[3], N[3], 0.016, 1, .low, 0.25)
            } else {
                C(q[0].mixed(q[1], 0.05), q[1], 0.13, 0.067 * (1 + 0.1 * y), N[0], N[0], 0.055, 0.72 * w, .up, 0.9)
                C(V3(q[0].x - 0.1 * H, q[0].y - 0.02 * H, q[0].z), q[1].mixed(q[2], 0.42), 0.088, 0.044 * th, N[0], N[1], 0.05, 0.75 * w, .up, 1)
                C(q[1], q[2], 0.058 * th, 0.028 * th, N[1], N[1], 0.025, 1, .low, 0.4); C(q[2], q[3], 0.029 * th, 0.029 * th, N[2], N[2], 0.016, 1, .low, 0.25)
            }
            let pr = 0.034 * th, end = q[f ? 4 : 3], T = L.toe
            C(V3(end.x + 0.012 * H, pr * H * 0.92, end.z), V3(T.x - pr * 0.55 * H, pr * 0.8 * H, T.z), pr * 1.06, pr * 0.86, paw, paw, 0.014, 1.12, .paw, 0.15)
        }
        let tr = br.tailR * (1 - 0.25 * y)
        func R(_ k: Double) -> Double { tr * (0.62 + 0.85 * sin(.pi * pow(k, 0.85) * 0.92)) * (1 - 0.55 * k * k) }
        for i in 0..<7 { cap(o.tail[i], o.tail[i + 1], R(Double(i) / 7), R(Double(i + 1) / 7), ("tail\(i)", "tail\(i)"), 0.02, 1, .tail, 1.6) }
        return P
    }

    // MARK: 표면 추출(naive surface nets)

    private static func surface(_ P: [Cone], H: Double, detail: Double) -> DogMesh {
        let cell = 0.0165 * H / detail, mg = 0.05 * H; var lo = V3(1e9, 1e9, 1e9), hi = V3(-1e9, -1e9, -1e9)
        for p in P { let r = max(p.ra, p.rb) * max(1, p.zs) + mg; for i in 0..<3 { lo[i] = min(lo[i], p.a[i] - r, p.b[i] - r); hi[i] = max(hi[i], p.a[i] + r, p.b[i] + r) } }
        let n = (0..<3).map { Int(((hi[$0] - lo[$0]) / cell).rounded(.up)) + 1 }, st = [1, n[0], n[0] * n[1]]
        var F = [Float](repeating: 9, count: n[0] * n[1] * n[2])
        for p in P {
            let m = p.k + 2 * cell; var a = [0, 0, 0], c = [0, 0, 0]
            for i in 0..<3 {
                let r = max(p.ra, p.rb) * (i == 2 ? max(1, p.zs) : 1) + m
                a[i] = max(0, Int(((min(p.a[i], p.b[i]) - r - lo[i]) / cell).rounded(.down))); c[i] = min(n[i] - 1, Int(((max(p.a[i], p.b[i]) + r - lo[i]) / cell).rounded(.up)))
            }
            F.withUnsafeMutableBufferPointer { F in
                for k in a[2]...c[2] { for j in a[1]...c[1] { for i in a[0]...c[0] {
                    let q = i + j * st[1] + k * st[2], v = p.dist(lo.x + Double(i) * cell, lo.y + Double(j) * cell, lo.z + Double(k) * cell).0, u = Double(F[q]), h = max(p.k - abs(u - v), 0) / p.k
                    F[q] = Float(min(u, v) - h * h * p.k * 0.25)
                } } }
            }
        }
        var pos: [V3] = [], ind: [UInt32] = [], vid = [Int32](repeating: -1, count: F.count), edges: [(Int, Int)] = []
        for a in 0..<8 { for bit in [1, 2, 4] where a & bit == 0 { edges.append((a, a | bit)) } }
        let step = (0..<8).map { ($0 & 1) + ($0 >> 1 & 1) * st[1] + ($0 >> 2 & 1) * st[2] }
        var v = [Double](repeating: 0, count: 8)
        for k in 0..<(n[2] - 1) { for j in 0..<(n[1] - 1) { for i in 0..<(n[0] - 1) {
            let q = i + j * st[1] + k * st[2]; var mask = 0
            for e in 0..<8 where F[q + step[e]] < 0 { mask |= 1 << e }
            if mask == 0 || mask == 255 { continue }
            for e in 0..<8 { v[e] = Double(F[q + step[e]]) }
            var s = V3.zero, ct = 0.0
            for (a, c) in edges where (v[a] < 0) != (v[c] < 0) {
                let t = v[a] / (v[a] - v[c])
                for x in 0..<3 { s[x] += lerp(Double(a >> x & 1), Double(c >> x & 1), t) }
                ct += 1
            }
            vid[q] = Int32(pos.count); pos.append(V3(lo.x + (Double(i) + s.x / ct) * cell, lo.y + (Double(j) + s.y / ct) * cell, lo.z + (Double(k) + s.z / ct) * cell))
        } } }
        for k in 1..<(n[2] - 1) { for j in 1..<(n[1] - 1) { for i in 1..<(n[0] - 1) {
            let q = i + j * st[1] + k * st[2], inside = F[q] < 0
            for a in 0..<3 where inside != (F[q + st[a]] < 0) {
                let u = st[(a + 1) % 3], w = st[(a + 2) % 3], A = vid[q], B = vid[q - u], C = vid[q - u - w], D = vid[q - w]
                if min(A, B, C, D) < 0 { continue }
                let t: [Int32] = inside ? [A, B, C, A, C, D] : [A, C, B, A, D, C]; ind.append(contentsOf: t.map(UInt32.init))
            }
        } } }
        // 표면의 방향
        func samp(_ x: Double, _ y: Double, _ z: Double) -> Double {
            let X = clamp((x - lo.x) / cell, 0, Double(n[0]) - 1.01), Y = clamp((y - lo.y) / cell, 0, Double(n[1]) - 1.01), Z = clamp((z - lo.z) / cell, 0, Double(n[2]) - 1.01)
            let i = Int(X), j = Int(Y), k = Int(Z), u = X - Double(i), v = Y - Double(j), t = Z - Double(k), q = i + j * st[1] + k * st[2]
            func row(_ c: Int) -> Double { lerp(Double(F[q + c]), Double(F[q + c + 1]), u) }
            return lerp(lerp(row(0), row(st[1]), v), lerp(row(st[2]), row(st[1] + st[2]), v), t)
        }
        var m = DogMesh(); m.indices = ind; m.positions = pos.map(\.float); let e = cell * 0.8
        m.normals = pos.map { p in V3(samp(p.x + e, p.y, p.z) - samp(p.x - e, p.y, p.z), samp(p.x, p.y + e, p.z) - samp(p.x, p.y - e, p.z), samp(p.x, p.y, p.z + e) - samp(p.x, p.y, p.z - e)).unit.float }
        return m
    }

    // MARK: 뼈 가중치, 털 길이, 무늬

    private mutating func paint(_ P: [Cone], _ d: Dog) {
        let b = d.body, H = b.H, br = d.br, y = b.y, o = d.frame, hs = b.head, mk = br.mark, grey = b.old * 0.75, top = 0.985, dep = br.depth * (1 + 0.06 * y), px = o.pivot.x / H
        let c0 = DogMesh.hex(br.colors[0]), c1 = DogMesh.hex(br.colors[1]), c2 = DogMesh.hex(br.colors[2]), hb = o.bones.first { $0.name == "head" }!
        let n = positions.count; colors.reserveCapacity(n); joints.reserveCapacity(n); weights.reserveCapacity(n)
        var ds = [(Double, Double)](repeating: (0, 0), count: P.count), wt = [Double](repeating: 0, count: o.bones.count)
        for i in 0..<n {
            let p = V3(positions[i]), nor = V3(normals[i]); var best = 1e9, bi = 0
            for a in 0..<P.count { ds[a] = P[a].dist(p.x, p.y, p.z); if ds[a].0 < best { best = ds[a].0; bi = a } }
            let bp = P[bi]; var fsum = 0.0, ws = 0.0; for a in 0..<wt.count { wt[a] = 0 }
            for (a, q) in P.enumerated() {
                let v = exp(-(ds[a].0 - best) / (0.02 * H)); if v < 0.02 || (q.leg != 0 && bp.leg != 0 && q.leg != bp.leg) { continue }
                let t = smooth(0.1, 0.9, ds[a].1); wt[q.j0] += v * (1 - t); wt[q.j1] += v * t; fsum += v * q.fur; ws += v
            }
            var ji = SIMD4<UInt16>(repeating: 0), jw = SIMD4<Float>(repeating: 0), tot = 0.0, pick: [(Int, Double)] = []
            for _ in 0..<4 { var mi = -1, mv = 0.0; for a in 0..<wt.count where wt[a] > mv { mi = a; mv = wt[a] }; if mi < 0 { break }; pick.append((mi, mv)); tot += mv; wt[mi] = 0 }
            for (k, q) in pick.enumerated() { ji[k] = UInt16(q.0); jw[k] = Float(q.1 / tot) }
            joints.append(ji); weights.append(jw)
            let T = bp.tag, fur = fsum / ws * (br.fluff + 0.008 + 0.012 * y) * H * (T == .tail ? 0.8 : 1)
            // 무늬
            let X = p.x / H, Y = p.y / H, Z = abs(p.z) / H, r = (DogMesh.noise(X * 26, Y * 26, p.z / H * 26) - 0.5) * 0.05, dx = p.x - hb.p.x, dy = p.y - hb.p.y
            let hx = (dx * hb.B.x.x + dy * hb.B.x.y) / H / hs, hy = (dx * hb.B.y.x + dy * hb.B.y.y) / H / hs, hz = Z / hs, face = T.face, snout = T == .muzzle || T == .jaw
            let under = smooth(0.02, -0.05, Y - (top - dep * 0.58) + r), legl = bp.leg != 0 ? smooth(0.02, -0.05, Y - b.pivY * 0.62 + r) : 0, chest = T == .chest; var li = 0.0, dk = 0.0
            switch mk {
            case "husky":
                li = max(under, legl, T == .neck ? smooth(-0.35, -0.75, nor.y - 0.55 * nor.x + r * 4) : 0, chest ? smooth(0.02, -0.03, Y - 0.72 + r) : 0)
                if face { let peak = hy - (0.24 - 0.34 * hz + (hz > 0.12 && hz < 0.3 ? 0.1 : 0)); li = max(smooth(0.05, -0.05, peak + r), snout ? 1 : 0) * (hz > 0.43 && hx < 0.25 ? 0.3 : 1) }
                if T == .tail { li = smooth(-0.1, -0.7, nor.y) * 0.8 }
            case "cheek":
                li = max(under * 0.95, legl * 0.7, chest ? 0.7 : 0); if face { li = smooth(0.06, -0.08, hy + 0.02 + r) }; if T == .tail { li = smooth(0.1, -0.6, nor.y) }
            case "blaze":
                li = max(under, legl, chest ? 1 : 0, T == .neck ? smooth(0.12, 0.3, nor.x + r * 3) : 0)
                if face { li = max(smooth(0.09, 0.05, hz + r - (hy > 0.1 ? 0 : 0.03)), snout ? 1 : 0, smooth(-0.12, -0.22, hy + r)) }
            case "tricolor":
                li = max(under, legl, chest ? 1 : 0); if face { li = max(smooth(0.09, 0.05, hz + r), snout ? 1 : 0) }
                if T == .tail { li = smooth(5, 6.2, Double(bi - P.count + 7) + ds[bi].1) }
                if T == .body || T == .up || (T == .neck && X < px + 0.1) { dk = smooth(-0.02, 0.05, Y - 0.74 + r * 2) }
            case "saddle":
                if T == .body || T == .up || T == .neck { dk = smooth(-0.03, 0.05, Y - 0.74 + r * 2) }
                if face { dk = max(snout ? 0.95 : 0, smooth(0.75, 0.95, hx + r)) }; if T == .tail { dk = smooth(-0.4, 0.4, nor.y) }; li = under * 0.8
            case "mask": if snout { dk = 0.9 }; li = chest ? 0.8 : 0
            default: li = under * 0.6
            }
            var c = c0.mixed(c1, clamp(li, 0, 1)).mixed(c2, clamp(dk * (1 - li), 0, 1))
            if grey > 0 && face { c = c.mixed(V3(0.72, 0.72, 0.72), grey * (snout ? 1 : 0.45)) }
            let sh = 0.93 + 0.14 * DogMesh.noise(X * 60, Y * 60, p.z / H * 60); colors.append(SIMD4(Float(c.x * sh), Float(c.y * sh), Float(c.z * sh), Float(fur)))
        }
    }

    private static func looks(_ d: Dog) -> Look {
        let b = d.body, br = d.br, H = b.H, hs = b.head * H, y = b.y; var l = Look(); let flop = br.ear == "flop", mask = br.mark == "mask"
        l.H = H; l.headSize = hs; l.noseX = (b.snout + b.head * 0.5) * H; l.noseWide = hs * (mask ? 0.13 : 0.1); l.eyeR = hs * 0.1 * (br.eyeS ?? 1) * (1 + 0.12 * y); l.eye = br.eye ?? l.eye; l.flop = flop
        l.earL = hs * (flop ? 0.68 : 0.55) * br.earS * (1 - (flop ? 0 : 0.22) * y); l.earX = hs * (flop ? 0.12 : 0.2); l.earY = hs * (flop ? 0.33 : 0.36); l.earZ = hs * (flop ? 0.4 : 0.27) + (flop ? br.fluff * H * 0.35 : 0)
        l.earColor = hex(br.colors[br.mark == "saddle" || mask ? 2 : 0]); if mask { l.earColor = l.earColor.mixed(hex(br.colors[0]), 0.7) }
        l.neckL = b.neck * H; l.neckR = (0.121 + br.fluff * 0.45 + 0.02 * y) * H
        return l
    }
}

public extension V3 {
    var float: SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
    init(_ f: SIMD3<Float>) { self.init(Double(f.x), Double(f.y), Double(f.z)) }
}

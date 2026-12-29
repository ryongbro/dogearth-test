import Foundation

/// 뼈대에서 강아지 겉모습을 계산해 만든다(외부 3D 모델 없음).
/// 둥근 원뿔들을 부드럽게 이어 붙인 거리 함수 → 표면 추출 → 뼈별 가중치.
public struct DogMesh: Sendable {
    public var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
    /// rgb는 선형 색, w는 털 길이(미터)
    public var colors: [SIMD4<Float>] = [], joints: [SIMD4<UInt16>] = [], weights: [SIMD4<Float>] = [], indices: [UInt32] = []
    /// 겉모습을 만들 때의 뼈 자세
    public var bind: [Bone] = [], look = Look()

    /// 눈·코·귀·목줄을 붙일 때 쓰는 치수(미터)와 자리(머리 뼈 기준)
    public struct Eye: Sendable { public var side = 1.0, p = V3.zero, yaw = 0.0, r = 0.01; var world = V3.zero }
    /// 귀 하나. colors의 w는 털 길이
    public struct Ear: Sendable { public var side = 1.0, at = V3.zero, positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], colors: [SIMD4<Float>] = [], indices: [UInt32] = [] }
    /// 목줄 자리: 목뼈(neck1) 기준 앞뒤 x, 위아래 y, 세로·가로 반지름
    public struct Collar: Sendable { public var x = 0.04, y = 0.0, ry = 0.06, rz = 0.05 }
    public struct Look: Sendable {
        public var H = 0.5, headSize = 0.1, noseX = 0.1, noseWide = 1.0, nose = V3.zero, eye = "#5a3a20", flop = false, eyes: [Eye] = [], ears: [Ear] = [], collar = Collar()
        var noseWorld = V3.zero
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

    /// colors: 털색 세 가지(바탕, 밝은 부분, 어두운 부분). 없으면 견종 기본색. detail 1.35가 기본, 작게 보일 때는 0.8이면 충분
    public static func build(breed: String, months: Double, colors: [String]? = nil, detail: Double = 1.35) -> DogMesh {
        let d = Dog(breed: breed, months: months); d.bind = true; d.p[.wA] = 0; d.solve(0)
        if let colors { for (i, c) in colors.prefix(3).enumerated() { d.br.colors[i] = c } }
        let cones = shape(d); let (m0, field) = surface(cones, H: d.body.H, detail: detail); var m = m0; m.bind = d.frame.bones
        m.look = looks(d, field); m.paint(cones, d); return m
    }

    // MARK: 몸을 이루는 원뿔들

    private static func shape(_ d: Dog) -> [Cone] {
        let o = d.frame, b = d.body, H = b.H, br = d.br, y = b.y; var P: [Cone] = []
        func idx(_ n: String) -> Int { o.bones.firstIndex { $0.name == n }! }
        func cap(_ a: V3, _ e: V3, _ ra: Double, _ rb: Double, _ j: (String, String), _ k: Double, _ zs: Double, _ tag: Tag, _ fur: Double = 1) {
            P.append(Cone(a: a, b: e, ra: ra * H, rb: rb * H, j0: idx(j.0), j1: idx(j.1), k: k * H, zs: zs, tag: tag, fur: fur, leg: 0)) }
        func at(_ x: Double, _ yy: Double, _ z: Double = 0) -> V3 { V3(x * H, yy * H, z * H) }
        let w = b.w, dep = br.depth * (1 + 0.06 * y), fl = min(br.fluff, 0.05), belly = 1 + 0.14 * y
        let wide = (1.16 + min(fl, 0.04) * 9) * (w > 1.3 ? 0.84 : 1), ruff = 1.1 + fl * 12, thick = 1.14 + fl * 7, th = (1 + 0.38 * y) * (0.75 + 0.25 * w) * thick   // 털에 덮인 몸통·목·다리의 두께
        let tx = o.bones[2].p.x / H, px = o.pivot.x / H, hx = o.hip.x / H, top = 0.985
        cap(at(px + 0.05, top - dep * 0.52), at(tx + 0.02, top - dep * 0.48), dep * 0.455, dep * 0.46, ("thorax", "thorax"), 0.05, 0.62 * w * wide, .body)
        cap(at(tx + 0.02, top - dep * 0.48), at(hx + 0.06, top - 0.185), dep * 0.43 * belly, 0.152, ("thorax", "lumbar"), 0.05, 0.70 * w * wide, .body)
        cap(at(hx + 0.1, top - 0.17), at(hx - 0.045 * br.len, top - 0.19), 0.15, 0.142, ("lumbar", "pelvis"), 0.05, 0.80 * w * wide, .body)
        cap(at(px + 0.12, top - dep * 0.66), at(px + 0.14, top - dep * 0.42), 0.105, 0.11, ("thorax", "thorax"), 0.07, 0.80 * w * wide, .chest)
        // 목·머리
        let hs = b.head, headBone = o.bones[idx("head")], mid = o.bones[idx("neck2")].p, HH = ("head", "head")
        func hd(_ x: Double, _ yy: Double, _ z: Double) -> V3 { headBone.B.world(headBone.p, V3(x * H, yy * H, z * H)) }
        cap(o.c7, mid, 0.128 * ruff, 0.112 * ruff, ("thorax", "neck1"), 0.08, 0.92, .neck, 1.35); cap(mid, o.head, 0.112 * ruff, hs * (0.40 + 0.07 * ruff), ("neck1", "neck2"), 0.05, 0.95, .neck, 1.35)
        cap(at(px + 0.01, top - 0.085), mid, 0.08 * ruff, 0.088 * ruff, ("thorax", "neck1"), 0.08, 0.95, .neck, 1.2)
        // 머리: 머리통, 눈썹뼈, 광대, 콧등, 윗입술, 아래턱(단위는 머리 크기 hs)
        let e9 = (b.snout + hs * 0.5) / hs, flat = b.snout / hs < 0.3
        func hc(_ a: V3, _ e: V3, _ r1: Double, _ r2: Double, _ k: Double, _ zs: Double, _ tag: Tag, _ fur: Double) {
            cap(hd(a.x * hs, a.y * hs, a.z * hs), hd(e.x * hs, e.y * hs, e.z * hs), r1 * hs, r2 * hs, tag == .jaw ? ("jaw", "jaw") : HH, k * hs / 0.228, zs, tag, fur) }
        hc(V3(0.09, 0.03, 0), V3(0.33, 0.06, 0), 0.41, 0.345, 0.03, 1.03, .skull, 0.42)
        for s in [-1.0, 1] {
            hc(V3(0.10, -0.14, s * 0.20), V3(0.30, -0.14, s * 0.17), 0.25, 0.20, 0.04, 1, .cheek, 0.62); hc(V3(0.34, -0.03, s * 0.19), V3(0.50, -0.05, s * 0.13), 0.165, 0.125, 0.03, 1, .cheek, 0.28)
            hc(V3(0.42, 0.19, s * 0.13), V3(0.49, 0.165, s * 0.155), 0.115, 0.085, 0.03, 1, .skull, 0.2)
        }
        if flat {
            hc(V3(0.36, -0.06, 0), V3(0.53, -0.05, 0), 0.25, 0.19, 0.03, 1.25, .muzzle, 0.12)
            for s in [-1.0, 1] { hc(V3(0.40, -0.15, s * 0.15), V3(0.56, -0.12, s * 0.075), 0.155, 0.13, 0.012, 1, .muzzle, 0.1) }
            hc(V3(0.28, -0.29, 0), V3(0.55, -0.255, 0), 0.14, 0.095, 0.006, 1.6, .jaw, 0.1)
        } else {
            hc(V3(0.44, 0.01, 0), V3(e9 - 0.125, -0.015, 0), 0.222, 0.138, 0.03, 1, .muzzle, 0.12)
            for s in [-1.0, 1] { hc(V3(0.52, -0.10, s * 0.075), V3(e9 - 0.135, -0.085, s * 0.045), 0.128, 0.10, 0.014, 1, .muzzle, 0.1) }
            hc(V3(0.28, -0.25, 0), V3(e9 - 0.20, -0.195, 0), 0.135, 0.072, 0.005, 1.22, .jaw, 0.1)
        }
        // 다리
        for i in 0..<4 {
            let L = o.legs[i], q = L.pts, n = d.feet[i].name, f = i < 2, side = String(n.prefix(1)), N = (f ? ["scap", "hum", "rad", "mc"] : ["fem", "tib", "mt"]).map { idx($0 + side) }, paw = idx("paw" + n)
            func C(_ a: V3, _ e: V3, _ ra: Double, _ rb: Double, _ j0: Int, _ j1: Int, _ k: Double, _ zs: Double, _ tag: Tag, _ fur: Double) {
                P.append(Cone(a: a, b: e, ra: ra * H, rb: rb * H, j0: j0, j1: j1, k: k * H, zs: zs, tag: tag, fur: fur, leg: i + 1)) }
            if f {
                C(q[0].mixed(q[1], 0.25), q[1], 0.075, 0.078, N[0], N[0], 0.06, 0.7 * w * wide, .up, 0.9); C(q[1], q[2], 0.078 * th, 0.05 * th, N[1], N[1], 0.045, 0.85, .up, 0.7)
                C(q[2], q[3], 0.046 * th, 0.031 * th, N[2], N[2], 0.022, 1, .low, 0.35); C(q[3], q[4], 0.031 * th, 0.03 * th, N[3], N[3], 0.016, 1, .low, 0.25)
            } else {
                C(q[0].mixed(q[1], 0.05), q[1], 0.13, 0.067 * (1 + 0.1 * y), N[0], N[0], 0.055, 0.72 * w * wide, .up, 0.9)
                C(V3(q[0].x - 0.1 * H, q[0].y - 0.02 * H, q[0].z), q[1].mixed(q[2], 0.42), 0.088, 0.044 * th, N[0], N[1], 0.05, 0.75 * w * wide, .up, 1)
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

    private static func surface(_ P: [Cone], H: Double, detail: Double) -> (DogMesh, (V3) -> Double) {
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
        return (m, { samp($0.x, $0.y, $0.z) })
    }

    // MARK: 뼈 가중치, 털 길이, 무늬

    private mutating func paint(_ P: [Cone], _ d: Dog) {
        let b = d.body, H = b.H, br = d.br, y = b.y, o = d.frame, hs = b.head, mk = br.mark, grey = b.old * 0.75, top = 0.985, dep = br.depth * (1 + 0.06 * y), px = o.pivot.x / H
        let c0 = DogMesh.hex(br.colors[0]), c1 = DogMesh.hex(br.colors[1]), c2 = DogMesh.hex(br.colors[2]), hb = o.bones.first { $0.name == "head" }!, nk = o.bones.first { $0.name == "neck1" }!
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
            let T: Tag = bp.tag == .chest && nor.x < 0.25 ? .body : bp.tag; var fur = fsum / ws * (br.fluff + 0.008 + 0.012 * y) * H * (T == .tail ? 0.8 : 1)
            if T == .neck || T == .cheek { fur *= lerp(0.4, 1, smooth(0.012, 0.05, abs(p.minus(nk.p).dot(nk.B.x) - look.collar.x) / H)) }   // 목줄에 눌린 털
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
            if face {                                                  // 눈가, 코 둘레, 입술은 털이 짧고 어둡다
                var bare = 0.0, m1 = 9.0, m2 = 9.0
                for e in look.eyes { let q = p.minus(e.world).length / e.r; bare = max(bare, smooth(1.32, 0.95, q)); fur *= smooth(0.95, 2.1, q) }
                let nq = p.minus(look.noseWorld).length / look.headSize; bare = max(bare, smooth(0.17, 0.11, nq) * 0.9); fur *= smooth(0.10, 0.30, nq)
                for (a, q) in P.enumerated() { if q.tag == .jaw { m1 = min(m1, ds[a].0) } else if q.tag == .muzzle { m2 = min(m2, ds[a].0) } }
                let lip = hx > 0.40 ? smooth(0.009, 0.002, abs(m1 - m2) / H) * smooth(0.40, 0.50, hx) : 0; bare = max(bare, lip); fur *= 1 - lip
                c = c.mixed(V3(0.012, 0.009, 0.008), bare)
            }
            let sh = 0.93 + 0.14 * DogMesh.noise(X * 60, Y * 60, p.z / H * 60); colors.append(SIMD4(Float(c.x * sh), Float(c.y * sh), Float(c.z * sh), Float(fur)))
        }
    }

    /// 목줄: 목 표면을 재서 둘레에 맞춘다
    private static func collar(_ d: Dog, _ field: (V3) -> Double) -> Collar {
        let H = d.body.H, n = d.frame.bones.first { $0.name == "neck1" }!, x = d.body.neck * 0.4, f = (d.br.fluff + 0.008) * 0.32 + 0.002
        func go(_ dy: Double, _ dz: Double) -> Double { var t = 0.0; while t < 0.4 { if field(n.B.world(n.p, V3(x * H, dy * t * H, dz * t * H))) > 0 { break }; t += 0.003 }; return t }
        let up = go(1, 0), dn = go(-1, 0); return Collar(x: x * H, y: (up - dn) / 2 * H, ry: ((up + dn) / 2 + f) * H, rz: (go(0, 1) + f) * H)
    }

    private static func looks(_ d: Dog, _ field: (V3) -> Double) -> Look {
        let b = d.body, br = d.br, H = b.H, hs = b.head, y = b.y, flat = b.snout / hs < 0.3, head = d.frame.bones.first { $0.name == "head" }!, e9 = (b.snout + hs * 0.5) / hs; var l = Look()
        l.H = H; l.headSize = hs * H; l.noseX = (b.snout + hs * 0.5) * H; l.noseWide = br.mark == "mask" ? 1.25 : 1; l.eye = br.eye ?? l.eye; l.flop = br.ear == "flop"; l.collar = collar(d, field)
        func world(_ q: V3) -> V3 { head.B.world(head.p, q.times(hs * H)) }
        // 머리 안에서 밖으로 나아가 표면을 만나는 자리
        func ray(_ o: V3, _ dir: V3) -> (V3, V3) { let D = dir.unit; var t = 0.0; for _ in 0..<400 { if field(world(o.plus(D, t))) > 0 { break }; t += 0.004 }; return (o.plus(D, t), D) }
        let er = 0.082 * (br.eyeS ?? 1) * (1 + 0.14 * y), yaw = flat ? 0.40 : 0.47
        l.eyes = [-1.0, 1].map { s in let (q, D) = ray(V3(0.30, 0.085, s * 0.10), V3(cos(yaw) * 0.99, 0.02, s * sin(yaw))); return Eye(side: s, p: q.plus(D, -er * 0.80).times(hs * H), yaw: yaw, r: er * hs * H, world: world(q)) }
        let (q, _) = ray(V3(flat ? 0.3 : e9 - 0.3, flat ? 0.015 : 0.012, 0), V3(1, 0, 0)); l.nose = V3((q.x - 0.035) * hs * H, q.y * hs * H, 0); l.noseWorld = world(q)
        l.ears = [-1.0, 1].map { ear($0, br, b) }
        return l
    }

    /// 귀: 앞뒤 두 면으로 된 잎 모양. 서는 귀는 앞을 향해 오목하고, 늘어진 귀는 뺨을 따라 내려온다
    private static func ear(_ s: Double, _ br: BreedDef, _ b: DogBody) -> Ear {
        let flop = br.ear == "flop", H = b.H, hs = b.head * H, L = hs * (flop ? 0.60 : 0.56) * pow(br.earS, 0.7) * (1 - (flop ? 0 : 0.22) * b.y), U = 12, V = 14, round = !flop && br.earS > 1.3
        let c0 = hex(br.colors[0]), c1 = hex(br.colors[1]), c2 = hex(br.colors[2])
        let back = br.mark == "saddle" ? c0.mixed(c2, 0.8) : br.mark == "mask" ? c0.mixed(c2, 0.3) : flop ? c0.times(br.colors[0] > "#f" ? 0.95 : 0.68) : c0
        let inner = c1.mixed(c0, 0.25).mixed(V3(0.62, 0.36, 0.30), 0.32), long = (flop ? 0.30 : 0.12) * (br.fluff + 0.006) * H
        var e = Ear(), pos: [V3] = [], nor = [V3](repeating: .zero, count: 2 * (U + 1) * (V + 1))
        e.side = s; e.at = V3(hs * (flop ? 0.13 : 0.10), hs * (flop ? 0.30 : 0.33), s * hs * (flop ? 0.335 : 0.235))
        for front in [false, true] { for j in 0...V { for i in 0...U {
            let t = Double(j) / Double(V), u = Double(i) / Double(U) * 2 - 1, q = max(1 - u * u, 0), q5 = q.squareRoot(); var P = V3.zero
            if flop {
                let w = 0.27 * (0.70 + 0.55 * t) * max(0, 1 - pow(t, 6)).squareRoot(), out = 0.17 * sin(.pi * min(1, t * 1.15)) * (1 - 0.35 * u * u), thick = (front ? -0.035 : 0.035) * q5 * (1 - 0.4 * t)
                P = V3(u * w + 0.10 * t - 0.02, 0.05 - t * 1.02 + 0.05 * q * (1 - t), s * (0.05 + out - 0.05 * t + thick))
            } else {
                let w = 0.35 * (0.72 + 0.28 * smooth(0, 0.28, t)) * pow(max(0, 1 - pow(t, round ? 3 : 1.75)), round ? 0.6 : 0.82), cup = 0.26 * (1 - 0.75 * t), thick = front ? 0.02 - 0.05 * q * (1 - t) : -0.055 * q5 * (1 - 0.7 * t)
                P = V3(cup * u * u * 0.9 - 0.10 * (1 - t) + 0.05 * t * t + thick, -0.14 + t * 1.12, u * w)
            }
            pos.append(P.times(L)); let edge = smooth(0.55, 0.95, abs(u)), c = (front ? inner.mixed(back, edge * 0.8) : back).times(front ? 0.85 : 1)
            let f0 = long * (front ? 0.5 + 0.5 * edge : 1) * (flop ? 0.55 + 0.6 * t : 0.9), fur = f0 + 0.004 * H * (front ? 0.6 : 1); e.colors.append(SIMD4(c.float, Float(fur)))
        } } }
        let n = (U + 1) * (V + 1)
        for f in 0..<2 {
            var tri: [Int] = [], facing = 0.0
            for j in 0..<V { for i in 0..<U { let a = f * n + j * (U + 1) + i, c = a + U + 1; tri += [a, c, a + 1, a + 1, c, c + 1] } }
            for k in stride(from: 0, to: tri.count, by: 3) { let A = tri[k], m = pos[tri[k + 1]].minus(pos[A]).cross(pos[tri[k + 2]].minus(pos[A])); for q in tri[k..<(k + 3)] { nor[q] = nor[q].plus(m) } }
            for i in (f * n)..<((f + 1) * n) { let l = nor[i].length; nor[i] = l > 0 ? nor[i].times(1 / l) : nor[i]; facing += flop ? nor[i].z * s : -nor[i].x }
            if (f == 1 ? -facing : facing) < 0 { for i in (f * n)..<((f + 1) * n) { nor[i] = nor[i].times(-1) }; for k in stride(from: 0, to: tri.count, by: 3) { tri.swapAt(k + 1, k + 2) } }      // 두 면이 서로 바깥을 보게 한다
            e.indices += tri.map(UInt32.init)
        }
        e.positions = pos.map(\.float); e.normals = nor.map(\.float); return e
    }
}

public extension V3 {
    var float: SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
    init(_ f: SIMD3<Float>) { self.init(Double(f.x), Double(f.y), Double(f.z)) }
}

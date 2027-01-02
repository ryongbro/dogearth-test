import Foundation

extension Dog {
    func tailShape() -> (Double, Double) {                          // 평소 꼬리에서 출발한다: -1 감춤, 0 평소, +1 최대로 올림
        if bind { return (4, 0) }
        let t = br.tail; var r0 = t.rest[0], r1 = t.rest[1]
        if let own = tailRest { r0 = own; r1 = lerp(t.rest[1], t.up[1], smooth(t.rest[0], t.up[0] + 0.01, own)) }
        let x = clamp(p[.tl], -1, 1.1), to = x < 0 ? t.tuck : t.up, a = abs(x)
        return (lerp(r0, to[0], a), lerp(r1, to[1], a))
    }

    /// 값들로부터 뼈 전체의 위치와 방향을 계산한다
    func solve(_ dt: Double) {
        let b = body, H = b.H, U = (gravity * b.L).squareRoot(), u = speed / U, go = gaitOn ? smooth(0.03, 0.3, u) : smooth(0.1, 0.4, u)
        let D = duty, w = gw[0], t = gw[1], g = gw[2], old = go, still = 1 - old
        func ph(_ i: Int) -> Double { tau * (phase - off[i]) }
        let mid = Double.pi * D
        func c1(_ i: Int) -> Double { cos(ph(i) - mid) }
        func c2(_ i: Int) -> Double { cos(2 * (ph(i) - mid)) }
        func bob(_ a: Int, _ z: Int) -> Double { let s2 = (c2(a) + c2(z)) / 2, s1 = (c1(a) + c1(z)) / 1.5; return go * (w * (br.step?.bob.map { -$0 } ?? 0.009) * s2 - t * 0.017 * s2 - g * 0.034 * s1) }
        let br_ = sin(breath), tr = p[.trem] * sin(time * 74) * 0.003, shF = time * tau * 4.6 * clamp(1 / b.scale, 0.9, 1.5)
        func lagSh(_ k: Double) -> Double { p[.shake] * sin(shF - k) }
        let st = p[.strain] * (0.5 + 0.5 * sin(time * 3.1))
        let hk = b.hipY / 0.78, hipDrop = go * (b.sink + 0.012 * w + 0.025 * t + 0.045 * g), pivDrop = go * (b.sink + 0.015 * w + 0.03 * t + 0.045 * g)
        var hip = (b.hipY + p[.hip] * hk + bob(2, 3) - hipDrop - 0.01 * st + tr) * H
        var piv = (b.pivY + p[.piv] * b.pk + bob(0, 1) - pivDrop + 0.002 * br_ * still + tr) * H
        // 허리: 달릴 때 모으고 펴는 움직임
        let spineK = go * g * 21 * cos(tau * (phase - (off[0] + off[1]) / 2) - tau * 0.42) * br.flex, arch = (p[.arch] - 7 * go * g - spineK - 5 * st) * deg
        func rv(_ v: (Double, Double), _ a: Double) -> (Double, Double) { (v.0 * cos(a) - v.1 * sin(a), v.0 * sin(a) + v.1 * cos(a)) }
        let V = b.V, v1 = rv(V[1], arch * 0.5), v2 = rv(V[2], arch), sx = (V[0].0 + v1.0 + v2.0) * H, sy = (V[0].1 + v1.1 + v2.1) * H, S = (sx * sx + sy * sy).squareRoot()
        // 발이 딛은 자리와 관절 한계에 맞춰 골반과 어깨 높이를 조정한다
        let cy = cos(yaw), sy0 = sin(yaw), sway = (p[.shZ] - go * w * 0.013 * (br.step?.sway ?? 1) * c1(2)) * H, fwd = p[.shX] * H, J0 = cfg.joints
        let o = V3(pos.x + cy * fwd + sy0 * sway, 0, pos.z - sy0 * fwd + cy * sway)
        // 어깨뼈와 넓적다리는 덜 돌고 아래 마디가 더 돈다: 다리가 앞뒤로 간 만큼 마디 사이 각도를 바꾼다
        let W9 = cfg.limb, st9 = go * clamp(strideT * 1.1 - 0.7, 0, 1)
        let reach = feet.map { f -> Double in let h = home(f.i), x = ((f.T.x - h.x) * cy - (f.T.z - h.z) * sy0) / H; return clamp(atan2(x, f.fore ? b.pivY : b.hipY), -0.3, 0.3) }
        func dlOf(_ f: Foot) -> Double {
            let bend = f.mode == .plant ? 0 : f.bend
            return f.fore ? (p[.dF] + bend * W9.bendF) * deg + W9.swingF * reach[f.i] * st9 : (p[.dH] + b.dHa + bend * W9.bendH) * deg + W9.swingH * reach[f.i] * st9
        }
        func spanOf(_ f: Foot, _ ce: Double) -> (Double, Double) {
            f.fore ? limbSpan(b.sc, b.hu, b.fa, dl: dlOf(f), b.mc, ce: ce * deg, J0["shoulder"]!, J0["elbow"]!) : limbSpan(b.fe, b.ti, b.mt, dl: dlOf(f), 0, ce: 0, J0["stifle"]!, J0["tarsus"]!)
        }
        let spans = feet.map { spanOf($0, p[.cF]) }
        let hipWant = hip, pivWant = piv
        for _ in 0..<3 {
            let hx = S * cos(asin(clamp((piv - hip) / S, -0.985, 0.985))) / 2; var h0 = -9.0, h1 = 9.0, p0 = -9.0, p1 = 9.0
            for f in feet where f.mode != .air {
                let x = f.fore ? hx : -hx, z = f.side * (f.fore ? b.zF * 0.72 : b.zH) * H, paw = (f.fore ? b.pawF : b.pawH) * H, pl = paw * cos(f.th * deg), q = spans[f.i]
                let jx = o.x + cy * x + sy0 * z, jz = o.z - sy0 * x + cy * z, ex = f.T.x - cy * pl - jx, ez = f.T.z + sy0 * pl - jz, d2 = ex * ex + ez * ez
                let y = b.pad * H + paw * sin(f.th * deg) + f.T.y, swing = f.mode == .swing
                let ease = swing ? 0.25 * H * smooth(0, 0.3, f.s) * (1 - smooth(0.45, 1, f.s)) : 0
                let q0 = q.0 * H, q1 = q.1 * H, lo = y + max(0, q0 * q0 - d2).squareRoot(), hi = y + max(0, q1 * q1 - d2).squareRoot() + ease
                if f.fore { if !swing { p0 = max(p0, lo) }; p1 = min(p1, hi) } else { if !swing { h0 = max(h0, lo) }; h1 = min(h1, hi) }
            }
            let k = 0.03 * H
            hip = softMax(softMin(hip, max(h1, hipWant - 0.16 * H), k), h0, k); piv = softMax(softMin(piv, max(p1, pivWant - 0.16 * H), k), p0, k)
        }
        let tilt = asin(clamp((piv - hip) / S, -0.985, 0.985)), pp = tilt - atan2(sy, sx), tp = pp + arch, hx = S * cos(tilt), rk = br.roll * (br.step?.roll ?? 1), zy = br.step?.yaw ?? 1
        let rollP = (go * (w * 3.6 + t * 2.2) * rk * c1(2) + p[.roll] + 11 * lagSh(1.6)) * deg, rollT = (go * (w * 2 + t * 1.5) * c1(0) + p[.roll] * 0.45 + 13 * lagSh(0.8)) * deg
        let wig = p[.wig] * sin(wagPh), lean = clamp(turn * 0.1, -0.25, 0.25)
        let yP = yaw + (-go * zy * (w * 5 + t * 3) * cos(ph(2)) + wig) * deg - lean, yT = yaw + (-go * zy * (w * 2.6 + t * 1.6) * cos(ph(0)) - wig * 0.35) * deg + lean
        let Bp = Basis(yaw: yP, pitch: pp, roll: rollP), Bl = Basis(yaw: (yP + yT) / 2, pitch: pp + arch * 0.5, roll: (rollP + rollT) / 2), Bt = Basis(yaw: yT, pitch: tp, roll: rollT)
        let hc = V3(o.x - cy * hx / 2, hip, o.z + sy0 * hx / 2)
        let l1 = Bp.world(hc, V3(V[0].0 * H, V[0].1 * H, 0)), t1 = Bl.world(l1, V3(V[1].0 * H, V[1].1 * H, 0)), pvt = Bt.world(t1, V3(V[2].0 * H, V[2].1 * H, 0))
        if go > 0.2 { J = nil } else { let a = hx / 2 / H; J = [a + p[.shX], a + p[.shX], -a + p[.shX], -a + p[.shX]] }
        var out = DogFrame(); out.bones.reserveCapacity(32)
        func put(_ n: String, _ at: V3, _ B: Basis) { out.bones.append(Bone(name: n, p: at, B: B)) }
        put("pelvis", hc, Bp); put("lumbar", l1, Bl); put("thorax", t1, Bt)

        for f in feet {
            let B = f.fore ? Bt : Bp, z = f.side * (f.fore ? b.zF * 0.72 : b.zH) * H, j = B.world(f.fore ? pvt : hc, V3(0, 0, z)), pl = (f.fore ? b.pawF : b.pawH) * H
            var T = f.T, th = f.th
            if f.mode == .air, let from = f.from0 {
                let k = smooth(0, 1, p[.lift]), A = Bp.world(j, V3(0.05 * H, -0.10 * H, 0.46 * H * (0.8 + 0.2 * b.hipY / 0.78)))
                T = V3(lerp(from.x, A.x, k), lerp(0, A.y, k), lerp(from.z, A.z, k)); th = 35 * k
            }
            let fy = yaw - f.side * ((f.fore ? 3 : 5) * (br.step?.toe ?? 1) + (f.fore ? 0 : p[.tH] * 0.3)) * deg, hd = V3(cos(fy), 0, -sin(fy)), c = cos(th * deg), s = sin(th * deg)
            var pad = V3(T.x - hd.x * pl * c, T.y + b.pad * H + pl * s, T.z - hd.z * pl * c)
            if f.mode != .plant {                                      // 공중에 있는 발은 관절이 허용하는 거리 안에 둔다
                let q = spanOf(f, f.ce)
                let v = pad.minus(j), d = v.length, n = clamp(d, q.0 * H, q.1 * H)
                if abs(n - d) > 1e-6 { let k = n / d - 1; T = T.plus(v, k); pad = pad.plus(v, k) }
            }
            var L: LegPose
            if f.fore { L = solveLimb(joint: j, B, target: pad, b.sc * H, b.hu * H, b.fa * H, dl: dlOf(f), b.mc * H, ce: f.ce * deg, twist: p[.tF] * deg, side: f.side) }
            else { let heel = f.th > 0 && f.mode == .plant ? -f.th * 0.12 : 0; L = solveLimb(joint: j, B, target: pad, b.fe * H, b.ti * H, b.mt * H, dl: dlOf(f) + heel * deg, 0, ce: 0, twist: p[.tH] * deg, side: f.side) }
            L.toe = T; L.pad = pad
            let names: [String] = f.fore ? ["scap", "hum", "rad", "mc"] : ["fem", "tib", "mt"], sd = String(f.name.prefix(1))
            for (i, n) in names.enumerated() { let a = L.dirs[i]; put(n + sd, L.pts[i], Basis(x: a.cross(L.N), y: a, z: L.N)) }
            let px = V3(hd.x * c, -s, hd.z * c), pz = V3(-hd.z, 0, hd.x); put("paw" + f.name, L.pts[f.fore ? 4 : 3], Basis(x: px, y: pz.cross(px), z: pz))
            out.legs.append(L); out.toes.append(T); out.pads.append(pad); out.planted.append(f.mode == .plant)
        }

        // 목·머리: 몸통이 흔들려도 시선은 안정
        let snf = p[.snf], c7 = Bt.world(t1, V3((V[2].0 + b.c7.0) * H, (V[2].1 + b.c7.1) * H, 0)), idle = 1 - go
        let look1 = noise(1, 0.55) * 13 * (mood == .alert || mood == .tense ? 0.25 : 1) * (1 - snf), look = (look1 + noise(3, 1.9) * 9 * snf) * lerp(1, 0.3, go)
        let hy = yaw + (p[.headY] + look * (1 - p[.strain])) * deg + turn * 0.28, bodyP = clamp(tp * 0.25, -0.25, 0.3), hr = (p[.headR] + noise(2, 0.4) * 3 * idle + 26 * lagSh(0)) * deg
        let nod = go * (w * 3.1 * cos(2 * ph(0) - 1.1) + g * 6 * cos(ph(0) - 1.6) + t * (1.5 * cos(2 * ph(0) - 1.1) - 0.5)), hs = b.head * H, sniff = br.sniff ?? [-64, 0, -7, -0.96], nl = b.neck * H * (1 + sniff[1] * snf)
        let hp = lerp((p[.headP] - 6 + nod * 0.5) * deg + bodyP * 0.3, sniff[0] * deg, snf); var na = (br.neckA + p[.neck] - 10 * go * t - 22 * go * g + nod) * deg + bodyP - (1 - go * g) * 0.7 * bob(0, 1) * H / nl   // 목은 몸통의 오르내림을 덜어 머리와 시선을 붙잡는다
        if snf > 0.001 {
            let nx = (b.snout + b.head * 0.5) * H, drop = (0.012 + 0.008 * noise(5, 3)) * H + 0.035 * H - c7.y - nx * sin(hp)
            na = lerp(na, asin(clamp(drop / nl, sniff[3], 0.9)), snf)
        }
        let cv = lerp(9, sniff[2], snf) * deg, hold = go * 0.85 * ((c7.x - o.x) * sy0 + (c7.z - o.z) * cy) / nl      // 목이 몸통의 좌우 흔들림도 덜어 낸다
        let B1 = Basis(yaw: lerp(yT, hy, 0.35) + hold, pitch: na - cv, roll: rollT * 0.6 + hr * 0.3), n2 = B1.world(c7, V3(nl * 0.5, 0, 0))
        let B2 = Basis(yaw: lerp(yT, hy, 0.7) + hold, pitch: na + cv, roll: hr * 0.6), hd = B2.world(n2, V3(nl * 0.5, 0, 0)), Bh = Basis(yaw: hy, pitch: hp, roll: hr)
        put("neck1", c7, B1); put("neck2", n2, B2); put("head", hd, Bh)
        put("jaw", Bh.world(hd, V3(hs * 0.12, -hs * 0.2, 0)), Basis(yaw: hy, pitch: hp - p[.mouth] * (17 + 3 * br_) * deg, roll: hr))
        // 귀의 관성
        if dt > 0 {
            let v = lastHead.map { (hd.y - $0) / max(dt, 1e-3) } ?? 0, ay = clamp((v - vy) / dt, -60, 60), m = min(dt, 0.033); vy = v
            for i in 0..<2 { earV[i] += (-ay * (br.ear == "flop" ? 26 : 5) - earS[i] * 420 - earV[i] * 22) * m; earS[i] = clamp(earS[i] + earV[i] * m, -40, 40) }
        } else { vy = lastHead.map { (hd.y - $0) / 1e-3 } ?? 0 }
        lastHead = hd.y

        // 꼬리
        let (e0, curl) = tailShape(), n = 7, tl = b.tail * H / Double(n), wide = clamp(1 - p[.tStiff] * 0.3, 0.2, 1) * br.tail.wag
        let lift = go * (g * 14 + t * 4) * (p[.tl] > -0.5 ? 1 : 0), bs = e0 + pp / deg * p[.tw] + lift + (1 - go) * 2 * noise(4, 0.7)
        // 걸을 때 꼬리는 몸을 따라 저절로 흔들린다: 한 걸음에 위아래 두 번, 좌우 한 번, 끝으로 갈수록 늦게
        let zs = br.step?.tail ?? [9, 4], loose = go * clamp(1 - (e0 + curl * 0.3 - 40) / 60, 0.25, 1) * (1 - 0.7 * p[.tStiff]), th9 = 2 * .pi * (D - 0.5)
        let bobA = loose * (w + t * 0.6 + g * 0.3) * zs[1], swayA = loose * (w + t * 0.4) * zs[0]
        let root = b.tb.map { V3($0.0 * H, $0.1 * H, 0) } ?? V3((-0.155 * br.len - 0.03) * H, 0.075 * H + (e0 > 20 ? 0.02 * H : 0), 0)
        var tp0 = Bp.world(hc, root); tailBase = tp0; out.tail = [tp0]
        for i in 0..<n {
            let k = (Double(i) + 0.5) / Double(n), e = (bs + curl * k * (i == 0 ? 0.6 : 1) - bobA * (0.4 + 1.1 * k) * cos(2 * (ph(2) - th9) + (1 - k) * 1.1)) * deg
            let wag = p[.wA] * wide * (0.45 + 0.75 * k) * sin(wagPh - k * 1.35 * (1 - 0.6 * p[.tStiff])), swing = -swayA * (0.25 + 1.2 * k) * cos(ph(2) - 2 * .pi * D + (1 - k) * 1.3)
            let y = (p[.wB] * (0.4 + 0.6 * k) + p[.tY] + wag + swing - turn * 9 * k + 14 * lagSh(2.2 + k)) * deg
            var W = Bp.world(.zero, V3(-cos(e) * cos(y), sin(e) * cos(y), sin(y))).unit
            let lo = (b.tailGap * H - tp0.y) / tl
            if W.y < lo {                                              // 땅에 닿으면 옆으로 눕는다
                let yy = clamp(lo, -1, 1), h = max(0, 1 - yy * yy).squareRoot(), fr = -(W.x * cy - W.z * sy0), sd = W.x * sy0 + W.z * cy
                let f1 = clamp(fr / 0.35, -1, 1), zz = sd + max(0, 1 - f1 * f1).squareRoot() * 0.8; var q = (f1 * f1 + zz * zz).squareRoot(); if q == 0 { q = 1 }
                let a = -f1 / q * h, c = zz / q * h; W = V3(a * cy + c * sy0, yy, -a * sy0 + c * cy)
            }
            let x = W.times(-1), z = Bp.z.plus(x, -x.dot(Bp.z)).unit
            put("tail\(i)", tp0, Basis(x: x, y: z.cross(x), z: z)); tp0 = tp0.plus(W, tl); out.tail.append(tp0)
        }
        out.nose = Bh.world(hd, V3((b.snout + b.head * 0.5) * H, -0.035 * H, 0)); out.head = hd; out.c7 = c7; out.hip = hc; out.pivot = pvt
        out.ears = (0..<2).map { (turn: clamp(p[.ear] + ($0 == 1 ? noise(6, 1.3) : noise(7, 1.1)) * 0.12, -1, 1.1), flap: earS[$0]) }
        out.mouth = p[.mouth]; out.hackle = p[.hack]; out.breath = br_; out.speed = speed; frame = out
    }

    /// 관절 각도(완전히 펴면 180도)
    func joints() -> [String: Double] {
        var o: [String: Double] = [:]; let P = frame.bones[0].B, il = P.x.times(cos(32 * deg)).plus(P.y, sin(32 * deg))
        for f in feet {
            let L = frame.legs[f.i], i = L.inner
            if f.fore { o["shoulder" + f.name] = i[0]; o["elbow" + f.name] = i[1]; o["carpus" + f.name] = i[2] }
            else { o["hip" + f.name] = acos(clamp(il.dot(L.dirs[0]), -1, 1)) / deg; o["stifle" + f.name] = i[0]; o["tarsus" + f.name] = i[1] }
        }
        return o
    }
}

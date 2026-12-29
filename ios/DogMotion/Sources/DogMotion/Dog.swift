import Foundation

public enum DogMove: String, CaseIterable, Sendable { case stand, walk, trot, gallop, sniff, sit, down, bow, pee, poop, shake }
public enum DogMood: String, CaseIterable, Sendable { case calm, happy, greet, alert, tense, fear }
public enum DogSex: String, CaseIterable, Sendable { case male = "M", female = "F" }
/// poop: 떨어진 자리, done: 쉬·응가·털기처럼 한 번 하고 끝나는 동작이 끝남
public enum DogEvent: Equatable, Sendable { case poop(V3), done }
public enum DogFlow: String, Sendable { case lift, squat, lean }

/// 자세 값 하나하나. 뜻은 dog-profiles.json 의 poses, moods 와 같다
enum K: Int, CaseIterable {
    case hip, piv, shX, shZ, arch, roll, fx, fz, hx, hz, dF, cF, dH, tF, tH, neck, headP, headY, headR, snf, tl, tY, tStiff, wA, wHz, wB, wig, ear, mouth, hack, trem, lift, strain, shake, tw
    var name: String { String(describing: self) }
    static let byName: [String: K] = Dictionary(uniqueKeysWithValues: allCases.map { ($0.name, $0) })
    var halfLife: Double? { switch self { case .ear: 0.06; case .wA: 0.16; case .tl: 0.15; case .mouth, .shake: 0.1; case .headY: 0.14; case .lift: 0.13; default: nil } }
}
struct Vals {
    var a = [Double](repeating: 0, count: K.allCases.count)
    subscript(k: K) -> Double { get { a[k.rawValue] } set { a[k.rawValue] = newValue } }
    static let start: Vals = { var v = Vals(); v[.dF] = -26; v[.cF] = 15; v[.dH] = -20; v[.wHz] = 1.2; return v }()
}

public struct Bone: Sendable { public let name: String, p: V3, B: Basis }

public struct DogFrame: Sendable {
    public internal(set) var bones: [Bone] = [], tail: [V3] = [], nose = V3.zero, head = V3.zero, c7 = V3.zero, hip = V3.zero, pivot = V3.zero
    /// 왼쪽, 오른쪽 귀의 방향(-1 뒤로, +1 앞으로)과 출렁임(도)
    public internal(set) var ears: [(turn: Double, flap: Double)] = [], mouth = 0.0, hackle = 0.0, breath = 0.0, speed = 0.0
    public internal(set) var planted: [Bool] = [], toes: [V3] = [], pads: [V3] = []
    var legs: [LegPose] = []
}

final class Foot {
    enum Mode { case plant, swing, step, air }
    let i: Int, name: String, fore: Bool, side: Double
    var mode = Mode.plant, T: V3, th = 0.0, ce = 15.0, s = 0.0, from = V3.zero, from0: V3?, dur = 0.2, up = 0.0, dash = 0.0, bend = 0.0
    var ph: Double?, r0: (Double, Double)?, s0 = 0.0, th0 = 0.0, ce0 = 0.0
    init(_ i: Int, _ T: V3) { self.i = i; name = ["LF", "RF", "LH", "RH"][i]; fore = i < 2; side = i % 2 == 1 ? 1 : -1; self.T = T }
}

/// 강아지 한 마리. set 으로 할 일을 정하고 step 으로 시간을 보낸다.
public final class Dog {
    let cfg: DogConfig, usesModelRig: Bool
    public private(set) var breedID: String
    var br: BreedDef
    public private(set) var body: DogBody
    public internal(set) var move = DogMove.stand, mood = DogMood.calm, sex: DogSex, frame = DogFrame(), flow: DogFlow?
    /// 지금까지 일어난 일. 읽은 뒤 비운다
    public var events: [DogEvent] = []
    /// 가고 싶은 방향(라디안, 왼쪽 +). 걷는 동안 그쪽으로 돈다
    public var goal: Double?
    /// 이 아이의 평소 꼬리 높이(도, 아래 -). 없으면 견종 기본값
    public var tailRest: Double?
    public private(set) var pos = (x: 0.0, z: 0.0), yaw = 0.0, speed = 0.0, time = 0.0
    var strideT = 0.0

    var turn = 0.0, phase = 0.0, gait = "walk", want = "walk", gaitOn = false, duty = 0.62, freq = 1.0, gw = [1.0, 0, 0], off: [Double]
    var script: (list: [DogConfig.Step], i: Int, t: Double, fired: Int)?
    var wagPh = 0.0, breath = 0.0, seed = 1.0, p = Vals.start, pv = Vals(), earS = [0.0, 0], earV = [0.0, 0], lastHead: Double?, vy = 0.0
    var feet: [Foot] = [], J: [Double]?, bind = false, bowing = false, tailBase = V3.zero

    /// usesModelRig: 외부 3D 모델 뼈대에 맞춘 비율을 쓸지. 코드로 만든 겉모습은 false
    public convenience init(breed: String, months: Double, sex: DogSex = .male, usesModelRig: Bool = false) { self.init(cfg: .shared, breed: breed, months: months, sex: sex, usesModelRig: usesModelRig) }
    init(cfg: DogConfig, breed: String, months: Double, sex: DogSex, usesModelRig: Bool) {
        self.cfg = cfg; self.sex = sex; breedID = breed; self.usesModelRig = usesModelRig; off = cfg.gaits["walk"]!.phase
        let d = cfg.breeds[breed] ?? cfg.breeds["mix"]!; br = usesModelRig ? d : d.plain; body = DogBody(br, months: months, cfg: cfg)
        feet = (0..<4).map { Foot($0, .zero) }; for f in feet { f.T = home(f.i) }
        solve(0)
    }
    /// 견종·나이를 바꿔도 하던 동작은 이어진다
    public func reshape(breed: String, months: Double) {
        breedID = breed
        let d = cfg.breeds[breed] ?? cfg.breeds["mix"]!; br = usesModelRig ? d : d.plain; body = DogBody(br, months: months, cfg: cfg)
        for f in feet { f.mode = .plant; let h = home(f.i); f.T = V3(h.x, 0, h.z) }
        solve(0)
    }
    /// 화면에 다 들어오게 볼 때의 높이(미터)
    public var framing: Double { (0.28 + 1.75 * pow(body.H / 0.56, 0.8) * 0.56) * 0.8 * pow(max(br.len, 1), 0.6) }
    /// 그 방향을 바로 보게 한다(라디안, 왼쪽 +)
    public func face(_ a: Double) { yaw = a; J = nil; for f in feet { f.mode = .plant; f.T = home(f.i) }; solve(0) }
    public func set(move m: DogMove? = nil, mood o: DogMood? = nil, sex x: DogSex? = nil) {
        if let o { mood = o }; if let x { sex = x }
        if let m { move = m; script = nil; if let s = cfg.scripts[m == .pee ? peeStyle : m.rawValue] { script = (s, 0, 0, 0) } }
    }
    var peeStyle: String { sex == .female ? "peeSquat" : body.youngMale ? "peeLean" : "peeLift" }

    @discardableResult public func step(_ seconds: Double) -> DogFrame {
        let dt = min(seconds, 0.1), n = max(1, Int((dt * 120).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n { tick(h) }
        solve(dt); return frame
    }

    // MARK: 목표 자세

    struct Target { var v = Vals.start, speed = 0.0, turn = 0.0, h = 0.15, settle = false }
    func target() -> Target {
        let M = cfg.moods[mood.rawValue]!; var q = Target(), post = move.rawValue, sp = 0.0, turn = 0.0
        if let s = script {
            let it = s.list[s.i]; post = it.pose ?? "stand"
            if let g = it.gait { sp = it.speed ?? 0; want = g; turn = (it.turn ?? 0) * deg }
        } else if let g = cfg.gaits[post] { sp = g.speed * (post == "walk" ? br.step?.speed ?? 1 : post == "trot" ? br.step?.trot?.speed ?? 1 : 1); want = post; post = "stand" }
        // 멈춘 다음에 앉고, 일어선 다음에 인사한다
        let low0 = (cfg.poses[post]?.v["low"] ?? 0) != 0, moving = speed > 0.05 * (gravity * body.L).squareRoot()
        if post != "bow" { bowing = false } else if !moving && p[.hip] > -0.045 && p[.hx] < 0.03 && !feet.contains(where: { !$0.fore && ahead($0) > 0.07 }) { bowing = true }
        if low0 && (moving || (post == "bow" && !bowing)) { post = "stand" }
        let pose = (cfg.poses[post] ?? PoseDef()).merged(br.poses?[post]), pv = pose.v
        for (n, x) in M { if let k = K.byName[n] { q.v[k] += x } }
        for (n, x) in pv { if let k = K.byName[n] { if k == .dF || k == .cF || k == .dH { q.v[k] = x } else { q.v[k] += x } } }
        if let t = pv["tlSet"], mood != .fear { q.v[.tl] = t }
        if let w = pv["wagK"] { q.v[.wA] *= w }
        if let yg = pose.young { q.v[.hx] += yg[0] * body.y }
        if (pv["low"] ?? 0) != 0 {
            let young = pose.young.map { $0[1] * body.y } ?? 0
            q.v[.hip] = (pv["hip"] ?? 0) + young + (M["hip"] ?? 0) * 0.15
            q.v[.piv] = (pv["piv"] ?? 0) + (M["piv"] ?? 0) * 0.3
            q.v[.shX] = pv["shX"] ?? 0; q.v[.arch] = pv["arch"] ?? 0
        }
        if mood == .calm && (script != nil || pv["snf"] ?? 0 != 0) { q.v[.mouth] = 0 }      // 편안하면 입을 살짝 벌리지만 냄새 맡기와 볼일 볼 때는 다문다
        if body.old != 0 { q.v[.neck] -= 7 * body.old; sp *= 1 - 0.22 * body.old }
        if body.months < 2.5 { sp *= 0.8 }
        if let z = br.step, let z2 = z.trot, sp > 0, mood != .alert, mood != .fear {        // 총총 뛸 때만 꼬리가 뒤로 뻗고, 움직일 때 머리를 낮추는 개체
            let k = clamp(gw[1] + gw[2], 0, 1); if mood == .calm { q.v[.tl] = max(q.v[.tl], (z2.tail ?? 0) * k + (z.carry ?? 0) * gw[0]) }
            q.v[.neck] += (z.neck ?? 0) * gw[0] + (z2.neck ?? 0) * gw[1]; q.v[.headP] += (z.headP ?? 0) * (1 - gw[2])
        }
        if mood == .fear { sp *= 0.85 }
        if mood == .happy || mood == .greet { sp *= 1.05 }
        q.speed = sp; q.turn = turn; q.h = (pv["h"] ?? 0.15) * lerp(0.85, 1, clamp(body.scale, 0, 1)); q.settle = (pv["settle"] ?? 0) != 0
        return q
    }

    /// 발이 제자리보다 앞에 있는 정도(H)
    func ahead(_ f: Foot) -> Double { let h = home(f.i); return ((f.T.x - h.x) * cos(yaw) - (f.T.z - h.z) * sin(yaw)) / body.H }
    /// 몸 가운데에서 발자국까지의 폭. 총총걸음까지는 가운데로 모이고, 달리면 다시 벌어진다
    private func lane(_ t: [Double]?, _ z0: Double, _ k: Double, _ sp: Double) -> Double {
        guard let t else { return z0 * (1 - k * (sp < 1 ? sp : 2 - sp)) }
        return sp < 0.4 ? lerp(z0, t[0], smooth(0, 0.4, sp)) : sp < 1 ? lerp(t[0], t[1], smooth(0.4, 1, sp)) : lerp(t[1], t[2], smooth(1, 1.4, sp))
    }
    /// 발의 제자리(세계 좌표)
    func home(_ i: Int) -> V3 {
        let b = body, H = b.H, fore = i < 2, sd: Double = i % 2 == 1 ? 1 : -1, sp = clamp(speed / (gravity * b.L).squareRoot(), 0, 1.4), f = b.T / 2
        var x = J?[i] ?? (fore ? f : -f), z: Double
        if fore { x += p[.fx] + b.pawF + b.fx0; z = lane(br.step?.tf, b.zF, 0.38, sp) + p[.fz] } else { x += p[.hx] + b.pawH + b.hx0; z = lane(br.step?.th, b.zHf, 0.3, sp) + p[.hz] }
        z *= sd * (1 + 0.22 * b.y * (b.months < 4 ? 1 : 0.5))
        let c = cos(yaw), s = sin(yaw)
        return V3(pos.x + H * (c * x + s * z), 0, pos.z + H * (-s * x + c * z))
    }

    // MARK: 시간 진행

    func tick(_ dt: Double) {
        let b = body, H = b.H, q = target(); time += dt
        // 자세 값: 임계 감쇠 스프링 → 위치와 속도가 모두 이어진다
        for k in K.allCases {
            let y = 2 * 0.6931 / (k.halfLife ?? q.h), j0 = p[k] - q.v[k], j1 = pv[k] + j0 * y, e = exp(-y * dt)
            p[k] = q.v[k] + (j0 + j1 * dt) * e; pv[k] = (pv[k] - j1 * y * dt) * e
        }
        // 속도: 일어선 다음에 출발한다
        let ready = p[.hip] > -0.09 && p[.lift] < 0.02, U = (gravity * b.L).squareRoot(), vt = ready ? q.speed * U * br.pace : 0
        let acc = (vt > speed ? 1.15 : 1.5) * U; speed += clamp(vt - speed, -acc * dt, acc * dt)
        var wantTurn = q.turn
        if wantTurn == 0, let goal { wantTurn = clamp(wrapHalf((goal - yaw) / tau) * tau * 1.6, -0.9, 0.9) }
        turn += ((speed > 0.05 ? wantTurn : 0) - turn) * min(1, dt * 5); yaw += turn * dt
        pos.x += cos(yaw) * speed * dt; pos.z -= sin(yaw) * speed * dt
        let u = speed / U, ue = max(u * 2.26, 0.35); var g = want
        if g == "gallop" && u < 1.15 { g = u < 0.62 ? "walk" : "trot" } else if g == "trot" && u < 0.62 { g = "walk" } else if g == "walk" && u > 0.9 { g = u > 1.35 ? "gallop" : "trot" }
        gait = g; let gi = g == "walk" ? 0 : g == "trot" ? 1 : 2, gph = cfg.gaits[g]!.phase, onTrot = g == "trot" && br.step?.trot != nil
        for i in 0..<3 { gw[i] += ((i == gi ? 1 : 0) - gw[i]) * min(1, dt * 5) }
        for i in 0..<4 { off[i] += clamp(wrapHalf(gph[i] + (i < 2 && gi < 2 ? (gi == 1 ? br.step?.trot?.lag : br.step?.lag) ?? 0 : 0) - off[i]) * dt * 5, -0.8 * dt, 0.8 * dt) }
        var D = clamp(0.652 - 0.21 * log(ue), 0.27, 0.68) * (g == "gallop" ? 0.86 : g == "trot" ? 0.95 : 1)
        let base = (0.52 / b.L).squareRoot(); var f = (1.314 + 0.762 * log(ue)) * base
        if ue < 1 { f = base * lerp(0.95, 1.314, clamp((ue - 0.35) / 0.65, 0, 1)) }
        f = max(f, speed * D / (0.74 * H * br.reach)) * ((1 + 0.06 * b.y) * (g == "gallop" ? 1 : (onTrot ? br.step?.trot?.freq : br.step?.freq) ?? 1))
        if g != "gallop" { D *= (onTrot ? br.step?.trot?.duty : br.step?.duty) ?? 1 }
        duty += (D - duty) * min(1, dt * 8); freq += (f - freq) * min(1, dt * 8)
        let moving = vt > 0 || speed > 0.2 * U; strideT = moving ? min(strideT + dt, 3) : 0
        if moving && !gaitOn { gaitOn = true }
        if !moving && gaitOn { gaitOn = false; for F in feet where F.mode == .swing { F.mode = .step; F.from = F.T; F.s = 0; F.dur = 0.2 * b.scale; F.up = 0.02 * H } }
        if gaitOn { phase += freq * dt }
        D = duty
        let liftH = cfg.limb.lift[0] * gw[0] + cfg.limb.lift[1] * gw[1] + cfg.limb.lift[2] * gw[2] + (br.step?.lift ?? 0) * (gw[0] + gw[1] * 0.6), steps = feet.filter { $0.mode == .step }.count
        var cand: Foot?, worst = 0.0
        for F in feet {
            let ph = frac(phase - off[F.i]), was = F.ph ?? ph; F.ph = ph; var hm = home(F.i)
            if F.i == 3 && p[.lift] > 0.004 { F.mode = .air; if F.from0 == nil { F.from0 = F.T }; continue } else if F.mode == .air { F.mode = .plant; F.T.y = 0; F.from0 = nil }
            if gaitOn { gaitFoot(F, ph, was, hm, D, u, liftH, dt) } else if F.mode != .step {
                F.th -= F.th * min(1, dt * 14); F.ce += (p[.cF] - F.ce) * min(1, dt * 14); F.bend *= exp(-dt * 14)
                let ex = hm.x - F.T.x, ez = hm.z - F.T.z, e = (ex * ex + ez * ez).squareRoot() / H
                if e > (q.settle ? 0.03 : 0.06) && e > worst { worst = e; cand = F }
            }
            if F.mode == .step {                                       // 제자리에서 발을 고쳐 딛기
                F.s = min(1, F.s + dt / F.dur); let s = F.s, e = jerk(s), b1 = sin(.pi * s), da = gaitOn ? F.dash : 0
                hm.x += cos(yaw) * da; hm.z -= sin(yaw) * da
                F.T = V3(lerp(F.from.x, hm.x, e), F.from.y * (1 - e) + F.up * pow(max(b1, 0), 1.5), lerp(F.from.z, hm.z, e))
                F.th += (18 * b1 - F.th) * min(1, dt * 30)
                let ceT = p[.cF] - 34 * b1 * (p[.dF] < 0 ? 1 : 0.2); F.ce += (ceT - F.ce) * min(1, dt * 30); F.bend *= exp(-dt * 14)
                if s >= 1 { F.mode = .plant; F.T.y = 0; F.dash = 0 }
            }
        }
        if let c = cand, steps < 1, p[.lift] < 0.004 { c.mode = .step; c.s = 0; c.from = c.T; c.dur = (0.15 + min(0.14, worst * 0.5)) * max(0.75, b.scale); c.up = min(0.06, 0.022 + worst * 0.25) * H }
        wagPh += dt * p[.wHz] * clamp(1 / b.scale, 0.9, 1.45) * tau
        breath += dt * tau * lerp(0.45, 2.6, clamp(p[.mouth] * 1.3 + u * 0.25, 0, 1)) * clamp(1 / b.scale, 0.9, 1.5)
        runScript(dt, q)
    }

    private func gaitFoot(_ F: Foot, _ ph: Double, _ was: Double, _ hm: V3, _ D: Double, _ u: Double, _ liftH: Double, _ dt: Double) {
        let b = body, H = b.H, c = cos(yaw), sn = sin(yaw), dx = F.T.x - hm.x, dz = F.T.z - hm.z
        let back = dx * c - dz * sn, far = back < -0.44 * H * br.reach || (dx * dx + dz * dz).squareRoot() > 0.58 * H
        if F.mode == .plant && ((was < D && ph >= D && ph < 0.82) || (far && ph < 0.84)) { F.mode = .swing; F.from = F.T; F.r0 = nil; F.s0 = ph; F.th0 = F.th; F.ce0 = F.ce }
        else if F.mode == .plant && back < -0.5 * H { F.mode = .step; F.s = 0; F.from = F.T; F.dur = 0.13 * b.scale; F.up = 0.06 * H; F.dash = speed * (F.dur + 0.5 * D / freq) }
        if F.mode == .swing {
            // 몸통 기준 3차 에르미트 곡선: 뒤로 밀리던 발이 앞으로 나왔다가 땅의 속도에 맞춰 내려온다
            let s = ph >= F.s0 - 1e-9 ? clamp((ph - F.s0) / (1 - F.s0), 0, 1) : 1, Tsw = (1 - F.s0) / freq
            func rel(_ p: V3) -> (Double, Double) { let x = p.x - pos.x, z = p.z - pos.z; return (c * x - sn * z, sn * x + c * z) }
            let r0 = F.r0 ?? rel(F.from); F.r0 = r0; var r1 = rel(hm)
            r1.0 += speed * 0.5 * D / freq - (F.fore ? b.fx0 - b.gf : b.hx0 - b.gh) * H
            r1.1 -= turn * 0.25 * D / freq * r1.0
            if b.months < 2.5 { r1.1 += 0.02 * H * sin(phase * 7.3 + Double(F.i) * 2) }
            let m = -speed * Tsw * lerp(1, 0.42, smooth(0.4, 1.3, u)), s2 = s * s, s3 = s2 * s
            let h10 = s3 - 2 * s2 + s, h01 = 3 * s2 - 2 * s3, h11 = s3 - s2
            let qx = (1 - h01) * r0.0 + h01 * r1.0 + (h10 + h11) * m, sweep = sin(.pi * s), qz = lerp(r0.1, r1.1, h01) + F.side * (br.step?.arc ?? 0) * H * sweep * sweep
            let rise = pow(max(sin(.pi * pow(s, 0.85)), 0), 1.6), yy = liftH * (F.fore ? 0.85 : 0.55) * H * (1 - 0.25 * b.old) * rise
            F.T = V3(pos.x + c * qx + sn * qz, yy, pos.z - sn * qx + c * qz); F.s = s
            let fl: [Double] = F.fore ? cfg.limb.foldF : cfg.limb.foldH, amp = ((fl[0] + (F.fore ? br.step?.fold ?? 0 : 0)) * gw[0] + fl[1] * gw[1] + fl[2] * gw[2]) * (1 - 0.25 * b.old)
            let bump = pow(max(sin(.pi * pow(s, 0.74)), 0), 1.5), hs = cfg.limb.hang, hang = (hs[0] * gw[0] + hs[1] * gw[1] + hs[2] * gw[2]) * (F.fore ? 1 : hs[3]) * (1 - 0.25 * b.old)
            F.th = lerp(F.th0, F.fore ? -4 : -3, smooth(0.4, 0.94, s)) + hang * pow(max(sin(.pi * pow(s, 0.66)), 0), 1.4)   // 땅을 떠난 발은 발끝이 아래와 뒤로 처졌다가 딛기 직전에 펴진다
            F.ce = lerp(F.ce0, 8, smooth(0, 0.9, s)) - amp * bump; F.bend = amp * bump
            if s >= 1 || (ph < D && ph < F.s0 - 0.2) { F.mode = .plant; F.T.y = 0 }
        }
        if F.mode == .plant {
            let s = clamp(ph / D, 0, 1.2), go = smooth(0.05, 0.3, u); F.s = s
            let roll = smooth(0.62, 1.02, s) * go * (F.fore ? 38 : 46); F.th += (roll - F.th) * min(1, dt * 40)
            let load = p[.cF] + 7 * sin(.pi * clamp(s, 0, 1)) * go - 12 * smooth(0.75, 1, s) * go
            F.ce += (load - F.ce) * min(1, dt * 40); F.bend *= exp(-dt * 30)
        }
    }

    private func runScript(_ dt: Double, _ q: Target) {
        guard var S = script else { flow = nil; return }
        let it = S.list[S.i], still = speed < 0.04 && abs(p[.hip] - q.v[.hip]) < 0.03 && p[.lift] > q.v[.lift] - 0.06
        if it.gait != nil || still { S.t += dt }
        if let d = it.drops, S.fired < d.count, S.t > d[S.fired] { S.fired += 1; events.append(.poop(tailBase)) }
        flow = S.t > 0.35 && S.t < it.t - 0.3 ? it.flow.flatMap(DogFlow.init) : nil
        script = S
        if S.t > it.t {
            S.i += 1; S.t = 0; S.fired = 0; flow = nil; script = S
            if S.i >= S.list.count { script = nil; move = .stand; events.append(.done) }
        }
    }

    func noise(_ k: Double, _ r: Double) -> Double { let t = time * r + k * 17.3 + seed; return (sin(t) + sin(t * 1.73 + 1) * 0.6 + sin(t * 0.41 + 2)) / 2.6 }
}

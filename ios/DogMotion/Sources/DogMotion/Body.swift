import Foundation

/// 견종 수치와 개월 수로 만든 그 시기의 몸(길이는 H 비율)
public struct DogBody: Sendable {
    /// 어깨높이(미터)
    public internal(set) var H = 0.5
    /// 개월 수
    public var age: Double { months }
    var months = 36.0, y = 0.0, old = 0.0, w = 1.0
    var pad = 0.022, pivY = 0.93, hipY = 0.78, sc = 0.0, hu = 0.0, fa = 0.0, mc = 0.0, fe = 0.0, ti = 0.0, mt = 0.0
    var pawF = 0.075, pawH = 0.072, zF = 0.0, zH = 0.0, zHf = 0.0, T = 0.0
    var V: [(Double, Double)] = [], c7 = (0.13, -0.19), neck = 0.0, head = 0.0, snout = 0.0, tail = 0.0
    var tb: (Double, Double)?, tailGap = 0.022, sink = 0.0, pk = 1.0
    var fx0 = -0.005, hx0 = -0.118, gf = -0.055, gh = -0.12, dHa = 0.0
    var L = 0.0, scale = 1.0, youngMale = false

    /// 개월 수 → 몸무게 비율(곰페르츠 성장 곡선)
    static func mass(_ months: Double, _ g: DogConfig.Growth) -> Double {
        func f(_ w: Double) -> Double { exp(-exp(-(w - g.c) / g.b)) }
        return f(months * 4.345) / f(104)
    }

    init(_ br: BreedDef, months: Double, cfg: DogConfig) {
        let m = min(1, DogBody.mass(months, cfg.growth[br.size]!)), s = pow(m, 1.0 / 3)
        let y = clamp((1 - s) / 0.5, 0, 1)
        self.months = months; self.y = y; H = br.H * s; old = smooth(96, 156, months)
        L = 0.87 * H; scale = (H / 0.56).squareRoot(); youngMale = months < cfg.legLiftMonths[br.size]!
        head = br.head * pow(s, -0.58)
        if let r = br.rig {
            let lk = 1 - 0.12 * y, dk = lk * (1 + 0.1 * y), drop = (1 - lk) * 0.85, Tk = 1 - 0.05 * y
            pad = r.pad; pivY = r.pivY - drop; hipY = r.hipY - drop
            sc = r.sc * lk; hu = r.hu * lk; fa = r.fa * dk; mc = r.mc * dk; fe = r.fe * lk; ti = r.ti * lk; mt = r.mt * dk
            pawF = 0.075; pawH = 0.075; zF = r.zF; zH = r.zH; zHf = r.zHf; T = r.T * Tk
            V = r.V.map { ($0[0] * Tk, $0[1]) }; c7 = (r.c7[0], r.c7[1]); neck = r.neck * (1 - 0.1 * y); snout = br.snout * (1 - 0.1 * y)
            tail = r.tail * (1 - 0.12 * y); tb = (r.tb[0], r.tb[1]); tailGap = r.tailGap; sink = r.sink; pk = 1 - drop / r.pivY * 1.4
            fx0 = r.fx0; hx0 = r.hx0; gf = r.gf; gh = r.gh; dHa = r.dHa
            return
        }
        let legR = br.leg - 0.075 * y * (br.leg / 0.53)
        let dist = 1 + 0.14 * y                                    // 어릴수록 발쪽 마디가 상대적으로 길다
        let mcF = 0.27 * dist, den = cos(15 * deg) * mcF + 1 - mcF
        mc = (legR - pad) * mcF / den; fa = (legR - pad) * (1 - mcF) / den
        sc = (pivY - legR) / (cos(26 * deg) + 0.95 * cos(40 * deg)); hu = 0.95 * sc
        hipY = 0.78 - 0.14 * (0.53 - legR)
        let mt0 = 0.27 * dist * (legR < 0.4 ? 0.85 : 1)
        let kd = 0.36 * cos(22 * deg) + 0.38 * cos(42 * deg) + mt0 * cos(2 * deg), k = (hipY - pad) / kd
        w = br.w * (1 + 0.1 * y); T = 0.655 * br.len * (1 - 0.05 * y)
        fe = 0.36 * k; ti = 0.38 * k; mt = mt0 * k; pawF = 0.075 * (1 + 0.2 * y); pawH = 0.072 * (1 + 0.2 * y)
        zF = 0.092 * w; zH = 0.088 * w; zHf = 0.088 * w
        V = [(0.2 * T, 0.1), (0.3 * T, 0.02), (0.5 * T, pivY - hipY - 0.12)]
        neck = br.neck * (1 - 0.12 * y); snout = br.snout * (1 - 0.3 * y) * pow(s, -0.3); tail = br.tailLen * (1 - 0.12 * y)
    }
}

struct LegPose { var pts: [V3] = [], dirs: [V3] = [], N = V3.zero, inner: [Double] = [], toe = V3.zero, pad = V3.zero }

/// 다리: 위 마디와 아래 마디가 거의 나란히 움직이는 구조를 발 위치에서 거꾸로 푼다
func solveLimb(joint: V3, _ B: Basis, target: V3, _ a: Double, _ b: Double, _ c: Double, dl: Double, _ e: Double, ce: Double, twist: Double, side: Double) -> LegPose {
    let d = B.local(target.minus(joint)); var r = (d.y * d.y + d.z * d.z).squareRoot(); if r == 0 { r = 1e-6 }
    let U = B.y.times(d.y / r).plus(B.z, d.z / r)
    let vx = c * sin(dl) + e * sin(dl + ce), vy = a + c * cos(dl) + e * cos(dl + ce)
    let A = (vx * vx + vy * vy).squareRoot(), al = atan2(vx, vy), D0 = (d.x * d.x + r * r).squareRoot()
    let D = clamp(D0, abs(A - b) * 1.0005, (A + b) * 0.9995)
    let th = atan2(d.x, r), be = acos(clamp((A * A + D * D - b * b) / (2 * A * D), -1, 1)), ph = th + be - al
    let ax = A * sin(th + be), ay = A * cos(th + be), ps = atan2(D * sin(th) - ax, D * cos(th) - ay)
    let axis = target.minus(joint).unit
    func tw(_ v: V3) -> V3 { twist == 0 ? v : v.rotated(about: axis, by: twist * side) }
    func dir(_ q: Double) -> V3 { tw(B.x.times(sin(q)).plus(U, cos(q))) }
    var o = LegPose(); o.dirs = [dir(ph), dir(ps), dir(ph + dl), dir(ph + dl + ce)]; o.N = tw(U.cross(B.x))
    let p1 = joint.plus(o.dirs[0], a), p2 = p1.plus(o.dirs[1], b), p3 = p2.plus(o.dirs[2], c), p4 = e == 0 ? p3 : p3.plus(o.dirs[3], e)
    o.pts = [joint, p1, p2, p3, p4]
    o.inner = [180 - abs(ph - ps) / deg, 180 - abs(ph + dl - ps) / deg, 180 + ce / deg]
    return o
}

/// 관절을 다치지 않는 범위에서 다리가 줄고 늘 수 있는 거리
func limbSpan(_ a: Double, _ b: Double, _ c: Double, dl: Double, _ e: Double, ce: Double, _ top: [Double], _ low: [Double]) -> (Double, Double) {
    let vx = c * sin(dl) + e * sin(dl + ce), vy = a + c * cos(dl) + e * cos(dl + ce)
    let A = (vx * vx + vy * vy).squareRoot(), al = atan2(vx, vy)
    func d(_ F: Double) -> Double { (A * A + b * b + 2 * A * b * cos(F + al)).squareRoot() }
    let bent = min(180 - top[0], 180 - low[0] - dl / deg) * deg, open = max(180 - top[1], 180 - low[1] - dl / deg) * deg
    return (d(bent), d(open))
}

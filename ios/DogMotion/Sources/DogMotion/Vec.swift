import Foundation

let deg = Double.pi / 180, tau = Double.pi * 2, gravity = 9.81

/// 좌표: x 앞, y 위, z 오른쪽(미터)
public struct V3: Equatable, Sendable {
    public var x: Double, y: Double, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    public static let zero = V3(0, 0, 0)
    subscript(i: Int) -> Double {
        get { i == 0 ? x : i == 1 ? y : z }
        set { if i == 0 { x = newValue } else if i == 1 { y = newValue } else { z = newValue } }
    }
    func plus(_ b: V3, _ k: Double = 1) -> V3 { V3(x + b.x * k, y + b.y * k, z + b.z * k) }
    func minus(_ b: V3) -> V3 { V3(x - b.x, y - b.y, z - b.z) }
    func times(_ k: Double) -> V3 { V3(x * k, y * k, z * k) }
    func dot(_ b: V3) -> Double { x * b.x + y * b.y + z * b.z }
    func cross(_ b: V3) -> V3 { V3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    var unit: V3 { let l = length; return l == 0 ? self : times(1 / l) }
    func rotated(about k: V3, by a: Double) -> V3 {
        let c = cos(a), s = sin(a), q = k.cross(self), d = k.dot(self) * (1 - c)
        return times(c).plus(q, s).plus(k, d)
    }
    public func mix(_ b: V3, _ t: Double) -> V3 { mixed(b, t) }
    func mixed(_ b: V3, _ t: Double) -> V3 { V3(lerp(x, b.x, t), lerp(y, b.y, t), lerp(z, b.z, t)) }
}

/// 뼈의 방향틀
public struct Basis: Sendable {
    public var x: V3, y: V3, z: V3
    public init(x: V3, y: V3, z: V3) { self.x = x; self.y = y; self.z = z }
    /// yaw(왼쪽 +) → pitch(머리 쪽 위 +) → roll(오른쪽으로 기욺 +)
    init(yaw: Double, pitch: Double, roll: Double) {
        let cy = cos(yaw), sy = sin(yaw), cp = cos(pitch), sp = sin(pitch)
        let fx = V3(cp * cy, sp, -cp * sy), y0 = V3(-sp * cy, cp, sp * sy)
        let up = y0.times(cos(roll)).plus(fx.cross(y0), sin(roll))
        x = fx; y = up; z = fx.cross(up)
    }
    public func world(_ o: V3, _ v: V3) -> V3 { o.plus(x, v.x).plus(y, v.y).plus(z, v.z) }
    func local(_ v: V3) -> V3 { V3(x.dot(v), y.dot(v), z.dot(v)) }
}

func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double { x < a ? a : x > b ? b : x }
func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func frac(_ x: Double) -> Double { x - x.rounded(.down) }
func smooth(_ a: Double, _ b: Double, _ v: Double) -> Double { let x = clamp((v - a) / (b - a), 0, 1); return x * x * (3 - 2 * x) }
func jerk(_ s: Double) -> Double { s * s * s * (10 + s * (6 * s - 15)) }
func wrapHalf(_ x: Double) -> Double { x - (x + 0.5).rounded(.down) }
func hypot3(_ a: Double, _ b: Double, _ c: Double) -> Double { (a * a + b * b + c * c).squareRoot() }
func softMax(_ a: Double, _ b: Double, _ k: Double) -> Double { let h = max(k - abs(a - b), 0) / k; return max(a, b) + h * h * k * 0.25 }
func softMin(_ a: Double, _ b: Double, _ k: Double) -> Double { -softMax(-a, -b, k) }

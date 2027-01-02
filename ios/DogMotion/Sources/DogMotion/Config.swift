import Foundation

/// dog-profiles.json 을 그대로 읽는다. 각도는 도, 길이는 어깨높이(H) 비율.
struct DogConfig: Decodable {
    struct Growth: Decodable { let c: Double, b: Double }
    struct Gait: Decodable { let speed: Double, phase: [Double] }
    struct Step: Decodable { let gait: String?, speed: Double?, turn: Double?, pose: String?, t: Double, drops: [Double]?, drop: String?, flow: String? }
    /// 다리를 앞뒤로 흔들 때 마디 사이 각도, 발을 드는 높이와 접는 정도
    struct Limb: Decodable { let swingF, swingH, bendF, bendH: Double, lift: [Double], foldF: [Double], foldH: [Double], hang: [Double] }
    let limb: Limb, growth: [String: Growth], joints: [String: [Double]], legLiftMonths: [String: Double]
    let gaits: [String: Gait], moods: [String: [String: Double]], poses: [String: PoseDef], scripts: [String: [Step]]
    var breeds: [String: BreedDef]

    static let shared: DogConfig = {
        guard let url = Bundle.module.url(forResource: "dog-profiles", withExtension: "json"), let data = try? Data(contentsOf: url),
              var c = try? JSONDecoder().decode(DogConfig.self, from: data) else { fatalError("dog-profiles.json 을 읽을 수 없습니다") }
        // 위스키도 코드로 만들 때는 허스키의 털 모양을 쓴다
        if let h = c.breeds["husky"], var w = c.breeds["weesky"], w.cut == nil { w.cut = h.cut; w.noseS = h.noseS; w.earW = h.earW; w.eyeS = h.eyeS; c.breeds["weesky"] = w }
        return c
    }()
}

/// 자세 하나: 숫자 값들과, 새끼일 때 더해지는 보정값
struct PoseDef: Decodable {
    var v: [String: Double] = [:], young: [Double]?
    struct Key: CodingKey { var stringValue: String; var intValue: Int? { nil }; init?(stringValue: String) { self.stringValue = stringValue }; init?(intValue: Int) { nil } }
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        for k in c.allKeys { if k.stringValue == "young" { young = try c.decode([Double].self, forKey: k) } else { v[k.stringValue] = try c.decode(Double.self, forKey: k) } }
    }
    func merged(_ o: PoseDef?) -> PoseDef { guard let o else { return self }; var r = self; r.v.merge(o.v) { $1 }; r.young = o.young ?? young; return r }
}

struct TailDef: Decodable { let rest: [Double], up: [Double], tuck: [Double], wag: Double }

struct RigDef: Decodable {
    let pad, pivY, hipY, sc, hu, fa, mc, fe, ti, mt, zF, zH, zHf, T, neck, tail, fx0, hx0, gf, gh, dHa, tailGap, sink: Double
    let V: [[Double]], c7: [Double], tb: [Double]
}

/// 그 아이만의 걸음새. 발 사이 폭(tf, th: 걷기와 빠른 걸음), 앞뒤 발의 박자(lag), 발놀림(freq), 디딤 시간(duty), 탄력(bob), 몸 흔들림(sway, roll, yaw)
struct StepStyle: Decodable {
    /// 총총걸음에서만 쓰는 값
    struct Trot: Decodable { let freq, duty, lag, speed, tail, neck: Double? }
    let trot: Trot?, neck: Double?, headP: Double?, carry: Double?, tail: [Double]?
    var tf: [Double]?, th: [Double]?, lag: Double?, freq: Double?, duty: Double?, lift: Double?, fold: Double?, arc: Double?, bob: Double?, sway: Double?, roll: Double?, yaw: Double?, toe: Double?, speed: Double?
}

/// 털로 정해지는 겉모습. 숱이 많은 견종은 몸의 선이 뼈가 아니라 다듬은 털로 정해지므로 덩어리로 붙인다
struct CoatDef: Decodable {
    /// 덩어리 하나: 두 끝점, 반지름 둘, 이어 붙이는 정도, 옆 폭, 부위, 털 길이. head는 머리 크기 비율, body는 [1이면 어깨·-1이면 엉덩이 기준, 앞뒤, 높이]
    struct Lump: Decodable {
        let a, b: [Double], ra, rb, k, zs: Double, tag: String, fur: Double, both: Bool, bones: [String]
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer(); a = try c.decode([Double].self); b = try c.decode([Double].self); ra = try c.decode(Double.self); rb = try c.decode(Double.self); k = try c.decode(Double.self); zs = try c.decode(Double.self)
            tag = try c.decode(String.self); fur = try c.decode(Double.self); var both = false, bones: [String] = []
            while !c.isAtEnd { if let s = try? c.decode(String.self) { bones.append(s) } else { both = try c.decode(Double.self) != 0 } }
            self.both = both; self.bones = bones
        }
    }
    let noEar, curl, leg, legF, earDark, eyeY, eyeZ: Double?, earAt, tongue: [Double]?, head, body: [Lump]?
}

struct BreedDef: Decodable {
    let ko: String, size: String, H: Double, leg: Double, len: Double, w: Double, neck: Double, neckA: Double, head: Double, snout: Double, depth: Double
    let tailLen: Double, tail: TailDef, tailR: Double, ear: String, earS: Double, fluff: Double, pace: Double, reach: Double, roll: Double, flex: Double
    var colors: [String]; let mark: String, eye: String?
    var eyeS: Double?, noseS: Double?, earW: Double?, earRound: Double?, earK: Double?, cut: CoatDef?
    /// 아직 고를 수 없는 견종
    let wip: Double?
    let step: StepStyle?
    var rig: RigDef?, sniff: [Double]?, poses: [String: PoseDef]?
    /// 외부 3D 모델 뼈대에 맞춘 값을 뺀, 코드로 만든 몸
    var plain: BreedDef { var b = self; if rig != nil { b.rig = nil; b.sniff = nil; b.poses = nil }; return b }
}

public enum DogCatalog {
    public struct Breed: Identifiable, Sendable, Hashable { public let id: String, name: String, adultHeight: Double, colors: [String] }
    static let order = ["weesky", "husky", "jindo", "shiba", "gsd", "golden", "lab", "beagle", "corgi", "dachshund", "poodle", "maltese", "bichon", "pomeranian", "chihuahua", "frenchie", "mix"]
    /// 고를 수 있는 강아지 목록(adultHeight: 다 자랐을 때 어깨높이, 미터)
    public static let breeds: [Breed] = order.compactMap { id in DogConfig.shared.breeds[id].flatMap { ($0.wip ?? 0) != 0 ? nil : Breed(id: id, name: $0.ko, adultHeight: $0.H, colors: $0.colors) } }
    /// 견종의 평소 꼬리 높이(도). 아래로 내린 꼬리는 음수
    public static func tailRest(_ breed: String) -> Double { (DogConfig.shared.breeds[breed] ?? DogConfig.shared.breeds["mix"]!).tail.rest[0] }
}

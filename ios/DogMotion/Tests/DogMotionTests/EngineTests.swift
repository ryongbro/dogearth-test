import Foundation
import Testing
@testable import DogMotion

struct Web: Decodable {
    struct Run: Decodable { let breed: String, months: Double, sex: String, rig: Bool, events: Int, frames: [[Double]] }
    struct Step: Decodable { let move: DogMove, mood: DogMood, sec: Double
        init(from d: Decoder) throws { var c = try d.unkeyedContainer(); move = DogMove(rawValue: try c.decode(String.self))!; mood = DogMood(rawValue: try c.decode(String.self))!; sec = try c.decode(Double.self) } }
    struct Mesh: Decodable { let breed: String, months: Double, verts: Int, tris: Int, pos: Double, col: Double, fur: Double, band: [Double], eye: [Double], ear: [Double] }
    let plan: [Step], runs: [Run], mesh: [Mesh]
    static let data = try! JSONDecoder().decode(Web.self, from: Data(contentsOf: Bundle.module.url(forResource: "web-engine", withExtension: "json")!))
}

@Suite struct EngineTests {
    /// 웹 시연에서 확인한 움직임과 모든 뼈의 위치·방향이 같다
    @Test(arguments: 0..<Web.data.runs.count) func matchesWebEngine(_ i: Int) {
        let r = Web.data.runs[i], d = Dog(cfg: .shared, breed: r.breed, months: r.months, sex: DogSex(rawValue: r.sex)!, usesModelRig: r.rig); d.goal = 0.6
        var n = 0, k = 0, worst = 0.0, at = "", events = 0
        for s in Web.data.plan {
            d.set(move: s.move, mood: s.mood); var c = 0.0
            while c < s.sec * 60 {
                let o = d.step(1.0 / 60); events += d.events.count; d.events = []
                if n % 47 == 0 {
                    let v: [Double] = o.bones.flatMap { [$0.p.x, $0.p.y, $0.p.z, $0.B.x.x, $0.B.x.y, $0.B.x.z] } + [o.tail[7].x, o.tail[7].y, o.tail[7].z, o.nose.x, o.nose.y, o.nose.z, o.ears[0].turn, o.ears[1].flap]
                    #expect(v.count == r.frames[k].count)
                    for (j, (a, b)) in zip(v, r.frames[k]).enumerated() where abs(a - b) > worst { worst = abs(a - b); at = "\(s.move) \(n)번째 값 \(j)" }
                    k += 1
                }
                n += 1; c += 1
            }
        }
        #expect(worst < 1e-5, "\(r.breed) \(r.months)개월: \(worst) \(at)"); #expect(events == r.events); #expect(k == r.frames.count)
    }

    /// 모든 견종·나이에서 관절이 범위를 넘지 않고 딛은 발이 미끄러지지 않는다
    @Test(arguments: DogCatalog.breeds.map(\.id)) func jointsStayInRange(_ breed: String) {
        let lim = ["shoulder": (35.0, 160.0), "elbow": (25, 175), "carpus": (18, 204), "hip": (38, 181), "stifle": (42, 174), "tarsus": (27, 188)]
        for months in [1.0, 6, 36, 150] {
            let d = Dog(breed: breed, months: months); var over = 0.0, slip = 0.0, last: [(Bool, V3)] = []
            for m in [DogMove.walk, .gallop, .sit, .down, .sit, .bow, .walk, .bow, .down, .stand, .pee] {
                d.set(move: m)
                for _ in 0..<150 {
                    let o = d.step(1.0 / 60)
                    for (k, a) in d.joints() { let l = lim[String(k.dropLast(2))]!; over = max(over, l.0 - a, a - l.1) }
                    let now = (0..<4).map { (o.planted[$0], o.toes[$0]) }
                    for (a, b) in zip(last, now) where a.0 && b.0 { slip = max(slip, abs(a.1.x - b.1.x), abs(a.1.z - b.1.z)) }
                    last = now
                }
            }
            #expect(over <= 1, "\(breed) \(months)개월 관절 \(over)도 초과"); #expect(slip < 1e-9)
        }
    }

    @Test func puppyGrowsUp() {
        let h = [1.0, 3, 6, 12, 36].map { Dog(breed: "husky", months: $0).body.H }
        #expect(h == h.sorted()); #expect(abs(h.last! - 0.56) < 0.01)
    }

    @Test func meshMatchesWeb() {
        for m in Web.data.mesh {
            let q = DogMesh.build(breed: m.breed, months: m.months), n = Double(m.verts)
            #expect(q.positions.count == m.verts); #expect(q.indices.count / 3 == m.tris)
            func close(_ a: Double, _ b: Double, _ what: String) { #expect(abs(a - b) / n < 1e-4, "\(m.breed) \(what) \(a) \(b)") }
            close(q.positions.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, m.pos, "위치"); close(q.colors.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, m.col, "색")
            close(q.colors.reduce(0.0) { $0 + Double($1.w) }, m.fur, "털")
            let k = q.look, y = k.eyes[1], w = k.band, face = [y.p.x, y.p.y, y.p.z, y.r, k.nose.x, k.nose.y, k.nose.z]
            for (a, b) in zip(face, m.eye) { #expect(abs(a - b) < 1e-4, "\(m.breed) 눈·코 \(a) \(b)") }
            let strap = [w.positions.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, w.normals.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, zip(w.weights, w.joints).reduce(0.0) { s, v in (0..<4).reduce(s) { $0 + Double(v.0[$1]) * Double(v.1[$1]) } }]
            for (a, b) in zip(strap, m.band) { #expect(abs(a - b) < 0.05, "\(m.breed) 목줄 \(a) \(b)") }
            #expect(k.ears.count == (m.ear.isEmpty ? 0 : 2)); guard let r = k.ears.last else { continue }
            let sums = [r.positions.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, r.normals.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, r.colors.reduce(0.0) { $0 + Double($1.x + $1.y + $1.z) }, r.colors.reduce(0.0) { $0 + Double($1.w) }]
            for (a, b) in zip(sums, m.ear) { #expect(abs(a - b) < 2e-2, "\(m.breed) 귀 \(a) \(b)") }
            #expect(q.indices.allSatisfy { Int($0) < m.verts })
        }
    }
}

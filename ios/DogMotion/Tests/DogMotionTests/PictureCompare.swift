import Foundation
import Testing

/// 같은 강아지를 두 번 그린 그림의 차이
///
/// 기준을 둔 이유: 애플 칩에서 같은 그림 4장 가운데 한 장이 48,000픽셀 중 1픽셀, 4/255만큼 다른 적이 있다(2026-12-31).
/// 털을 여러 겹 섞을 때 생기는 GPU 반올림 차이로 보여, 2를 넘게 다른 픽셀이 0.1% 이하이고 가장 큰 차이가 16 이하면 같은 그림으로 본다.
/// 메모리가 깨진 그림은 많은 픽셀이 크게 달라져 여기에 걸린다.
struct PictureDifference: CustomStringConvertible {
    var pixels = 0, over2 = 0, worst = 0, total = 0
    init(_ a: Data, _ b: Data) {
        guard a.count == b.count, !a.isEmpty else { worst = 255; return }
        let a = [UInt8](a), b = [UInt8](b); total = a.count / 4
        for i in 0..<total { let d = (0..<4).map { abs(Int(a[i * 4 + $0]) - Int(b[i * 4 + $0])) }.max()!; if d > 0 { pixels += 1 }; if d > 2 { over2 += 1 }; worst = max(worst, d) }
    }
    var same: Bool { worst <= 16 && over2 * 1000 <= total }
    var description: String { "다른 픽셀 \(pixels)개(2를 넘는 것 \(over2)개), 전체 \(total)개, 가장 큰 차이 \(worst)/255" }
}

@Suite struct PictureCompareTests {
    let w = 240, h = 200
    var picture: [UInt8] {
        var p = [UInt8](repeating: 0, count: w * h * 4)
        for i in p.indices { let v = i * 7 + i / 960 * 13; p[i] = UInt8(v % 251) }
        return p
    }
    func same(_ change: (inout [UInt8]) -> Void) -> Bool { let a = picture; var b = a; change(&b); return PictureDifference(Data(a), Data(b)).same }

    @Test func allowsRounding() {
        #expect(same { _ in }); #expect(same { $0[4000] ^= 4 })                                       // 실제로 본 차이
        #expect(same { for i in 0..<48 { $0[i * 400] ^= 4 } })
    }
    @Test func catchesBrokenPictures() {
        #expect(!same { for i in 0..<49 { $0[i * 400] ^= 4 } }, "작은 차이가 많음"); #expect(!same { $0[4000] ^= 32 }, "한 픽셀이 크게 다름")
        #expect(!same { for i in 0..<960 { $0[i + 96_000] = 0 } }, "한 줄이 지워짐"); #expect(!same { let top = $0.prefix(960); $0.removeFirst(960); $0 += top }, "한 줄씩 밀림")
        #expect(!same { for i in 0..<4096 { $0[i + 40_000] = 0xAA } }, "메모리 한 쪽이 덮어써짐"); #expect(!same { $0.removeLast(4) }, "크기가 다름")
        #expect(!same { $0 = [] }, "빈 그림")
    }
}

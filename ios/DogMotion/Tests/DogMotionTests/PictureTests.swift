#if canImport(Metal)
import DogMotion
@testable import DogMotionUI
import Foundation
import ImageIO
import Metal
import Testing
import UniformTypeIdentifiers

/// Mac에서 실제로 그려 본다. DOG_PICTURES 폴더를 주면 그림을 남긴다
@Suite struct PictureTests {
    static let shots: [(String, String, Int, DogMove, DogMood, Double, DogCamera)] = [
        ("01-husky-stand", "husky", 36, .stand, .calm, 2, DogCamera()), ("02-weesky-walk", "weesky", 36, .walk, .calm, 2.4, DogCamera(yaw: 0)), ("03-weesky-alert", "weesky", 36, .stand, .alert, 2, DogCamera()),
        ("14-husky-face", "husky", 36, .stand, .greet, 2, DogCamera(yaw: -0.9, pitch: 0.06, zoom: 0.6)), ("15-weesky-behind", "weesky", 36, .walk, .calm, 2.5, DogCamera(yaw: 1.57, pitch: 0.08, zoom: 0.9)),
        ("04-golden-sit", "golden", 36, .sit, .happy, 2.5, DogCamera()), ("05-husky-puppy", "husky", 2, .stand, .happy, 2, DogCamera()), ("06-corgi-down", "corgi", 36, .down, .calm, 2.5, DogCamera()),
        ("07-beagle-gallop", "beagle", 36, .gallop, .happy, 3, DogCamera(yaw: 0)), ("08-jindo-pee", "jindo", 36, .pee, .calm, 3.6, DogCamera(yaw: 0)), ("09-poodle-poop", "poodle", 36, .poop, .calm, 9.5, DogCamera()),
        ("10-pomeranian-bow", "pomeranian", 24, .bow, .greet, 2, DogCamera()), ("11-gsd-sniff", "gsd", 60, .sniff, .calm, 2, DogCamera(yaw: 0)), ("12-frenchie-old", "frenchie", 156, .stand, .calm, 2, DogCamera()), ("13-map", "jindo", 36, .walk, .calm, 2, .map),
    ]
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func draws() async throws {
        let dir = ProcessInfo.processInfo.environment["DOG_PICTURES"].map { URL(fileURLWithPath: $0) }
        for (name, breed, months, move, mood, after, cam) in Self.shots {
            let small = name.hasSuffix("map"), img = try #require(await DogSnapshot.image(breed: breed, months: months, move: move, mood: mood, after: after, camera: cam, width: small ? 160 : 720, height: small ? 160 : 560))
            let data = try #require(img.dataProvider?.data as Data?), row = img.bytesPerRow, w = img.width, h = img.height
            func alpha(_ x: Int, _ y: Int) -> Int { Int(data[y * row + x * 4 + 3]) }
            var filled = 0; for y in stride(from: 0, to: h, by: 4) { for x in stride(from: 0, to: w, by: 4) where alpha(x, y) > 250 { filled += 1 } }
            let share = Double(filled * 16) / Double(w * h); #expect(share > 0.05 && share < 0.6, "\(name) 채운 비율 \(share)"); #expect(alpha(2, 2) == 0)
            if let dir { let u = dir.appendingPathComponent(name + ".png") as CFURL, d = try #require(CGImageDestinationCreateWithURL(u, UTType.png.identifier as CFString, 1, nil)); CGImageDestinationAddImage(d, img, nil); #expect(CGImageDestinationFinalize(d)) }
        }
    }
    /// 그리기 준비는 한 번만 하고, 여러 마리를 한꺼번에 그려도 같은 그림이 나온다
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func sharesOneKit() async throws {
        DogView.prepare(breed: "jindo", months: 6); let a = try #require(await DogKit.load()), b = try #require(await DogKit.load()); #expect(a === b)
        let pics = await withTaskGroup(of: Data?.self) { g in
            for _ in 0..<4 { g.addTask { await DogSnapshot.image(breed: "jindo", months: 6, move: .sit, after: 1, width: 240, height: 200)?.dataProvider?.data as Data? } }
            return await g.reduce(into: [Data?]()) { $0.append($1) }
        }
        let got = pics.compactMap { $0 }; #expect(got.count == 4, "그려지지 않은 그림 \(4 - got.count)장")
        for (i, p) in got.enumerated().dropFirst() {
            var pixels = Set<Int>(), worst = 0; #expect(p.count == got[0].count)
            for (k, (x, y)) in zip(p, got[0]).enumerated() where x != y { pixels.insert(k / 4); worst = max(worst, abs(Int(x) - Int(y))) }
            print("같은 그림 비교 \(i): 다른 픽셀 \(pixels.count)개, 가장 큰 차이 \(worst)/255")
            #expect(worst <= 2, "그림 \(i): 다른 픽셀 \(pixels.count)개, 가장 큰 차이 \(worst)/255")      // GPU 반올림 차이만 허용한다
        }
    }
    /// 60분의 1초 안에 계산이 끝나는지(최적화 없이 재므로 넉넉한 기준)
    @Test func fastEnough() { let d = Dog(breed: "husky", months: 36); d.set(move: .trot); let t = Date(); for _ in 0..<600 { d.step(1.0 / 60) }; #expect(Date().timeIntervalSince(t) / 600 < 0.008) }
}
#endif

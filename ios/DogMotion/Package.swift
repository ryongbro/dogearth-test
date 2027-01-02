// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DogMotion",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DogMotion", targets: ["DogMotion"]),
        .library(name: "DogMotionUI", targets: ["DogMotionUI"]),
    ],
    targets: [
        // 계산 엔진과 몸 만들기: Foundation만 사용
        .target(name: "DogMotion", resources: [.process("Resources")]),
        // 화면 표시: Metal + SwiftUI
        .target(name: "DogMotionUI", dependencies: ["DogMotion"]),
        .testTarget(name: "DogMotionTests", dependencies: ["DogMotion", "DogMotionUI"], resources: [.process("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)

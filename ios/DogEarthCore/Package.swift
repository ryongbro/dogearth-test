// swift-tools-version: 6.0
import PackageDescription

// 화면과 애플 전용 기능에 기대지 않는 계산만 둔다. 그래서 Mac이 없어도 시험할 수 있다.
let package = Package(
    name: "DogEarthCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "DogEarthCore", targets: ["DogEarthCore"])],
    targets: [
        .target(name: "DogEarthCore"),
        .testTarget(name: "DogEarthCoreTests", dependencies: ["DogEarthCore"]),
    ]
)

import Foundation

public enum DogSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large

    /// 다 자랐다고 보는 개월 수.
    public var adultMonths: Int {
        switch self {
        case .small: 12
        case .medium: 15
        case .large: 18
        }
    }

    /// 노령기로 보는 개월 수. 큰 개일수록 빠르다.
    public var seniorMonths: Int {
        switch self {
        case .small: 132
        case .medium: 120
        case .large: 96
        }
    }
}

/// id는 움직임 엔진의 견종 id와 같다.
public struct Breed: Identifiable, Hashable, Sendable {
    public struct Coat: Hashable, Sendable {
        public var name: String
        /// 주된 색, 배와 가슴 색, 코와 눈 둘레 색(#RRGGBB).
        public var colors: [String]
    }

    public var id: String
    public var name: String
    public var size: DogSize
    /// 다 자란 수컷의 어깨높이 근사치(m).
    public var shoulderHeight: Double
    /// 주둥이가 짧아 더위와 숨가쁨에 약한 견종.
    public var isFlatFaced: Bool
    /// 속털이 두꺼워 추위에 강한 견종.
    public var isColdHardy: Bool { id == "husky" }
    public var coats: [Coat]

    public static let all: [Breed] = [
        .init("mix", "믹스견", .medium, 0.42, [("갈색", "#8d6242", "#f1e6d4", "#2a201b"), ("검정", "#2b2826", "#d9cdbd", "#141212"), ("크림", "#e3cda6", "#f8f0e0", "#2a201b"), ("회색", "#7d7f82", "#e9e7e2", "#202124")]),
        .init("jindo", "진돗개", .medium, 0.50, [("황구", "#e6cf9f", "#fbf6ea", "#3a2c22"), ("백구", "#f5efe2", "#fffdf8", "#3a2c22"), ("흑구", "#2a2725", "#4a423c", "#151313"), ("재구", "#8d8a84", "#dcd7cd", "#242220")]),
        .init("maltese", "말티즈", .small, 0.23, [("흰색", "#fbf8f1", "#ffffff", "#1f1a18")]),
        .init("poodle", "푸들", .small, 0.28, [("갈색", "#b9774a", "#c98a5b", "#2a1d16"), ("검정", "#262423", "#34302e", "#121111"), ("흰색", "#f8f4ec", "#ffffff", "#1f1a18"), ("은색", "#9a9b9d", "#b9babb", "#232325")]),
        .init("pomeranian", "포메라니안", .small, 0.21, [("오렌지", "#d98d45", "#f3cf9d", "#2c1f17"), ("흰색", "#faf6ee", "#ffffff", "#1f1a18"), ("검정", "#292523", "#3d3632", "#141212")]),
        .init("bichon", "비숑 프리제", .small, 0.27, [("흰색", "#fcfaf5", "#ffffff", "#1f1a18")]),
        .init("chihuahua", "치와와", .small, 0.20, [("황갈색", "#d6ac7b", "#f4e6cf", "#2a1e18"), ("검정", "#2d2826", "#b98352", "#161312"), ("크림", "#ecdcbd", "#faf3e4", "#2a1e18")]),
        .init("dachshund", "닥스훈트", .small, 0.23, [("적갈색", "#7a4426", "#a8683c", "#1f1713"), ("검정", "#2a2321", "#a4683a", "#151111")]),
        .init("shiba", "시바견", .medium, 0.39, [("적색", "#c8753a", "#f8ead6", "#2c211b"), ("흑색", "#2f2825", "#e2c49d", "#171312"), ("크림", "#ecd9b7", "#fbf5e8", "#2c211b")]),
        .init("corgi", "웰시코기", .medium, 0.29, [("적색", "#cb7b39", "#f9f4ea", "#2c211b"), ("삼색", "#352c28", "#f4ece0", "#1c1715")]),
        .init("beagle", "비글", .medium, 0.37, [("삼색", "#b46f35", "#f7f2e8", "#241f1d"), ("레몬", "#dcae6b", "#fbf6ea", "#3a2c22")]),
        .init("frenchie", "프렌치 불도그", .small, 0.30, flat: true, [("황갈색", "#d5bb95", "#efe2cb", "#2b2422"), ("브린들", "#443a34", "#6a5b50", "#1b1817"), ("크림", "#eadfc9", "#f8f2e6", "#2b2422")]),
        .init("golden", "골든 리트리버", .large, 0.58, [("골드", "#d9a55c", "#ecc98e", "#2d211a"), ("크림", "#ecd8b0", "#f8edd6", "#2d211a")]),
        .init("lab", "래브라도 리트리버", .large, 0.57, [("옐로", "#e8cf9f", "#f3e4c4", "#2d211a"), ("검정", "#232120", "#2e2b2a", "#111010"), ("초콜릿", "#59382a", "#6d4836", "#2b1b15")]),
        .init("husky", "시베리안 허스키", .large, 0.56, [("회색", "#6b7079", "#f4f3ef", "#22242a"), ("검정", "#2a2b2f", "#f1efea", "#111214"), ("적색", "#a8683f", "#f7efe4", "#3a2218")]),
        .init("gsd", "저먼 셰퍼드", .large, 0.62, [("검정·황갈색", "#b9854f", "#caa06c", "#221e1c"), ("검정", "#242220", "#2f2b29", "#111010")]),
    ]

    public static func find(_ id: String) -> Breed { all.first { $0.id == id } ?? all[0] }

    init(_ id: String, _ name: String, _ size: DogSize, _ height: Double, flat: Bool = false, _ coats: [(String, String, String, String)]) {
        self.id = id
        self.name = name
        self.size = size
        shoulderHeight = height
        isFlatFaced = flat
        self.coats = coats.map { Coat(name: $0.0, colors: [$0.1, $0.2, $0.3]) }
    }
}

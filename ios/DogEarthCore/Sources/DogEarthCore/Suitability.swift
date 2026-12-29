import Foundation

public struct WeatherSnapshot: Codable, Hashable, Sendable {
    public var temperature: Double
    public var apparentTemperature: Double
    /// 0...1
    public var humidity: Double
    /// m/s
    public var windSpeed: Double
    /// 앞으로 한 시간의 비 확률 0...1
    public var rainChance: Double
    public var isRaining: Bool
    public var uvIndex: Int
    public var isDaylight: Bool

    public init(temperature: Double, apparentTemperature: Double, humidity: Double, windSpeed: Double, rainChance: Double, isRaining: Bool, uvIndex: Int, isDaylight: Bool) {
        self.temperature = temperature
        self.apparentTemperature = apparentTemperature
        self.humidity = humidity
        self.windSpeed = windSpeed
        self.rainChance = rainChance
        self.isRaining = isRaining
        self.uvIndex = uvIndex
        self.isDaylight = isDaylight
    }
}

/// 날씨를 강아지 기준으로 읽은 산책 적합도. 기준 온도는 참고용 근사치이며 진단이 아니다.
/// 미세먼지는 자료의 변경 금지 조건 때문에 여기에 섞지 않고 화면에 따로 보여 준다.
public struct Suitability: Hashable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case good, care, avoid
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
        public var title: String {
            switch self {
            case .good: "걷기 좋아요"
            case .care: "짧게 걸어요"
            case .avoid: "지금은 쉬어요"
            }
        }
    }

    public let level: Level
    /// 가장 중요한 이유가 앞에 온다.
    public let reasons: [String]

    public init(_ w: WeatherSnapshot, size: DogSize, months: Double, isFlatFaced: Bool) {
        // 새끼, 노령견, 주둥이가 짧은 견종은 더위와 추위에 더 일찍 조심한다.
        let isFragile = months < 6 || months >= Double(size.seniorMonths)
        let heatShift = (isFlatFaced ? 3.0 : 0) + (isFragile ? 2.0 : 0)
        let coldShift = (size == .small ? 5.0 : 0) + (isFragile ? 3.0 : 0)
        let heat = max(w.temperature, w.apparentTemperature) + heatShift
        let cold = min(w.temperature, w.apparentTemperature) - coldShift

        var found: [(Level, String)] = []
        if heat >= 32 { found.append((.avoid, "너무 더워요. 해가 진 뒤가 좋아요")) }
        else if heat >= 27 { found.append((.care, "더워요. 그늘로 걷고 물을 챙겨요")) }
        if w.isDaylight, w.temperature >= 25, w.uvIndex >= 5 {
            found.append((w.temperature >= 30 ? .avoid : .care, "아스팔트가 뜨거울 수 있어요. 손등으로 먼저 확인해요"))
        }
        if cold <= -15 { found.append((.avoid, "너무 추워요. 집에서 놀아 주세요")) }
        else if cold <= -3 { found.append((.care, "추워요. 옷을 입히고 짧게 다녀와요")) }
        if w.isRaining { found.append((.care, "비가 와요. 다녀와서 발을 말려 주세요")) }
        else if w.rainChance >= 0.5 { found.append((.care, "곧 비가 올 수 있어요")) }
        if w.windSpeed >= 14 { found.append((.avoid, "바람이 아주 강해요")) }
        else if w.windSpeed >= 9 { found.append((.care, "바람이 강해요")) }

        level = found.map(\.0).max() ?? .good
        reasons = found.sorted { $0.0 > $1.0 }.map(\.1)
    }
}

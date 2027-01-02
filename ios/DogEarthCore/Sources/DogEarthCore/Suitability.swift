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
    public var isSnowing: Bool
    public var uvIndex: Int
    public var isDaylight: Bool

    public init(temperature: Double, apparentTemperature: Double, humidity: Double, windSpeed: Double, rainChance: Double, isRaining: Bool, isSnowing: Bool = false, uvIndex: Int, isDaylight: Bool) {
        self.temperature = temperature
        self.apparentTemperature = apparentTemperature
        self.humidity = humidity
        self.windSpeed = windSpeed
        self.rainChance = rainChance
        self.isRaining = isRaining
        self.isSnowing = isSnowing
        self.uvIndex = uvIndex
        self.isDaylight = isDaylight
    }
}

/// 날씨를 강아지 기준으로 읽은 산책 적합도. 진단이 아니라 참고다.
/// 기준은 수의사가 검토한 해외 안내에서 왔다. 29도 이상은 산책 대신 실내 놀이나 아침저녁,
/// 4도 이하는 소형·중형견 주의, 0도 미만은 10~15분.
/// https://www.goodrx.com/pet-health/dog/what-temperature-too-hot-for-dogs-to-walk
/// 어린 개, 노견, 주둥이가 짧은 개에게 몇 도 일찍 알리는 폭은 직접 정한 값이라 출시 전에 수의사 검토가 필요하다.
/// 미세먼지는 자료의 변경 금지 조건 때문에 여기에 섞지 않고 화면에 따로 보여 준다.
public struct Suitability: Hashable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case good, care, avoid
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Reason: Hashable, Sendable { case heat, hotGround, cold, freezing, rain, snow, wind }

    public let level: Level
    /// 가장 중요한 이유가 앞에 온다.
    public let reasons: [Reason]

    public init(_ w: WeatherSnapshot, breed: Breed, months: Double) {
        let isFragile = months < 6 || months >= Double(breed.size.seniorMonths)
        let heat = max(w.temperature, w.apparentTemperature) + (breed.isFlatFaced ? 2 : 0) + (isFragile ? 2 : 0)
        let cold = min(w.temperature, w.apparentTemperature) - (isFragile ? 2 : 0) + (breed.isColdHardy ? 10 : 0)

        var found: [(Level, Reason)] = []
        if heat >= 29 { found.append((.avoid, .heat)) } else if heat >= 25 { found.append((.care, .heat)) }
        if w.isDaylight, w.temperature >= 25, w.uvIndex >= 5 { found.append((.care, .hotGround)) }
        if cold <= -12 { found.append((.avoid, .freezing)) }
        else if cold < 0 { found.append((.care, .freezing)) }
        else if cold <= 4, breed.size != .large { found.append((.care, .cold)) }
        if w.isSnowing { found.append((.care, .snow)) }
        else if w.isRaining || w.rainChance >= 0.6 { found.append((.care, .rain)) }
        if w.windSpeed >= 14 { found.append((.avoid, .wind)) }

        level = found.map(\.0).max() ?? .good
        reasons = found.filter { $0.0 == .avoid }.map(\.1) + found.filter { $0.0 != .avoid }.map(\.1)
    }
}

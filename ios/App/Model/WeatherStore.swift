import CoreLocation
import DogEarthCore
import Foundation
import Observation
import WeatherKit

/// 애플 날씨. 받지 못하면 날씨 없이 인사만 보여 준다.
@Observable final class WeatherStore {
    private(set) var now: WeatherSnapshot?
    private(set) var hourly: [(date: Date, weather: WeatherSnapshot)] = []
    private(set) var attribution: WeatherAttribution?
    @ObservationIgnored private var fetchedAt = Date.distantPast
    @ObservationIgnored private var isLoading = false

    func refresh(at location: CLLocation) async {
        guard !isLoading, Date.now.timeIntervalSince(fetchedAt) > 20 * 60 else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let (current, hours) = try await WeatherService.shared.weather(for: location, including: .current, .hourly)
            let next = hours.forecast.first { $0.date.timeIntervalSinceNow > 0 }
            now = WeatherSnapshot(
                temperature: current.temperature.converted(to: .celsius).value,
                apparentTemperature: current.apparentTemperature.converted(to: .celsius).value,
                humidity: current.humidity, windSpeed: current.wind.speed.converted(to: .metersPerSecond).value,
                rainChance: next?.precipitationChance ?? 0, isRaining: Self.isWet(current.condition), isSnowing: Self.isSnow(current.condition),
                uvIndex: current.uvIndex.value, isDaylight: current.isDaylight)
            hourly = hours.forecast.map { h in
                (h.date, WeatherSnapshot(
                    temperature: h.temperature.converted(to: .celsius).value,
                    apparentTemperature: h.apparentTemperature.converted(to: .celsius).value,
                    humidity: h.humidity, windSpeed: h.wind.speed.converted(to: .metersPerSecond).value,
                    rainChance: h.precipitationChance, isRaining: Self.isWet(h.condition), isSnowing: Self.isSnow(h.condition),
                    uvIndex: h.uvIndex.value, isDaylight: h.isDaylight))
            }
            attribution = try? await WeatherService.shared.attribution
            fetchedAt = .now
        } catch {
            // 30분 넘은 날씨로 "걷기 좋아요"라고 말하지 않도록 비운다.
            if Date.now.timeIntervalSince(fetchedAt) > 30 * 60 { now = nil }
        }
    }

    func forecast(at date: Date) -> WeatherSnapshot? {
        hourly.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
            .flatMap { abs($0.date.timeIntervalSince(date)) <= 3600 ? $0.weather : nil }
    }

    private static func isWet(_ c: WeatherCondition) -> Bool {
        switch c {
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .thunderstorms, .sleet, .sunShowers, .wintryMix, .hurricane, .tropicalStorm, .hail: true
        default: false
        }
    }

    private static func isSnow(_ c: WeatherCondition) -> Bool {
        switch c {
        case .snow, .heavySnow, .flurries, .blizzard, .blowingSnow, .sunFlurries: true
        default: false
        }
    }

    #if DEBUG
    func useDemo(_ w: WeatherSnapshot) {
        now = w
        fetchedAt = .distantFuture
    }
    #endif
}

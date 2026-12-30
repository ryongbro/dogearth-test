import DogEarthCore
import SwiftUI
import WidgetKit

nonisolated struct DogEntry: TimelineEntry {
    var date: Date
    var dog: WidgetDog?
}

nonisolated struct DogTimeline: TimelineProvider {
    /// 하늘빛과 인사말이 바뀌는 때.
    private static let hours = [0, 5, 7, 9, 11, 14, 17, 19, 20, 22]

    func placeholder(in _: Context) -> DogEntry { DogEntry(date: .now, dog: nil) }
    func getSnapshot(in _: Context, completion: @escaping (DogEntry) -> Void) { completion(DogEntry(date: .now, dog: WidgetDog.load())) }

    func getTimeline(in _: Context, completion: @escaping (Timeline<DogEntry>) -> Void) {
        let dog = WidgetDog.load(), cal = Calendar.current, now = Date.now
        let later = (0...1).flatMap { d in Self.hours.compactMap { h in
            cal.date(byAdding: .day, value: d, to: cal.startOfDay(for: now)).flatMap { cal.date(bySettingHour: h, minute: 0, second: 0, of: $0) }
        } }.filter { $0 > now }.prefix(10)
        completion(Timeline(entries: ([now] + later).map { DogEntry(date: $0, dog: dog) }, policy: .atEnd))
    }
}

struct DogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "dog", provider: DogTimeline()) { DogWidgetEntryView(entry: $0) }
            .configurationDisplayName("우리 강아지")
            .description("홈 화면에서 강아지가 시간에 맞춰 인사해요.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

private struct DogWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: DogEntry

    var body: some View {
        let isWide = family == .systemMedium
        let url = entry.dog.flatMap { WidgetDog.picture(lying: $0.isLying(at: entry.date, calendar: .current)) }
        DogWidgetView(dog: entry.dog, picture: url.flatMap { UIImage(contentsOfFile: $0.path) }, date: entry.date, isWide: isWide)
            .containerBackground(for: .widget) { DogWidgetView.Background(dog: entry.dog, date: entry.date, isWide: isWide) }
    }
}

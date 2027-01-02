import DogEarthCore
import SwiftData
import SwiftUI

/// 한 달이나 한 해 동안 걸은 길을 날짜 순서로 모은 그림. 지도 없이 선만 있어 어디인지는 드러나지 않는다.
struct RoutePoster: View {
    var title: String
    var walks: [Walk]
    var dogs: [Dog]
    /// 한 해처럼 길이 많을 때는 날짜를 빼고 선만 촘촘히 놓는다.
    var showsDays: Bool

    var body: some View {
        let cal = Calendar.current
        let days = Dictionary(grouping: walks) { cal.startOfDay(for: $0.startedAt) }
        let lines = days.sorted { $0.key < $1.key }.compactMap { day, w in w.filter(\.hasRoute).max { $0.distance < $1.distance }.map { (day, $0.glyph) } }
        let names = dogs.filter { d in walks.contains { $0.dogIDs.contains(d.id) } }.map(\.name)
        // 적게 걸으면 크게, 많이 걸으면 촘촘하게.
        let columns = min(showsDays ? 5 : 14, max(2, Int(Double(lines.count).squareRoot().rounded(.up))))
        let gap: CGFloat = columns > 7 ? 5 : columns > 5 ? 8 : 14
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 40, weight: .semibold))
                Text(names.isEmpty ? "함께 걸은 길" : "\(names.joined(separator: ", ").with(.with)) 걸은 길").font(.system(size: 17))
            }
            // 그림으로 저장할 때 모두 그려지도록 게으른 격자를 쓰지 않는다.
            Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                ForEach(Array(stride(from: 0, to: lines.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(start..<(start + columns), id: \.self) { i in
                            if i < lines.count {
                                VStack(spacing: 4) {
                                    RouteLine(segments: lines[i].1)
                                        .stroke(Theme.brass, style: StrokeStyle(lineWidth: columns > 7 ? 1.2 : columns > 3 ? 2 : 2.5, lineCap: .round, lineJoin: .round))
                                        .aspectRatio(1, contentMode: .fit)
                                        .padding(columns > 7 ? 1 : 3)
                                    if showsDays { Text(cal.component(.day, from: lines[i].0), format: .number.grouping(.never)).font(.system(size: 11)).opacity(0.6) }
                                }
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
            }
            HStack(alignment: .lastTextBaseline) {
                Text("\(days.count)일").font(.system(size: 22, weight: .light))
                Text(Format.distanceText(walks.reduce(0) { $0 + $1.distance })).font(.system(size: 22, weight: .light))
                Spacer()
                Text("DogEarth").font(.system(size: 13, weight: .medium)).opacity(0.7)
            }
        }
        .foregroundStyle(Theme.ivory)
        .padding(28)
        .frame(width: 340)
        .background(Theme.pine)
        .clipShape(.rect(cornerRadius: 6))
    }
}

struct PosterView: View {
    private enum Span: Hashable { case month, year }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    /// 그해의 모든 산책.
    @Query private var walks: [Walk]
    var month: Date
    @State private var span = Span.month
    @State private var image: Image?

    init(month: Date, showsYear: Bool = false) {
        self.month = month
        _span = State(initialValue: showsYear ? .year : .month)
        let span = Calendar.current.dateInterval(of: .year, for: month) ?? DateInterval(start: month, duration: 0)
        let start = span.start, end = span.end
        _walks = Query(filter: #Predicate<Walk> { $0.startedAt >= start && $0.startedAt < end }, sort: \.startedAt)
    }

    private var title: String { month.formatted(span == .month ? .dateTime.month(.wide) : .dateTime.year()) }

    private var poster: RoutePoster {
        let shown = span == .year ? walks : walks.filter { Calendar.current.isDate($0.startedAt, equalTo: month, toGranularity: .month) }
        return RoutePoster(title: title, walks: shown, dogs: dogs, showsDays: span == .month)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Picker("기간", selection: $span) {
                        Text("한 달").tag(Span.month)
                        Text("한 해").tag(Span.year)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                    poster.shadow(color: Theme.pine.opacity(0.25), radius: 18, y: 10).accessibilityElement(children: .combine)
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.ground)
            .navigationTitle("\(title)의 길")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let image { ShareLink(item: image, preview: SharePreview("\(title)의 길", image: image)) { Label("보내기", systemImage: "square.and.arrow.up") } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
            .task(id: span) {
                image = nil
                let r = ImageRenderer(content: poster)
                r.scale = max(3, scale)
                image = r.uiImage.map(Image.init(uiImage:))
            }
        }
    }
}

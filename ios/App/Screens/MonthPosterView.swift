import DogEarthCore
import SwiftData
import SwiftUI

/// 한 달 동안 걸은 길을 날짜 순서로 모은 그림. 지도 없이 선만 있어 어디인지는 드러나지 않는다.
struct MonthPoster: View {
    var month: Date
    var walks: [Walk]
    var dogs: [Dog]

    var body: some View {
        let cal = Calendar.current
        let days = Dictionary(grouping: walks) { cal.startOfDay(for: $0.startedAt) }
        let lines = days.sorted { $0.key < $1.key }.compactMap { day, w in w.filter(\.hasRoute).max { $0.distance < $1.distance }.map { (day, $0.glyph) } }
        let names = dogs.filter { d in walks.contains { $0.dogIDs.contains(d.id) } }.map(\.name)
        // 적게 걸은 달은 크게, 많이 걸은 달은 촘촘하게.
        let columns = lines.count <= 4 ? 2 : lines.count <= 9 ? 3 : lines.count <= 16 ? 4 : 5
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 4) {
                Text(month.formatted(.dateTime.month(.wide))).font(.system(size: 40, weight: .semibold))
                Text(names.isEmpty ? "함께 걸은 길" : "\(names.joined(separator: ", ").with(.with)) 걸은 길").font(.system(size: 17))
            }
            // 그림으로 저장할 때 모두 그려지도록 게으른 격자를 쓰지 않는다.
            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                ForEach(Array(stride(from: 0, to: lines.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(start..<(start + columns), id: \.self) { i in
                            if i < lines.count {
                                VStack(spacing: 4) {
                                    RouteLine(segments: lines[i].1).stroke(Theme.brass, style: StrokeStyle(lineWidth: columns > 3 ? 2 : 2.5, lineCap: .round, lineJoin: .round)).aspectRatio(1, contentMode: .fit).padding(3)
                                    Text(cal.component(.day, from: lines[i].0), format: .number.grouping(.never)).font(.system(size: 11)).opacity(0.6)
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

struct MonthPosterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @Query(sort: \Dog.createdAt) private var dogs: [Dog]
    var month: Date
    var walks: [Walk]
    @State private var image: Image?

    var body: some View {
        let poster = MonthPoster(month: month, walks: walks, dogs: dogs)
        NavigationStack {
            ScrollView {
                poster.shadow(color: Theme.pine.opacity(0.25), radius: 18, y: 10).padding(.vertical, 24).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            }
            .background(Theme.ground)
            .navigationTitle("\(month.formatted(.dateTime.month(.wide)))의 길")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let image { ShareLink(item: image, preview: SharePreview("\(month.formatted(.dateTime.month(.wide)))의 길", image: image)) { Label("보내기", systemImage: "square.and.arrow.up") } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
            .task {
                let r = ImageRenderer(content: poster)
                r.scale = max(3, scale)
                image = r.uiImage.map(Image.init(uiImage:))
            }
        }
    }
}

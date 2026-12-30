import DogEarthCore
import SwiftData
import SwiftUI

/// 산책과 성장 사진을 달마다 모아 본다.
struct AlbumView: View {
    @Query(sort: \Photo.takenAt, order: .reverse) private var photos: [Photo]

    private var months: [(month: Date, photos: [Photo])] {
        Dictionary(grouping: photos) { Calendar.current.dateInterval(of: .month, for: $0.takenAt)?.start ?? $0.takenAt }
            .map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if photos.isEmpty {
                    EmptyNote(title: "아직 사진이 없어요", text: "산책 엽서와 자라 온 모습에 넣은 사진이 여기에 모여요.")
                }
                ForEach(months, id: \.month) { m in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(m.month.formatted(.dateTime.year().month(.wide))).font(.title3.weight(.semibold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 4)], spacing: 4) {
                            ForEach(m.photos) { p in
                                if let w = p.walk {
                                    NavigationLink(value: w) { cell(p) }.accessibilityLabel("\(w.startedAt.formatted(date: .abbreviated, time: .omitted)) 산책 사진")
                                } else {
                                    cell(p).accessibilityLabel(p.growthMonths.map { "\(Age.text(months: $0)) 사진" } ?? "사진")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.ground)
        .navigationTitle("사진")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func cell(_ p: Photo) -> some View {
        Color.clear.aspectRatio(1, contentMode: .fit).overlay { StoredPhoto(photo: p, side: 480) }.clipped().contentShape(.rect).accessibilityElement()
    }
}

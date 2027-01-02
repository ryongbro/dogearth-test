import SwiftUI
import WeatherKit

/// 애플 날씨를 쓸 때 반드시 보여야 하는 표시와 출처 링크.
struct WeatherCredit: View {
    @Environment(\.colorScheme) private var scheme
    var attribution: WeatherAttribution

    var body: some View {
        Link(destination: attribution.legalPageURL) {
            AsyncImage(url: scheme == .dark ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL) { $0.resizable().scaledToFit() } placeholder: { Text("Apple Weather").font(.caption) }
                .frame(height: 12)
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityLabel("날씨 정보 출처")
    }
}

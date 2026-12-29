import DogEarthCore
import SwiftUI

/// 걸은 길을 한 줄로 그린 모양. 달력, 첫 화면의 땅, 엽서가 모두 이 선을 쓴다.
struct RouteLine: Shape {
    var segments: [[RouteShape.Point]]

    nonisolated func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        return Path { p in
            for seg in segments where seg.count > 1 {
                p.addLines(seg.map { CGPoint(x: origin.x + $0.x * side, y: origin.y + $0.y * side) })
            }
        }
    }
}

struct RouteGlyph: View {
    var segments: [[RouteShape.Point]]
    var width: CGFloat = 2

    var body: some View {
        if segments.contains(where: { $0.count > 1 }) {
            RouteLine(segments: segments)
                .stroke(Theme.trail, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                .padding(width)
        } else {
            Circle().fill(Theme.trail).frame(width: width * 3, height: width * 3).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

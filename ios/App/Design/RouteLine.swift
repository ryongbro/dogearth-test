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
                p.addSmoothLine(seg.map { CGPoint(x: origin.x + $0.x * side, y: origin.y + $0.y * side) })
            }
        }
    }
}

extension Path {
    /// 줄인 점들의 모서리를 둥글려 손으로 그은 선처럼 잇는다. 처음과 끝은 그대로 지난다.
    nonisolated mutating func addSmoothLine(_ points: [CGPoint]) {
        guard let first = points.first, let last = points.last else { return }
        move(to: first)
        for (a, b) in zip(points.dropFirst(), points.dropFirst(2)) {
            addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        addLine(to: last)
    }
}

/// 길을 그리지 못한 산책의 그림. 언덕과 그 위의 해를 한 줄로 그린다.
struct HorizonLine: Shape {
    nonisolated func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.78))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.74), control1: CGPoint(x: r.minX + r.width * 0.3, y: r.minY + r.height * 0.42), control2: CGPoint(x: r.minX + r.width * 0.62, y: r.minY + r.height * 0.5))
            let d = r.width * 0.17
            p.addEllipse(in: CGRect(x: r.minX + r.width * 0.62, y: r.minY + r.height * 0.18, width: d, height: d))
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

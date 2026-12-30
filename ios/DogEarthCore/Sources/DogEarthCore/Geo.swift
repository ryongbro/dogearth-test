import Foundation

/// WGS84 좌표.
public struct Coordinate: Codable, Hashable, Sendable {
    public var lat: Double
    public var lng: Double

    public init(lat: Double, lng: Double) {
        self.lat = lat
        self.lng = lng
    }

    static let earthRadius = 6_371_008.8

    /// 두 점 사이의 지표면 거리(m).
    public func distance(to other: Coordinate) -> Double {
        let p1 = lat * .pi / 180, p2 = other.lat * .pi / 180
        let dp = p2 - p1, dl = (other.lng - lng) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * Self.earthRadius * asin(min(1, h.squareRoot()))
    }

    /// 진행 방향(북쪽 0도, 시계 방향).
    public func bearing(to other: Coordinate) -> Double {
        let p1 = lat * .pi / 180, p2 = other.lat * .pi / 180
        let dl = (other.lng - lng) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }

    /// 방향과 거리만큼 떨어진 점. 수백 m 범위에서만 쓴다.
    public func moved(bearing: Double, meters: Double) -> Coordinate {
        let b = bearing * .pi / 180
        let dLat = meters * cos(b) / Self.earthRadius * 180 / .pi
        let dLng = meters * sin(b) / (Self.earthRadius * cos(lat * .pi / 180)) * 180 / .pi
        return Coordinate(lat: lat + dLat, lng: lng + dLng)
    }
}

/// 경로를 그림으로 바꾸는 계산. 기록 달력의 작은 선과 엽서의 큰 선이 같은 값을 쓴다.
public enum RouteShape {
    public struct Point: Codable, Hashable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    /// 가로세로 비율을 지키며 0...1 정사각형 가운데에 맞춘다. y는 아래로 갈수록 커진다.
    public static func normalized(_ segments: [[Coordinate]]) -> [[Point]] {
        let all = segments.flatMap { $0 }
        guard let first = all.first else { return [] }
        let k = cos(first.lat * .pi / 180)
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for c in all {
            minX = min(minX, c.lng * k); maxX = max(maxX, c.lng * k)
            minY = min(minY, -c.lat); maxY = max(maxY, -c.lat)
        }
        let span = max(maxX - minX, maxY - minY)
        guard span > 0 else { return segments.map { $0.map { _ in Point(x: 0.5, y: 0.5) } } }
        let ox = (1 - (maxX - minX) / span) / 2, oy = (1 - (maxY - minY) / span) / 2
        return segments.map { seg in
            seg.map { Point(x: ($0.lng * k - minX) / span + ox, y: (-$0.lat - minY) / span + oy) }
        }
    }

    /// 모양을 유지하며 점을 줄인다(Douglas–Peucker). tolerance는 m.
    public static func simplified(_ line: [Coordinate], tolerance: Double) -> [Coordinate] {
        guard line.count > 2, tolerance > 0 else { return line }
        let k = cos(line[0].lat * .pi / 180)
        let m = Coordinate.earthRadius * .pi / 180
        let pts = line.map { Point(x: ($0.lng - line[0].lng) * k * m, y: ($0.lat - line[0].lat) * m) }
        var keep = [Bool](repeating: false, count: line.count)
        keep[0] = true
        keep[line.count - 1] = true
        var stack = [(0, line.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b > a + 1 else { continue }
            var far = 0.0, index = a
            for i in (a + 1)..<b {
                let d = distance(pts[i], from: pts[a], to: pts[b])
                if d > far { far = d; index = i }
            }
            if far > tolerance {
                keep[index] = true
                stack.append((a, index))
                stack.append((index, b))
            }
        }
        return zip(line, keep).filter(\.1).map(\.0)
    }

    private static func distance(_ p: Point, from a: Point, to b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = dx * dx + dy * dy
        let t = len == 0 ? 0 : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len))
        let ex = p.x - a.x - t * dx, ey = p.y - a.y - t * dy
        return (ex * ex + ey * ey).squareRoot()
    }
}

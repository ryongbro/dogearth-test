import Foundation

/// 다른 앱에서도 열 수 있는 경로 파일.
public enum GPX {
    public static func document(name: String, segments: [[TrackPoint]]) -> String {
        let f = ISO8601DateFormatter()
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"DogEarth\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n<trk><name>\(escape(name))</name>\n"
        for seg in segments {
            s += "<trkseg>\n"
            for p in seg {
                s += "<trkpt lat=\"\(p.coordinate.lat)\" lon=\"\(p.coordinate.lng)\"><time>\(f.string(from: p.at))</time></trkpt>\n"
            }
            s += "</trkseg>\n"
        }
        return s + "</trk>\n</gpx>\n"
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}

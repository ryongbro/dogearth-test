import Foundation

/// 이름 뒤에 붙는 조사를 받침에 맞게 고른다.
public enum Josa: Sendable {
    case subject, topic, object, with, call, be

    var pair: (closed: String, open: String) {
        switch self {
        case .subject: ("이", "가")
        case .topic: ("은", "는")
        case .object: ("을", "를")
        case .with: ("과", "와")
        case .call: ("아", "야")
        case .be: ("이에요", "예요")
        }
    }
}

extension String {
    public func with(_ josa: Josa) -> String {
        guard let s = unicodeScalars.last(where: { !CharacterSet.whitespaces.contains($0) }) else { return self }
        let closed: Bool = switch s.value {
        case 0xAC00...0xD7A3: (s.value - 0xAC00) % 28 != 0
        // 숫자는 읽는 소리의 받침을 따른다.
        case 0x30...0x39: "013678".unicodeScalars.contains(s)
        // 영문은 l, m, n으로 끝날 때 받침이 있는 것으로 본다.
        default: "lmnLMN".unicodeScalars.contains(s)
        }
        return self + (closed ? josa.pair.closed : josa.pair.open)
    }
}

public enum Format {
    public static func distance(_ meters: Double) -> (value: String, unit: String) {
        // 999.6m가 "1000m"로 보이지 않게 반올림한 값으로 단위를 고른다.
        let m = Int(meters.rounded())
        if m < 1000 { return ("\(m)", "m") }
        return (String(format: "%.2f", meters / 1000), "km")
    }

    public static func distanceText(_ meters: Double) -> String {
        let d = distance(meters)
        return d.value + d.unit
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%02d:%02d", s / 60, s % 60)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let m = Int(max(0, seconds)) / 60
        if m < 1 { return "1분 미만" }
        if m < 60 { return "\(m)분" }
        return m % 60 == 0 ? "\(m / 60)시간" : "\(m / 60)시간 \(m % 60)분"
    }
}

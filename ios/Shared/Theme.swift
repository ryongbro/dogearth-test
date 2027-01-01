import SwiftUI

nonisolated extension Color {
    init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    init(light: String, dark: String) {
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }

    /// 두 색 사이를 섞는다. t는 0...1.
    func mixed(_ other: Color, _ t: Double) -> Color { mix(with: other, by: min(1, max(0, t)), in: .perceptual) }
}

/// 색은 로고의 짙은 소나무색에서 시작한다. 황동색은 목줄 버클에서 가져왔고, 걸은 길과 산책 시작에만 쓴다.
nonisolated enum Theme {
    static let ground = Color(light: "#E7EBE6", dark: "#0F1A17")
    static let surface = Color(light: "#F6F8F5", dark: "#1A2925")
    /// 목록과 입력 화면의 칸.
    static let row = Color(light: "#FFFFFF", dark: "#1A2925")
    static let ink = Color(light: "#1D332C", dark: "#E6EAE4")
    static let muted = Color(light: "#55665F", dark: "#9AABA3")
    static let line = Color(light: "#C9D2CB", dark: "#2C3E38")
    static let trail = Color(light: "#7D5A17", dark: "#D9B15F")
    static let danger = Color(light: "#A03E27", dark: "#E58A72")

    static let pine = Color(hex: "#1D332C")
    static let brass = Color(hex: "#D9B15F")
    static let ivory = Color(hex: "#ECE8E0")
}

extension Font {
    /// 산책 시간처럼 걸으면서 읽는 큰 숫자.
    static func figure(_ size: CGFloat) -> Font { .system(size: size, weight: .light).monospacedDigit() }
}

/// 화면에 하나만 두는 가장 중요한 동작.
struct LeadButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.pine)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Theme.brass, in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(.capsule)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background(Theme.line.opacity(configuration.isPressed ? 0.9 : 0.55), in: .capsule)
            .contentShape(.capsule)
    }
}

/// 글자만 있는 단추. 글자 둘레 44pt까지 눌린다.
struct PlainTextButtonStyle: ButtonStyle {
    var color = Theme.trail
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minWidth: 44, minHeight: 44).contentShape(.rect).foregroundStyle(color).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// 여럿 가운데 고르는 알약 모양 단추.
struct ChoiceButtonStyle: ButtonStyle {
    var isOn: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(isOn ? .semibold : .regular))
            .foregroundStyle(isOn ? Theme.pine : Theme.ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(isOn ? Theme.brass : Theme.surface, in: .capsule)
            .contentShape(.capsule)
    }
}

extension ButtonStyle where Self == PlainTextButtonStyle { static var text: Self { .init() } }
extension ButtonStyle where Self == LeadButtonStyle { static var lead: Self { .init() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: Self { .init() } }

/// 비어 있는 화면. 무엇을 하면 채워지는지 알려 준다.
struct EmptyNote: View {
    var title: String
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}

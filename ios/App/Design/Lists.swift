import SwiftUI

/// 목록과 입력 화면. 시스템 회색 대신 앱의 땅색과 칸색을 쓴다.
struct PineForm<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { Form { Group { content }.listRowBackground(Theme.row) }.pineBackground() }
}

struct PineList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { List { Group { content }.listRowBackground(Theme.row) }.pineBackground() }
}

extension View {
    fileprivate func pineBackground() -> some View { scrollContentBackground(.hidden).background(Theme.ground).groundBars() }

    /// iOS 18의 위아래 막대는 회색이라 땅색으로 맞춘다. iOS 26부터는 유리 막대를 그대로 둔다.
    @ViewBuilder func groundBars() -> some View {
        if #available(iOS 26, *) { self } else { toolbarBackground(Theme.ground, for: .navigationBar, .tabBar) }
    }

    /// 첫 화면의 그림 위에서는 iOS 18의 탭 글자가 묻히므로 막대를 늘 보인다.
    @ViewBuilder func solidTabBar() -> some View {
        if #available(iOS 26, *) { self } else { toolbarBackground(Theme.ground, for: .tabBar).toolbarBackground(.visible, for: .tabBar) }
    }
}

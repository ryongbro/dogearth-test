import AppIntents

/// 시리, 단축어, 동작 버튼에서 바로 산책을 시작한다. 위치를 기록하므로 앱을 앞으로 연다.
nonisolated struct StartWalkIntent: AppIntent {
    static let title: LocalizedStringResource = "산책 시작"
    static let description = IntentDescription("DogEarth를 열고 산책 기록을 바로 시작해요.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        AppModel.current?.startFromOutside()
        return .result()
    }
}

nonisolated struct WalkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWalkIntent(), phrases: ["\(.applicationName) 산책 시작", "\(.applicationName)에서 산책 시작해 줘"], shortTitle: "산책 시작", systemImageName: "figure.walk")
    }
}

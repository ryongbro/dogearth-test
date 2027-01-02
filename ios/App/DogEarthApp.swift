import SwiftData
import SwiftUI

@main struct DogEarthApp: App {
    @State private var model: AppModel

    static let schema = Schema([Dog.self, Walk.self, Photo.self, CareNote.self, SpecialDay.self])

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            _model = State(initialValue: Demo.model())
            return
        }
        #endif
        // iCloud 보관은 애플 개발자 계정에 iCloud 권한을 더한 뒤 .automatic으로 바꾼다. 모델은 그 조건에 맞춰 두었다.
        let config = ModelConfiguration(schema: Self.schema, cloudKitDatabase: .none)
        do { _model = State(initialValue: AppModel(container: try ModelContainer(for: Self.schema, configurations: config))) } catch {
            // 저장소를 못 연 채로 쓰면 새 기록까지 잃는다. 조용히 비우지 않고 멈춘다.
            fatalError("기록 저장소를 열지 못했습니다: \(error)")
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-widgets") { WidgetGallery() } else {
            RootView().overlay(alignment: .top) { if ProcessInfo.processInfo.arguments.contains("-meter") { HangMeter() } }
        }
        #else
        RootView()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .modelContainer(model.container)
                .tint(Theme.trail)
        }
    }
}

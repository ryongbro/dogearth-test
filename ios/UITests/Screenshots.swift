import XCTest

final class Screenshots: XCTestCase {
    @MainActor func testLaunch() {
        let app = XCUIApplication()
        app.launch()
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = "launch"; a.lifetime = .keepAlways; add(a)
    }
}

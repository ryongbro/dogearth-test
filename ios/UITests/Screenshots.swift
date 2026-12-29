import XCTest

/// 주요 화면을 실제로 눌러 보며 그림으로 남긴다.
nonisolated final class Screenshots: XCTestCase {
    @MainActor private func launch(_ args: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"] + args
        app.launch()
        return app
    }

    @MainActor private func shoot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor func testFirstMeeting() {
        let app = launch("-empty")
        XCTAssert(app.buttons["우리 강아지 소개하기"].waitForExistence(timeout: 20))
        shoot("01-welcome")
        app.buttons["우리 강아지 소개하기"].tap()
        let name = app.textFields["dog-name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Whisky\n")
        shoot("02-dog-editor")
        app.buttons["dog-save"].tap()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 5))
        sleep(2)
        shoot("03-first-day")
    }

    @MainActor func testWalkAndTabs() {
        let app = launch()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        sleep(2)
        shoot("10-place")
        for (i, tab) in ["기록", "강아지", "친구"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(3)
            shoot("1\(i + 1)-tab")
        }
        app.tabBars.buttons["산책"].tap()
        app.buttons["start-walk"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssert(app.buttons["end-walk"].waitForExistence(timeout: 10))
        sleep(8)
        shoot("20-walking")
        app.buttons["end-walk"].tap()
        app.buttons["산책 끝내기"].firstMatch.tap()
        XCTAssert(app.buttons["keep-postcard"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("21-postcard")
        app.buttons["keep-postcard"].tap()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 10))
        shoot("22-after-walk")
    }
}

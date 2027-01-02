import CoreLocation
import XCTest

/// 주요 화면을 실제로 눌러 보며 그림으로 남긴다.
nonisolated final class Screenshots: XCTestCase {
    @MainActor private func launch(_ args: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // 실행기의 시각과 상관없이 밝은 때와 밤을 골라 찍는다.
        app.launchEnvironment["TZ"] = Self.zone(hour: args.contains("-night") ? 21 : 15)
        app.launchArguments = ["-demo", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR"] + args
        app.launch()
        return app
    }

    private static func zone(hour: Int) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let shift = (hour - utc.component(.hour, from: .now) + 36) % 24 - 12
        // Etc/GMT는 부호가 반대다.
        return shift == 0 ? "Etc/GMT" : "Etc/GMT\(shift > 0 ? "-" : "+")\(abs(shift))"
    }

    /// 서울숲 둘레를 걷는다.
    @MainActor private func stroll(_ steps: Range<Int>) {
        for i in steps {
            let a = Double(i) / 14 * 2 * .pi
            let at = CLLocationCoordinate2D(latitude: 37.5444 + 0.00028 * sin(a) * (1 + 0.3 * cos(2 * a)), longitude: 127.0374 + 0.0004 * cos(a))
            XCUIDevice.shared.location = XCUILocation(location: CLLocation(coordinate: at, altitude: 20, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: .now))
            sleep(4)
        }
    }

    @MainActor private func shoot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        // 작은 아이폰에서 찍은 것은 이름으로 구분한다.
        a.name = name + (ProcessInfo.processInfo.environment["SHOT_SUFFIX"] ?? "")
        a.lifetime = .keepAlways
        add(a)
    }

    @MainActor func testFirstMeeting() {
        let app = launch("-empty")
        XCTAssert(app.buttons["우리 강아지 소개하기"].waitForExistence(timeout: 20))
        sleep(6)
        shoot("01-welcome")
        app.buttons["우리 강아지 소개하기"].tap()
        let name = app.textFields["dog-name"]
        XCTAssert(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Whisky\n")
        shoot("02-dog-editor")
        app.buttons["dog-save"].tap()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 5))
        sleep(6)
        shoot("03-first-day")
        for (i, tab) in ["기록", "강아지", "친구"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(3)
            shoot("0\(i + 4)-first-tab")
        }
        app.tabBars.buttons["산책"].tap()
        stroll(0..<1)
        app.buttons["start-walk"].tap()
        sleep(2)
        shoot("07-first-permission")
        allowLocation()
        XCTAssert(app.buttons["end-walk"].waitForExistence(timeout: 10))
        stroll(1..<6)
        app.buttons["end-walk"].tap()
        app.buttons["산책 끝내기"].firstMatch.tap()
        XCTAssert(app.buttons["keep-postcard"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("08-first-postcard")
        app.buttons["keep-postcard"].tap()
        sleep(2)
        shoot("09-first-reminder")
        app.buttons["괜찮아요"].firstMatch.tap()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 5), "거절해도 첫 화면으로 돌아와야 한다")
    }

    @MainActor func testWalkAndTabs() {
        let app = launch()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        sleep(10)
        shoot("10-place")
        for (i, tab) in ["기록", "강아지", "친구"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(8)
            shoot("1\(i + 1)-tab")
            if tab == "강아지" {
                app.swipeUp()
                sleep(2)
                shoot("14-dog-more")
            }
        }
        app.tabBars.buttons["산책"].tap()
        stroll(0..<1)
        app.buttons["start-walk"].tap()
        allowLocation()
        XCTAssert(app.buttons["end-walk"].waitForExistence(timeout: 10))
        stroll(0..<13)
        shoot("20-walking")
        app.buttons["end-walk"].tap()
        app.buttons["산책 끝내기"].firstMatch.tap()
        XCTAssert(app.buttons["keep-postcard"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("21-postcard")
        app.swipeUp()
        app.buttons["보리"].firstMatch.tap()
        sleep(1)
        app.swipeDown()
        XCTAssert(app.staticTexts["위스키와 보리"].firstMatch.waitForExistence(timeout: 5) || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "위스키와 보리")).firstMatch.exists)
        shoot("23-with-friend")
        app.buttons["keep-postcard"].tap()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 10))
        sleep(4)
        shoot("22-after-walk")
    }

    @MainActor private func allowLocation() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    @MainActor func testDetailsAndSharing() {
        stroll(0..<1)
        let app = launch()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        app.tabBars.buttons["친구"].tap()
        app.buttons["내 초대 보여 주기"].tap()
        XCTAssert(app.images["내 초대 QR"].waitForExistence(timeout: 30))
        shoot("40-invite")
        app.buttons["닫기"].firstMatch.tap()
        app.tabBars.buttons["기록"].tap()
        let past = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "에 걸은 길 보기")).firstMatch
        if past.waitForExistence(timeout: 3) {
            shoot("46-new-month")
            past.tap()
            sleep(3)
            shoot("47-past-poster")
            app.buttons["닫기"].firstMatch.tap()
        }
        // 예시 산책은 어제까지라 매달 1일에는 이 달이 비어 있다.
        if !app.buttons["한 장으로 모아 보기"].waitForExistence(timeout: 5) { app.buttons["이전 달"].tap() }
        app.buttons["한 장으로 모아 보기"].tap()
        sleep(3)
        shoot("45-month-poster")
        app.buttons["닫기"].firstMatch.tap()
        app.buttons["사진"].firstMatch.tap()
        sleep(3)
        shoot("44-album")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", 산책 1번")).allElementsBoundByIndex.last?.tap()
        app.scrollViews.firstMatch.swipeUp()
        sleep(1)
        shoot("41-day")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "km, ")).firstMatch.tap()
        sleep(6)
        shoot("42-walk-detail")
        app.tabBars.buttons["산책"].tap()
        app.buttons["start-walk"].tap()
        allowLocation()
        let share = app.buttons["위치 공유"]
        XCTAssert(share.waitForExistence(timeout: 10))
        share.tap()
        sleep(3)
        shoot("43-share-consent")
    }

    @MainActor func testNightAndTools() {
        let app = launch("-night")
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        sleep(10)
        shoot("30-night")
        app.buttons["다른 선택"].tap()
        app.buttons["이거 먹어도 돼요?"].tap()
        sleep(3)
        shoot("31-food")
        app.terminate()
        let rainy = launch("-rain")
        XCTAssert(rainy.buttons["설정"].waitForExistence(timeout: 20))
        sleep(10)
        shoot("32-rain")
        rainy.buttons["설정"].tap()
        sleep(3)
        shoot("33-settings")
        rainy.terminate()
        let snowy = launch("-snow")
        XCTAssert(snowy.buttons["설정"].waitForExistence(timeout: 20))
        sleep(10)
        shoot("34-snow")
        snowy.terminate()
        let quiet = launch("-farewell")
        XCTAssert(quiet.buttons["함께한 날 보기"].waitForExistence(timeout: 20))
        XCTAssertFalse(quiet.buttons["산책 시작"].exists)
        sleep(6)
        shoot("35-farewell")
        quiet.terminate()
        _ = launch("-widgets")
        sleep(12)
        shoot("60-widgets")
    }

    /// 글자를 크게 쓰는 사람의 화면과, 애플의 자동 접근성 검사.
    @MainActor func testLargeTextAndAccessibility() throws {
        let app = launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        sleep(6)
        shoot("50-large-place")
        for (i, tab) in ["기록", "강아지", "친구"].enumerated() {
            app.tabBars.buttons[tab].tap()
            sleep(4)
            shoot("5\(i + 1)-large-tab")
        }
        app.terminate()
        let normal = launch()
        XCTAssert(normal.buttons["start-walk"].waitForExistence(timeout: 20))
        sleep(4)
        var found: [String] = []
        for tab in ["산책", "기록", "강아지", "친구"] {
            normal.tabBars.buttons[tab].tap()
            sleep(3)
            // 지도 속 글자처럼 고칠 수 없는 것도 잡히므로 목록으로 남기고 사람이 고른다.
            try normal.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped, .dynamicType]) { issue in
                found.append("\(tab) | \(issue.compactDescription) | \(issue.element?.label ?? "-") | \(issue.element?.frame ?? .zero)")
                return true
            }
        }
        let list = XCTAttachment(string: found.joined(separator: "\n"))
        list.name = "audit"
        list.lifetime = .keepAlways
        add(list)
    }

    /// 앱이 갑자기 꺼져도 산책이 이어지고, 오래전에 끊긴 산책은 물어보고 저장한다.
    @MainActor func testWalkSurvivesQuitting() {
        stroll(0..<1)
        let app = launch()
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        app.buttons["start-walk"].tap()
        allowLocation()
        XCTAssert(app.buttons["end-walk"].waitForExistence(timeout: 10))
        stroll(0..<5)
        app.terminate()
        let again = launch("-keep")
        XCTAssert(again.buttons["end-walk"].waitForExistence(timeout: 20), "다시 켜면 산책 중이어야 한다")
        sleep(3)
        shoot("70-resumed")
        again.buttons["end-walk"].tap()
        again.buttons["산책 끝내기"].firstMatch.tap()
        XCTAssert(again.buttons["keep-postcard"].waitForExistence(timeout: 10))
        again.terminate()

        let stale = launch("-stale")
        XCTAssert(stale.staticTexts["끝나지 않은 산책이 있어요"].waitForExistence(timeout: 20))
        shoot("71-stale")
        stale.buttons["나중에"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(stale.staticTexts["끝나지 않은 산책이 있어요"].exists)
        XCUIDevice.shared.press(.home)
        sleep(2)
        stale.activate()
        XCTAssert(stale.staticTexts["끝나지 않은 산책이 있어요"].waitForExistence(timeout: 10), "돌아오면 다시 물어야 한다")
        stale.buttons["여기까지 저장"].firstMatch.tap()
        XCTAssert(stale.buttons["keep-postcard"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("72-stale-postcard")
    }

    /// 저장 공간이 모자라 산책을 저장하지 못해도 잃지 않고, 다시 저장할 수 있다.
    @MainActor func testWalkSurvivesFullDisk() {
        stroll(0..<1)
        let app = launch("-full-disk")
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        app.buttons["start-walk"].tap()
        allowLocation()
        XCTAssert(app.buttons["end-walk"].waitForExistence(timeout: 10))
        stroll(1..<5)
        app.buttons["end-walk"].tap()
        sleep(1)
        shoot("77-end-walk")
        app.buttons["산책 끝내기"].firstMatch.tap()
        let ask = app.staticTexts["아직 저장하지 못한 산책이 있어요"]
        XCTAssert(ask.waitForExistence(timeout: 10))
        shoot("75-not-saved")
        app.buttons["다시 저장"].firstMatch.tap()
        sleep(2)
        XCTAssert(ask.waitForExistence(timeout: 10), "또 실패하면 다시 물어야 한다")
        app.buttons["다시 저장"].firstMatch.tap()
        XCTAssert(app.buttons["keep-postcard"].waitForExistence(timeout: 10))
        sleep(1)
        shoot("76-saved-again")
    }

    /// 앱이 꺼졌다 켜져도 켜 둔 공유는 이어지고, 끈 공유는 그 말이 서버에 닿지 않아도 되살아나지 않는다.
    @MainActor func testStoppedSharingStaysOff() {
        stroll(0..<1)
        var app = launch("-stop-lost")
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        app.buttons["start-walk"].tap()
        allowLocation()
        XCTAssert(app.buttons["위치 공유"].waitForExistence(timeout: 10))
        app.buttons["위치 공유"].tap()
        let friend = app.switches["보리네"].firstMatch
        XCTAssert(friend.waitForExistence(timeout: 10))
        friend.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        shoot("73-share-chooser")
        app.buttons["공유 시작"].tap()
        XCTAssert(app.buttons["공유 중"].waitForExistence(timeout: 10))
        app.terminate()

        app = launch("-stop-lost", "-keep")
        XCTAssert(app.buttons["공유 중"].waitForExistence(timeout: 20), "켜 둔 공유는 이어져야 한다")
        app.buttons["공유 중"].tap()
        app.buttons["지금 끄기"].tap()
        XCTAssert(app.buttons["위치 공유"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(5)
        XCTAssertFalse(app.buttons["공유 중"].exists, "앱으로 돌아와도 꺼져 있어야 한다")
        app.terminate()

        app = launch("-stop-lost", "-keep")
        XCTAssert(app.buttons["위치 공유"].waitForExistence(timeout: 20))
        sleep(5)
        XCTAssertFalse(app.buttons["공유 중"].exists, "다시 켜도 꺼져 있어야 한다")
        shoot("74-sharing-stays-off")
        app.terminate()
    }

    @MainActor func testTwoDogs() {
        stroll(0..<4)
        let app = launch("-two")
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 20))
        app.buttons["다른 선택"].tap()
        sleep(1)
        shoot("90-two-choose")
        app.buttons["두부"].firstMatch.tap()
        sleep(4)
        shoot("91-two-place")
        app.tabBars.buttons["강아지"].tap()
        XCTAssert(app.buttons["강아지 고르기"].waitForExistence(timeout: 10))
        app.buttons["강아지 고르기"].tap()
        app.buttons["두부"].firstMatch.tap()
        XCTAssert(app.staticTexts["두부"].firstMatch.waitForExistence(timeout: 5))
        sleep(4)
        shoot("92-second-dog")
        let add = app.buttons["건강 메모 더하기"]
        for _ in 0..<4 where !add.isHittable { app.swipeUp() }
        add.tap()
        let kg = app.textFields["0.0"]
        XCTAssert(kg.waitForExistence(timeout: 5))
        kg.tap()
        kg.typeText("3.2")
        app.buttons["저장"].tap()
        XCTAssert(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "3.2kg")).firstMatch.waitForExistence(timeout: 5), "둘째의 몸무게는 둘째에게 적혀야 한다")
        shoot("93-second-weight")
        app.tabBars.buttons["산책"].tap()
        app.buttons["start-walk"].tap()
        allowLocation()
        stroll(4..<10)
        sleep(2)
        shoot("94-two-walking")
        app.buttons["끝내기"].firstMatch.tap()
        let end = app.buttons["산책 끝내기"].firstMatch
        if end.waitForExistence(timeout: 3) { end.tap() }
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "위스키", "두부")).firstMatch.waitForExistence(timeout: 10), "엽서에는 함께 걸은 둘의 이름이 있어야 한다")
        shoot("95-two-postcard")
    }

    /// 산책 1,000번이 쌓인 뒤에도 화면이 멈칫하지 않는지 잰다.
    @MainActor func testThreeYearsOfWalks() {
        var lines: [String] = []
        // 기록이 적을 때도 같이 재야 기록 수 때문에 느린 것인지 알 수 있다.
        measure("적을 때", launch("-meter"), &lines)
        launch("-heavy", "-meter").terminate()
        measure("3년 치", launch("-heavy", "-meter", "-keep"), &lines)
        let list = XCTAttachment(string: lines.joined(separator: "\n"))
        list.name = "speed"
        list.lifetime = .keepAlways
        add(list)
    }

    @MainActor private func measure(_ name: String, _ app: XCUIApplication, _ lines: inout [String]) {
        let began = Date.now
        XCTAssert(app.buttons["start-walk"].waitForExistence(timeout: 60))
        lines.append("\(name) 첫 화면까지 \(Int(Date.now.timeIntervalSince(began) * 1000))ms")
        let hang = app.buttons["hang"]
        func note(_ what: String) {
            sleep(3)
            hang.tap()
            lines.append("\(name) \(what) \(hang.label)ms")
        }
        note("첫 화면")
        for tab in ["기록", "강아지", "친구", "산책", "기록"] {
            app.tabBars.buttons[tab].tap()
            note(tab)
        }
        app.buttons["이전 달"].tap()
        note("이전 달")
        app.buttons["한 장으로 모아 보기"].tap()
        sleep(2)
        app.buttons["한 해"].tap()
        sleep(4)
        if name == "3년 치" { shoot("80-year-poster") }
        app.buttons["닫기"].firstMatch.tap()
        note("한 해 포스터")
        app.terminate()
    }
}

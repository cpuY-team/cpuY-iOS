import XCTest

final class CPUYSmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDeviceEntries() {
        let cases = [
            ("iPhone 18 Pro Max", "A20 Pro", "6.9-inch OLED, 120Hz ProMotion"),
            ("iPhone Duo", "A20 Pro", "7.6-inch folding OLED and 5.4-inch outer OLED, up to 120Hz"),
            ("iPad mini (A20 Pro)", "A20 Pro", "8.5-inch Super Retina XDR OLED")
        ]
        for (name, chip, display) in cases {
            let app = XCUIApplication()
            app.launch()
            app.tabBars.buttons["More"].tap()
            app.staticTexts["Device Encyclopedia"].tap()
            XCTAssertTrue(app.navigationBars["Encyclopedia"].waitForExistence(timeout: 10))
            let search = app.searchFields.firstMatch
            if !search.isHittable { app.swipeDown() }
            if !search.exists && app.buttons["Search"].firstMatch.isHittable {
                app.buttons["Search"].firstMatch.tap()
            }
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText(name)
            let result = app.staticTexts[name]
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            result.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts[chip].exists)
            let displayValue = app.staticTexts[display]
            scrollTo(displayValue, in: app)
            XCTAssertTrue(displayValue.isHittable)
            screenshot(name)
            app.terminate()
        }
    }

    func testDiagnosticRecordingHistoryAndComparison() {
        let app = XCUIApplication()
        app.launch()
        openDiagnostics(in: app)
        let start = app.buttons["Start 60-Second Diagnostic"]
        let recording = app.staticTexts["Recording…"]
        let cpu = app.switches["Include CPU test"]

        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(recording.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Live Readings"].waitForExistence(timeout: 5))
        screenshot("diagnostic-recording")
        XCTAssertTrue(start.waitForExistence(timeout: 75))
        XCTAssertFalse(app.staticTexts["Completed diagnostics appear here."].exists)

        cpu.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let cpuEnabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: cpu)
        XCTAssertEqual(XCTWaiter.wait(for: [cpuEnabled], timeout: 5), .completed)
        start.tap()
        XCTAssertTrue(recording.waitForExistence(timeout: 5))
        XCTAssertTrue(start.waitForExistence(timeout: 75))

        app.terminate()
        app.launch()
        openDiagnostics(in: app)
        let compare = app.staticTexts["Compare Selected Sessions"].firstMatch
        let rows = app.buttons.matching(identifier: "diagnosticComparisonSession")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, 2)
        for index in 0..<2 {
            let row = rows.element(boundBy: index)
            scrollTo(row, in: app)
            XCTAssertTrue(row.isHittable)
            row.tap()
        }
        scrollTo(compare, in: app)
        XCTAssertTrue(compare.isHittable)
        compare.tap()
        XCTAssertTrue(app.navigationBars["Comparison"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["RAM"].exists || app.staticTexts["RAM"].exists)
        screenshot("diagnostic-comparison")
        let summary = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Peak Used RAM")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10), app.debugDescription)
        let cpuResult = app.descendants(matching: .any).matching(
            NSPredicate(format: "label ENDSWITH %@ OR value ENDSWITH %@", " ms", " ms")
        ).firstMatch
        XCTAssertTrue(cpuResult.waitForExistence(timeout: 10), app.debugDescription)
    }

    func testLeavingDiagnosticsExplainsStoppedRecording() {
        let app = XCUIApplication()
        app.launch()
        openDiagnostics(in: app)
        let start = app.buttons["Start 60-Second Diagnostic"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(app.staticTexts["Recording…"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Info"].tap()
        XCTAssertTrue(app.navigationBars["Info"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Performance"].tap()
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Recording stopped because")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(start.exists)
    }

    func testAskOpensOrExplainsWhyUnavailable() {
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.staticTexts["Ask cpuY"].tap()
        XCTAssertTrue(app.navigationBars["Ask cpuY"].waitForExistence(timeout: 10))
        let ready = app.descendants(matching: .any)["askField"].firstMatch
        let unavailable = app.staticTexts["Ask cpuY Unavailable"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5) || unavailable.waitForExistence(timeout: 5), app.debugDescription)
        screenshot("ask-cpuy")
    }

    func testPinnedLiveActivityStartsAndSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launch()
        openLiveActivitySettings(in: app)
        let pin = app.switches["Keep Pinned to Dynamic Island"]
        let active = app.staticTexts["Active"]
        XCTAssertTrue(pin.waitForExistence(timeout: 10))
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(active.waitForExistence(timeout: 10), app.debugDescription)
        screenshot("live-activity-settings")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        screenshot("live-activity-home-screen")

        app.launch()
        openLiveActivitySettings(in: app)
        XCTAssertTrue(active.waitForExistence(timeout: 10), app.debugDescription)
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.staticTexts["Waiting"].waitForExistence(timeout: 10), app.debugDescription)
    }

    private func openLiveActivitySettings(in app: XCUIApplication) {
        app.tabBars.buttons["More"].tap()
        let entry = app.staticTexts["Live Activity"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Live Activity"].waitForExistence(timeout: 5))
    }

    private func openDiagnostics(in app: XCUIApplication) {
        app.tabBars.buttons["Performance"].tap()
        let entry = app.staticTexts["Performance Diagnostics"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        scrollTo(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 5))
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.isHittable { return }
            app.swipeUp()
        }
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

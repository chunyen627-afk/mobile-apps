import XCTest

/// 模擬器 UI 測試：用示範資料啟動（不啟動藍牙、不要權限），檢查畫面並存截圖。
final class WatchLinkUITests: XCTestCase {

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDemo"]
        app.launch()
        return app
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func visibleTexts(_ app: XCUIApplication) -> String {
        app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " | ")
    }

    func testMainScreenShowsDemoWeatherAndEvents() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["手錶連結"].waitForExistence(timeout: 15))
        shot("01-main")
        app.buttons["天氣與行事曆"].tap()
        // LabeledContent 會把標籤與內容合併成「現在、陣雨 22°C」，所以用包含比對
        let weather = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "陣雨 22°C")).firstMatch
        XCTAssertTrue(weather.exists, "畫面文字：\(visibleTexts(app))")
        XCTAssertTrue(app.staticTexts["示範行程：週會"].exists, "畫面文字：\(visibleTexts(app))")
    }

    func testNavigationCanBeOpenedWithoutAKey() {
        let app = launch()
        let navigation = app.buttons["導航"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        navigation.tap()
        XCTAssertTrue(app.textFields["搜尋目的地"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["打開手錶 Google 地圖"].exists)
    }

    func testScrollToHelpSection() {
        let app = launch()
        XCTAssertTrue(app.navigationBars["手錶連結"].waitForExistence(timeout: 15))
        app.buttons["天氣與行事曆"].tap()
        app.swipeUp()
        shot("02-bottom")
        XCTAssertTrue(app.staticTexts["示範行程：晚餐"].exists || app.staticTexts["說明"].exists || app.staticTexts["說明".uppercased()].exists,
                      "畫面文字：\(visibleTexts(app))")
    }
}

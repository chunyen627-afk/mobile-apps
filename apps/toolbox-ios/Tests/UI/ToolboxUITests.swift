import UIKit
import XCTest

// Drives the toolbox on a simulator: every tool is reachable from the tab bar, each keeps its own
// screen while another is in use, and the last tool opens again after a relaunch. The album runs
// on its built-in simulator fixtures (LIGHTBOX_UI_TEST), the miner on its offline demo and the
// desk remote against the fake helper that scripts/build.sh serves on the Mac's loopback, so no
// real PC or device is involved. Each screen is kept as a screenshot.
final class ToolboxUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchEnvironment["LIGHTBOX_UI_TEST"] = "1"
        // -resumeLive NO: the miner starts in its demo even when an earlier test on this simulator
        // (the iPad layout shots) left it reading a live source.
        app.launchArguments = ["-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW", "-resumeLive", "NO"]
    }

    /// Every failure keeps the screen it happened on ("fail-L<line>" in the screenshots).
    override func record(_ issue: XCTIssue) {
        var issue = issue
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "fail-L\(issue.sourceCodeContext.location?.lineNumber ?? 0)"
        shot.lifetime = .keepAlways
        issue.add(shot)
        super.record(issue)
    }

    override func tearDownWithError() throws {
        // A crash during the test shows up here as "not running", reported as such rather than
        // as XCUITest's opaque "Failed to terminate" (run 40330467762, test01).
        switch app.state {
        case .runningForeground, .runningBackground, .runningBackgroundSuspended:
            app.terminate()
        default:
            XCTFail("the app was no longer running at the end of the test (state \(app.state.rawValue)); it may have crashed")
        }
    }

    private var albumTab: XCUIElement { tab("相簿") }
    private var minerTab: XCUIElement { tab("礦機狀態") }
    private var deskTab: XCUIElement { tab("桌面遙控") }

    /// A tool's tab: in the tab bar at the bottom on an iPhone; on an iPad (iPadOS 18 and later) the
    /// tabs float at the top and are not a tab bar to XCUITest, so they are found by their label.
    private func tab(_ name: String) -> XCUIElement {
        if UIDevice.current.userInterfaceIdiom != .pad {
            return app.tabBars.buttons[name]
        }
        return app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }
    private var albumStart: XCUIElement { app.buttons["開始播放"] }
    // firstMatch: the iPad shows the banner in both the sidebar and the detail column.
    private var minerBanner: XCUIElement { app.descendants(matching: .any).matching(identifier: "mode-banner").firstMatch }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func test01OpensOnTheAlbumWithBothTools() throws {
        app.launch()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 60), "album did not open first")
        XCTAssertTrue(albumTab.exists && minerTab.exists && deskTab.exists && thermoTab.exists && tab("手錶連結").exists, "missing toolbox tab")
        XCTAssertTrue(albumTab.isSelected, "album tab not selected")
        snapshot("01-toolbox-album")
    }

    func testWatchLinkOpensNavigationAndReturnsToAlbum() {
        app.launchArguments.append("-uiTestDemo")
        app.launch()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 60))
        tab("手錶連結").tap()
        let navigation = app.buttons["導航"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 10))
        navigation.tap()
        XCTAssertTrue(app.buttons["打開手錶 Google 地圖"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["搜尋目的地"].exists)
        snapshot("11-toolbox-watch-navigation")
        albumTab.tap()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 10))
    }

    func testWatchDashboardShowsDeviceActivityAndWeather() {
        app.launchArguments.append("-uiTestDemo")
        app.launch()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 60))
        tab("手錶連結").tap()
        let battery = element("watch-battery")
        XCTAssertTrue(battery.waitForExistence(timeout: 15) && battery.label.contains("76%"))
        snapshot("09-toolbox-watch-dashboard")
        element("watch-gallery").tap()
        snapshot("gallery-library")
        element("gallery-tour0").tap()
        XCTAssertTrue(app.buttons["左上外圈"].waitForExistence(timeout:10))
        app.buttons["左上外圈"].tap()
        app.buttons["手錶電量"].firstMatch.tap()
        snapshot("gallery-editor")
        if !app.switches["自動啟動流暢版"].exists { app.swipeUp() }
        XCTAssertTrue(app.switches["自動啟動流暢版"].exists)
        for _ in 0..<3 where !app.sliders["走時聲音量"].isHittable { app.swipeUp() }
        let volume = app.sliders["走時聲音量"]
        XCTAssertTrue(volume.isHittable)
        volume.adjust(toNormalizedSliderPosition: 0.35)
        let chosen = volume.value as? String
        XCTAssertNotNil(chosen)
        app.navigationBars.buttons.firstMatch.tap()
        element("gallery-tour1").tap()
        for _ in 0..<4 where !volume.isHittable { app.swipeUp() }
        XCTAssertNotEqual(volume.value as? String, chosen)
        app.navigationBars.buttons.firstMatch.tap()
        element("gallery-tour0").tap()
        for _ in 0..<4 where !volume.isHittable { app.swipeUp() }
        XCTAssertEqual(volume.value as? String, chosen)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        if !app.buttons["健康與運動"].isHittable { app.swipeUp() }
        app.buttons["健康與運動"].tap()
        let steps = element("watch-steps")
        XCTAssertTrue(steps.waitForExistence(timeout:10) && steps.label.replacingOccurrences(of:",",with:"").contains("5230"))
        snapshot("10-toolbox-watch-dashboard-lower")

    }

    func testPhotoFaceEditorRemembersSecondsWhenReenabled() throws {
        app.launchArguments.append("-uiTestDemo")
        app.launch()
        tab("手錶連結").tap()
        element("watch-gallery").tap()
        let photo = element("gallery-photo")
        for _ in 0..<5 where !photo.isHittable { app.swipeUp() }
        XCTAssertTrue(photo.isHittable)
        photo.tap()
        let edit = app.buttons["photo-layout-editor"]
        for _ in 0..<3 where !edit.isHittable { app.swipeUp() }
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.tap()
        let corner = app.buttons["左上外圈"].firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 10))
        corner.tap()
        app.buttons["手錶電量"].firstMatch.tap()
        XCTAssertTrue(poll(timeout: 8) { corner.value as? String == "手錶電量" })
        let visible = app.buttons["photo-seconds-visible"]
        let hidden = app.buttons["photo-seconds-hidden"]
        for _ in 0..<4 where !visible.isHittable && !hidden.isHittable { app.swipeUp() }
        let wasVisible = visible.exists
        let before = wasVisible ? visible : hidden
        let after = wasVisible ? hidden : visible
        XCTAssertTrue(before.isHittable)
        before.tap()
        XCTAssertTrue(after.waitForExistence(timeout: 10), "Seconds did not change after tapping the display setting")
        app.buttons["完成"].tap()
        let standard = app.buttons["photo-layout-default"]
        XCTAssertTrue(standard.waitForExistence(timeout: 10))
        standard.tap()
        XCTAssertTrue(poll(timeout: 8) { !standard.exists })
        edit.tap()
        XCTAssertTrue(corner.waitForExistence(timeout: 10))
        XCTAssertEqual(corner.value as? String, "手錶電量")
        for _ in 0..<4 where !after.isHittable { app.swipeUp() }
        XCTAssertTrue(after.isHittable, "Seconds changed after restoring the saved layout")
    }

    func testWatchUpdaterRequiresPairingAndSignedFiles() {
        app.launchArguments.append("-uiTestDemo")
        app.launch()
        tab("手錶連結").tap()
        let tools = app.buttons["手錶工具"].firstMatch
        for _ in 0..<4 where !tools.isHittable { app.swipeUp() }
        tools.tap()
        let update = app.buttons["更新手錶"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout: 5))
        update.tap()
        XCTAssertTrue(app.navigationBars["更新手錶"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["配對這支手錶"].isEnabled)
        XCTAssertFalse(app.buttons["讀取手錶版本"].isEnabled)
        XCTAssertTrue(app.buttons["從「檔案」匯入已簽署 APK"].exists)
    }

    func testWatchHubSettingsAndPower() throws {
        app.launchArguments.append("-uiTestDemo")
        app.launch()
        tab("手錶連結").tap()
        let alerts = app.buttons["通知與來電"].firstMatch
        XCTAssertTrue(alerts.waitForExistence(timeout:15))
        if !alerts.isHittable { app.swipeUp() }
        alerts.tap()
        XCTAssertTrue(app.navigationBars["通知與來電"].waitForExistence(timeout:5))
        let custom = app.switches["custom-line"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout:5))
        func flip(_ toggle: XCUIElement) {
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            // The switch sits at the row's trailing edge: 28 pt in from the right hits it on an
            // iPhone and on an iPad, whose wider row put 91% of its width left of the switch
            // (iPad mini run 47095160649: the custom alert never turned on).
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -28, dy: 0)).tap()
        }
        for _ in 0..<2 {
            flip(custom)
            let receive = app.switches["receive-line"].firstMatch
            XCTAssertTrue(receive.waitForExistence(timeout:3))
            flip(receive)
            XCTAssertFalse(app.switches["vibrate-line"].exists)
            flip(receive)
            flip(app.switches["vibrate-line"].firstMatch)
            flip(custom)
            XCTAssertFalse(receive.exists)
        }
        snapshot("watch-alerts")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["電量"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["電量與續航"].waitForExistence(timeout:5))
    }

    func test02SwitchingKeepsEachToolsScreen() throws {
        app.launch()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 60), "album did not open first")
        minerTab.tap()
        XCTAssertTrue(minerBanner.waitForExistence(timeout: 10), "miner tab shows no mode banner")
        XCTAssertTrue(minerBanner.label.contains("示範模式"), "miner should start in its offline demo: \(minerBanner.label)")
        let row = app.descendants(matching: .any)["machine-demo-rig-a"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "miner demo rows missing")
        snapshot("02-toolbox-miner")
        // The miner's detail screen opens inside its tab and back still works.
        row.tap()
        XCTAssertTrue(app.navigationBars["詳情（示範）"].waitForExistence(timeout: 10), "miner detail did not open in the tab")
        snapshot("03-toolbox-miner-detail")
        albumTab.tap()
        XCTAssertTrue(albumStart.waitForExistence(timeout: 10), "album screen lost after switching")
        minerTab.tap()
        XCTAssertTrue(app.navigationBars["詳情（示範）"].waitForExistence(timeout: 10), "miner tab did not keep its screen")
        // On an iPad the list stays beside the detail: there is no back.
        guard UIDevice.current.userInterfaceIdiom != .pad else {
            XCTAssertTrue(row.exists, "the machine list is not beside the detail")
            return
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "back from the miner detail did not return to the list")
    }

    func test03ReopensTheLastTool() throws {
        // Without the album fixtures the stored choice decides, as on the phone.
        app.launchEnvironment["LIGHTBOX_UI_TEST"] = nil
        app.launch()
        XCTAssertTrue(minerTab.waitForExistence(timeout: 30), "tab bar missing")
        minerTab.tap()
        XCTAssertTrue(minerBanner.waitForExistence(timeout: 10), "miner tab shows no mode banner")
        app.terminate()
        app.launch()
        XCTAssertTrue(minerBanner.waitForExistence(timeout: 30), "the last tool (miner) did not open again")
        XCTAssertTrue(minerTab.isSelected, "miner tab not selected after relaunch")
        snapshot("04-toolbox-reopened-miner")
        albumTab.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(albumTab.waitForExistence(timeout: 30) && albumTab.isSelected, "the album was not reopened")
    }

    func test04TestHarnessCanChooseTheTool() throws {
        app.launchEnvironment["TOOLBOX_TOOL"] = "miner"
        app.launch()
        XCTAssertTrue(minerBanner.waitForExistence(timeout: 30), "TOOLBOX_TOOL=miner did not open the miner")
        XCTAssertTrue(minerTab.isSelected, "miner tab not selected")
    }

    /// The desk remote in its tab, talking to the fake helper: its PC list, PC page and a
    /// conversation open inside the tab, the input bar sits above the tab bar, and the tab keeps
    /// its screen while the album is in use. Its own 41 UI tests also run here (DeskRemoteUITests).
    func test05DeskRemoteInItsTab() throws {
        let environment = ProcessInfo.processInfo.environment
        func setting(_ key: String) throws -> String {
            try XCTUnwrap(environment[key], "\(key) not set: run through scripts/build.sh, which serves the desk remote's fake helper")
        }
        let host = try setting("DESK_HELPER_HOST"), port = try setting("DESK_HELPER_PORT"), token = try setting("DESK_HELPER_TOKEN")
        let preset = "示範電腦|\(host)|\(port)|\(token)"
        // As on the phone: no album fixtures; the desk remote's own test mode keeps its secrets in memory.
        app.launchEnvironment["LIGHTBOX_UI_TEST"] = nil
        app.launchEnvironment["DESK_UI_TEST"] = "1"
        app.launchEnvironment["DESK_UI_PC"] = preset
        app.launch()
        let row = element("pc-row-示範電腦")
        XCTAssertTrue(row.waitForExistence(timeout: 30), "DESK_UI_TEST=1 did not open the desk remote with its preset PC")
        XCTAssertTrue(deskTab.isSelected, "desk remote tab not selected")
        XCTAssertTrue(poll(timeout: 20) { row.label.contains("連線正常") }, "the fake helper was not reached: \(row.label)")
        snapshot("05-toolbox-desk")
        row.tap()
        let presence = element("pc-presence")
        XCTAssertTrue(presence.waitForExistence(timeout: 15), "the PC page did not open in the tab")
        let claude = element("app-row-claude")
        XCTAssertTrue(claude.waitForExistence(timeout: 10), "Claude row missing")
        claude.tap()
        let session = element("session-row-local_11111111-1111-4111-8111-111111111111")
        XCTAssertTrue(session.waitForExistence(timeout: 15), "conversation list did not open in the tab")
        snapshot("06-toolbox-desk-sessions")
        session.tap()
        let input = element("chat-input")
        XCTAssertTrue(input.waitForExistence(timeout: 15), "the conversation did not open in the tab")
        if UIDevice.current.userInterfaceIdiom == .pad {
            // The tabs float at the top on an iPad: the input bar only has to be on the screen.
            XCTAssertTrue(deskTab.exists, "tabs missing in the conversation")
            XCTAssertLessThanOrEqual(input.frame.maxY, app.windows.firstMatch.frame.maxY + 1, "the input bar is off the screen: \(input.frame)")
        } else {
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.exists, "tab bar missing in the conversation")
            XCTAssertLessThanOrEqual(input.frame.maxY, tabBar.frame.minY + 1, "the input bar is under the tab bar: \(input.frame) vs \(tabBar.frame)")
        }
        snapshot("07-toolbox-desk-chat")
        albumTab.tap()
        XCTAssertTrue(poll(timeout: 10) { albumTab.isSelected }, "album tab did not open")
        deskTab.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 10), "the desk remote tab did not keep its conversation")
    }

    /// The thermometer tab on its built-in demo: three thermometers, a page with the history
    /// chart, a name that stays after going back.
    func test06ThermoDemoRenameAndChart() throws {
        app.launchEnvironment["LIGHTBOX_UI_TEST"] = nil
        app.launchEnvironment["TOOLBOX_TOOL"] = "thermo"
        app.launchEnvironment["THERMO_UI_TEST"] = "1"
        app.launch()
        XCTAssertTrue(thermoTab.waitForExistence(timeout: 30), "tab bar has no thermometer tab")
        XCTAssertTrue(thermoTab.isSelected, "TOOLBOX_TOOL=thermo did not open the thermometers")
        XCTAssertTrue(element("thermo-demo-banner").waitForExistence(timeout: 15), "demo banner missing")
        let row = element("thermo-row-A4:C1:38:00:00:01")
        XCTAssertTrue(row.waitForExistence(timeout: 15), "demo thermometer missing")
        XCTAssertTrue(element("thermo-row-A4:C1:38:00:00:03").exists, "third demo thermometer missing")
        XCTAssertTrue(shows("26.1°", in: row), "temperature not shown: \(row.label)")
        XCTAssertTrue(shows("12%", in: element("thermo-row-A4:C1:38:00:00:03")), "low battery not shown")
        XCTAssertTrue(element("thermo-low-battery").exists, "low battery reminder missing")
        XCTAssertTrue(element("thermo-room-header-\(unassigned)").exists, "unassigned room section missing")
        snapshot("08-thermo-demo-list")
        row.tap()
        XCTAssertTrue(element("thermo-detail-reading").waitForExistence(timeout: 10), "thermometer page did not open")
        XCTAssertTrue(element("thermo-detail-battery").label.contains("93%"), "battery missing: \(element("thermo-detail-battery").label)")
        // 26.1 °C and 64.5 % are above the standard comfortable range (20–26 °C, 40–60 %).
        XCTAssertTrue(element("thermo-comfort").label.contains("偏熱"), "comfort: \(element("thermo-comfort").label)")
        let summary = element("thermo-summary")
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "history summary missing")
        XCTAssertTrue(summary.label.contains("最高"), "summary: \(summary.label)")
        snapshot("09-thermo-demo-chart-day")
        app.segmentedControls["thermo-range"].buttons["週"].tap()
        app.segmentedControls["thermo-metric"].buttons["濕度"].tap()
        XCTAssertTrue(poll(timeout: 10) { self.element("thermo-summary").label.contains("%") }, "humidity summary missing")
        snapshot("10-thermo-demo-chart-week-humidity")
        // Rename as in Mi Home: the name row opens a dialog holding the current name.
        let renameRow = element("thermo-rename")
        for _ in 0..<6 where !renameRow.isHittable {
            app.swipeUp()
        }
        renameRow.tap()
        renameIn(alertWith: "客廳", to: "Office A", shot: "11-thermo-rename-dialog")
        XCTAssertTrue(app.navigationBars["Office A"].waitForExistence(timeout: 5), "title did not take the new name")
        // Put it in a room, as Mi Home groups devices by room.
        let roomRow = element("thermo-room")
        for _ in 0..<4 where !roomRow.isHittable {
            app.swipeUp()
        }
        roomRow.tap()
        let study = element("thermo-room-書房")
        XCTAssertTrue(study.waitForExistence(timeout: 10), "room choices missing")
        snapshot("12-thermo-room-picker")
        study.tap()
        XCTAssertTrue(poll(timeout: 10) { roomRow.label.contains("書房") }, "room not set: \(roomRow.label)")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "list did not come back")
        XCTAssertTrue(element("thermo-room-header-書房").waitForExistence(timeout: 10), "room section missing")
        XCTAssertTrue(poll(timeout: 10) { self.shows("Office A", in: row) }, "new name not in the list: \(row.label)")
        XCTAssertFalse(shows("客廳", in: row), "old name still shown: \(row.label)")
        // Swipe left on another thermometer in the list.
        let bedroom = element("thermo-row-A4:C1:38:00:00:02")
        bedroom.swipeLeft()
        let swipe = app.buttons["thermo-swipe-rename"].exists ? app.buttons["thermo-swipe-rename"] : app.buttons["改名"]
        XCTAssertTrue(swipe.waitForExistence(timeout: 5), "swipe action missing")
        swipe.tap()
        renameIn(alertWith: "臥室", to: "Bedroom B", shot: nil)
        XCTAssertTrue(poll(timeout: 10) { self.shows("Bedroom B", in: bedroom) }, "swipe rename not in the list: \(bedroom.label)")
        // Fahrenheit, from the settings.
        element("thermo-settings").tap()
        let unit = app.segmentedControls["thermo-unit"]
        XCTAssertTrue(unit.waitForExistence(timeout: 10), "unit setting missing")
        unit.buttons["華氏 °F"].tap()
        snapshot("13-thermo-settings")
        app.buttons["取消"].tap()
        XCTAssertTrue(poll(timeout: 10) { self.shows("79.0°F", in: row) }, "Fahrenheit not shown: \(row.label)")
        snapshot("14-thermo-rooms-fahrenheit")
    }

    private var unassigned: String { "未指定房間" }

    /// Fills the rename dialog, which must open holding `current`.
    private func renameIn(alertWith current: String, to name: String, shot: String?) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "rename dialog did not open")
        let field = alert.textFields.firstMatch
        XCTAssertTrue(poll(timeout: 5) { (field.value as? String) == current }, "dialog should hold \(current): \(String(describing: field.value))")
        if let shot { snapshot(shot) }
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 4) + name)
        alert.buttons["儲存"].firstMatch.tap()
        XCTAssertTrue(poll(timeout: 5) { !alert.exists }, "rename dialog did not close")
    }

    /// The thermometer tab against two gateways: the fake gateway that scripts/build.sh serves
    /// (four thermometers, one stale, one failing) and an address where nothing answers.
    func test07ThermoGatewaysAndHiding() throws {
        let url = try XCTUnwrap(ProcessInfo.processInfo.environment["THERMO_GATEWAY_URL"],
                                "THERMO_GATEWAY_URL not set: run through scripts/build.sh, which serves the fake gateway")
        let dead = try XCTUnwrap(ProcessInfo.processInfo.environment["THERMO_DEAD_URL"], "THERMO_DEAD_URL not set")
        app.launchEnvironment["LIGHTBOX_UI_TEST"] = nil
        app.launchEnvironment["TOOLBOX_TOOL"] = "thermo"
        app.launchEnvironment["THERMO_UI_GATEWAYS"] = "\(url)|\(dead)"
        app.launch()
        let room = element("thermo-row-A4:C1:38:00:00:03")
        XCTAssertTrue(room.waitForExistence(timeout: 30), "fake gateway's thermometers missing")
        XCTAssertFalse(element("thermo-demo-banner").exists, "demo banner shown with gateways set")
        // The fixture is 40 minutes old when the fake gateway starts, and ages with it: the gateway
        // starts before all the UI tests, so by this test it can be past the hour (iPad run
        // 42490517389 said "1 小時前"). Either way it is an old reading, never "剛剛".
        XCTAssertTrue((shows("分鐘前", in: room) || shows("小時前", in: room)) && !shows("剛剛", in: room),
                      "stale age missing: \(room.label)")
        XCTAssertTrue(shows("連線讀取失敗", in: element("thermo-row-A4:C1:38:00:00:04")), "thermometer error missing")
        XCTAssertTrue(element("thermo-gateway-error").waitForExistence(timeout: 30), "the dead gateway shows no error")
        snapshot("15-thermo-gateways")
        room.tap()
        XCTAssertTrue(element("thermo-summary").waitForExistence(timeout: 15), "history from the fake gateway missing")
        snapshot("16-thermo-gateway-chart")
        let gatewayRow = element("thermo-detail-gateway")
        for _ in 0..<8 where !(gatewayRow.exists && gatewayRow.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(gatewayRow.label.contains("示範閘道"), "gateway name missing: \(gatewayRow.label)")
        // The gateway's push rules (the fake gateway has no ntfy topic).
        let alerts = element("thermo-alerts-enabled")
        for _ in 0..<3 where !alerts.exists {
            app.swipeDown()
        }
        XCTAssertTrue(alerts.exists && alerts.label.contains("沒有設定推播"), "notification rules missing: \(alerts.label)")
        let hide = app.switches["thermo-hide"]
        for _ in 0..<6 where !hide.isHittable {
            app.swipeDown()
        }
        // A swiped list coasts on, and a tap while it moves only stops it (iPad run 42459465153:
        // the switch stayed off): tap once the switch has stopped moving. Should a tap still do
        // nothing, it is tapped again only after 3 s without the switch turning on, never twice.
        XCTAssertTrue(settled(hide), "the list keeps moving")
        for _ in 0..<2 where (hide.value as? String) != "1" {
            hide.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            _ = poll(timeout: 3) { (hide.value as? String) == "1" }
        }
        XCTAssertTrue(poll(timeout: 3) { (hide.value as? String) == "1" }, "hide switch did not turn on")
        app.navigationBars.buttons.firstMatch.tap()
        let hidden = element("thermo-hidden-group")
        XCTAssertTrue(hidden.waitForExistence(timeout: 10), "hidden section missing")
        XCTAssertFalse(room.exists, "hidden thermometer still in its gateway's list")
        snapshot("17-thermo-hidden")
        element("thermo-settings").tap()
        XCTAssertTrue(app.segmentedControls["thermo-unit"].waitForExistence(timeout: 10), "settings did not open")
        let gateways = element("thermo-gateways")
        for _ in 0..<4 where !(gateways.exists && gateways.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(gateways.exists, "gateway addresses missing from the settings")
        snapshot("18-thermo-settings-gateways")
        app.buttons["取消"].tap()
        // A name given here is kept by the gateway: after a relaunch with this phone's own
        // settings wiped (THERMO_UI_GATEWAYS starts clean), the list still shows it.
        let living = element("thermo-row-A4:C1:38:00:00:01")
        XCTAssertTrue(living.waitForExistence(timeout: 10), "living room thermometer missing")
        living.swipeLeft()
        let swipe = app.buttons["thermo-swipe-rename"].exists ? app.buttons["thermo-swipe-rename"] : app.buttons["改名"]
        XCTAssertTrue(swipe.waitForExistence(timeout: 5), "swipe action missing")
        swipe.tap()
        renameIn(alertWith: "客廳", to: "Living A", shot: nil)
        XCTAssertTrue(poll(timeout: 10) { self.shows("Living A", in: living) }, "rename not shown: \(living.label)")
        app.terminate()
        app.launch()
        XCTAssertTrue(living.waitForExistence(timeout: 30), "list missing after relaunch")
        XCTAssertTrue(poll(timeout: 15) { self.shows("Living A", in: living) }, "the gateway did not keep the name: \(living.label)")
        snapshot("19-thermo-name-from-gateway")
    }

    private var thermoTab: XCUIElement { tab("溫濕度") }

    /// A list row's text: SwiftUI exposes it either in the row's own label or as static texts.
    private func shows(_ text: String, in row: XCUIElement) -> Bool {
        row.label.contains(text) || row.staticTexts[text].exists
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// True once the element's frame stays put for a moment (a swiped list has stopped coasting).
    private func settled(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        var last = CGRect.null
        return poll(timeout: timeout) {
            guard element.exists else {
                last = .null
                return false
            }
            let now = element.frame
            defer { last = now }
            return now == last && !now.isEmpty
        }
    }

    private func poll(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return condition()
    }
}

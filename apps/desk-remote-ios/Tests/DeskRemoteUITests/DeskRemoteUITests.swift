import XCTest

// Drives the real app on a simulator against the fake helper that scripts/build.sh runs on the
// Mac's loopback (the real HTTP, auth and file parsers over hand-written fixtures). Address,
// port and token come in through TEST_RUNNER_ environment variables; none is written here.
// Each screen is kept as a screenshot.
final class DeskRemoteUITests: XCTestCase {
    private var app: XCUIApplication!
    private let claudeA = "local_11111111-1111-4111-8111-111111111111"
    private let claudeB = "local_22222222-2222-4222-8222-222222222222"
    private let claudeC = "local_33333333-3333-4333-8333-333333333333"
    private let claudeArchived = "local_44444444-4444-4444-8444-444444444444"
    private let claudeQuestion = "local_66666666-6666-4666-8666-666666666666"
    private let codexX = "0a000000-0000-4000-8000-000000000001"
    private let codexY = "0a000000-0000-4000-8000-000000000002"
    private let codexGuardian = "0a000000-0000-4000-8000-000000000003"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Every failure keeps the screen it happened on ("fail-L<line>" in the screenshots), so a
    /// rare failure can be read from one run instead of guessed at.
    override func record(_ issue: XCTIssue) {
        var issue = issue
        if app != nil {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "fail-L\(issue.sourceCodeContext.location?.lineNumber ?? 0)"
            shot.lifetime = .keepAlways
            issue.add(shot)
        }
        super.record(issue)
    }

    // MARK: - PC list and form

    func test01EmptyState() throws {
        launch(pc: nil)
        XCTAssertTrue(element("pc-empty").waitForExistence(timeout: 10), "empty state missing")
        XCTAssertTrue(element("pc-add").exists, "add button missing")
        XCTAssertTrue(waitFor(element("app-version"), labelContains: "App 版本 ", timeout: 5), "app version missing")
        snapshot("01-empty")
    }

    func test02FormRejectsBadAddress() throws {
        launch(pc: nil)
        openAddForm()
        type("Office", into: app.textFields["pc-name"])
        type("http://bad", into: app.textFields["pc-host"])
        let problem = element("pc-form-problem")
        XCTAssertTrue(waitFor(problem, labelContains: "不要加 http://", timeout: 5), "bad address shows no problem: \(problem.label)")
        XCTAssertFalse(app.buttons["pc-save"].isEnabled, "save must stay disabled")
        snapshot("02-form-invalid")
    }

    func test03AddPCThroughForm() throws {
        let helper = try helperSettings()
        launch(pc: nil)
        openAddForm()
        type("Office", into: app.textFields["pc-name"])
        type(helper.host, into: app.textFields["pc-host"])
        let port = app.textFields["pc-port"]
        port.tap()
        port.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + helper.port)
        type(helper.token, into: app.secureTextFields["pc-token"])
        let save = app.buttons["pc-save"]
        XCTAssertTrue(poll(timeout: 5) { save.isEnabled }, "save stays disabled; problem: \(element("pc-form-problem").label)")
        snapshot("03a-form-filled")
        save.tap()
        let row = element("pc-row-Office")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "saved PC is not listed")
        XCTAssertTrue(waitFor(row, labelContains: "連線正常", timeout: 15), "row says \(row.label)")
        XCTAssertTrue(row.label.contains("閒置 7 分鐘"), "presence missing: \(row.label)")
        // The weekly reset counted down under the PC (asked 11/12; helper 0.5.59 turns Claude's
        // "週日上午11:00 重設" into a moment).
        XCTAssertTrue(waitFor(row, labelContains: "重設・剩", timeout: 15), "reset countdown missing: \(row.label)")
        XCTAssertTrue(row.label.contains("Claude 每週 46%"), "Claude's week missing: \(row.label)")
        snapshot("03-pc-list")
    }

    func test04PCDetail() throws {
        try launchWithHelper()
        openPC()
        XCTAssertTrue(waitFor(element("pc-presence"), labelContains: "閒置 7 分鐘", timeout: 10), "presence not shown")
        XCTAssertTrue(element("app-row-claude").waitForExistence(timeout: 5), "Claude row missing")
        XCTAssertFalse(element("app-row-claude").label.contains("桌面版"),
                       "whether the window is open is not said: \(element("app-row-claude").label)")
        XCTAssertTrue(element("app-row-codex").exists, "Codex row missing")
        snapshot("04-pc-detail")
    }

    // MARK: - Conversations

    func test05ClaudeSessions() throws {
        try launchWithHelper()
        openSessions("claude")
        let a = element("session-row-\(claudeA)"), b = element("session-row-\(claudeB)"), c = element("session-row-\(claudeC)")
        XCTAssertTrue(a.waitForExistence(timeout: 10), "conversation A missing")
        snapshot("05-claude-sessions")
        XCTAssertTrue(b.exists && c.exists, "conversations B or C missing")
        XCTAssertFalse(element("session-row-\(claudeArchived)").exists, "archived conversation must be hidden")
        XCTAssertFalse(element("session-row-local_77777777-7777-4777-8777-777777777777").exists, "a scheduled task's run must be hidden")
        // C was started from A: nested right under it, indented, before B (asked 11/1).
        XCTAssertTrue(a.frame.minY < c.frame.minY && c.frame.minY < b.frame.minY, "A, then its child C, then B expected")
        // The row itself spans the cell; the branch line inside it is what marks the child.
        let line = element("tree-line")
        XCTAssertTrue(line.exists, "no branch line in front of the child")
        XCTAssertTrue(c.frame.minY <= line.frame.midY && line.frame.midY <= c.frame.maxY, "the branch line is not on C's row: \(line.frame) vs \(c.frame)")
        XCTAssertTrue(waitFor(a, labelContains: "最近有更新", timeout: 5), "A says \(a.label)")
        XCTAssertTrue(a.label.contains("demo-app"), "folder missing: \(a.label)")
        XCTAssertTrue(waitFor(b, labelContains: "需要處理", timeout: 5), "B says \(b.label)")
        let warning = element("sessions-warning")
        XCTAssertTrue(waitFor(warning, labelContains: "1 個檔案無法解析", timeout: 5),
                      "warning missing: exists=\(warning.exists) label=\(warning.label); texts: "
                      + app.staticTexts.allElementsBoundByIndex.prefix(12).map(\.label).joined(separator: " | "))
    }

    func test06ChatShowsTranscriptAndLiveEvents() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "reply missing")
        // The fake helper appends two lines a few seconds after the conversation is first opened;
        // a new row scrolls the chat to the bottom. Waited for first: scrolling up to the earlier
        // rows while that scroll-to-the-end runs lost the race now and then (CI 10/31, 11/1).
        XCTAssertTrue(text("已加上解除安裝").waitForExistence(timeout: 25), "live reply did not arrive")
        XCTAssertTrue(reveal(text("再加上解除安裝的步驟。")), "live user line did not arrive")
        XCTAssertTrue(element("chat-input").exists, "input box missing")
        snapshot("06-chat-live")
        // The chat is a lazy stack scrolled to the bottom: earlier rows are revealed by scrolling.
        // Tool calls in a row are folded into one line (asked 10/31): opened first.
        openToolGroups()
        XCTAssertTrue(reveal(element("tool-Bash")), "Bash tool row missing")
        XCTAssertTrue(reveal(element("tool-Read")), "Read tool row missing")
        XCTAssertTrue(reveal(text("請整理 README 的安裝段落")), "user message missing")
        XCTAssertFalse(text("internal note the user never typed").exists, "injected text must be hidden")
        XCTAssertFalse(text("subagent text").exists, "subagent text must be hidden")
        snapshot("06a-chat")
    }

    func test07ToolOutputExpands() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        openToolGroups()
        let tool = element("tool-Read")
        XCTAssertTrue(reveal(tool), "Read tool row missing")
        tool.tap()
        let output = element("tool-output")
        XCTAssertTrue(output.waitForExistence(timeout: 5), "tool output did not expand")
        XCTAssertFalse(output.label.contains("第 120 行"), "output should start shortened")
        let full = element("tool-load-full")
        XCTAssertTrue(reveal(full), "load-full button missing")
        full.tap()
        XCTAssertTrue(waitFor(output, labelContains: "第 120 行", timeout: 10), "full output not loaded")
        snapshot("07-tool-expanded")
    }

    func test08PermissionCard() throws {
        try launchWithHelper()
        openChat("claude", claudeB)
        let card = element("prompt-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "permission card missing")
        XCTAssertTrue(waitFor(element("prompt-text"), labelContains: "要求權限：編輯", timeout: 5),
                      "card says \(element("prompt-text").label)")
        XCTAssertTrue(element("prompt-allow").exists && element("prompt-deny").exists, "answer buttons missing")
        XCTAssertFalse(text("永遠允許").exists, "the phone must not offer a broader permission")
        snapshot("08-permission-card")
    }

    func test09CodexListAndChat() throws {
        try launchWithHelper()
        openSessions("codex")
        let x = element("session-row-\(codexX)")
        XCTAssertTrue(x.waitForExistence(timeout: 10), "Codex thread X missing")
        XCTAssertTrue(element("session-row-\(codexY)").exists, "Codex thread Y missing")
        XCTAssertFalse(element("session-row-\(codexGuardian)").exists, "approval sub-thread must be hidden")
        XCTAssertTrue(x.label.contains("回覆 A1") && x.label.contains("demo-app"), "X says \(x.label)")
        snapshot("09a-codex-sessions")
        x.tap()
        XCTAssertTrue(text("有 README.md 和 main.c 兩個檔案。").waitForExistence(timeout: 10), "Codex reply missing")
        XCTAssertTrue(reveal(element("tool-指令")), "Codex command row missing")
        XCTAssertTrue(reveal(text("測試：請回覆 A1")), "Codex user message missing")
        snapshot("09-codex-chat")
    }

    // MARK: - Failures

    func test10WrongToken() throws {
        let helper = try helperSettings()
        launch(pc: "示範電腦|\(helper.host)|\(helper.port)|wrong-token-wrong-token-wrong-token-0")
        let row = element("pc-row-示範電腦")
        XCTAssertTrue(waitFor(row, labelContains: "連線密碼不正確", timeout: 15), "row says \(row.label)")
        snapshot("10-wrong-token")
    }

    func test11UnreachablePC() throws {
        let helper = try helperSettings()
        let dead = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_DEAD_PORT"], "DESK_DEAD_PORT not set")
        launch(pc: "關機的電腦|\(helper.host)|\(dead)|\(helper.token)")
        let row = element("pc-row-關機的電腦")
        XCTAssertTrue(waitFor(row, labelContains: "無法連線", timeout: 20), "row says \(row.label)")
        XCTAssertTrue(row.label.contains("重連 ZeroTier"), "row says \(row.label)")
        snapshot("11-unreachable")
        // The PC page spells out what to do; it keeps retrying on its own.
        row.tap()
        let error = element("pc-error")
        XCTAssertTrue(waitFor(error, labelContains: "ZeroTier 關掉再打開", timeout: 20), "page says \(error.label)")
        XCTAssertTrue(error.label.contains("每 5 秒自動重試"), "page says \(error.label)")
        snapshot("11b-unreachable-hint")
    }

    // MARK: - Driving the PC (fake helper)

    func test12PermissionAllowOnce() throws {
        try launchWithHelper()
        openChat("claude", claudeB)
        let allow = element("prompt-allow")
        XCTAssertTrue(allow.waitForExistence(timeout: 10), "allow button missing")
        allow.tap()
        // The question goes away once the PC answered it, and the conversation carries on.
        XCTAssertTrue(text("已補上分號並存檔（示範）").waitForExistence(timeout: 20), "answer did not reach the PC")
        XCTAssertTrue(poll(timeout: 10) { !self.element("prompt-card").exists }, "card stayed after answering")
        XCTAssertFalse(element("open-on-pc").exists, "an answered conversation must not ask to be opened on the PC")
        snapshot("12-permission-answered")
    }

    func test13SendMessage() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        // A vertical TextField is a text view to XCUITest, so look it up by identifier only.
        let input = element("chat-input")
        XCTAssertTrue(input.waitForExistence(timeout: 5), "input box missing")
        input.tap()
        input.typeText("please check again")
        snapshot("13a-typed")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：please check again").waitForExistence(timeout: 25), "reply to the sent message missing")
        XCTAssertTrue(poll(timeout: 10) { !self.element("pending-bubble").exists }, "pending bubble stayed after the transcript had it")
        XCTAssertTrue(text("please check again").exists, "sent message not in the transcript")
        snapshot("13-sent")
    }

    func test14BusyPCAsksBeforeSending() throws {
        let helper = try helperSettings()
        let busy = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_BUSY_PORT"], "DESK_BUSY_PORT not set")
        launch(pc: "示範電腦|\(helper.host)|\(busy)|\(helper.token)")
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        let input = element("chat-input")
        input.tap()
        input.typeText("send while busy")
        app.buttons["chat-send"].tap()
        let sendAnyway = app.alerts.buttons["仍要送出"]
        XCTAssertTrue(sendAnyway.waitForExistence(timeout: 10), "no confirmation while someone uses the PC")
        XCTAssertTrue(app.alerts.firstMatch.label.contains("電腦有人在用"), "alert says \(app.alerts.firstMatch.label)")
        snapshot("14a-busy-confirm")
        sendAnyway.tap()
        XCTAssertTrue(text("（示範）收到：send while busy").waitForExistence(timeout: 25), "forced send did not arrive")
        snapshot("14-busy-sent")
    }

    func test15NewCodexConversation() throws {
        try launchWithHelper()
        openSessions("codex")
        let new = element("new-session")
        XCTAssertTrue(new.waitForExistence(timeout: 10), "new conversation button missing")
        new.tap()
        let field = element("new-session-text")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "new conversation sheet missing")
        field.tap()
        field.typeText("look at README")
        // The conversation page's camera and microphone are on the sheet too (asked 11/14).
        let camera = element("chat-camera")
        XCTAssertTrue(camera.waitForExistence(timeout: 10), "camera button missing on the new-conversation sheet")
        camera.tap()
        XCTAssertTrue(element("chat-photo-preview").waitForExistence(timeout: 5), "the shot is not shown on the sheet")
        XCTAssertTrue(element("chat-mic").exists, "microphone button missing on the new-conversation sheet")
        XCTAssertTrue(element("chat-photo").exists, "photo button missing on the new-conversation sheet")
        // The sheet offers the model and effort for the new conversation (helper 0.5.36).
        let effort = element("new-session-effort")
        XCTAssertTrue(effort.waitForExistence(timeout: 10), "effort picker missing on the new-conversation sheet")
        effort.tap()
        let high = app.buttons["高"]
        if high.waitForExistence(timeout: 5) { high.tap() }
        snapshot("15a-new-session")
        app.buttons["new-session-send"].tap()
        XCTAssertTrue(app.navigationBars["look at README"].waitForExistence(timeout: 25), "did not open the new conversation")
        XCTAssertTrue(text("（示範）新對話收到：look at README").waitForExistence(timeout: 20), "new conversation reply missing")
        XCTAssertTrue(poll(timeout: 15) { self.app.descendants(matching: .any).matching(identifier: "picture").count >= 1 }, "the photo did not reach the new conversation")
        snapshot("15-new-session-chat")
    }

    func test44HermesLaunchAndNewConversation() throws {
        let helper = try helperSettings()
        let closed = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_CLOSED_PORT"])
        launch(pc: "示範電腦|\(helper.host)|\(closed)|\(helper.token)")
        openSessions("hermes")
        XCTAssertTrue(element("hermes-launch-status").waitForExistence(timeout: 15))
        let mode = app.staticTexts["hermes-console-mode"]
        let model = app.staticTexts["hermes-model-status"]
        XCTAssertTrue(waitFor(mode, labelContains: "小型遊戲", timeout: 10))
        XCTAssertTrue(waitFor(model, labelContains: "已關閉", timeout: 10))
        let daily = element("hermes-daily")
        XCTAssertTrue(daily.waitForExistence(timeout: 10))
        XCTAssertTrue(settled(daily))
        daily.tap()
        let confirm = app.alerts.buttons["切回日常"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(waitFor(mode, labelContains: "日常", timeout: 15))
        XCTAssertTrue(waitFor(model, labelContains: "已載入", timeout: 10))
        XCTAssertFalse(daily.exists)
        let new = element("new-session")
        XCTAssertTrue(new.waitForExistence(timeout: 10))
        new.tap()
        let field = element("new-session-text")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("hello")
        XCTAssertTrue(element("chat-mic").exists)
        XCTAssertTrue(element("chat-photo").waitForExistence(timeout: 10))
        let camera = element("chat-camera")
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        camera.tap()
        XCTAssertTrue(element("chat-photo-preview").waitForExistence(timeout: 8))
        let level = element("new-session-effort")
        XCTAssertTrue(level.waitForExistence(timeout: 10))
        level.tap()
        XCTAssertTrue(app.buttons["高"].waitForExistence(timeout: 6))
        app.buttons["高"].tap()
        app.buttons["new-session-send"].tap()
        XCTAssertTrue(text("Hermes demo: hello / 高 / 1").waitForExistence(timeout: 25))
        XCTAssertTrue(element("picture").waitForExistence(timeout: 15))
        let change = element("hermes-chat-effort")
        XCTAssertTrue(change.waitForExistence(timeout: 12))
        change.tap()
        XCTAssertTrue(app.buttons["低"].waitForExistence(timeout: 6))
        app.buttons["低"].tap()
        XCTAssertTrue(element("chat-photo").exists)
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        camera.tap()
        XCTAssertTrue(element("chat-photo-preview").waitForExistence(timeout: 8))
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("描述照片中的內容。 / 低 / 1").waitForExistence(timeout: 25))
        snapshot("44-hermes-chat")
    }

    func test16AnswerOptionQuestion() throws {
        try launchWithHelper()
        openChat("claude", claudeQuestion)
        let card = element("question-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "question card missing")
        XCTAssertFalse(element("chat-working").exists, "a conversation waiting on the person is not 'working'")
        snapshot("16a-question-card")
        let submit = element("question-submit")
        XCTAssertTrue(reveal(submit), "submit button missing")
        XCTAssertFalse(submit.isEnabled, "submit must wait until every question is answered")
        for id in ["question-option-0-藍綠部署", "question-option-1-ntfy", "question-option-1-Email"] {
            let option = element(id)
            XCTAssertTrue(reveal(option), "\(id) missing")
            option.tap()
        }
        XCTAssertTrue(reveal(submit) && submit.isEnabled, "submit stays disabled after answering")
        snapshot("16b-question-chosen")
        submit.tap()
        XCTAssertTrue(text("（示範）收到選擇：藍綠部署／ntfy、Email").waitForExistence(timeout: 25), "answer did not reach the PC")
        XCTAssertTrue(poll(timeout: 10) { !self.element("question-card").exists }, "card stayed after answering")
        snapshot("16-question-answered")
    }

    func test17QuickReply() throws {
        try launchWithHelper()
        openChat("claude", claudeC)
        let reply = element("quick-reply-好，繼續")
        XCTAssertTrue(reply.waitForExistence(timeout: 10), "quick reply missing")
        XCTAssertFalse(element("quick-reply-commit").exists, "app actions are not quick replies")
        // The recap is one line until its chevron is tapped (0.6.4).
        XCTAssertTrue(element("next-step-recap").exists, "recap missing")
        element("next-step-toggle").tap()
        snapshot("17a-quick-replies")
        reply.tap()
        XCTAssertTrue(text("（示範）收到：好，繼續寫下週計畫。").waitForExistence(timeout: 25), "quick reply was not sent")
        XCTAssertTrue(poll(timeout: 10) { !self.element("quick-reply-好，繼續").exists }, "quick replies stayed after use")
        snapshot("17-quick-reply-sent")
    }

    // MARK: - Administrator approval (elevate)

    func test18ElevateApproveWithKey() throws {
        let helper = try helperSettings()
        let key = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_ELEVATE_KEY"], "DESK_ELEVATE_KEY not set")
        launch(pc: "示範電腦|\(helper.host)|\(helper.port)|\(helper.token)|\(key)")
        let row = element("pc-row-示範電腦")
        XCTAssertTrue(waitFor(row, labelContains: "2 個管理員權限請求", timeout: 15), "row says \(row.label)")
        row.tap()
        let content = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'elevate-content' AND label CONTAINS 'Restart-Service'")).firstMatch
        let shown = reveal(content)
        snapshot("18a-elevate-waiting")
        XCTAssertTrue(shown, "the waiting command is not shown; texts: "
                      + app.staticTexts.allElementsBoundByIndex.prefix(20).map(\.label).joined(separator: " | "))
        let allow = app.buttons.matching(identifier: "elevate-allow").firstMatch
        XCTAssertTrue(reveal(allow) && allow.isEnabled, "allow must be enabled with this PC's key")
        allow.tap()
        let result = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'elevate-result' AND label CONTAINS '結束碼 0'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15) || reveal(result), "the approved command did not run")
        XCTAssertFalse(content.exists, "the approved request is still waiting")
        snapshot("18-elevate-approved")
    }

    func test19ElevateWithoutKeyCanOnlyDeny() throws {
        try launchWithHelper()
        openPC()
        let card = element("elevate-card")
        XCTAssertTrue(reveal(card), "the remaining request is not shown")
        XCTAssertTrue(reveal(element("elevate-no-key")), "missing-key note not shown")
        XCTAssertFalse(app.buttons.matching(identifier: "elevate-allow").firstMatch.isEnabled, "allow must be disabled without a key")
        snapshot("19a-elevate-no-key")
        let deny = app.buttons.matching(identifier: "elevate-deny").firstMatch
        XCTAssertTrue(reveal(deny), "deny missing")
        deny.tap()
        XCTAssertTrue(reveal(element("elevate-empty")), "the denied request is still waiting")
        snapshot("19-elevate-denied")
        // Finished requests can be cleared off the page (they piled up, 10/28) and stay cleared.
        let clear = app.buttons.matching(identifier: "elevate-clear").firstMatch
        XCTAssertTrue(reveal(clear), "no clear button under the finished requests")
        clear.tap()
        XCTAssertTrue(poll(timeout: 5) { !self.element("elevate-result").exists }, "finished requests still shown")
        XCTAssertFalse(clear.exists, "the clear button stays with nothing to clear")
        RunLoop.current.run(until: Date().addingTimeInterval(7))  // the page re-reads every 5 s
        XCTAssertFalse(element("elevate-result").exists, "a refresh brought them back")
        snapshot("19b-elevate-cleared")
    }

    /// A message's long-press menu offers copy-all and "select text", which opens the whole message
    /// in a text view where part of it can be selected. A long press there selects one word and
    /// shows the word menu (Look Up / Translate, found in CI 10/27); SwiftUI's own text selection
    /// on iOS only copies everything (reported 10/27).
    func test20ReplyTextSelectsPart() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        let reply = text("整理好了，安裝段落改成三步")
        XCTAssertTrue(reply.waitForExistence(timeout: 10), "reply missing")
        reply.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["拷貝全部"].waitForExistence(timeout: 5), "copy-all missing from the menu")
        let select = app.buttons["選取文字"]
        XCTAssertTrue(select.exists, "select-text missing from the menu")
        snapshot("20a-message-menu")
        select.tap()
        let sheet = element("select-text")
        XCTAssertTrue(waitFor(sheet, labelContains: "整理好了，安裝段落改成三步", timeout: 5), "select-text sheet missing")
        sheet.press(forDuration: 1.2)
        let wordMenu = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label IN %@", ["查詢", "翻譯", "Look Up", "Translate", "全選", "Select All"])).firstMatch
        XCTAssertTrue(wordMenu.waitForExistence(timeout: 5),
                      "no partial-selection menu; menu: " + app.menuItems.allElementsBoundByIndex.prefix(8).map(\.label).joined(separator: " | "))
        snapshot("20-select-part")
        element("select-done").tap()
        XCTAssertTrue(poll(timeout: 5) { !self.element("select-text").exists }, "sheet did not close")
    }

    func test21ChatShowsModelContextAndSwitchesTheModel() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        let bar = element("chat-meta")
        XCTAssertTrue(waitFor(bar, labelContains: "Opus 5.5・高・上下文 18%", timeout: 10), "meta bar says \(bar.label)")
        snapshot("21a-chat-meta")
        bar.tap()
        XCTAssertTrue(waitFor(element("meta-context"), labelContains: "18%（18.3 萬 / 100 萬）", timeout: 5),
                      "context detail missing")
        let weekly = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'usage-claude' AND label CONTAINS '每週'")).firstMatch
        XCTAssertTrue(waitFor(weekly, labelContains: "每週 46%・週日上午11:00 重設", timeout: 10),
                      "weekly limit missing: \(said(weekly))")
        snapshot("21b-model-sheet")
        let sonnet = element("model-Sonnet 5.5")
        XCTAssertTrue(revealInSheet(sonnet), "model choices missing")
        sonnet.tap()
        XCTAssertTrue(revealInSheet(element("model-busy")), "no switch progress shown")
        XCTAssertTrue(waitFor(element("model-busy"), labelContains: "已切換為 Sonnet 5.5", timeout: 20),
                      "switch did not finish: \(said(element("model-busy")))")
        // Back to the top of the sheet by scrolling its own list: swiping the whole app down closes
        // the sheet on an iPad (a form sheet in the middle of the screen).
        // Where the row is, not whether it is hittable: asking a row scrolled out of the sheet
        // fails the test outright ("activation point invalid", iPad run 42463296836).
        let metaModel = element("meta-model")
        let list = sheetList
        for _ in 0 ..< 6 where !(metaModel.exists && inside(metaModel, list)) {
            list.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(poll(timeout: 30) { metaModel.exists && metaModel.label.contains("Sonnet 5.5") },
                      "sheet still shows the old model: \(said(metaModel))")
        snapshot("21-model-switched")
        element("meta-done").tap()
        XCTAssertTrue(waitFor(bar, labelContains: "Sonnet 5.5", timeout: 10), "meta bar says \(bar.label)")
    }

    func test22PCShowsPlanLimits() throws {
        try launchWithHelper()
        openPC()
        let claude = element("usage-claude"), codex = element("usage-codex")
        XCTAssertTrue(reveal(codex), "Codex limits missing")
        XCTAssertTrue(waitFor(codex, labelContains: "每週 5%", timeout: 5), "Codex says \(codex.label)")
        XCTAssertTrue(claude.exists && claude.label.contains("Claude"), "Claude limits missing: \(claude.label)")
        snapshot("22-pc-usage")
    }

    func test23StopARunningTurn() throws {
        try launchWithHelper()
        openChat("claude", claudeC)
        type("長任務：請慢慢整理", into: element("chat-input"))
        app.buttons["chat-send"].tap()
        let stop = app.buttons["chat-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), "no stop button while the turn runs")
        snapshot("23a-running")
        stop.tap()
        XCTAssertTrue(poll(timeout: 20) { self.element("chat-stop-state").exists || self.reveal(self.element("chat-stop-state")) },
                      "no stop progress shown")
        XCTAssertTrue(waitFor(element("chat-stop-state"), labelContains: "已停止", timeout: 20),
                      "stop did not finish: \(said(element("chat-stop-state")))")
        XCTAssertTrue(text("（已停止）").waitForExistence(timeout: 20), "the stopped turn is not in the transcript")
        snapshot("23-stopped")
    }

    func test24ScreenView() throws {
        try launchWithHelper()
        openPC()
        XCTAssertTrue(element("pc-presence").waitForExistence(timeout: 30), "PC state did not load")
        let row = element("pc-screen")
        XCTAssertTrue(reveal(row), "screen row missing")
        row.tap()
        XCTAssertTrue(element("screen-image").waitForExistence(timeout: 15), "the screen picture did not load")
        snapshot("24-screen")
    }

    /// The notification's link, handed in at launch (opened from outside, iOS first asks whether
    /// to open the app; the link's parsing has unit tests).
    func test25NotificationLinkOpensTheConversation() throws {
        let link = "deskremote://open?pc=%E7%A4%BA%E7%AF%84%E9%9B%BB%E8%85%A6&app=claude&session=\(claudeB)"
            + "&title=%E4%BF%AE%E6%AD%A3%E5%BB%BA%E7%BD%AE%E9%8C%AF%E8%AA%A4"
        try launchWithHelper(openURL: link)
        XCTAssertTrue(app.navigationBars["修正建置錯誤"].waitForExistence(timeout: 15), "the linked conversation did not open")
        // test12 already answered this conversation's question on the shared fake helper.
        XCTAssertTrue(text("要修改 main.c 第 42 行").waitForExistence(timeout: 15), "its transcript is not shown")
        snapshot("25-opened-from-link")
    }

    func test26EffortAndPermissionMode() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        let bar = element("chat-meta")
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "meta bar missing")
        bar.tap()
        let effort = element("effort-超高")
        XCTAssertTrue(revealInSheet(effort), "effort choices missing")
        effort.tap()
        XCTAssertTrue(revealInSheet(element("effort-busy")), "no effort progress shown")
        XCTAssertTrue(waitFor(element("effort-busy"), labelContains: "推理強度已切換為 超高", timeout: 20),
                      "effort switch did not finish: \(said(element("effort-busy")))")
        let mode = element("mode-計畫")
        XCTAssertTrue(revealInSheet(mode), "mode choices missing")
        mode.tap()
        XCTAssertTrue(revealInSheet(element("mode-busy")), "no mode progress shown")
        XCTAssertTrue(waitFor(element("mode-busy"), labelContains: "權限模式已切換為 計畫", timeout: 20),
                      "mode switch did not finish: \(said(element("mode-busy")))")
        snapshot("26-effort-and-mode")
        // The mode row is at the top of the sheet: reopen the sheet rather than scroll back up
        // (a downward swipe at its top closes it).
        element("meta-done").tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "chat did not come back")
        bar.tap()
        XCTAssertTrue(waitFor(element("meta-permission"), labelContains: "計畫", timeout: 30),
                      "sheet still shows the old mode: \(said(element("meta-permission")))")
    }

    /// Codex thread Y has no turn on record (like one imported from another account): the bar
    /// says so instead of vanishing, and a mode picked there shows until a reply records one.
    func test27ImportedCodexThreadNoteAndModePick() throws {
        try launchWithHelper()
        openChat("codex", codexY)
        let bar = element("chat-meta")
        XCTAssertTrue(waitFor(bar, labelContains: "匯入的舊對話，回覆一次後才有資料", timeout: 10), "meta bar says \(said(bar))")
        snapshot("27a-imported-note")
        bar.tap()
        XCTAssertTrue(element("meta-note").waitForExistence(timeout: 5), "the sheet does not explain the missing data")
        let mode = element("mode-代我核准")
        XCTAssertTrue(revealInSheet(mode), "Codex mode choices missing")
        mode.tap()
        XCTAssertTrue(revealInSheet(element("mode-busy")), "no mode progress shown")
        XCTAssertTrue(waitFor(element("mode-busy"), labelContains: "下一則回覆起生效", timeout: 20),
                      "mode pick did not finish: \(said(element("mode-busy")))")
        element("meta-done").tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "chat did not come back")
        bar.tap()
        XCTAssertTrue(waitFor(element("meta-permission"), labelContains: "代我核准（下一則回覆起生效）", timeout: 30),
                      "sheet does not show the pick: \(said(element("meta-permission")))")
        snapshot("27-codex-mode-picked")
    }

    /// Coming into a desktop app that has no window on the PC opens it there, without a word.
    func test28ComingInOpensAClosedDesktopApp() throws {
        let helper = try helperSettings()
        let closed = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_CLOSED_PORT"], "DESK_CLOSED_PORT not set")
        XCTAssertEqual(codexWindowOpen(helper, port: closed), false, "the fake Codex should start with no window")
        launch(pc: "示範電腦|\(helper.host)|\(closed)|\(helper.token)")
        openSessions("codex")
        XCTAssertTrue(element("session-row-\(codexX)").waitForExistence(timeout: 10), "Codex conversations missing")
        XCTAssertTrue(poll(timeout: 20) { codexWindowOpen(helper, port: closed) == true }, "Codex was not opened on the PC")
        XCTAssertFalse(text("桌面版").exists, "the phone should not talk about the window")
        snapshot("28-codex-opened-quietly")
    }

    /// Two PCs on one plan: the PC whose own Codex limits are older shows the other's newer ones.
    func test29PCsOnOnePlanShowTheNewerLimits() throws {
        let helper = try helperSettings()
        let other = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_CLOSED_PORT"], "DESK_CLOSED_PORT not set")
        launch(pc: "示範電腦|\(helper.host)|\(helper.port)|\(helper.token);第二台|\(helper.host)|\(other)|\(helper.token)")
        XCTAssertTrue(element("pc-row-第二台").waitForExistence(timeout: 10), "second PC missing")
        openPC()
        let codex = element("usage-codex")
        XCTAssertTrue(reveal(codex), "Codex limits missing")
        XCTAssertTrue(waitFor(codex, labelContains: "每週 37%", timeout: 20), "Codex says \(codex.label)")
        XCTAssertTrue(waitFor(element("usage-source-codex"), labelContains: "來自第二台", timeout: 5),
                      "source says \(element("usage-source-codex").label)")
        snapshot("29-usage-from-the-other-pc")
    }

    /// The camera button (the simulator has no camera: UI tests get a made-up shot): the shot
    /// shows as the preview and goes out with the message.
    func test30CameraShotGoesOutWithTheMessage() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        let camera = element("chat-camera")
        XCTAssertTrue(camera.waitForExistence(timeout: 5), "camera button missing")
        camera.tap()
        XCTAssertTrue(element("chat-photo-preview").waitForExistence(timeout: 5), "the shot is not shown")
        let input = element("chat-input")
        input.tap()
        input.typeText("camera shot")
        snapshot("30a-camera-shot")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：camera shot").waitForExistence(timeout: 25), "the shot was not sent")
        XCTAssertFalse(element("chat-photo-preview").exists, "the preview should clear once sent")
        snapshot("30-camera-sent")
    }

    /// The microphone button (the simulator cannot speak: UI tests get a fixed phrase) puts the
    /// words into the box without the keyboard, after what was already typed.
    func test31MicrophoneTypesIntoTheBox() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        let mic = element("chat-mic")
        XCTAssertTrue(mic.waitForExistence(timeout: 5), "microphone button missing")
        let input = element("chat-input")
        input.tap()
        input.typeText("先打字，")
        mic.tap()
        XCTAssertTrue(waitFor(input, labelContains: "先打字，語音輸入測試", timeout: 5), "box says \(said(input))")
        XCTAssertTrue(poll(timeout: 5) { !self.app.keyboards.firstMatch.exists }, "the keyboard should go away")
        snapshot("31a-dictated")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：先打字，語音輸入測試").waitForExistence(timeout: 25), "the dictated text was not sent")
        snapshot("31-dictated-sent")
    }

    /// A window that pops up on the PC (a firewall question kept messages from going through,
    /// 10/29) shows on the PC page and above the chat, and its button is pressed from the phone.
    func test32APopupOnThePCIsAnsweredFromThePhone() throws {
        let helper = try helperSettings()
        let port = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_POPUP_PORT"], "DESK_POPUP_PORT not set")
        launch(pc: "示範電腦|\(helper.host)|\(port)|\(helper.token)")
        openPC()
        let card = element("popup-card")
        XCTAssertTrue(card.waitForExistence(timeout: 10), "the pop-up is not on the PC page")
        XCTAssertTrue(text("電腦跳出視窗：Windows 安全性").exists, "the pop-up has no title")
        snapshot("32a-popup-on-pc-page")
        let session = element("session-row-\(claudeA)")
        XCTAssertTrue(tap(element("app-row-claude"), until: session), "conversation missing")
        session.tap()
        XCTAssertTrue(element("popup-card").waitForExistence(timeout: 15), "the pop-up is not above the chat")
        let allow = element("popup-button-允許")
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "the pop-up's button is missing")
        // Above a chat the card is folded to its title and buttons (0.6.4); the chevron shows the words.
        XCTAssertFalse(text("Windows 防火牆已封鎖").exists, "the folded card shows its words")
        element("popup-toggle").tap()
        XCTAssertTrue(text("Windows 防火牆已封鎖").waitForExistence(timeout: 5), "the words did not open")
        snapshot("32c-popup-opened")
        element("popup-toggle").tap()
        allow.tap()
        // firstMatch: on an iPad the confirmation is a popover and XCUITest lists its button twice.
        let confirm = app.buttons["按「允許」"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "pressing was not confirmed first")
        snapshot("32b-popup-confirm")
        confirm.tap()
        XCTAssertTrue(waitFor(element("popup-result"), labelContains: "已在電腦上按「允許」", timeout: 25),
                      "result says \(said(element("popup-result")))")
        XCTAssertTrue(poll(timeout: 15) { !self.element("popup-card").exists }, "the answered pop-up is still shown")
        snapshot("32-popup-answered")
    }

    /// Several photos (three made-up camera shots) go out in one message, in order.
    func test33SeveralPhotosGoInOneMessage() throws {
        let helper = try helperSettings()
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 10), "chat did not load")
        let before = try XCTUnwrap(userPhotos(helper, session: claudeA), "could not read the transcript")
        let camera = element("chat-camera")
        XCTAssertTrue(camera.waitForExistence(timeout: 5), "camera button missing")
        // The PC's state (how many photos it takes) arrives just after the chat opens.
        XCTAssertTrue(poll(timeout: 10) {
            camera.tap()
            return self.app.descendants(matching: .any).matching(identifier: "chat-photo-preview").count >= 2
        }, "a second shot replaced the first")
        camera.tap()
        XCTAssertTrue(poll(timeout: 5) {
            self.app.descendants(matching: .any).matching(identifier: "chat-photo-preview").count == 3
        }, "previews: \(app.descendants(matching: .any).matching(identifier: "chat-photo-preview").count)")
        XCTAssertTrue(waitFor(element("chat-photo-count"), labelContains: "3 張照片", timeout: 5), "count line missing")
        let input = element("chat-input")
        input.tap()
        input.typeText("three shots")
        snapshot("33a-three-photos")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：three shots").waitForExistence(timeout: 30), "the photos were not sent")
        XCTAssertEqual(userPhotos(helper, session: claudeA), before + 3, "the PC did not get three photos")
        // The photos come back as pictures in the conversation, not as "[圖片]" (asked 10/31).
        XCTAssertTrue(poll(timeout: 15) {
            self.app.descendants(matching: .any).matching(identifier: "picture").count >= 3
        }, "thumbnails: \(app.descendants(matching: .any).matching(identifier: "picture").count), loading: \(app.descendants(matching: .any).matching(identifier: "picture-loading").count)")
        snapshot("33-three-photos-sent")
        app.descendants(matching: .any).matching(identifier: "picture").firstMatch.tap()
        XCTAssertTrue(element("picture-viewer").waitForExistence(timeout: 5), "the picture did not open")
        snapshot("33b-picture-open")
        app.buttons["關閉"].tap()
    }

    /// A reply with a Markdown table, a heading and a list is laid out as the desktop apps show
    /// it, not as rows of "|".
    func test34TablesShowAsTables() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        let input = element("chat-input")
        XCTAssertTrue(input.waitForExistence(timeout: 10), "chat did not load")
        input.tap()
        input.typeText("請用表格整理")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：請用表格整理").waitForExistence(timeout: 25), "the reply did not arrive")
        app.swipeUp()
        snapshot("34-table")
        // The bubble reads as one element (its parts combined), so the table is checked by its text.
        XCTAssertTrue(text("RTX 5080，192 TH/s、187 W").exists, "the table rows are not read as cells")
        XCTAssertFalse(text("| RTX 5080 |").exists, "the table is shown as rows of |")
        XCTAssertFalse(text("| --- |").exists, "the table's separator row is shown as text")
        XCTAssertFalse(text("**+15").exists, "a cell's bold marks are shown")
        XCTAssertFalse(text("## 各卡現況").exists, "the heading marks are shown")
        XCTAssertTrue(text("• 先改設定").exists, "the list has no bullets")
    }

    func test35FirstScreenLinksToEachPCsNewestConversations() throws {
        // Helper 0.5.58 (asked 11/12): the newest six of all apps together, no share per app, so
        // which conversations are listed depends on what earlier tests wrote. The helper's own
        // list says which; the first idle one carries the dot.
        let helper = try helperSettings()
        let recent = (ask(helper, "/v1/state")?["recent"] as? [[String: Any]]) ?? []
        XCTAssertLessThanOrEqual(recent.count, 6, "more than six conversations listed: \(recent.count)")
        let idle = try XCTUnwrap(recent.first { ($0["status"] as? String) != "active" && $0["app"] is String },
                                 "no idle conversation listed")
        let id = try XCTUnwrap(idle["id"] as? String)
        let appName = (idle["app"] as? String) == "codex" ? "Codex" : "Claude"
        // As if the user had last looked long ago: the conversations are all new.
        try launchWithHelper(environment: ["DESK_UI_SEEN_BEFORE": "2000-01-01T00:00:00Z"])
        let codex = element("pc-recent-示範電腦-\(id)")
        XCTAssertTrue(codex.waitForExistence(timeout: 15), "the newest idle conversation is not on the first screen")
        let links = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pc-recent-示範電腦-'"))
        let labels = links.allElementsBoundByIndex.map(\.label)
        XCTAssertTrue(labels.contains { $0.contains(appName) }, "\(labels)")
        XCTAssertLessThanOrEqual(labels.count, 6, "at most six together")
        let marked = poll(timeout: 10) { (codex.value as? String) == "有新訊息" }
        snapshot("35-recent")
        XCTAssertTrue(marked, "not marked new: \(said(codex)) \(String(describing: codex.value))")
        codex.tap()
        XCTAssertTrue(element("chat-input").waitForExistence(timeout: 10), "the link did not open the conversation")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(codex.waitForExistence(timeout: 10), "back on the first screen")
        XCTAssertTrue(poll(timeout: 5) { (codex.value as? String) != "有新訊息" }, "still marked new after opening it")
    }

    func test36LongConversationOpensAtItsNewestAndJumpsBothWays() throws {
        let helper = try helperSettings()
        let path = "/v1/codex/sessions/\(codexY)"
        func written(_ reply: String) -> Bool {
            let events = ask(helper, "\(path)/events?after=0")?["events"] as? [[String: Any]] ?? []
            return events.contains { $0["text"] as? String == reply }
        }
        for n in 1 ... 8 {
            ask(helper, "\(path)/messages", body: ["text": "長對話第 \(n) 則", "clientMsgId": UUID().uuidString, "force": true])
            XCTAssertTrue(poll(timeout: 30) { written("（示範）收到：長對話第 \(n) 則") }, "reply \(n) was not written")
        }
        try launchWithHelper()
        openChat("codex", codexY)
        let newest = text("（示範）收到：長對話第 8 則")
        XCTAssertTrue(newest.waitForExistence(timeout: 15), "the conversation did not load")
        let landed = poll(timeout: 5) { newest.isHittable }
        snapshot("36-newest")
        XCTAssertTrue(landed, "opening did not land on the newest message")
        let top = element("chat-to-top")
        XCTAssertTrue(top.waitForExistence(timeout: 5), "no button to the top")
        top.tap()
        let first = text("建議先做模擬器版本")
        XCTAssertTrue(poll(timeout: 6) { first.exists && first.isHittable }, "the top button did not reach the first message")
        XCTAssertFalse(newest.exists && newest.isHittable, "the newest message is still on screen after going to the top")
        snapshot("36-top")
        element("chat-to-bottom").tap()
        XCTAssertTrue(poll(timeout: 6) { newest.exists && newest.isHittable }, "the bottom button did not reach the newest message")
        // The scroll bar at the right edge, like the desktop's (asked 10/30): the thumb sits at the
        // end now; holding the blank track above it pages up, a page at a time, towards the finger.
        let rail = top.frame
        XCTAssertGreaterThan(rail.minX, app.windows.firstMatch.frame.maxX - 30, "the bar is not at the right edge: \(rail)")
        let bar = element("chat-scrollbar")
        XCTAssertTrue(bar.exists, "no scroll bar")
        // The bar says where its thumb is ("位置 p 大小 s …"); the thumb's own frame does not
        // follow its offset in the accessibility tree, so the thumb is placed from these.
        func barState() -> (position: Double, size: Double) {
            let numbers = (bar.value as? String ?? "").split(whereSeparator: { !"0123456789.-".contains($0) }).compactMap { Double($0) }
            return (numbers.first ?? -1, numbers.dropFirst().first ?? -1)
        }
        let frame = bar.frame
        let arrow = 18.0, track = frame.height - 2 * arrow
        func thumbTop(_ state: (position: Double, size: Double)) -> Double {
            arrow + (track - max(36, track * state.size)) * state.position
        }
        // Points on the bar from the screen's origin: a coordinate on the bar itself re-queries it
        // during a drag, which timed out while the app kept scrolling (CI 10/30).
        func point(_ y: Double) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.minY + y))
        }
        let opened = barState()
        XCTAssertGreaterThan(opened.position, 0.6, "the thumb is not near the end of a conversation opened at its end: \(bar.value ?? "-")")
        XCTAssertLessThan(opened.size, 0.95, "the thumb fills the track: \(bar.value ?? "-")")
        // Held on the track above the thumb for a moment: pages up towards the finger (a page is
        // half of this short conversation, so it may well reach the top).
        point(max(arrow + 6, thumbTop(opened) - 40)).press(forDuration: 0.6)
        XCTAssertTrue(poll(timeout: 3) { !(newest.exists && newest.isHittable) },
                      "holding the track above the thumb did not scroll up: \(bar.value ?? "-")")
        XCTAssertTrue(poll(timeout: 2) { barState().position < opened.position - 0.2 }, "the thumb did not move up: \(bar.value ?? "-")")
        snapshot("36-scrollbar")
        // The thumb dragged to the bottom of the track: back at the newest message.
        let now = barState()
        point(thumbTop(now) + max(36, track * now.size) / 2)
            .press(forDuration: 0.2, thenDragTo: point(frame.height - arrow - 2), withVelocity: .default, thenHoldForDuration: 0.3)
        XCTAssertTrue(poll(timeout: 6) { newest.exists && newest.isHittable }, "dragging the thumb to the bottom did not reach the newest message: \(bar.value ?? "-")")
    }

    func test37CodexFastModeSwitch() throws {
        try launchWithHelper()
        openChat("codex", codexX)
        let bar = element("chat-meta")
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "meta bar missing")
        bar.tap()
        let toggle = app.switches["fast-toggle"]
        XCTAssertTrue(revealInSheet(toggle), "no fast mode switch for Codex")
        XCTAssertTrue(poll(timeout: 5) { toggle.isEnabled }, "the switch stays disabled")
        XCTAssertEqual(toggle.value as? String, "0", "fast mode starts off")
        let note = element("fast-busy")
        XCTAssertTrue(flip(toggle, until: note), "the switch did not start switching: \(said(note))")
        XCTAssertTrue(waitFor(note, labelContains: "已切換為快速模式", timeout: 20), "did not finish: \(said(note))")
        XCTAssertTrue(poll(timeout: 5) { toggle.value as? String == "1" }, "the switch went back off")
        snapshot("37-fast-on")
        element("meta-done").tap()
        XCTAssertTrue(waitFor(bar, labelContains: "⚡", timeout: 15), "the chat's top line has no lightning: \(said(bar))")
        // Off again, for the tests after this one.
        bar.tap()
        XCTAssertTrue(revealInSheet(toggle), "the switch is gone")
        XCTAssertTrue(poll(timeout: 5) { toggle.isEnabled && toggle.value as? String == "1" }, "the sheet shows it off")
        XCTAssertTrue(flip(toggle, until: note), "the switch did not start switching back: \(said(note))")
        XCTAssertTrue(waitFor(note, labelContains: "已切換為標準模式", timeout: 20), "did not switch back: \(said(note))")
        element("meta-done").tap()
    }

    func test38ClaudeUpdateIsPressedOnlyFromThePhone() throws {
        let helper = try helperSettings()
        let port = try XCTUnwrap(ProcessInfo.processInfo.environment["DESK_POPUP_PORT"], "DESK_POPUP_PORT not set")
        launch(pc: "示範電腦|\(helper.host)|\(port)|\(helper.token)")
        openPC()
        // Helper 0.5.30 (11/01): memory nearly full, a leaking Steam freed on its own, and a newer
        // helper on disk that the phone restarts into.
        let memory = element("pc-memory")
        XCTAssertTrue(memory.waitForExistence(timeout: 15), "no memory row")
        XCTAssertTrue(memory.label.contains("92%"), "memory: \(said(memory))")
        XCTAssertTrue(waitFor(element("pc-memory-action"), labelContains: "已自動關掉", timeout: 90),
                      "what was freed is not shown: \(said(element("pc-memory-action")))")
        XCTAssertTrue(element("pc-memory-top").label.contains("247 萬個 handle"), "top: \(said(element("pc-memory-top")))")
        let restart = element("helper-restart")
        XCTAssertTrue(restart.exists && restart.label.contains("9.9.9"), "no restart for the newer helper: \(said(restart))")
        snapshot("38-memory-and-helper")
        restart.tap()
        let restartConfirm = app.buttons["重啟小幫手"].firstMatch
        XCTAssertTrue(restartConfirm.waitForExistence(timeout: 5), "restarting the helper was not confirmed first")
        restartConfirm.tap()
        XCTAssertTrue(waitFor(element("helper-restart-note"), labelContains: "已換成", timeout: 40),
                      "the restart did not finish: \(said(element("helper-restart-note")))")
        XCTAssertFalse(element("helper-restart").exists, "the button stays after restarting")
        let button = element("claude-update")
        XCTAssertTrue(reveal(button), "no update button for Claude's downloaded version")
        XCTAssertTrue(button.label.contains("4.30.0"), "the button does not name the version: \(said(button))")
        XCTAssertTrue(element("app-row-claude").label.contains("已下載"), "the Claude row does not say: \(said(element("app-row-claude")))")
        // Codex's own "有可用的更新" is only done at the PC: named after its version (helper 0.5.30, 11/01).
        XCTAssertTrue(element("app-row-codex").label.contains("左下角的「有可用的更新」"),
                      "the Codex row does not say: \(said(element("app-row-codex")))")
        snapshot("38a-update-waiting")
        let note = element("claude-update-note")
        func pressUpdate() {
            XCTAssertTrue(reveal(element("claude-update")), "the update button is gone")
            let confirm = app.buttons["重新啟動以更新"].firstMatch
            // The row is on screen and settled, and still the tap can be dropped while the page
            // is rebuilt around it (iPhone run 42758950390, fail-L846: the button in view, no
            // confirmation after 5 s): when nothing came, it is tapped once more.
            for _ in 0 ..< 2 {
                element("claude-update").tap()
                if confirm.waitForExistence(timeout: 8) { break }
            }
            XCTAssertTrue(confirm.exists, "no confirmation before ending Claude Code sessions")
            XCTAssertTrue(text("Claude Code 工作").exists, "the confirmation does not say what is lost")
            confirm.tap()
        }
        // Claude Code is working (fake): Claude asks on the PC first, and the phone answers (10/30).
        pressUpdate()
        XCTAssertTrue(waitFor(revealing: note, labelContains: "仍在處理中", timeout: 30), "the PC's question is not mentioned: \(said(note))")
        // The question is listed at the top of the PC page, above the memory rows (0.6.3): the
        // update button sits far below it, and a list builds only the rows on screen.
        let cancel = element("popup-button-取消")
        XCTAssertTrue(poll(timeout: 30) { self.reveal(cancel) }, "Claude's question is not shown with its buttons")
        XCTAssertTrue(element("popup-button-等待 Claude").exists && element("popup-button-仍要更新").exists, "buttons missing")
        snapshot("38b-claude-asks")
        XCTAssertTrue(reveal(cancel), "the cancel button cannot be reached")
        cancel.tap()
        let sure = app.buttons["按「取消」"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 5), "pressing was not confirmed first")
        sure.tap()
        XCTAssertTrue(waitFor(element("popup-result"), labelContains: "已在電腦上按「取消」", timeout: 25),
                      "result says \(said(element("popup-result")))")
        XCTAssertTrue(poll(timeout: 15) { !self.element("popup-button-取消").exists }, "the question is still shown")
        XCTAssertTrue(reveal(element("claude-update")), "cancelling took the update button away")
        snapshot("38c-cancelled")
        // Again, and this time update anyway: it updates.
        pressUpdate()
        // Back at the top of the page, which the update button has scrolled away, and the list
        // builds no row off screen: look for it as for 取消 above, not only wait (CI run
        // 42506489990: the note told of the question while its card was not built).
        let quit = element("popup-button-仍要更新")
        XCTAssertTrue(poll(timeout: 30) { self.reveal(quit) }, "Claude's question did not come back")
        XCTAssertTrue(reveal(quit), "the quit button cannot be reached")
        quit.tap()
        let sureQuit = app.buttons["按「仍要更新」"].firstMatch
        XCTAssertTrue(sureQuit.waitForExistence(timeout: 5), "pressing was not confirmed first")
        sureQuit.tap()
        XCTAssertTrue(waitFor(element("popup-result"), labelContains: "已在電腦上按「仍要更新」", timeout: 25),
                      "result says \(said(element("popup-result")))")
        XCTAssertTrue(poll(timeout: 90) { !element("claude-update").exists }, "the button stays after updating")
        XCTAssertTrue(element("app-version-claude").label.contains("4.30.0"), "version: \(said(element("app-version-claude")))")
        XCTAssertTrue(waitFor(revealing: note, labelContains: "已更新為 4.30.0", timeout: 45), "the note still talks of the question: \(said(note))")
        snapshot("38d-updated")
    }

    func test39HugeMessagesAfterASavedCopyStillEndAtTheNewest() throws {
        let helper = try helperSettings()
        let path = "/v1/codex/sessions/\(codexX)"
        func written(_ reply: String) -> Bool {
            let events = ask(helper, "\(path)/events?after=0")?["events"] as? [[String: Any]] ?? []
            return events.contains { $0["text"] as? String == reply }
        }
        try launchWithHelper()
        openChat("codex", codexX)
        XCTAssertTrue(element("bubble-reply").waitForExistence(timeout: 15), "the conversation did not load")
        app.navigationBars.buttons.element(boundBy: 0).tap()  // the phone keeps this copy
        let row = element("session-row-\(codexX)")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "back on the list")
        // Meanwhile two huge messages come on the PC, then a short one (10/30: it stopped in the
        // middle of a long blue bubble). The fake echoes a message's first 30 characters.
        let huge = String(repeating: "很長的貼上內容，一行接一行。", count: 400)
        for (n, message) in ["甲：" + huge, "乙：" + huge, "尾巴第 39 則"].enumerated() {
            ask(helper, "\(path)/messages", body: ["text": message, "clientMsgId": UUID().uuidString, "force": true])
            XCTAssertTrue(poll(timeout: 30) { written("（示範）收到：\(message.prefix(30))") }, "reply \(n + 1) was not written")
        }
        row.tap()
        let newest = text("（示範）收到：尾巴第 39 則")
        if !newest.waitForExistence(timeout: 25) {
            // Failed twice on CI (10/30) after passing twice: say what the screen holds, so the
            // log tail tells whether the rows came at all or the view stopped short of them.
            let replies = app.descendants(matching: .any).matching(identifier: "bubble-reply").allElementsBoundByIndex
            let users = app.descendants(matching: .any).matching(identifier: "bubble-user").allElementsBoundByIndex
            let shown = (replies + users).filter { self.onScreen($0) }.map { String($0.label.prefix(24)) }
            let events = ask(helper, "\(path)/events?after=0")?["events"] as? [[String: Any]] ?? []
            snapshot("39-stuck")
            let texts = app.staticTexts.allElementsBoundByIndex.prefix(12).map { String($0.label.prefix(16)) }
            XCTFail("the new messages did not come: title \(said(app.navigationBars.firstMatch)), \(app.staticTexts.count) texts "
                    + "\(texts), \(replies.count) replies and \(users.count) user bubbles in the tree, "
                    + "on screen \(shown), bar \(element("chat-scrollbar").exists) \(element("chat-scrollbar").value ?? "-"), "
                    + "landing \(element("chat-landing").exists), "
                    + "error \(said(element("chat-error"))), "
                    + "helper has \(events.count) events, last: \(String((events.last?["text"] as? String ?? "").prefix(30)))")
        }
        // The last reply is static text. Check its visible frame after layout settles.
        // XCTest can throw when sampling a text activation point during scrolling.
        let input = element("chat-input")
        let landed = poll(timeout: 8) {
            guard self.onScreen(newest), let reply = self.look(newest)?.frame,
                  let composer = self.look(input)?.frame else { return false }
            return !reply.isEmpty && reply.maxY <= composer.minY && !self.element("chat-landing").exists
        }
        snapshot("39-newest-after-huge")
        XCTAssertTrue(landed, "it did not end at the newest message after the huge ones")
    }

    func test40ToolCallsInARowFoldIntoOneLine() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 30), "chat did not load (the huge messages of test39 are in this chat)")
        let input = element("chat-input")
        input.tap()
        input.typeText("多工具 列出檔案")
        app.buttons["chat-send"].tap()
        XCTAssertTrue(text("（示範）收到：多工具 列出檔案").waitForExistence(timeout: 30), "the reply did not come")
        let group = element("tool-group")
        XCTAssertTrue(reveal(group), "the tool calls were not folded into one line")
        XCTAssertTrue(group.label.contains("已執行 2 個指令") && group.label.contains("已讀取 1 個檔案"), "the fold says: \(group.label)")
        XCTAssertFalse(element("tool-Read").exists, "the inner rows show while folded")
        snapshot("40-tools-folded")
        group.tap()
        XCTAssertTrue(element("tool-Read").waitForExistence(timeout: 5), "opening the fold did not show the rows")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "tool-Bash").count, 2, "two Bash rows expected")
        snapshot("40-tools-open")
    }

    func test41TaskListShowsUnderTheChat() throws {
        try launchWithHelper()
        openChat("claude", claudeA)
        XCTAssertTrue(text("整理好了，安裝段落改成三步").waitForExistence(timeout: 30), "chat did not load (the huge messages of test39 are in this chat)")
        let input = element("chat-input")
        input.tap()
        input.typeText("計畫 做三件事")
        app.buttons["chat-send"].tap()
        let card = element("plan-card")
        XCTAssertTrue(card.waitForExistence(timeout: 20), "the task list did not show")
        XCTAssertTrue(card.label.contains("任務 1/3") && card.label.contains("改程式"), "the card says: \(card.label)")
        snapshot("41-plan-closed")
        card.tap()
        XCTAssertTrue(poll(timeout: 5) { self.app.descendants(matching: .any).matching(identifier: "plan-item").count == 3 },
                      "the steps did not open")
        snapshot("41-plan-open")
    }

    /// The shared clipboard (helper 0.5.40): the fixture items newest first, a tap copies one to
    /// this phone (shown by its check mark), and text typed here reaches the PC and comes back in
    /// the list as the phone's. The fake helper's folder is shared by the tests of one run, so the row count is
    /// not asserted.
    func test42SharedClipboardListsCopiesAndSends() throws {
        try launchWithHelper()
        let link = element("clipboard-link")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "clipboard link missing")
        XCTAssertTrue(settled(link), "the clipboard link keeps moving")
        link.tap()
        let newest = element("clipboard-row-1762560120000_手機")
        XCTAssertTrue(newest.waitForExistence(timeout: 15), "the fixture items did not load")
        XCTAssertTrue(newest.label.contains("https://example.com/tn12/weekly-report"), "the row says: \(newest.label)")
        XCTAssertTrue(reveal(element("clipboard-row-1762560060000_示範電腦")), "the picture item is missing")
        XCTAssertTrue(reveal(element("clipboard-row-1762560000000_家裡")), "the oldest text item is missing")
        snapshot("42-clipboard-list")
        // A tap on the picture opens it full size (its share sheet saves it to Photos); the row
        // itself never copies (asked 11/9).
        let picture = element("clipboard-row-1762560060000_示範電腦")
        XCTAssertTrue(reveal(picture), "the picture row is not on screen")
        picture.tap()
        XCTAssertTrue(element("picture-viewer").waitForExistence(timeout: 10), "the picture did not open")
        snapshot("42-clipboard-picture")
        app.buttons["關閉"].tap()
        XCTAssertTrue(poll(timeout: 5) { !self.element("picture-viewer").exists }, "the picture viewer stayed open")
        // Only the copy button copies. The newest row is a web address, which a tap would hand to
        // the browser, so the test does not tap the row itself. The app leaves the system
        // pasteboard alone under test (its sync with the Mac hangs a headless runner); the
        // button's check mark says the copy happened.
        let copy = app.buttons["clipboard-copy-1762560120000_手機"]
        XCTAssertTrue(reveal(copy), "the copy button of the newest row is not on screen")
        copy.tap()
        XCTAssertTrue(waitFor(copy, labelContains: "已複製到手機", timeout: 10), "no check mark after copying: \(copy.label)")
        // A vertical TextField is a text view to XCUITest, so look it up by identifier only.
        let input = element("clipboard-text")
        XCTAssertTrue(reveal(input), "the text box is missing")
        input.tap()
        input.typeText("從模擬器送到電腦")
        app.buttons["clipboard-send"].tap()
        XCTAssertTrue(waitFor(element("clipboard-note"), labelContains: "已送到 示範電腦", timeout: 15),
                      "the note says: \(said(element("clipboard-note")))")
        let sent = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'clipboard-row-' AND label CONTAINS '從模擬器送到電腦'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 15), "the text sent did not come back in the list")
        XCTAssertTrue(sent.label.contains("手機"), "the row is not marked as the phone's: \(sent.label)")
        snapshot("42-clipboard-sent")
    }

    /// The webcam page (helper 0.5.41): frames keep arriving while it is open.
    func test43CameraStreamsWhileThePageIsOpen() throws {
        try launchWithHelper()
        openPC()
        XCTAssertTrue(element("pc-presence").waitForExistence(timeout: 30), "PC state did not load")
        let row = element("pc-camera")
        XCTAssertTrue(reveal(row), "camera row missing")
        row.tap()
        XCTAssertTrue(element("camera-image").waitForExistence(timeout: 15), "the camera picture did not load")
        XCTAssertTrue(waitFor(element("camera-note"), labelContains: "省流量：每秒約", timeout: 10), "frames did not keep coming")
        // The light the fake helper watches in this picture (helper 0.5.45): its state and today's changes.
        XCTAssertTrue(waitFor(element("camera-light"), labelContains: "玻璃門：亮著", timeout: 15), "the watched light is missing")
        XCTAssertTrue(waitFor(element("camera-light-today"), labelContains: "08:05 亮、12:01 暗", timeout: 5), "today's changes are missing")
        snapshot("43-camera")
        app.buttons["camera-clear"].tap()
        XCTAssertTrue(waitFor(element("camera-note"), labelContains: "清晰：每秒約", timeout: 10), "the clear picture did not take over")
        snapshot("43-camera-clear")
    }

    // MARK: - Helpers

    /// How many photos the fake helper's transcript of `session` holds from the user.
    private func userPhotos(_ helper: Helper, session: String) -> Int? {
        guard let url = URL(string: "http://\(helper.host):\(helper.port)/v1/claude/sessions/\(session)/events?after=0") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("Bearer \(helper.token)", forHTTPHeaderField: "Authorization")
        var count: Int?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let page = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            count = (page?["events"] as? [[String: Any]])?.filter {
                $0["kind"] as? String == "user" && $0["text"] as? String == "[圖片]"
            }.count
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 6)
        return count
    }

    private struct Helper {
        let host: String
        let port: String
        let token: String
    }

    private func helperSettings() throws -> Helper {
        let environment = ProcessInfo.processInfo.environment
        func value(_ key: String) throws -> String {
            try XCTUnwrap(environment[key], "\(key) not set: run through scripts/build.sh, which serves the fake helper")
        }
        return Helper(host: try value("DESK_HELPER_HOST"), port: try value("DESK_HELPER_PORT"),
                      token: try value("DESK_HELPER_TOKEN"))
    }

    private func launch(pc: String?, openURL: String? = nil, environment: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchEnvironment["DESK_UI_TEST"] = "1"
        if let pc { app.launchEnvironment["DESK_UI_PC"] = pc }
        if let openURL { app.launchEnvironment["DESK_UI_OPEN_URL"] = openURL }
        app.launchEnvironment.merge(environment) { $1 }
        app.launch()
    }

    /// Asks the fake helper directly (not through the app), e.g. to write to a conversation.
    @discardableResult
    private func ask(_ helper: Helper, _ path: String, body: [String: Any]? = nil) -> [String: Any]? {
        guard let url = URL(string: "http://\(helper.host):\(helper.port)\(path)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Bearer \(helper.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        var out: [String: Any]?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            out = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 12)
        return out
    }

    /// What the fake helper on `port` says about Codex's window, asked directly.
    private func codexWindowOpen(_ helper: Helper, port: String) -> Bool? {
        guard let url = URL(string: "http://\(helper.host):\(port)/v1/state") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("Bearer \(helper.token)", forHTTPHeaderField: "Authorization")
        var running: Bool?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let state = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            let apps = state?["apps"] as? [String: Any]
            running = (apps?["codex"] as? [String: Any])?["running"] as? Bool
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 6)
        return running
    }

    private func launchWithHelper(openURL: String? = nil, environment: [String: String] = [:]) throws {
        let helper = try helperSettings()
        launch(pc: "示範電腦|\(helper.host)|\(helper.port)|\(helper.token)", openURL: openURL, environment: environment)
    }

    /// An element's label for a failure message; reading a missing element's label fails the test.
    private func said(_ element: XCUIElement) -> String {
        look(element)?.label ?? "（畫面上沒有）"
    }

    /// One look at an element, or nil when it is not there. Asking `exists` and then reading its
    /// `label` or `frame` looks twice, and a row SwiftUI rebuilds in between fails the test outright
    /// ("Failed to get matching snapshot", iPad run 42511452483, test38: the helper's restart note).
    private func look(_ element: XCUIElement) -> XCUIElementSnapshot? {
        try? element.snapshot()
    }

    private func openAddForm() {
        let add = element("pc-add")
        XCTAssertTrue(add.waitForExistence(timeout: 10), "add button missing")
        add.tap()
        XCTAssertTrue(app.textFields["pc-name"].waitForExistence(timeout: 5), "form did not open")
    }

    private func openPC() {
        let row = element("pc-row-示範電腦")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "preset PC missing")
        XCTAssertTrue(settled(row), "the PC row keeps moving")
        row.tap()
        // The status refresh can redraw the row as it is tapped. In that case the
        // list stays on screen (run 46420844170). Retry only on that same list.
        let list = app.navigationBars["桌面遙控"]
        if !poll(timeout: 3, { !list.exists }), list.exists, row.isHittable {
            row.tap()
        }
    }

    private func openSessions(_ app: String) {
        openPC()
        // Rows move down when the PC's state arrives; a tap during that layout change was lost
        // (CI 10/27, once the state also carried plan limits), so wait for it first.
        // 30 s: the iPad runner once took longer than 10 s for the first state (run 43563469463).
        XCTAssertTrue(element("pc-presence").waitForExistence(timeout: 30), "PC state did not load")
        let row = element("app-row-\(app)")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(app) row missing")
        // The memory, pop-up and usage rows of the state can still push it down after the
        // presence row is there; a tap on a moving row was lost (iPad run 42459465153, test14).
        XCTAssertTrue(settled(row), "the \(app) row keeps moving")
        row.tap()
    }

    /// Opens the folded runs of tool calls that are on the screen now (no scrolling: a search
    /// that scrolls the whole chat left the next `reveal` short of its row, CI 10/31).
    private func openToolGroups() {
        for _ in 0 ..< 3 {
            let group = element("tool-group")
            guard group.exists, group.isHittable else { return }
            let label = group.label
            group.tap()
            _ = poll(timeout: 2) { !group.exists || group.label != label }
        }
    }

    private func openChat(_ app: String, _ id: String) {
        openSessions(app)
        let row = element("session-row-\(id)")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "conversation \(id) missing")
        XCTAssertTrue(settled(row), "the conversation row keeps moving")
        row.tap()
    }

    private func type(_ text: String, into field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 5), "field missing")
        field.tap()
        field.typeText(text)
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ fragment: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", fragment)).firstMatch
    }

    private func waitFor(_ element: XCUIElement, labelContains text: String, timeout: TimeInterval) -> Bool {
        poll(timeout: timeout) {
            guard let seen = self.look(element) else { return false }
            return seen.label.contains(text) || ((seen.value as? String)?.contains(text) ?? false)
        }
    }

    /// Like waitFor, scrolling to the element while the list has not built it (the update note
    /// sits below the fold on the longer PC page of 0.6.3, CI 11/02).
    /// Reading a label needs the row built, not tapped: `reveal` asked the note whether it was
    /// hittable while its text was being replaced, and that fails the test outright ("activation
    /// point invalid", toolbox release run 42187212800, 11/06; test38 had failed before as well).
    private func waitFor(revealing element: XCUIElement, labelContains text: String, timeout: TimeInterval) -> Bool {
        poll(timeout: timeout) {
            if !element.exists { self.scrollUntilBuilt(element) }
            return self.look(element)?.label.contains(text) ?? false
        }
    }

    private func scrollUntilBuilt(_ element: XCUIElement) {
        for _ in 0 ..< 6 where !element.exists { drag(towardsEnd: false) }
        for _ in 0 ..< 12 where !element.exists { drag(towardsEnd: true) }
    }

    /// Scrolls until the element is on screen and hittable, and has stopped moving.
    /// Drags without a flick (`drag`): a flicked list coasts on, so a check could find the row
    /// passing by, the next flick carry it off again, and the tap that followed only stopped the
    /// coasting list (test27 "no mode progress", test38 "cancelling took the update button away").
    /// Towards the element once the list has built it; before that up the page, then down.
    private func reveal(_ element: XCUIElement) -> Bool {
        // On screen first: asking an off-screen card's button whether it is hittable fails the
        // test outright ("activation point invalid", CI 11/02).
        let visible = { element.exists && self.onScreen(element) && element.isHittable }
        if poll(timeout: 2, visible) { return settled(element) }
        var searched = 0
        for _ in 0 ..< 18 {
            let towardsEnd: Bool
            if let frame = look(element)?.frame {
                towardsEnd = frame.midY > app.windows.firstMatch.frame.midY
            } else {
                towardsEnd = searched >= 6
                searched += 1
            }
            drag(towardsEnd: towardsEnd)
            if poll(timeout: 1, visible) { return settled(element) }
        }
        return false
    }

    /// Moves the page by about a third of its height and holds before lifting the finger, so
    /// the list stops where it was dragged to instead of coasting.
    private func drag(towardsEnd: Bool, in area: XCUIElement? = nil) {
        let target = area ?? app.windows.firstMatch
        let from = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardsEnd ? 0.7 : 0.35))
        let to = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardsEnd ? 0.35 : 0.7))
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// True once the element's frame stays put for a moment: a sheet sliding in, or rows still
    /// shifting while a page fills in, take a tap at the wrong place or drop it.
    private func settled(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        var last = CGRect.null
        return poll(timeout: timeout) {
            guard let now = self.look(element)?.frame else {
                last = .null
                return false
            }
            defer { last = now }
            return now == last && !now.isEmpty
        }
    }

    private func inside(_ element: XCUIElement, _ area: XCUIElement) -> Bool {
        guard let box = look(area)?.frame, let frame = look(element)?.frame else { return false }
        return box.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// The open sheet's list (the chat behind it is a scroll view, not a list).
    private var sheetList: XCUIElement {
        look(app.collectionViews.firstMatch) != nil ? app.collectionViews.firstMatch : app.tables.firstMatch
    }

    /// Flips a switch at its knob and waits for what it starts. A sheet that has just come up
    /// does not take touches until it has finished sliding in, and its rows report their final
    /// place before that (iPad run 42463296836: the fast switch's second tap did nothing); only
    /// when nothing started is it tapped once more, so it is never flipped twice.
    private func flip(_ toggle: XCUIElement, until started: XCUIElement) -> Bool {
        guard settled(toggle) else { return false }
        for _ in 0 ..< 2 {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            if started.waitForExistence(timeout: 3) { return true }
        }
        return false
    }

    /// A list row just below the screen's edge already exists and reports itself hittable, so
    /// `reveal` tapped it without scrolling and the tap landed off screen (CI 11/02: the PC page's
    /// memory rows pushed Claude's row there). Its middle has to be inside the window, and not
    /// under the navigation bar or the bottom tab bar either: the list runs on beneath both, and a
    /// row there also reports itself hittable while a tap on it lands on the bar (CI run
    /// 42490517389, test38: Claude's 取消 sat under the title and the tap did nothing). The bars
    /// are only counted where they are (iOS 26 puts an iPad's tab bar at the top).
    private func onScreen(_ element: XCUIElement) -> Bool {
        let window = app.windows.firstMatch.frame
        var top = window.minY + 40
        var bottom = window.maxY - 40
        let nav = app.navigationBars.firstMatch
        if nav.exists, nav.frame.maxY < window.midY { top = max(top, nav.frame.maxY) }
        let tabs = app.tabBars.firstMatch
        if tabs.exists, tabs.frame.minY > window.midY { bottom = min(bottom, tabs.frame.minY) }
        guard let frame = look(element)?.frame else { return false }
        return frame.midY > top && frame.midY < bottom && frame.midX > window.minX && frame.midX < window.maxX
    }

    /// Taps until `next` shows: a row that moves while the PC page is still filling in (the
    /// memory rows, CI 11/01) can swallow the tap.
    private func tap(_ row: XCUIElement, until next: XCUIElement) -> Bool {
        for attempt in 1 ... 3 {
            guard reveal(row) else {
                snapshot("tap-\(attempt)-row-gone")
                return next.exists
            }
            row.tap()
            if next.waitForExistence(timeout: 5) { return true }
            snapshot("tap-\(attempt)-no-change")  // what the tap left on screen (CI 11/02: test32)
        }
        return false
    }

    /// Scrolls a sheet's list up only: a downward swipe at the top of a sheet closes it (CI 10/27).
    /// Without a flick and by where the row is, as `reveal`.
    private func revealInSheet(_ element: XCUIElement) -> Bool {
        // Right after the tap that opens the sheet neither list is there yet, and asking the
        // missing table for its frame fails the test outright (iPad run 42758950390, test26:
        // "No matches found for … Descendants matching type Table"): wait for the sheet first.
        // Looked at, not asked `exists`: on a slow iPad runner `exists` once took too long behind
        // the chat and failed the test outright (run 44319237149, test26: "Failed to get matching
        // snapshots: Timed out while evaluating UI query"); a look that times out is only a miss.
        guard poll(timeout: 10, { self.look(self.app.collectionViews.firstMatch) != nil || self.look(self.app.tables.firstMatch) != nil }) else {
            return false
        }
        let list = sheetList
        let visible = { self.inside(element, list) && element.isHittable }
        if poll(timeout: 2, visible) { return settled(element) }
        for _ in 0 ..< 10 {
            drag(towardsEnd: true, in: list)
            if poll(timeout: 1, visible) { return settled(element) }
        }
        return false
    }

    private func poll(timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return condition()
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

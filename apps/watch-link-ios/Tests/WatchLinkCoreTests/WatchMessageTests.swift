import XCTest
@testable import WatchLinkCore

final class WatchMessageTests: XCTestCase {

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    func testParsesWatchMessages() {
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"sync\"}".utf8)), .sync)
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"find\"}".utf8)), .findPhone)
        let status = WatchMessage.parse(Data("{\"t\":\"status\",\"battery\":81,\"charging\":true,\"steps\":4321,\"atMs\":1700000000000}".utf8))
        XCTAssertEqual(status, .status(WatchStatus(battery: 81, charging: true, steps: 4321, atMs: 1_700_000_000_000)))
    }

    func testStatusToleratesMissingFieldsAndRejectsUnknown() {
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"status\"}".utf8)),
                       .status(WatchStatus(battery: -1, charging: false, steps: -1, atMs: 0)))
        XCTAssertNil(WatchMessage.parse(Data("{\"t\":\"other\"}".utf8)))
        XCTAssertNil(WatchMessage.parse(Data("garbage".utf8)))
    }

    func testFindWatchCommandIsValidJson() throws {
        let on = try JSONSerialization.jsonObject(with: PhoneCommand.findWatch(on: true)) as? [String: Any]
        XCTAssertEqual(on?["t"] as? String, "find")
        XCTAssertEqual(on?["on"] as? Bool, true)
        let off = try JSONSerialization.jsonObject(with: PhoneCommand.findWatch(on: false)) as? [String: Any]
        XCTAssertEqual(off?["on"] as? Bool, false)
    }

    func testRecordKeepsDailyMaximumAndTrimsOldDays() {
        var h = StepHistory.record([:], day: "2026-11-28", steps: 3000)
        h = StepHistory.record(h, day: "2026-11-28", steps: 2500)
        XCTAssertEqual(h["2026-11-28"], 3000)
        h = StepHistory.record(h, day: "2026-11-28", steps: -1)
        XCTAssertEqual(h["2026-11-28"], 3000)
        h = StepHistory.record(h, day: "2026-11-29", steps: 10, keep: 1)
        XCTAssertEqual(h, ["2026-11-29": 10])
    }

    func testStreakCountsBackFromYesterdayWhenTodayIsNotDone() {
        let history = ["2026-11-25": 9000, "2026-11-26": 8000, "2026-11-27": 12000, "2026-11-28": 500]
        XCTAssertEqual(StepHistory.streak(history, goal: 8000, today: date(2026, 11, 28), calendar: calendar), 3)
        XCTAssertEqual(StepHistory.streak(history, goal: 8000, today: date(2026, 11, 27), calendar: calendar), 3)
        XCTAssertEqual(StepHistory.streak(history, goal: 10000, today: date(2026, 11, 28), calendar: calendar), 1)
        XCTAssertEqual(StepHistory.streak([:], goal: 8000, today: date(2026, 11, 28), calendar: calendar), 0)
        XCTAssertEqual(StepHistory.dayKey(date(2026, 1, 5), calendar: calendar), "2026-01-05")
        XCTAssertEqual(StepHistory.recent(history, days: 3, today: date(2026, 11, 28), calendar: calendar), [8000, 12000, 500])
    }
}

final class VoiceNavigationMessageTests: XCTestCase {
    func testParsesNavigateAndStop() {
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"navigate\",\"q\":\" 台北車站 \",\"mode\":\"scooter\"}".utf8)),
                       .navigate(query: "台北車站", mode: "scooter"))
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"navigate\",\"q\":\"101\"}".utf8)),
                       .navigate(query: "101", mode: "scooter"))
        XCTAssertNil(WatchMessage.parse(Data("{\"t\":\"navigate\",\"q\":\"  \"}".utf8)))
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"navigate_stop\"}".utf8)), .stopNavigation)
    }

    func testPlaceChoicesOrderAndMessages() {
        let items = [
            PlaceChoice(name: "工研院六甲院區", detail: "台南市", meters: 92_000),
            PlaceChoice(name: "工研院中興院區", detail: "竹東鎮", meters: 3_200),
            PlaceChoice(name: "工研院中興院區", detail: "竹東鎮", meters: 3_200),
            PlaceChoice(name: "工研院光復院區", detail: "新竹市", meters: 8_500),
            PlaceChoice(name: "工研院南分院", detail: "台南市", meters: 95_000),
            PlaceChoice(name: "工研院宿舍", detail: "竹東鎮", meters: 100),
        ]
        // 留最相關的前四筆（重複的不算），再由近到遠
        XCTAssertEqual(PlaceChoices.order(items), [1, 3, 0, 4])
        XCTAssertEqual(PlaceChoices.order([items[0]]), [0])
        XCTAssertEqual(PlaceChoices.order([items[1], items[2]]), [0])
        XCTAssertEqual(String(decoding: PhoneCommand.choices(query: "工研院", items: [items[1]]), as: UTF8.self),
                       "{\"items\":[{\"d\":\"竹東鎮\",\"m\":3200,\"n\":\"工研院中興院區\"}],\"q\":\"工研院\",\"t\":\"choices\"}")
        XCTAssertEqual(WatchMessage.parse(Data("{\"t\":\"choose\",\"i\":2}".utf8)), .choose(2))
        XCTAssertNil(WatchMessage.parse(Data("{\"t\":\"choose\"}".utf8)))
        XCTAssertNil(WatchMessage.parse(Data("{\"t\":\"choose\",\"i\":-1}".utf8)))
    }
}

final class VoiceQueryTests: XCTestCase {
    func testNearestAndCategories() {
        var r = VoiceQuery.parse("最近的加油站")
        XCTAssertEqual(r.query, "加油站"); XCTAssertTrue(r.nearest)
        r = VoiceQuery.parse("找附近的餐廳")
        XCTAssertEqual(r.query, "餐廳"); XCTAssertTrue(r.nearest)
        r = VoiceQuery.parse("離我最近的全聯")
        XCTAssertEqual(r.query, "全聯"); XCTAssertTrue(r.nearest)
        r = VoiceQuery.parse("便利商店")
        XCTAssertEqual(r.query, "便利商店"); XCTAssertTrue(r.nearest)
        r = VoiceQuery.parse(" 台北車站 ")
        XCTAssertEqual(r.query, "台北車站"); XCTAssertFalse(r.nearest)
        r = VoiceQuery.parse("附近")
        XCTAssertEqual(r.query, "附近"); XCTAssertFalse(r.nearest)
    }
}

final class VoiceRequestTests: XCTestCase {
    func testSpokenSentencesAndAudioMessage() {
        XCTAssertEqual(VoiceQuery.request("導航到台北車站。"), .go("台北車站"))
        XCTAssertEqual(VoiceQuery.request("帶我去最近的加油站"), .go("最近的加油站"))
        XCTAssertEqual(VoiceQuery.request("板橋大遠百"), .go("板橋大遠百"))
        XCTAssertEqual(VoiceQuery.request("去"), .go("去"))
        XCTAssertEqual(VoiceQuery.request("幫我結束導航！"), .stop)
        XCTAssertNil(VoiceQuery.request(" 。 "))
        let audio = Data([0, 1, 2, 0x7B])
        XCTAssertEqual(WatchMessage.parse(WatchMessage.voiceMagic + audio), .voice(audio))
        XCTAssertNil(WatchMessage.parse(WatchMessage.voiceMagic))
        XCTAssertEqual(String(decoding: PhoneCommand.heard(text: "去\"A\"店"), as: UTF8.self),
                       "{\"t\":\"heard\",\"text\":\"去\\\"A\\\"店\"}")
        XCTAssertEqual(String(decoding: PhoneCommand.heard(text: "", problem: "沒聽清楚"), as: UTF8.self),
                       "{\"error\":\"沒聽清楚\",\"t\":\"heard\",\"text\":\"\"}")
    }
}

final class ContactPayloadTests: XCTestCase {
    func testNormalizesPhoneNumbers() {
        XCTAssertEqual(ContactPayload.normalize("0912-345 678"), "0912345678")
        XCTAssertEqual(ContactPayload.normalize("+886 (912) 345-678"), "+886912345678")
        XCTAssertEqual(ContactPayload.normalize("分機"), "")
    }

    func testEncodeSkipsIncompleteContactsAndHonoursLimit() throws {
        let data = ContactPayload.encode([
            ContactEntry(name: "王小明", phones: ["0912-345-678", ""]),
            ContactEntry(name: "  ", phones: ["0911111111"]),
            ContactEntry(name: "沒有電話", phones: []),
            ContactEntry(name: "陳大文", phones: ["02 2345 6789"]),
            ContactEntry(name: "超過上限", phones: ["0933333333"]),
        ], limit: 2)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(object?["t"] as? String, "contacts")
        let list = object?["list"] as? [[String: Any]]
        XCTAssertEqual(list?.count, 2)
        XCTAssertEqual(list?.first?["n"] as? String, "王小明")
        XCTAssertEqual(list?.first?["p"] as? [String], ["0912345678"])
        XCTAssertEqual(list?.last?["n"] as? String, "陳大文")
    }
}

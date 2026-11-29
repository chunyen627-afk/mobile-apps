import Foundation
import XCTest
@testable import WatchLinkCore

final class HealthHistoryTests: XCTestCase {
    let midnight = 1_728_000_000
    var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    func testHealthWireAndIndependentAcknowledgements() throws {
        let msg = try XCTUnwrap(WatchMessage.parse(Data(#"{"t":"health","hr":[],"sl":[[100,1]]}"#.utf8)))
        guard case .health(let batch) = msg else { return XCTFail("unexpected message") }
        XCTAssertEqual(String(decoding: batch.acknowledgement, as: UTF8.self), #"{"t":"health_ack","hr":-1,"sl":100}"#)
        for raw in [#"{"t":"health","hr":[[1,60,80,90,1]],"sl":[[100,1]]}"#,
                    #"{"t":"health","hr":[],"sl":[[100,3]]}"#, #"{"t":"health","hr":[]}"#] {
            XCTAssertNil(WatchMessage.parse(Data(raw.utf8)))
        }
    }

    func testWeightedReplayQuietAndRetention() throws {
        let k = midnight / 600
        let batch = HealthBatch(hr: [[k,60,54,64,3],[k+1,100,90,115,1],[k-144*100,80,80,80,1]],
                                sl: [[midnight,0],[midnight+650,2]])
        var h = HealthHistory()
        let now = Date(timeIntervalSince1970: Double(midnight+3600))
        h.merge(batch, now: now)
        h.merge(batch, now: now)
        let d = try XCTUnwrap(h.recent(now: now, calendar: calendar).last)
        XCTAssertEqual(d.low,54)
        XCTAssertEqual(d.high,115)
        XCTAssertEqual(d.mean,70)
        XCTAssertEqual(d.quietMean,60)
        let older = now.addingTimeInterval(-100*86_400)
        XCTAssertNil(h.recent(now: older, calendar: calendar).last?.mean)
    }

    func testSleepAcrossMidnightExcludesAwakeTimeAndOpenInterval() throws {
        let events = [[midnight-3600,1],[midnight+3600,0],[midnight+5400,1],
                      [midnight+7200,0],[midnight+8000,1]]
        var h = HealthHistory()
        let now = Date(timeIntervalSince1970: Double(midnight+9000))
        h.merge(HealthBatch(hr: [], sl: events), now: now)
        let d = try XCTUnwrap(h.recent(now: now, calendar: calendar).last)
        XCTAssertEqual(d.sleepSeconds,9000)
        XCTAssertEqual(d.sleepStart?.timeIntervalSince1970,Double(midnight-3600))
        XCTAssertEqual(d.sleepEnd?.timeIntervalSince1970,Double(midnight+7200))
    }

    func testFilePersistsAndCorruptionDoesNotOverwrite() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("history.json")
        let store = WatchHealthFile(file: url)
        let now = Date(timeIntervalSince1970: Double(midnight+3600))
        let batch = HealthBatch(hr: [[midnight/600,61,59,63,2]], sl: [])
        _ = try await store.receive(batch, now: now)
        let restored = try await WatchHealthFile(file: url).load()
        XCTAssertEqual(restored.recent(now: now, calendar: calendar).last?.mean,61)
        try Data([0xff]).write(to: url)
        do {
            _ = try await store.receive(batch, now: now)
            XCTFail("damaged data must not be acknowledged")
        } catch {
            XCTAssertEqual(try Data(contentsOf: url),Data([0xff]))
        }
    }
}

import Foundation
import XCTest
@testable import WatchLinkCore

final class ActivityReadingTests: XCTestCase {
    private let start: Int64 = 1_728_000_000_000
    private func reading(_ kind: String, _ key: Int64, _ at: Int64, _ value: Double, _ name: String? = nil) -> ActivityReading {
        ActivityReading(kind: kind, start: key, time: at, value: value, revision: UUID(), label: name)
    }

    func testUpdatesReplayAndLegacyHistory() throws {
        var history = try JSONDecoder().decode(HealthHistory.self, from: Data(#"{"heart":{},"states":{}}"#.utf8))
        var batch = HealthBatch(hr: [], sl: [])
        let latest = reading("steps", start, start + 1000, 10)
        let old = reading("steps", start, start + 500, 5)
        batch.activity = [latest, old]
        XCTAssertTrue(batch.valid)
        let now = Date(timeIntervalSince1970: Double(start) / 1000 + 90)
        history.merge(batch, now: now)
        history.merge(batch, now: now)
        XCTAssertEqual(history.recent(days: 1, now: now, calendar: .current).last?.totals["steps"], 10)
        let ack = try XCTUnwrap(JSONSerialization.jsonObject(with: batch.acknowledgement) as? [String: Any])
        XCTAssertEqual(ack["activity_ack"] as? [String], [latest, old].map { $0.revision.uuidString.lowercased() })
        batch.activity = [reading("meters", start, start - 1, 3)]
        XCTAssertFalse(batch.valid)
    }

    func testExerciseTransitionsChangeTypeAndCloseOnce() throws {
        var history = HealthHistory()
        var batch = HealthBatch(hr: [], sl: [])
        batch.activity = [(0, 1, "Walking"), (1000, 1, "Walking"), (2000, 1, "Running"), (8000, 0, "")].map {
            let at = start + Int64($0.0)
            return reading("workout", at, at, Double($0.1), $0.2)
        }
        let now = Date(timeIntervalSince1970: Double(start) / 1000 + 10)
        history.merge(batch, now: now)
        let sessions = try XCTUnwrap(history.recent(days: 1, now: now, calendar: .current).last).workouts
        XCTAssertEqual(sessions.map(\.type), ["Walking", "Running"])
        XCTAssertEqual(sessions[0].end, sessions[1].start)
        XCTAssertEqual(try XCTUnwrap(sessions[1].end).timeIntervalSince(sessions[1].start), 6)
    }
}

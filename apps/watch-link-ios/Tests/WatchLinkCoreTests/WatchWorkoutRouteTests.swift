import Foundation
import XCTest
@testable import WatchLinkCore

final class WatchWorkoutRouteTests: XCTestCase {
    let start: Int64 = 1_710_000_000_000
    let id = UUID()
    private func page(offset: Int, total: Int, rows: [[Int64]]) -> WatchRoutePage {
        WatchRoutePage(id: id, kind: "跑步", start: start, end: start + 200_000, interrupted: false,
            offset: offset, total: total, meters: 130, points: rows)
    }

    func testPagedRouteCommitsOnlyWhenCompleteAndReplaysSafely() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WatchRouteArchive(folder: folder)
        let rows: [[Int64]] = (0..<32).map { [start + Int64($0)*1000, 240_000_000, 1_210_000_000+Int64($0)] }
        let first = page(offset: 0,total: 33,rows: rows)
        let last = page(offset: 32,total: 33,rows: [[start+180_000,240_000_000,1_210_001_000]])
        do { _ = try await store.receive(last); XCTFail("missing first page") } catch {}
        let partial = try await store.receive(first)
        XCTAssertNil(partial)
        _ = try await store.receive(first)
        let pending = try await store.list()
        XCTAssertTrue(pending.isEmpty)
        let result = try await store.receive(last)
        let route = try XCTUnwrap(result)
        _ = try await store.receive(last)
        let reopened = WatchRouteArchive(folder: folder)
        let list = try await reopened.list()
        XCTAssertEqual(list, [route])
        let segments = try await reopened.segments(for: route)
        XCTAssertEqual(segments.map(\.count), [32,1])
        XCTAssertEqual(segments[0][0][0],24)
        let ack = try XCTUnwrap(JSONSerialization.jsonObject(with: last.acknowledgement) as? [String: Any])
        XCTAssertEqual(ack["next"] as? Int,33)
    }

    func testValidationEmptyRouteAndPassiveOverlap() throws {
        XCTAssertFalse(page(offset: 0,total: 1,rows: [[start,910_000_000,0]]).valid)
        XCTAssertFalse(page(offset: 0,total: 2,rows: [[start,0,0],[start,0,0]]).valid)
        let empty = page(offset: 0,total: 0,rows: [])
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(empty)) as? [String:Any])
        wire["t"] = "workout_route"
        XCTAssertEqual(WatchMessage.parse(try JSONSerialization.data(withJSONObject: wire)), .route(empty))
        let now = Date(timeIntervalSince1970: Double(start)/1000 + 220)
        var history = HealthHistory()
        var batch = HealthBatch(hr: [], sl: [])
        batch.activity = [ActivityReading(kind: "workout",start: start,time: start,value: 1,revision: UUID(),label: "Running"),
            ActivityReading(kind: "workout",start: start+190_000,time: start+190_000,value: 0,revision: UUID(),label: nil)]
        history.merge(batch, now: now)
        let manual = WatchWorkoutRoute(empty)
        let day = try XCTUnwrap(history.recent(days:1,now:now,calendar:.current).first)
        let merged = day.including(routes:[manual],calendar:.current)
        XCTAssertEqual(merged.workouts.count,1)
        XCTAssertEqual(merged.workouts.first?.type,"跑步")
        XCTAssertEqual(merged.workouts.first?.end,manual.end)
    }
}

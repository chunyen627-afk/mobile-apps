import XCTest
@testable import WatchLinkCore

final class RouteMathTests: XCTestCase {

    func testArrowFromChineseInstructions() {
        XCTAssertEqual(TurnArrow.symbol(for: "在忠孝東路四段右轉"), "→")
        XCTAssertEqual(TurnArrow.symbol(for: "於中山北路左轉"), "←")
        XCTAssertEqual(TurnArrow.symbol(for: "靠右行駛進入市民大道"), "↗")
        XCTAssertEqual(TurnArrow.symbol(for: "靠左繼續走建國南路"), "↖")
        XCTAssertEqual(TurnArrow.symbol(for: "在前方迴轉"), "↩")
        XCTAssertEqual(TurnArrow.symbol(for: "目的地在右側"), "⚑")
        XCTAssertEqual(TurnArrow.symbol(for: "繼續直行 300 公尺"), "↑")
    }

    func testDistanceBetweenPoints() {
        let a = GeoPoint(latitude: 25.0330, longitude: 121.5654)
        let north = GeoPoint(latitude: 25.0340, longitude: 121.5654)
        XCTAssertEqual(RouteMath.distance(a, north), 111.3, accuracy: 1.0)
        XCTAssertEqual(RouteMath.distance(a, a), 0, accuracy: 0.001)
    }

    func testDistanceToPath() {
        // 一條往北的路，點在路的東邊約 50 公尺
        let path = [GeoPoint(latitude: 25.0, longitude: 121.5), GeoPoint(latitude: 25.01, longitude: 121.5)]
        let beside = GeoPoint(latitude: 25.005, longitude: 121.5005)
        XCTAssertEqual(RouteMath.distance(from: beside, toPath: path), 50.4, accuracy: 2.0)
        // 超出線段端點時，量到端點
        let beyond = GeoPoint(latitude: 25.011, longitude: 121.5)
        XCTAssertEqual(RouteMath.distance(from: beyond, toPath: path), 111.3, accuracy: 2.0)
        XCTAssertEqual(RouteMath.distance(from: beside, toPath: []), .infinity)
        XCTAssertEqual(RouteMath.distance(from: beside, toPath: [beside]), 0, accuracy: 0.001)
    }

    func testDisplayMetersRoundsLongDistances() {
        XCTAssertEqual(RouteMath.displayMeters(1234.4), 1230)
        XCTAssertEqual(RouteMath.displayMeters(104.9), 100)
        XCTAssertEqual(RouteMath.displayMeters(87.6), 88)
        XCTAssertEqual(RouteMath.displayMeters(-5), 0)
    }
}

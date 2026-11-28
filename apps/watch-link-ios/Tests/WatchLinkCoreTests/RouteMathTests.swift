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

final class RouteSketchTests: XCTestCase {
    private let origin = GeoPoint(latitude: 25.0, longitude: 121.5)

    func testStraightNorthPointsUp() {
        let ahead = [GeoPoint(latitude: 25.0009, longitude: 121.5)]   // 約 100 公尺正北
        let sketch = RouteSketch.build(position: origin, heading: 0, ahead: ahead, turn: ahead[0])
        XCTAssertEqual(sketch.points.count, 4)
        XCTAssertEqual(Array(sketch.points.prefix(2)), [0, 0])
        XCTAssertEqual(sketch.points[2], 0)
        XCTAssertEqual(Double(sketch.points[3]), 100.2 / RouteSketch.unitMeters, accuracy: 1.5)
        XCTAssertEqual(sketch.turn, Array(sketch.points.suffix(2)))
    }

    func testHeadingRotatesSoTravelDirectionIsUp() {
        // 往東走：前方的點要畫在上方；之後往南的轉彎要畫成右轉
        let east = GeoPoint(latitude: 25.0, longitude: 121.501)
        let thenSouth = GeoPoint(latitude: 24.9995, longitude: 121.501)
        let sketch = RouteSketch.build(position: origin, heading: 90, ahead: [east, thenSouth], turn: east)
        XCTAssertEqual(sketch.points[2], 0)
        XCTAssertGreaterThan(sketch.points[3], 20)
        XCTAssertGreaterThan(sketch.points[4], 10, "a turn to the south while heading east is a right turn")
        XCTAssertEqual(RouteSketch.bearing(origin, east), 90, accuracy: 0.5)
        XCTAssertEqual(RouteSketch.bearing(origin, GeoPoint(latitude: 24.99, longitude: 121.5)), 180, accuracy: 0.5)
    }

    func testCutsAtMaxDistanceThinsAndClamps() {
        let far = (1...200).map { GeoPoint(latitude: 25.0 + Double($0) * 0.0001, longitude: 121.5) }
        let sketch = RouteSketch.build(position: origin, heading: 0, ahead: far, turn: far[199], maxMeters: 300, maxPoints: 10)
        XCTAssertLessThanOrEqual(sketch.points.count / 2, 11)
        XCTAssertLessThanOrEqual(sketch.points.max() ?? 0, 127)
        XCTAssertEqual(sketch.turn, [0, 127], "a turn beyond the drawable range is clamped to the edge")
        XCTAssertEqual(RouteSketch.build(position: origin, heading: 0, ahead: [], turn: nil).points, [0, 0])
    }
}

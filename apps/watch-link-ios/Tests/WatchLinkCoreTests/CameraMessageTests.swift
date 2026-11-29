import Foundation
import XCTest
@testable import WatchLinkCore

final class CameraMessageTests: XCTestCase {
    func testCameraCommandsRequireSessionAndUniqueShutterID() throws {
        let session = UUID(), shot = UUID()
        func parse(_ op: String, _ id: String, _ capture: String = "") throws -> WatchMessage? {
            let bytes = try JSONSerialization.data(withJSONObject: ["t":"camera","op":op,"id":id,"shot":capture])
            return WatchMessage.parse(bytes)
        }
        for op in ["open","frame","close"] {
            XCTAssertEqual(try parse(op, session.uuidString), .camera(operation: op, session: session, shot: nil))
        }
        XCTAssertEqual(try parse("shutter",session.uuidString,shot.uuidString),
                       .camera(operation: "shutter", session: session, shot: shot))
        XCTAssertNil(try parse("shutter",session.uuidString))
        XCTAssertNil(try parse("open",""))
        XCTAssertNil(try parse("unknown",session.uuidString))
    }
}

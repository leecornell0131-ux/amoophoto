import XCTest
@testable import TidyKit

final class ScenesTests: XCTestCase {
    func testScenesStayInsideTheVideo() {
        for duration in [0.4, 3, 8, 600] {
            let at = Scenes.seconds(of: duration)
            XCTAssertTrue(at.allSatisfy { $0 > 0 && $0 < duration })
            XCTAssertEqual(at, at.sorted())
        }
        XCTAssertEqual(Scenes.seconds(of: 0), [0])
        XCTAssertEqual(Scenes.seconds(of: 600).count, 5, "긴 영상도 다섯 장면만 본다")
    }

    func testOneGlimpseDoesNotDecideALongVideo() {
        XCTAssertEqual(Scenes.kind([-1, 0, -1, 0, 1]), 0)
        XCTAssertEqual(Scenes.kind([-1, 1, -1, -1, -1]), -1)
        XCTAssertEqual(Scenes.kind([0, 0, 1, 1, -1]), -1, "비겼는데 정했다")
        XCTAssertEqual(Scenes.kind([-1, 2, -1]), 2)
        XCTAssertEqual(Scenes.kind([]), -1)
    }
}

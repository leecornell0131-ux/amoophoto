import XCTest
@testable import TidyKit

final class SweepTests: XCTestCase {
    private func run(_ first: Int, _ chosen: Set<Int>, _ path: [Int]) -> Set<Int> {
        var now = chosen, sweep = Sweep(Array(0..<20), from: first, chosen: chosen)!
        for at in path { if let (on, off) = sweep.reach(at) { now.formUnion(on); now.subtract(off) } }
        return now
    }

    func testPicksTheRunAndKeepsTheRest() {
        XCTAssertEqual(run(3, [10], [3, 5, 7]), [3, 4, 5, 6, 7, 10])
        XCTAssertEqual(run(7, [], [7, 3]), [3, 4, 5, 6, 7])
    }

    func testStartingOnAPickedPhotoTakesAway() {
        XCTAssertEqual(run(2, [1, 2, 3, 4, 9], [2, 4, 6]), [1, 9])
    }

    func testComingBackRestores() {
        XCTAssertEqual(run(3, [5], [3, 8, 4]), [3, 4, 5])
        XCTAssertEqual(run(5, [4, 5, 6, 7], [5, 7, 3]), [6, 7])
    }

    func testStaysInside() {
        XCTAssertEqual(run(18, [], [18, 40]), [18, 19])
        XCTAssertNil(Sweep([1, 2], from: 2, chosen: []))
    }

    func testIndex() {
        func at(_ x: Double, _ y: Double) -> Int? { Sweep<Int>.index(x: x, y: y, width: 306, columns: 3, gap: 3, count: 8) }
        XCTAssertEqual(at(10, 10), 0)
        XCTAssertEqual(at(250, 110), 5)
        XCTAssertEqual(at(300, 220), 7)
        XCTAssertEqual(at(-20, -50), 0)
        XCTAssertEqual(at(10, 9_000), 6)
    }
}

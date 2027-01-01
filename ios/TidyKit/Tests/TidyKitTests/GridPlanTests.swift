import XCTest
@testable import TidyKit

final class GridPlanTests: XCTestCase {
    func testRowsFillTheWidthAndMonthsStack() {
        let plan = GridPlan(counts: [4, 3], columns: 3, width: 304, gap: 2, head: 50)
        XCTAssertEqual(plan.side, 100)
        XCTAssertEqual(plan.box(0, 0), Box(0, 50, 100, 100))
        XCTAssertEqual(plan.box(0, 2).x + 100, 304)
        XCTAssertEqual(plan.box(0, 3), Box(0, 152, 100, 100))
        XCTAssertEqual(plan.tops, [0, 254])
        XCTAssertEqual(plan.height, 254 + 50 + 102)
    }

    func testCellsInViewMatchBruteForce() {
        let plan = GridPlan(counts: [1, 40, 7, 0, 90, 2], columns: 5, width: 402)
        for top in stride(from: -80.0, to: plan.height + 80, by: 37) {
            let bottom = top + 640
            var all: [GridPlan.Cell] = []
            for (section, count) in plan.counts.enumerated() {
                for item in 0..<count {
                    let box = plan.box(section, item)
                    if box.y < bottom, box.y + box.h > top { all.append(.init(section: section, item: item, box: box)) }
                }
            }
            let found = plan.cells(from: top, to: bottom)
            // 틈에 걸친 한 줄이 더 들어올 수는 있어도 보이는 사진이 빠지면 안 된다.
            for cell in all { XCTAssertTrue(found.contains(cell), "\(top) \(cell)") }
            XCTAssertLessThanOrEqual(found.count, all.count + 10)
        }
    }

    func testEmpty() {
        let plan = GridPlan(counts: [], columns: 3, width: 402)
        XCTAssertEqual(plan.height, 0)
        XCTAssertTrue(plan.cells(from: 0, to: 700).isEmpty)
    }

    func testZoomFollowsTheFingerAcrossSteps() {
        let zoom = GridZoom(sides: [200, 132.7, 78.8])
        XCTAssertEqual(zoom.between(200).low, 0)
        XCTAssertEqual(zoom.between(200).t, 0, accuracy: 1e-9)
        XCTAssertEqual(zoom.between(79).low, 1)
        // 크기가 이어지면 섞이는 정도도 끊기지 않는다.
        var last = 0.0
        for side in stride(from: 200.0, through: 78.8, by: -0.5) {
            let (low, t) = zoom.between(side), now = Double(low) + t
            XCTAssertGreaterThanOrEqual(now, last - 1e-9)
            XCTAssertLessThan(now - last, 0.02)
            last = now
        }
    }

    func testReleaseUsesSpeed() {
        let zoom = GridZoom(sides: [200, 132.7, 78.8])
        XCTAssertEqual(zoom.landing(130, speed: 0), 1)
        XCTAssertEqual(zoom.landing(130, speed: 3), 0)
        XCTAssertEqual(zoom.landing(190, speed: -8), 2)
        XCTAssertLessThan(zoom.held(400), 280)
        XCTAssertEqual(zoom.held(100), 100)
    }

    func testSpringArrivesWithoutPassing() {
        var x = 1.0, v = 0.0
        for _ in 0..<60 { (x, v) = GridZoom.spring(x, v, to: 0, 1 / 120.0); XCTAssertGreaterThanOrEqual(x, 0) }
        XCTAssertLessThan(x, 0.01)
    }

    func testTiers() {
        func photo(_ id: String, _ bytes: Int64) -> Photo { Photo(id: id, date: .now, bytes: bytes, kind: .video) }
        let tiers = Storage.tiers(Storage.largestFirst([photo("a", 5), photo("b", 2_000_000_000), photo("c", 20_000_000)]))
        XCTAssertEqual(tiers.map(\.name), ["1GB 이상", "10MB 이상", "10MB 미만"])
        XCTAssertEqual(tiers.map { $0.photos.map(\.id) }, [["b"], ["c"], ["a"]])
    }
}

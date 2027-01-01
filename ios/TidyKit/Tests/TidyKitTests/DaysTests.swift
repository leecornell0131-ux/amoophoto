import XCTest
@testable import TidyKit

final class DaysTests: XCTestCase {
    private var korea: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Seoul")!; return c }
    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { korea.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    func testFirstDayIsOne() {
        let days = Days(met: day(2026, 1, 1, 23))
        XCTAssertEqual(days.words(on: day(2026, 1, 1, 1), calendar: korea), "D+1")
        XCTAssertEqual(days.words(on: day(2026, 4, 10), calendar: korea), "D+100")
        XCTAssertEqual(days.words(on: day(2025, 12, 31), calendar: korea), "D-1")
        XCTAssertNil(Days(met: day(2026, 1, 1), shown: false).words(on: day(2026, 1, 2)))
        XCTAssertNil(Days().words(on: day(2026, 1, 2)))
    }

    func testBaseFallsBackToTheDateThatExists() {
        XCTAssertEqual(Days(wed: day(2026, 1, 1), base: .met).counting, .wed)
        XCTAssertEqual(Days(met: day(2020, 1, 1), wed: day(2026, 1, 1), base: .wed).words(on: day(2026, 1, 3), calendar: korea), "D+3")
    }

    func testSplitsByPeriod() {
        let dates = [day(2019, 12, 1), day(2020, 1, 1), day(2020, 4, 9), day(2020, 4, 10), day(2020, 12, 31), day(2021, 1, 1), day(2023, 5, 1), day(2024, 5, 1)]
        let photos = dates.enumerated().map { Photo(id: "\($0.offset)", date: $0.element) }
        let made = Split.byDays(photos, Days(met: day(2020, 1, 1), wed: day(2023, 5, 1)), calendar: korea)
        XCTAssertEqual(made.map(\.name), ["만나기 전", "100일까지", "1주년까지", "1주년부터", "결혼하고 1년", "결혼 2년째"])
        XCTAssertEqual(made.map(\.photos.count), [1, 2, 2, 1, 1, 1])
        XCTAssertEqual(Split.byDays(photos, Days(wed: day(2023, 5, 1)), calendar: korea).map(\.name), ["결혼 전", "결혼하고 1년", "결혼 2년째"])
    }

    func testFolderKeepsDaysAndChildFollows() throws {
        var tree = FolderTree()
        let love = tree.create("데이트"), food = tree.create("맛집", in: love)
        tree.setDays(Days(met: day(2024, 1, 1)), of: love, splitting: true)
        XCTAssertEqual(tree[love]?.lens, .days)
        XCTAssertEqual(tree.days(for: food)?.met, day(2024, 1, 1))
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: JSONEncoder().encode(tree)), tree)
        tree.setDays(Days(), of: love, splitting: true)
        XCTAssertNil(tree[love]?.lens)
        XCTAssertNil(tree.days(for: food))
    }
}

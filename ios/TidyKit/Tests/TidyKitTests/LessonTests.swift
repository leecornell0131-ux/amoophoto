import XCTest
@testable import TidyKit

final class LessonTests: XCTestCase {
    /// 갈래마다 다른 방향을 보는 사진을 만든다. 숫자는 늘 같다.
    private var seed: UInt64 = 7
    private func noise() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(seed >> 40) / Float(1 << 24) - 0.5
    }
    private func photo(_ kind: Int, spread: Float = 0.5) -> [Float] {
        (0..<64).map { 0.6 + ($0 / 8 == kind ? 1 : 0) + noise() * spread }
    }
    private func album() -> PhotoPrints {
        var prints = PhotoPrints(model: "t")
        for kind in 0..<6 { for i in 0..<40 { prints.add("\(kind)-\(i)", photo(kind)) } }
        return prints
    }
    private func names(_ kind: Int, _ range: Range<Int>) -> [PhotoID] { range.map { "\(kind)-\($0)" } }

    func testFindsTheRestOfTheFolder() throws {
        let prints = album(), examples = names(2, 0..<10)
        let lesson = try XCTUnwrap(Lesson(examples: examples, rejected: [], prints: prints, day: { Int($0.dropFirst(2))! / 3 }))
        let found = lesson.search(prints)
        XCTAssertEqual(Set(found.map(\.id)), Set(names(2, 10..<40)), "예시는 다시 권하지 않고 다른 갈래는 섞이지 않는다")
        XCTAssertGreaterThan(found.filter(\.sure).count, 20)
        XCTAssertEqual(lesson.search(prints, without: ["2-10"]).count, found.count - 1)
    }

    func testRejectedPhotosPushTheirKindAway() throws {
        // 두 갈래가 섞인 폴더에서 한 갈래를 아니라고 하면 그 갈래가 뒤로 밀린다.
        let prints = album(), examples = names(1, 0..<8) + names(4, 0..<2)
        func score(_ no: [PhotoID]) throws -> Float {
            let lesson = try XCTUnwrap(Lesson(examples: examples, rejected: no, prints: prints, day: { _ in 0 }))
            return lesson.search(prints).filter { $0.id.hasPrefix("4-") }.map(\.score).max() ?? 0
        }
        XCTAssertLessThan(try score(names(4, 10..<14)), max(0.65, try score([])))
        let lesson = try XCTUnwrap(Lesson(examples: examples, rejected: ["1-20"], prints: prints, day: { _ in 0 }))
        XCTAssertFalse(lesson.search(prints).contains { $0.id == "1-20" })
    }

    func testNeedsReadExamples() {
        XCTAssertNil(Lesson(examples: ["0-1", "0-2", "없는 사진"], rejected: [], prints: album(), day: { _ in 0 }))
        XCTAssertNil(Lesson(examples: [], rejected: [], prints: PhotoPrints(model: "t"), day: { _ in 0 }))
    }

    func testTypicalExamplesShowWhatWasLearned() throws {
        // 하나만 다른 갈래인 예시는 맨 뒤로 가고, 날마다 하나씩 먼저 나온다.
        let examples = names(2, 0..<9) + names(5, 0..<1)
        let lesson = try XCTUnwrap(Lesson(examples: examples, rejected: [], prints: album(), day: { $0.hasPrefix("5") ? 0 : Int($0.dropFirst(2))! % 3 }))
        XCTAssertEqual(Set(lesson.typical), Set(examples))
        XCTAssertEqual(lesson.typical.count, examples.count)
        XCTAssertEqual(Set(lesson.typical.prefix(3).map { Int($0.dropFirst(2))! % 3 }), [0, 1, 2])
        XCTAssertEqual(lesson.typical.last, "5-0")
    }

    func testTellsScatteredFolderFromFocusedOne() throws {
        let prints = album()
        func lesson(_ examples: [PhotoID]) throws -> Lesson { try XCTUnwrap(Lesson(examples: examples, rejected: [], prints: prints, day: { _ in 0 })) }
        XCTAssertFalse(try lesson(names(2, 0..<12)).scattered)
        XCTAssertFalse(try lesson(names(2, 0..<8) + names(4, 0..<8)).scattered, "두 가지를 모은 폴더는 배울 수 있다")
        XCTAssertTrue(try lesson((0..<6).flatMap { names($0, 0..<4) }).scattered, "모든 갈래를 고루 섞으면 배울 것이 없다")
    }

    func testOldReportStillReads() throws {
        let old = #"{"photos":3,"videos":0,"unread":{},"looked":9,"skipped":1}"#
        XCTAssertNil(try JSONDecoder().decode(LessonReport.self, from: Data(old.utf8)).scattered)
    }

    func testReportSaysTheRealReason() throws {
        var report = LessonReport()
        report.videos = 2
        for _ in 0..<9 { report.miss(.cloud, code: 3164) }
        report.miss(.brain)
        XCTAssertFalse(report.enough)
        XCTAssertEqual(report.failure, "예시 12개 중 10개를 읽지 못해서 배우지 못했어요")
        XCTAssertEqual(report.reasons.count, 2)
        XCTAssertTrue(report.reasons[0].hasPrefix("9개는 원본이 iCloud"))
        XCTAssertFalse(report.reasons.contains { $0.contains("인터넷") }, "끊긴 것이 아니면 인터넷 탓을 하지 않는다")
        XCTAssertEqual(report.code, 3164)
        XCTAssertEqual(report.seen, "영상 2개")
        report.photos = 1
        XCTAssertTrue(report.enough)
        XCTAssertEqual(try JSONDecoder().decode(LessonReport.self, from: JSONEncoder().encode(report)), report)
    }

    func testPrintsSurviveSavingAndForget() throws {
        var prints = album()
        let back = try XCTUnwrap(PhotoPrints(prints.data(), model: "t"))
        XCTAssertEqual(back.ids, prints.ids)
        XCTAssertEqual(back.values(17), prints.values(17))
        XCTAssertEqual(back.mean[3], prints.mean[3], accuracy: 1e-4)
        XCTAssertNil(PhotoPrints(try prints.data(), model: "다른 AI"))
        XCTAssertNil(PhotoPrints(Data([1, 2, 3]), model: "t"))
        prints.keep(Set(names(3, 0..<40)))
        XCTAssertEqual(prints.count, 40)
        XCTAssertFalse(prints.has("2-1"))
        prints.add("0", [Float](repeating: 0, count: 64)); prints.add("짧은 값", [1, 2])
        XCTAssertEqual(prints.count, 40, "쓸 수 없는 값은 받지 않는다")
    }

    func testSmallCellsKeepTheValue() {
        var prints = PhotoPrints(model: "t")
        let v = Lesson.unit(photo(1))
        prints.add("a", v)
        XCTAssertGreaterThan(Lesson.dot(Lesson.unit(prints.values(0)), v), 0.9999)
    }
}

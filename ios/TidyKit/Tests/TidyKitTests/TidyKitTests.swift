import XCTest
@testable import TidyKit

private let seoul: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return c
}()
private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    seoul.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}
private let t0 = day(2026, 12, 10)
private func shot(_ id: String, _ seconds: Double = 0, _ feature: [Float] = [0], quality: Double = 0.5, fav: Bool = false,
                  edited: Bool = false, bytes: Int64 = 10, kind: MediaKind = .photo) -> Photo {
    Photo(id: id, date: t0.addingTimeInterval(seconds), bytes: bytes, kind: kind, isFavorite: fav, isEdited: edited,
          quality: Quality(overall: quality, sharpness: quality), feature: feature)
}

final class SimilarTests: XCTestCase {
    let finder = SimilarFinder(threshold: 1)

    func testGroupsCloseShots() {
        let g = finder.groups(in: [shot("b", 5, [0.2]), shot("a", 0, [0]), shot("far", 500, [0])])
        XCTAssertEqual(g.map { $0.photos.map(\.id) }, [["a", "b"]])
    }
    func testWindowEdge() {
        XCTAssertEqual(finder.groups(in: [shot("a", 0), shot("b", 90)]).count, 1)
        XCTAssertEqual(finder.groups(in: [shot("a", 0), shot("b", 91)]).count, 0)
    }
    func testChainDoesNotDragInDifferentPhoto() {
        // a≈b, b≈c 이지만 a와 c는 다르다.
        let g = finder.groups(in: [shot("a", 0, [0]), shot("b", 5, [0.9]), shot("c", 10, [1.8])])
        XCTAssertEqual(g.map { $0.photos.map(\.id) }, [["a", "b"]])
    }
    func testInterleavedSubjectsStaySeparate() {
        let g = finder.groups(in: [shot("a1", 0, [0]), shot("b1", 2, [9]), shot("a2", 4, [0.1]), shot("b2", 6, [9.1])])
        XCTAssertEqual(Set(g.map { $0.photos.map(\.id) }), [["a1", "a2"], ["b1", "b2"]])
    }
    func testVideosScreenshotsAndUnanalyzedAreLeftOut() {
        XCTAssertTrue(finder.groups(in: [shot("v1", 0, kind: .video), shot("v2", 1, kind: .video), shot("s1", 2, kind: .screenshot),
                                         shot("s2", 3, kind: .screenshot), shot("n1", 4, []), shot("n2", 5, [])]).isEmpty)
    }
    func testBestWeights() {
        XCTAssertEqual(BestPick.score(Quality(overall: 1, sharpness: 0)), 0.7, accuracy: 1e-9)
        XCTAssertEqual(BestPick.score(Quality(overall: 0, face: 1, eyesOpen: 1, smile: 0)), 0.7, accuracy: 1e-9)
        XCTAssertEqual(BestPick.score(Quality(overall: 0.6)), 0.6, accuracy: 1e-9) // 시뮬레이터처럼 일부만 잰 경우
        XCTAssertEqual(BestPick.score(Quality()), 0)
    }
    func testFavoriteAlwaysWins() {
        XCTAssertEqual(BestPick.best(of: [shot("a", 0, quality: 1), shot("b", 1, quality: 0.1, fav: true)])?.id, "b")
    }
    func testPreselectionSkipsBestFavoriteAndEdited() {
        var g = SimilarGroup(photos: [shot("a", quality: 0.9), shot("b"), shot("c", fav: true), shot("d", edited: true)])!
        XCTAssertEqual(g.bestID, "c")
        XCTAssertEqual(g.preselected.map(\.id), ["a", "b"])
        g.choose("a"); XCTAssertEqual(g.preselected.map(\.id), ["b"])
        g.choose("없는 사진"); XCTAssertEqual(g.bestID, "a")
        g.keepsAll = true; XCTAssertTrue(g.preselected.isEmpty)
    }
}

final class DeletionTests: XCTestCase {
    func testNeverEmptiesAGroup() {
        let ps = [shot("a", quality: 0.9), shot("b"), shot("c")]
        let plan = DeletionPlan(selected: ps, groups: [SimilarGroup(photos: ps)!], existing: ["a", "b", "c"])
        XCTAssertEqual(plan.photos.map(\.id), ["b", "c"])
        XCTAssertEqual(plan.rescued.map(\.id), ["a"])
        XCTAssertEqual(plan.bytes, 20)
    }
    func testKeepsOneWhenBestWasAlreadyGone() {
        let ps = [shot("a", quality: 0.9), shot("b", quality: 0.6), shot("c", quality: 0.1)]
        let plan = DeletionPlan(selected: [ps[1], ps[2]], groups: [SimilarGroup(photos: ps)!], existing: ["b", "c"])
        XCTAssertEqual(plan.photos.map(\.id), ["c"])
    }
    func testDuplicatesCountOnce() {
        let a = shot("a")
        XCTAssertEqual(DeletionPlan(selected: [a, a], groups: [], existing: ["a"]).count, 1)
    }
    func testSwipeUndoAndRestore() throws {
        var s = SwipeSession()
        s.choose(.delete, for: "a"); s.choose(.keep, for: "b"); s.choose(.folder("food"), for: "c"); s.choose(.delete, for: "d")
        XCTAssertEqual(s.undo()?.id, "d")
        XCTAssertEqual(s.pendingDeletion, ["a"])
        XCTAssertEqual(s.remaining(in: ["a", "b", "c", "d"]), ["d"])
        var back = try JSONDecoder().decode(SwipeSession.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        back.finishDeletion(of: ["a"])
        XCTAssertTrue(back.pendingDeletion.isEmpty)
        XCTAssertEqual(back.remaining(in: ["b", "c"]), [])
    }
}

final class MonthlyTests: XCTestCase {
    let planner = MonthlyPlanner(finder: SimilarFinder(threshold: 1), calendar: seoul)
    func photo(_ id: String, _ date: Date, _ category: String, folders: Set<String> = []) -> Photo {
        Photo(id: id, date: date, categories: [category], folders: folders)
    }
    func testOnlyNewAndRespectsUserRemoval() {
        var d = Decisions(); d.removed["음식"] = ["뺀것"]
        let lib = [photo("old", day(2026, 10, 1), "food"), photo("nov", day(2026, 11, 20), "food"), photo("dec", day(2026, 12, 2), "food"),
                   photo("뺀것", day(2026, 12, 3), "food"), photo("이미", day(2026, 12, 4), "food", folders: ["음식"])]
        let p = planner.plan(library: lib, since: day(2026, 10, 31), rules: [FolderRule(folder: "음식", category: "food")], decisions: d)
        XCTAssertEqual(p.filings.map { $0.photos.map(\.id) }, [["dec", "nov"]]) // 건너뛴 11월도 함께
        XCTAssertEqual(p.newPhotos.count, 4)
    }
    func testDeletedPhotosAreNotFiled() {
        var a = shot("a", 0, quality: 0.9), b = shot("b", 1)
        a.categories = ["food"]; b.categories = ["food"]
        let p = planner.plan(library: [a, b], since: nil, rules: [FolderRule(folder: "음식", category: "food")], decisions: Decisions())
        XCTAssertEqual(p.selectedForDeletion.map(\.id), ["b"])
        XCTAssertEqual(p.filingsToApply.flatMap(\.photos).map(\.id), ["a"])
    }
    func testScreenshotsAreNeverPreselected() {
        var p = planner.plan(library: [shot("s", kind: .screenshot)], since: nil, rules: [], decisions: Decisions())
        XCTAssertTrue(p.selectedForDeletion.isEmpty)
        p.chosenScreenshots = ["s"]
        XCTAssertEqual(p.selectedForDeletion.map(\.id), ["s"])
    }
    func testSuggestionNeedsTwentyPhotosOnTwoDays() {
        func camp(_ n: Int, days: Int) -> [Photo] { (0..<n).map { photo("c\($0)", day(2026, 12, 1 + $0 % days), "camping") } }
        func ask(_ lib: [Photo], _ d: Decisions = Decisions(), rules: [FolderRule] = []) -> [FolderSuggestion] {
            planner.suggestions(in: lib, rules: rules, decisions: d)
        }
        XCTAssertTrue(ask(camp(19, days: 2)).isEmpty)
        XCTAssertTrue(ask(camp(25, days: 1)).isEmpty)
        XCTAssertEqual(ask(camp(20, days: 2)).first?.days, 2)
        var muted = Decisions(); muted.mutedCategories = ["camping"]
        XCTAssertTrue(ask(camp(30, days: 3), muted).isEmpty)
        XCTAssertTrue(ask(camp(30, days: 3), rules: [FolderRule(folder: "캠핑", category: "camping")]).isEmpty)
    }
    func testDaysFollowLocalMidnight() {
        // 한국 시각으로 밤 11시와 새벽 1시는 다른 날이다.
        let lib = (0..<20).map { photo("c\($0)", $0 < 10 ? day(2026, 12, 1, 23) : day(2026, 12, 2, 1), "camping") }
        XCTAssertEqual(planner.suggestions(in: lib, rules: [], decisions: Decisions()).first?.days, 2)
    }
}

final class PeopleTests: XCTestCase {
    let m = FaceMatcher(sureDistance: 0.5, askDistance: 1, margin: 0.2)
    func face(_ x: Float) -> Face { Face(photo: "p", date: t0, feature: [x]) }

    func testSureAskUnknown() {
        let a = Person(id: "a", name: "아기", examples: [face(0), face(5)])
        XCTAssertEqual(m.match(face(0.3), people: [a]), .sure("a"))
        XCTAssertEqual(m.match(face(5.1), people: [a]), .sure("a")) // 다른 시기의 대표 얼굴
        XCTAssertEqual(m.match(face(0.8), people: [a]), .ask("a"))
        XCTAssertEqual(m.match(face(2.5), people: [a]), .unknown)
    }
    func testSiblingsTooCloseToCallAreAsked() {
        let a = Person(id: "a", name: "첫째", examples: [face(0)]), b = Person(id: "b", name: "둘째", examples: [face(0.5)])
        XCTAssertEqual(m.match(face(0.2), people: [a, b]), .ask("a"))
        XCTAssertEqual(m.match(face(0.05), people: [a, b]), .sure("a"))
    }
    func testRejectedFaceStaysOut() {
        let a = Person(id: "a", name: "첫째", examples: [face(0)], rejected: [face(0.4)])
        XCTAssertEqual(m.match(face(0.4), people: [a]), .unknown)
        XCTAssertEqual(m.match(face(0.1), people: [a]), .sure("a"))
    }
    func testPersonSearchPiles() {
        let s = PersonSearch(person: "x", faces: ["1": [.sure("x")], "2": [.sure("x"), .unknown], "3": [.ask("x")], "4": [.sure("y")],
                                                 "5": [.sure("x"), .ask("x")]])
        XCTAssertEqual(s.alone, ["1"]); XCTAssertEqual(s.withOthers, ["2", "5"]); XCTAssertEqual(s.unsure, ["3"])
        XCTAssertEqual(s.preselected, ["1"]); XCTAssertEqual(s.count, 4)
    }
    func testAge() {
        let b = day(2025, 5, 20)
        func l(_ d: Date) -> String? { Age.label(on: d, birthday: b, calendar: seoul) }
        XCTAssertNil(l(day(2025, 5, 19))); XCTAssertEqual(l(day(2025, 5, 20, 1)), "태어난 달")
        XCTAssertEqual(l(day(2025, 11, 19)), "생후 5개월"); XCTAssertEqual(l(day(2025, 11, 20, 0)), "생후 6개월")
        XCTAssertEqual(l(day(2027, 5, 19)), "생후 23개월"); XCTAssertEqual(l(day(2027, 5, 20)), "2살")
    }
}

final class StorageTests: XCTestCase {
    func testSortAndShortVideos() {
        XCTAssertEqual(Storage.largestFirst([shot("a", bytes: 1), shot("b", bytes: 9), shot("c", bytes: 9)]).map(\.id), ["b", "c", "a"])
        func v(_ id: String, _ d: Double) -> Photo { Photo(id: id, date: t0, kind: .video, duration: d) }
        XCTAssertEqual(Storage.accidentalVideos([v("a", 2.9), v("b", 3), v("모름", 0)]).map(\.id), ["a"])
    }
    func testPlaces() {
        let photos = [shot("폰", bytes: 100), shot("구름", bytes: 1_000), shot("반", bytes: 10), shot("모름", bytes: 7), shot("커짐", bytes: 5)]
        let all = Storage.places(photos, here: ["폰": 100, "구름": 0, "반": 4, "커짐": 50])
        XCTAssertEqual([all.phone, all.cloud, all.unknown], [109, 1_006, 7])
        XCTAssertEqual(all.phone + all.cloud + all.unknown, photos.totalBytes)
        XCTAssertEqual(all.onPhone.map(\.id), ["폰", "커짐"])
        XCTAssertEqual(all.inCloud.map(\.id), ["구름", "반"])
    }
    func testSampling() {
        XCTAssertEqual(Storage.sampleTimes(duration: 3), [1.5])
        XCTAssertEqual(Storage.sampleTimes(duration: 20).count, 4)
        let long = Storage.sampleTimes(duration: 3600)
        XCTAssertEqual(long.count, 20); XCTAssertLessThan(long.last!, 3600); XCTAssertGreaterThan(long.last!, 3400)
        XCTAssertTrue(Storage.sampleTimes(duration: 0).isEmpty)
    }
}

final class LearnedFolderTests: XCTestCase {
    let matcher = ExampleMatcher(sureDistance: 0.5, askDistance: 1)

    func testNeedsThreeAnalyzedExamples() {
        XCTAssertNil(ExampleRule(folder: "거실", examples: [[0], [1], []]))
        XCTAssertNotNil(ExampleRule(folder: "거실", examples: [[0], [1], [2]]))
    }
    func testSureAskAndRemovedLookalikes() {
        var rule = ExampleRule(folder: "거실", examples: [[0], [0.1], [0.2]])!
        XCTAssertEqual(matcher.match(shot("a", 0, [0.5]), rule), .sure)
        XCTAssertEqual(matcher.match(shot("b", 0, [1.0]), rule), .ask)
        XCTAssertEqual(matcher.match(shot("c", 0, [3]), rule), .no)
        XCTAssertEqual(matcher.match(shot("미분석", 0, []), rule), .no)
        rule.rejected = [[0.5]]
        XCTAssertEqual(matcher.match(shot("a", 0, [0.5]), rule), .no)
        XCTAssertEqual(matcher.match(shot("d", 0, [0.1]), rule), .sure)
    }
    func testMonthlyPlanFilesSureAndAsksUnsure() {
        let planner = MonthlyPlanner(finder: SimilarFinder(window: 0, threshold: 0), examples: matcher, calendar: seoul)
        let rule = ExampleRule(folder: "거실", examples: [[0], [0], [0]])!
        var d = Decisions(); d.removed["거실"] = ["뺀것"]
        let lib = [shot("맞음", 0, [0.2]), shot("애매", 100, [0.8]), shot("뺀것", 200, [0.1]), shot("다름", 300, [9])]
        let p = planner.plan(library: lib, since: nil, rules: [], exampleRules: [rule], decisions: d)
        XCTAssertEqual(p.filings.flatMap(\.photos).map(\.id), ["맞음"])
        XCTAssertEqual(p.questions.flatMap(\.photos).map(\.id), ["애매"])
        XCTAssertEqual(p.filingsToApply.flatMap(\.photos).map(\.id), ["맞음"])
    }
}

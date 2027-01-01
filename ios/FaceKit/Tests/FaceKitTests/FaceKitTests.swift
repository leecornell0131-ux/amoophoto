import XCTest
@testable import FaceKit

final class FaceKitTests: XCTestCase {
    let limits = FaceLimits(sure: 0.6, ask: 0.4, group: 0.5)

    /// 사람마다 다른 축을 쓰고, 사진마다 조금씩 다르게 흔든다.
    func face(_ person: Int, _ wobble: Int = 0, clear: Bool = true, noise: Float = 0.3) -> FoundFace {
        var values = [Float](repeating: 0, count: 32)
        values[person] = 1
        values[16 + wobble % 16] = noise
        return FoundFace(box: FaceBox(x: 0, y: 0, width: 0.2, height: 0.2), clear: clear, print: FacePrint(values)!)
    }

    func index(_ photos: [String: [FoundFace]]) -> FaceIndex {
        var index = FaceIndex(model: "test")
        index.add(photos)
        return index
    }

    func testPrintLikeness() throws {
        let a = FacePrint([1, 0, 0])!, b = FacePrint([0, 2, 0])!, c = FacePrint([-3, 0, 0])!
        XCTAssertEqual(a.likeness(a), 1, accuracy: 1e-5)
        XCTAssertEqual(a.likeness(b), 0, accuracy: 1e-5)
        XCTAssertEqual(a.likeness(c), -1, accuracy: 1e-5)
        XCTAssertEqual(a.likeness(FacePrint([1, 0])!), -1)
        XCTAssertNil(FacePrint([0, 0]))
        XCTAssertNil(FacePrint([.nan, 1]))
        XCTAssertNil(FacePrint([]))
        let back = try JSONDecoder().decode([FacePrint].self, from: JSONEncoder().encode([a]))
        XCTAssertEqual(back, [a])
    }

    func testShrinkingToBytesKeepsLikeness() {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<20 {
            let a = (0..<512).map { _ in Float.random(in: -1...1, using: &dice) }
            let b = a.map { $0 + Float.random(in: -1...1, using: &dice) }
            func dot(_ p: [Float], _ q: [Float]) -> Float { zip(p, q).reduce(0) { $0 + $1.0 * $1.1 } }
            let exact = dot(a, b) / (dot(a, a) * dot(b, b)).squareRoot()
            XCTAssertEqual(FacePrint(a)!.likeness(FacePrint(b)!), exact, accuracy: 0.01)
        }
    }

    func testAlignPutsTiltedFaceUpright() throws {
        // 정해진 자리의 얼굴을 30도 돌리고 3배 키워 옮긴 뒤, 되돌아오는지 본다.
        let c = cos(Double.pi / 6) * 3, s = sin(Double.pi / 6) * 3
        func move(_ p: FacePoint) -> FacePoint { FacePoint(c * p.x - s * p.y + 500, s * p.x + c * p.y + 200) }
        let t = FaceAlign.target
        let align = try XCTUnwrap(FaceAlign(FiveMarks(leftEye: move(t.leftEye), rightEye: move(t.rightEye), nose: move(t.nose),
                                                      leftMouth: move(t.leftMouth), rightMouth: move(t.rightMouth))))
        for p in t.all {
            let q = align.apply(move(p))
            XCTAssertEqual(q.x, p.x, accuracy: 1e-6)
            XCTAssertEqual(q.y, p.y, accuracy: 1e-6)
        }
        XCTAssertEqual(align.scale, 1.0 / 3, accuracy: 1e-9)
        let same = FacePoint(5, 5)
        XCTAssertNil(FaceAlign(FiveMarks(leftEye: same, rightEye: same, nose: same, leftMouth: same, rightMouth: same)))
    }

    func testCoupleFolderIsGuessedAsBoth() {
        let photos = (0..<6).map { "p\($0)" }
        let index = index(Dictionary(uniqueKeysWithValues: photos.enumerated().map { i, id in
            (id, i == 5 ? [face(0, i)] : [face(0, i), face(1, i + 3), face(2 + i, i)])
        }))
        let guess = FolderGuess(photos: photos, index: index, limits: limits)
        XCTAssertEqual(guess.people.count, 2)
        XCTAssertEqual(guess.people[0].photos.count, 6)
        XCTAssertEqual(guess.picked.count, 2)
    }

    func testOnePersonFolderWithPassersby() {
        let photos = (0..<8).map { "p\($0)" }
        let index = index(Dictionary(uniqueKeysWithValues: photos.enumerated().map { i, id in
            (id, i < 3 ? [face(0, i), face(1, i)] : [face(0, i)])
        }))
        let guess = FolderGuess(photos: photos, index: index, limits: limits)
        XCTAssertEqual(guess.people.count, 2, "세 번 나온 사람도 고를 수는 있다")
        XCTAssertEqual(guess.picked.map { $0.photos.count }, [8])
    }

    func testNoGuessWithoutCommonFace() {
        let index = index(["a": [face(0)], "b": [face(1)], "c": [face(2)], "d": []])
        let guess = FolderGuess(photos: ["a", "b", "c", "d", "unseen"], index: index, limits: limits)
        XCTAssertTrue(guess.people.isEmpty)
        XCTAssertTrue(guess.picked.isEmpty)
        XCTAssertNil(FaceRule(guess.picked, index: index))
    }

    func testTwoFacesInOnePhotoAreNeverOnePerson() {
        // 쌍둥이처럼 닮아도 한 사진에 같이 있으면 두 사람이다.
        let photos = ["a", "b", "c"]
        let index = index(Dictionary(uniqueKeysWithValues: photos.enumerated().map { i, id in (id, [face(0, i, noise: 0.1), face(0, i + 5, noise: 0.1)]) }))
        for person in FolderGuess(photos: photos, index: index, limits: limits).people {
            XCTAssertEqual(person.faces.count, person.photos.count)
        }
    }

    private func couple() -> (FaceIndex, FaceRule) {
        var index = index(Dictionary(uniqueKeysWithValues: (0..<4).map { ("in\($0)", [face(0, $0), face(1, $0)]) }))
        let rule = FaceRule(FolderGuess(photos: (0..<4).map { "in\($0)" }, index: index, limits: limits).picked, index: index)!
        index.add(["both": [face(1, 9), face(5), face(0, 8)], "one": [face(0, 7)], "other": [face(6), face(7)],
                   "none": [], "blurry": [face(0, 6, clear: false), face(1, 6)], "half": [face(0, 5), face(1, 5, noise: 1.5)]])
        return (index, rule)
    }

    func testBothMustBeInThePhoto() {
        let (index, rule) = couple()
        XCTAssertEqual(rule.people.count, 2)
        let inside = Set((0..<4).map { "in\($0)" })
        let found = rule.search(index, without: inside, limits: limits)
        XCTAssertEqual(found.filter(\.sure).map(\.photo), ["both"])
        XCTAssertEqual(Set(found.filter { !$0.sure }.map(\.photo)), ["blurry", "half"], "흐리거나 덜 닮으면 묻는다")
        XCTAssertEqual(Set(found[0].faces.map(\.index)), [0, 2])
    }

    func testLearnsFromAnswers() throws {
        var (index, rule) = couple()
        let half = try XCTUnwrap(rule.search(index, limits: limits).first { $0.photo == "half" })
        var no = rule
        no.learn(half, right: false, index: index)
        XCTAssertFalse(no.search(index, limits: limits).contains { $0.photo == "half" })
        XCTAssertTrue(no.search(index, limits: limits).contains { $0.photo == "both" }, "다른 사진은 그대로 찾는다")

        rule.learn(half, right: true, index: index)
        XCTAssertGreaterThan(rule.people[half.weakest].examples.count, 4)
        rule.learn(half, right: false, index: index)
        XCTAssertFalse(rule.people[half.weakest].examples.contains(index[half.faces[half.weakest]]!.print), "답을 바꾸면 예시에서도 뺀다")
        index.forget(missingFrom: ["both"])
        XCTAssertEqual(index.faces.count, 1)
    }

    func testExamplesStayBounded() {
        let many = (0..<200).map { _ in face(0).print }
        XCTAssertEqual(FaceRule.spread(many).count, FaceRule.mostExamples)
    }

    func testRuleAndIndexSurviveSaving() throws {
        let (index, rule) = couple()
        XCTAssertEqual(try JSONDecoder().decode(FaceIndex.self, from: JSONEncoder().encode(index)), index)
        XCTAssertEqual(try JSONDecoder().decode(FaceRule.self, from: JSONEncoder().encode(rule)), rule)
    }
}

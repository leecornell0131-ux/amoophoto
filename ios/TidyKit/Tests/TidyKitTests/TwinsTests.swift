import XCTest
@testable import TidyKit

final class TwinsTests: XCTestCase {
    /// 자리마다 밝기가 천천히 바뀌는 무늬. `move`만큼 옆으로 민다.
    private func cells(_ seed: Double, move: Int = 0, side: Int = Look.side) -> [UInt8] {
        (0..<side * side).map { at in
            let x = Double(at % side + move) * 32 / Double(side), y = Double(at / side) * 32 / Double(side)
            return UInt8(128 + 60 * sin(x * 0.35 * seed + y * 0.2) + 50 * cos(y * 0.4 * seed - x * 0.13))
        }
    }
    private func look(_ seed: Double, move: Int = 0, aspect: Double = 0.75) -> Look { Look(cells: cells(seed, move: move), aspect: aspect)! }
    private func shot(_ id: String, _ at: Double, kind: MediaKind = .photo, fav: Bool = false, place: GeoPoint? = nil) -> Photo {
        Photo(id: id, date: Date(timeIntervalSince1970: 1_000_000 + at), bytes: 10, kind: kind, isFavorite: fav, place: place)
    }
    /// 앞의 두 값으로 닮은 정도를 정한다.
    private func prints(_ turns: [String: Double]) -> PhotoPrints {
        var prints = PhotoPrints(model: "t")
        for (id, turn) in turns.sorted(by: { $0.key < $1.key }) { prints.add(id, [Float(cos(turn)), Float(sin(turn))]) }
        return prints
    }

    func testDriftForgivesSmallMoves() {
        let a = cells(1).map(Float.init)
        XCTAssertEqual(Twins.drift(a, a), 1, accuracy: 0.001)
        XCTAssertGreaterThan(Twins.drift(a, cells(1, move: 3).map(Float.init)), 0.99)
        XCTAssertLessThan(Twins.drift(a, cells(2.3).map(Float.init)), 0.7)
        XCTAssertEqual(Twins.drift(a, [Float](repeating: 9, count: 1024)), 0, accuracy: 0.05)
    }

    func testBurstIsGroupedAndOthersAreNot() {
        let photos = [shot("a", 0), shot("b", 3), shot("c", 6), shot("late", 200), shot("turned", 8), shot("other", 9)]
        let looks = ["a": look(1), "b": look(1, move: 2), "c": look(1, move: 1), "late": look(1), "turned": look(1, aspect: 1.33), "other": look(2.3)]
        XCTAssertEqual(Twins.candidates(photos, looks), ["a", "b", "c"])
        let mind = prints(["a": 0, "b": 0.1, "c": 0.15, "late": 0, "turned": 0, "other": 0.6])
        XCTAssertEqual(Twins.alike(photos, looks, mind).map { $0.map(\.id) }, [["a", "b", "c"]])
    }

    func testSlowChangeDoesNotChain() {
        // 이웃끼리는 닮았지만(0.96) 처음과 끝은 다르다(0.83).
        let photos = [shot("a", 0), shot("b", 3), shot("c", 6)], looks = ["a": look(1), "b": look(1), "c": look(1)]
        XCTAssertEqual(Twins.alike(photos, looks, prints(["a": 0, "b": 0.29, "c": 0.58])).map { $0.map(\.id) }, [["a", "b"]])
    }

    func testScreensAreNeverSimilar() {
        let looks = ["a": look(1), "b": look(1), "c": look(1, aspect: 0.46), "d": look(1, aspect: 0.46)]
        let photos = [shot("a", 0, kind: .screenshot), shot("b", 1, kind: .screenshot), shot("c", 2), shot("d", 3)]
        XCTAssertTrue(Twins.candidates(photos, looks).isEmpty)
        XCTAssertTrue(Twins.alike(photos, looks, prints(["a": 0, "b": 0, "c": 0, "d": 0])).isEmpty)
    }

    func testUnreadPhotosAreLeftOut() {
        XCTAssertTrue(Twins.alike([shot("a", 0), shot("b", 1)], ["a": look(1), "b": look(1)], prints(["a": 0])).isEmpty)
    }

    func testCopiesAreFoundWheneverSaved() {
        let photos = [shot("a", 0), shot("b", 9_000_000), shot("c", 50), shot("dark1", 60), shot("dark2", 70)]
        let dark = Look(cells: [UInt8](repeating: 3, count: 1024), aspect: 0.75)!
        let found = Twins.twins(photos, ["a": look(1), "b": look(1), "c": look(2.3), "dark1": dark, "dark2": dark])
        XCTAssertEqual(Twins.joined(found), [["a", "b"]])
    }

    func testBurstIsNeverCopies() {
        let looks = ["a": look(1), "b": look(1), "c": look(1)]
        XCTAssertTrue(Twins.twins([shot("a", 0), shot("b", 4)], looks).isEmpty, "4초 뒤에 찍은 것은 사본이 아니다")
        XCTAssertEqual(Twins.twins([shot("a", 0), shot("c", 0)], looks).count, 1, "찍은 때까지 같으면 사본")
    }

    func testFilteredIsNotSame() {
        var a: [UInt8] = []
        for i in 0..<Twins.hues * Twins.hues { a.append(UInt8(i % 200)); a.append(UInt8(i % 90)); a.append(UInt8(i % 50)) }
        let bright: [UInt8] = a.map { $0 + 9 }
        XCTAssertFalse(Twins.tinted(a, bright), "밝기만 다르면 같은 색")
        var red = a
        for i in stride(from: 0, to: a.count, by: 3) { red[i] += 20 }
        XCTAssertTrue(Twins.tinted(a, red))
        XCTAssertTrue(Twins.tinted(a, []))
    }

    func testOneChangedLineIsNotSame() {
        let a = cells(1, side: Twins.fine)
        XCTAssertTrue(Twins.same(a, a.map { $0 + 6 }), "전체가 조금 밝아진 것은 같은 사진")
        var b = a
        for y in 40..<44 { for x in 40..<44 { b[y * Twins.fine + x] = b[y * Twins.fine + x] > 128 ? 0 : 255 } }
        XCTAssertFalse(Twins.same(a, b))
        XCTAssertFalse(Twins.same(a, []))
    }

    func testMostPhotosFirst() {
        let two = SimilarGroup(photos: [shot("a", 100), shot("b", 101)])!, old = SimilarGroup(photos: [shot("c", 0), shot("d", 1)])!
        let three = SimilarGroup(photos: [shot("e", 50), shot("f", 51), shot("g", 52)])!
        XCTAssertEqual(Twins.sorted([old, two, three], by: .most).map(\.id), ["e", "a", "c"])
        XCTAssertEqual(Twins.sorted([old, three, two], by: .recent).map(\.id), ["a", "e", "c"])
        // 오래전 사진의 사본을 오늘 저장했어도 화면에 적힌 날짜대로 놓인다.
        let copied = SimilarGroup(copies: [shot("x", 10), shot("y", 900)], pixels: [:])!
        XCTAssertEqual(Twins.sorted([copied, two, old], by: .recent).map { $0.photos[0].id }, ["a", "x", "c"])
    }

    func testCopiesKeepTheLargest() {
        let photos = [shot("small", 0, place: GeoPoint(1, 1)), shot("big", 9), shot("bigger", 20, place: GeoPoint(1, 1))]
        XCTAssertEqual(SimilarGroup(copies: photos, pixels: ["small": 1, "big": 5, "bigger": 5])?.bestID, "bigger")
        XCTAssertEqual(SimilarGroup(copies: photos + [shot("fav", 30, fav: true)], pixels: ["big": 5])?.bestID, "fav")
        XCTAssertNil(SimilarGroup(copies: [photos[0]], pixels: [:]))
    }

    func testGroupsDoNotShareAndRespectKept() {
        let photos = ["a", "b", "c", "d", "e"].enumerated().map { shot($1, Double($0)) }
        let found = Twins.groups(same: [["a", "b"]], alike: [[photos[1], photos[2], photos[3]]], photos: photos, pixels: [:])
        XCTAssertEqual(found.map { $0.photos.map(\.id) }, [["a", "b"], ["c", "d"]])
        XCTAssertEqual(found.map(\.isCopies), [true, false])
        // 모두 남기기로 한 묶음은 다시 묻지 않는다. 새 사진이 더해지면 다시 묻는다.
        XCTAssertTrue(Twins.groups(same: [], alike: [[photos[0], photos[1]]], photos: photos, pixels: [:], kept: [["a", "b", "c"]]).isEmpty)
        XCTAssertEqual(Twins.groups(same: [], alike: [Array(photos[0...3])], photos: photos, pixels: [:], kept: [["a", "b", "c"]]).count, 1)
    }

    func testSpeed() {
        let photos = (0..<1_500).map { shot("p\($0)", Double($0) * 20) }
        let looks = Dictionary(uniqueKeysWithValues: photos.enumerated().map { ($1.id, look(1 + Double($0 % 97) / 30)) })
        let began = Date()
        _ = Twins.candidates(photos, looks)
        _ = Twins.twins(photos, looks)
        print("TWINS 1,500장: \(Date().timeIntervalSince(began))초")
    }
}

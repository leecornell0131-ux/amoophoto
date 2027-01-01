import XCTest
@testable import TidyKit

final class MapTests: XCTestCase {
    private func photo(_ id: String, _ t: Double = 0) -> Photo { Photo(id: id, date: Date(timeIntervalSince1970: t)) }

    func testNestedFoldersShareAndCount() {
        var tree = FolderTree()
        let work = tree.create("일"), gear = tree.create("장비", in: work, photos: ["a", "b"])
        tree.put(["c"], in: work)
        XCTAssertEqual(tree.allPhotos(in: work), ["a", "b", "c"])
        let root = MapNode.home(tree, photos: ["d", "c", "b", "a"].map { photo($0) }, title: "내 사진", restName: "나머지", looseName: "정리 전")
        XCTAssertEqual(root.kids.map(\.name), ["일", "정리 전"])
        XCTAssertEqual(root.find(work)?.photos, ["c", "b", "a"])
        XCTAssertEqual(root.find(work)?.kids.map(\.name), ["장비", "나머지"])
        XCTAssertEqual(root.find(gear)?.photos, ["b", "a"])
        XCTAssertEqual(root.find("loose")?.photos, ["d"])
    }

    func testFolderCannotMoveInsideItself() {
        var tree = FolderTree()
        let a = tree.create("a"), b = tree.create("b", in: a), c = tree.create("c", in: b)
        XCTAssertFalse(tree.move(a, into: c))
        XCTAssertFalse(tree.move(a, into: a))
        XCTAssertFalse(tree.merge(a, into: c))
        XCTAssertTrue(tree.move(c, into: nil))
        XCTAssertNil(tree[c]?.parent)
    }

    func testTakingOutIsRememberedUntilPutBack() {
        var tree = FolderTree()
        let a = tree.create("a"), b = tree.create("b", in: a, photos: ["1", "2"])
        tree.take(["1"], from: a)
        XCTAssertEqual(tree[b]?.photos, ["2"])
        XCTAssertEqual(tree.decisions.removed[b], ["1"])
        tree.put(["1"], in: b)
        XCTAssertEqual(tree.decisions.removed[b], [])
    }

    func testRemoveAndMergeKeepPhotos() {
        var tree = FolderTree()
        let a = tree.create("a", photos: ["1"]), b = tree.create("b", photos: ["2"]), c = tree.create("c", in: a, photos: ["3"])
        XCTAssertTrue(tree.merge(a, into: b))
        XCTAssertEqual(tree[b]?.photos, ["1", "2"])
        XCTAssertEqual(tree[c]?.parent, b)
        tree.remove(b)
        XCTAssertTrue(tree.folders.isEmpty)
    }

    func testTreeSurvivesSaving() throws {
        var tree = FolderTree()
        let a = tree.create("a", photos: ["1"], spot: Spot(0.2, 0.3))
        tree.take(["1"], from: a)
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: JSONEncoder().encode(tree)), tree)
    }

    func testCardsStayOnScreenAndApart() {
        for count in 1...40 {
            let kids = (0..<count).map { MapNode(id: "\($0)", name: "", kind: .group(""), photos: []) }
            let root = MapNode(id: "r", name: "", kind: .root, photos: [], kids: kids)
            MapLayout.place(root, width: 402, height: 650)
            XCTAssertEqual(MapLayout.slots(count).spots.count, count)
            for (i, a) in kids.enumerated() {
                XCTAssertGreaterThanOrEqual(a.box.x, -0.5, "\(count)")
                XCTAssertLessThanOrEqual(a.box.x + a.box.w, 402.5, "\(count)")
                for b in kids[(i + 1)...] {
                    let clear = abs(a.box.midX - b.box.midX) >= a.box.w * 0.85 || abs(a.box.midY - b.box.midY) >= a.box.h * 0.6
                    XCTAssertTrue(clear, "\(count)개일 때 겹침")
                }
            }
        }
    }

    private func galaxy(_ list: [(String, Int)], lift: Double = 0, gathers: Bool = true, spots: [String: Spot] = [:]) -> MapNode {
        let kids = list.map { name, n in
            MapNode(id: name, name: name, kind: name == "정리 전" ? .loose : .folder(name), photos: (0..<n).map(String.init), spot: spots[name])
        }
        let root = MapNode(id: "r", name: "", kind: .root, photos: [], kids: kids)
        MapLayout.place(root, width: 402, height: 604, lift: lift, gathers: gathers)
        return root
    }
    private func away(_ kid: MapNode) -> Double { hypot(kid.box.midX - 201, kid.box.midY - 302) }
    /// 폴더마다 장수가 크게 다른 보관함. 이름과 장수는 지어냈다.
    private let real = [("Mina", 1500), ("Toto", 2000), ("셀카", 150), ("산책", 140), ("영수증", 30), ("그림", 160), ("짧은 영상", 15),
                        ("서류", 4), ("일상", 130), ("스크린샷", 400), ("작업", 120), ("메모", 1), ("정리 전", 1600)]

    func testFewPhotosSitNearTheCenter() {
        let before = galaxy(real, gathers: false), after = galaxy(real)
        for name in ["메모", "서류", "짧은 영상", "영수증"] {
            XCTAssertLessThan(away(after.find(name)!), away(before.find(name)!) - 20, name)
        }
        // 많은 폴더는 제자리에 있고, 적은 폴더는 어느 많은 폴더보다 가깝다.
        for name in ["Mina", "Toto", "정리 전"] { XCTAssertEqual(away(after.find(name)!), away(before.find(name)!), accuracy: 0.01, name) }
        let big = ["Mina", "Toto", "정리 전", "스크린샷"].map { away(after.find($0)!) }.min()!
        for name in ["메모", "서류", "짧은 영상", "영수증"] { XCTAssertLessThan(away(after.find(name)!), big, name) }
    }

    func testGatheredFoldersTouchNothing() {
        var seed = 7
        func random(_ n: Int) -> Int { seed = seed * 16_807 % 2_147_483_647; return seed % n }
        var lists = [real]
        for count in 2...14 { lists.append((0..<count).map { ("폴더\($0)", [1, 4, 14, 30, 120, 400, 2000][random(7)]) }) }
        for list in lists {
            for lift in [0.0, 30] {
                let kids = galaxy(list, lift: lift).kids, flat = galaxy(list, lift: lift, gathers: false).kids
                func marks(_ kids: [MapNode]) -> [MapLayout.Footprint] { kids.map { .init($0, x: $0.box.midX, y: $0.box.midY, unit: $0.box.w / 100) } }
                let now = marks(kids), was = marks(flat)
                for i in kids.indices {
                    XCTAssertGreaterThanOrEqual(now[i].room(hub: 201, 302, 402 * 74 / 393), 0, "\(list.count)개, 가운데 원에 가림")
                    for j in kids.indices where j > i {
                        XCTAssertGreaterThanOrEqual(now[i].room(now[j]), min(0, was[i].room(was[j])) - 0.01, "\(list.count)개, \(kids[i].name) \(kids[j].name)")
                    }
                }
            }
        }
    }

    func testGatheringKeepsChosenSpotsAndHub() {
        let root = galaxy(real, spots: ["메모": Spot(0.12, 0.5)])
        XCTAssertEqual(root.find("메모")?.at, Spot(0.12, 0.5))
        // 바짝 붙은 폴더의 칸이 원을 덮어도 원 안을 누르면 가운데다.
        let close = galaxy(real)
        for turn in stride(from: 0.0, to: 2 * .pi, by: 0.3) {
            XCTAssertTrue(MapLayout.hit(close, x: 201 + 60 * cos(turn), y: 302 + 60 * sin(turn), scale: 1, width: 402).onHub)
        }
        for kid in close.kids {
            XCTAssertEqual(MapLayout.hit(close, x: kid.box.midX, y: kid.box.midY - kid.box.w * 0.17, scale: 1, width: 402).card?.id, kid.id)
            XCTAssertEqual(MapLayout.deepest(close, x: kid.box.midX, y: kid.box.midY, scale: 402 / kid.box.w, width: 402).id, kid.id)
        }
    }

    func testChosenSpotIsKept() {
        let kids = [MapNode(id: "a", name: "", kind: .group(""), photos: [], spot: Spot(0.5, 0.148)),
                    MapNode(id: "b", name: "", kind: .group(""), photos: [])]
        let root = MapNode(id: "r", name: "", kind: .root, photos: [], kids: kids)
        MapLayout.place(root, width: 400, height: 600)
        XCTAssertEqual(kids[0].at, Spot(0.5, 0.148))
        XCTAssertEqual(kids[1].at, Spot(0.5, 0.865))
    }

    func testDroppedSpotMovesOffTheHub() {
        let spot = MapLayout.apart(Spot(0.52, 0.5), from: [Spot(0.5, 0.148)], count: 2)
        XCTAssertTrue(abs(spot.x - 0.5) >= 0.295 || abs(spot.y - 0.5) >= 0.295)
    }

    func testZoomingInOpensTheFolderUnderTheFinger() {
        let leaf = MapNode(id: "leaf", name: "", kind: .group(""), photos: ["1"])
        let mid = MapNode(id: "mid", name: "", kind: .group(""), photos: ["1"], kids: [leaf])
        let root = MapNode(id: "r", name: "", kind: .root, photos: [], kids: [mid])
        MapLayout.place(root, width: 400, height: 600)
        let far = MapLayout.hit(root, x: mid.box.midX, y: mid.box.midY, scale: 1, width: 400)
        XCTAssertEqual(far.card?.id, "mid")
        let s = 400 / mid.box.w
        XCTAssertEqual(MapLayout.deepest(root, x: mid.box.midX, y: mid.box.midY, scale: s, width: 400).id, "mid")
        XCTAssertTrue(MapLayout.hit(root, x: mid.box.midX, y: mid.box.midY, scale: s, width: 400).onHub)
        XCTAssertEqual(MapLayout.hit(root, x: leaf.box.midX, y: leaf.box.midY, scale: s, width: 400).card?.id, "leaf")
    }

    func testFlightEndsWhereItShould() {
        let end = MapLayout.flight(from: (1, 0, 0), to: (3.4, 50, 80), progress: 1)
        XCTAssertEqual(end.s, 3.4, accuracy: 1e-9)
        XCTAssertEqual(end.x, 50, accuracy: 1e-9)
        XCTAssertEqual(end.y, 80, accuracy: 1e-9)
    }

    func testBigLibraryBuildsQuickly() {
        let photos = (0..<50_000).map { photo("\($0)", Double(-$0)) }
        var tree = FolderTree()
        for f in 0..<30 { tree.create("f\(f)", photos: Set((0..<1_000).map { "\(f * 1_000 + $0)" })) }
        let start = Date()
        let root = MapNode.home(tree, photos: photos, title: "", restName: "", looseName: "")
        XCTAssertEqual(root.find("loose")?.photos.count, 20_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }
}

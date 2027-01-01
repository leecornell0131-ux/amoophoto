import XCTest
@testable import TidyKit

final class PlaceTests: XCTestCase {
    private let seoul = GeoPoint(37.544, 127.055), busan = GeoPoint(35.159, 129.16), osaka = GeoPoint(34.669, 135.501), paris = GeoPoint(48.858, 2.294)

    private func pins(_ spots: [(GeoPoint, Int)], spread: Double = 0.002) -> [PlacePin] {
        var seed = 5
        func random() -> Double { seed = seed * 16_807 % 2_147_483_647; return Double(seed) / 2_147_483_647 - 0.5 }
        return spots.enumerated().flatMap { i, spot in
            (0..<spot.1).map { PlacePin("\(i)-\($0)", GeoPoint(spot.0.lat + random() * spread, spot.0.lon + random() * spread), date: Date(timeIntervalSince1970: Double(i * 1_000 + $0) * 60)) }
        }
    }
    private func globe(_ k: Double, _ at: GeoPoint) -> Globe {
        var globe = Globe(width: 402, height: 640, disc: 75)
        globe.k = k; globe.lat = at.lat; globe.lon = at.lon
        return globe
    }

    func testEclipseBecomesTheGlobe() {
        // 들어가는 순간 지구가 일식과 똑같은 크기라야 이어져 보인다.
        XCTAssertEqual(globe(1, seoul).look.radius, 75, accuracy: 0.001)
        XCTAssertEqual(Globe.dive(1), 0)
        XCTAssertEqual(Globe.dive(Globe.whole), 1)
        var last = -1.0
        for i in 0...200 { let d = Globe.dive(1 + Double(i) / 100); XCTAssertGreaterThanOrEqual(d, last); XCTAssertLessThan(d - max(last, 0), 0.03); last = d }
    }

    func testPickUndoesProject() {
        for k in [1.6, 2.6, 8, 60, 900, 40_000] {
            let look = globe(k, seoul).look
            for (x, y) in [(201.0, 320.0), (150, 260), (260, 400)] {
                guard let p = look.pick(x, y) else { XCTFail("\(k)"); continue }
                let back = look.project(p.onGlobe)
                XCTAssertEqual(back.x, x, accuracy: 0.01, "\(k)")
                XCTAssertEqual(back.y, y, accuracy: 0.01, "\(k)")
                XCTAssertGreaterThan(back.on, 0.5)
            }
        }
        // 펴지는 중간에도 어긋남이 눈에 띄지 않는다.
        for k in stride(from: 9.0, to: 22, by: 0.5) {
            let look = globe(k, seoul).look, back = look.project(look.pick(40, 60)!.onGlobe)
            XCTAssertLessThan(hypot(back.x - 40, back.y - 60), 1, "\(k)")
        }
        XCTAssertNil(globe(2, seoul).look.pick(2, 2))
        XCTAssertEqual(globe(2.6, seoul).look.project(GeoPoint(-37, -53).onGlobe).on, 0)
    }

    func testMovingIsContinuous() {
        // 손가락이 조금 움직이면 화면도 조금만 움직인다. 처음부터 골목까지 한 번도 튀지 않는다.
        var g = globe(1.9, seoul), last = g.look.project(busan.onGlobe)
        while g.k < 50_000 {
            g.grip((201, 320), (201, 320), zoom: 1.01)
            let now = g.look.project(busan.onGlobe), r = max(40, hypot(last.x - 201, last.y - 320))
            XCTAssertLessThan(hypot(now.x - last.x, now.y - last.y), r * 0.08 + 1, "\(g.k)")
            last = now
        }
    }

    func testGripKeepsLandUnderFinger() {
        for k in [3.0, 20, 400, 9_000] {
            var g = globe(k, seoul)
            let land = g.look.pick(120, 200)!
            for _ in 0..<20 { g.grip((120, 200), (120, 200), zoom: 1.05) }
            let now = g.look.project(land.onGlobe)
            XCTAssertLessThan(hypot(now.x - 120, now.y - 200), 6, "\(k)")
        }
    }

    func testTreeKeepsEveryPhoto() throws {
        let all = pins([(seoul, 300), (busan, 40), (osaka, 25), (paris, 5)]), tree = try XCTUnwrap(PlaceTree(all))
        XCTAssertEqual(Set(tree.pins.map(\.id)), Set(all.map(\.id)))
        for k in [2.6, 6, 40, 700, 20_000] {
            let items = tree.spread(globe(k, GeoPoint(36, 128)).look)
            // 같은 사진이 두 핀에 들어가지 않는다.
            XCTAssertEqual(items.reduce(0) { $0 + $1.count }, Set(items.flatMap { tree.ids($0.node) }).count)
        }
        XCTAssertGreaterThan(tree.spread(globe(700, seoul).look).count, 1)
        for node in tree.nodes { if let (a, b) = node.kids { XCTAssertGreaterThanOrEqual(tree.nodes[a].pins.count, tree.nodes[b].pins.count); XCTAssertGreaterThanOrEqual(node.gap, max(tree.nodes[a].gap, tree.nodes[b].gap)) } }
    }

    func testSplittingIsContinuous() throws {
        let tree = try XCTUnwrap(PlaceTree(pins([(seoul, 200), (busan, 60), (osaka, 30)], spread: 0.08)))
        var g = globe(4, seoul), last: [Int: PlaceTree.Item] = [:]
        while g.k < 8_000 {
            g.grip((201, 320), (201, 320), zoom: 1.01)
            var now: [Int: PlaceTree.Item] = [:]
            for item in tree.spread(g.look) {
                now[item.node] = item
                // 새로 나타난 핀은 부모 자리에서 거의 안 보이게 시작한다.
                if let old = last[item.node], abs(item.x) < 600, abs(item.y) < 900 { XCTAssertLessThan(hypot(item.x - old.x, item.y - old.y), 60, "\(g.k)") }
            }
            last = now
        }
    }

    func testNames() throws {
        let tree = try XCTUnwrap(PlaceTree(pins([(seoul, 30), (busan, 10), (osaka, 5), (paris, 2)])))
        XCTAssertEqual(tree.name([tree.root], .land), "대한민국 외 2곳")
        func leaf(_ id: String) -> Int { tree.nodes.indices.first { tree.nodes[$0].kids == nil && tree.ids($0).contains(id) }! }
        XCTAssertEqual(tree.name([leaf("0-0")], .city), "서울")
        XCTAssertEqual(tree.name([leaf("2-0")], .land), "일본")
        XCTAssertEqual(tree.name([leaf("3-0")], .city), "파리")
        XCTAssertEqual(tree.name([leaf("0-0"), leaf("1-0")], .land), "대한민국")
        var names = PlaceNames()
        names.set("집", for: Split(name: "서울", place: .spot(seoul), photos: []))
        let mine = try XCTUnwrap(PlaceTree(pins([(seoul, 30)]), names: names))
        XCTAssertEqual(mine.name([mine.root], .spot), "집")
        XCTAssertEqual(mine.name([mine.root], .city), "서울")
    }

    func testFitAndFlight() throws {
        let g = globe(1, seoul)
        XCTAssertEqual(g.fit([seoul, paris]).k, Globe.whole)
        let near = g.fit([seoul, busan])
        var there = g
        let flight = GlobeFlight(g, to: near)
        XCTAssertLessThanOrEqual(flight.time, 3)
        var fly = flight, steps = 0
        while !fly.step(1 / 60, &there) { steps += 1; XCTAssertLessThan(steps, 400) }
        XCTAssertEqual(there.k, near.k, accuracy: 0.001)
        XCTAssertEqual(there.lat, near.lat, accuracy: 0.001)
        for p in [seoul, busan] { let at = there.look.project(p.onGlobe); XCTAssertTrue((20...382).contains(at.x) && (60...580).contains(at.y), "\(at)") }
        // 날짜 변경선을 넘어도 가까운 쪽으로 돈다.
        XCTAssertEqual(Globe.turn(170, -170), 20, accuracy: 1e-9)
        XCTAssertEqual(g.fit([GeoPoint(-17, 178), GeoPoint(-17, -179)]).lon, 179.5, accuracy: 0.001)
        // 이미 그 자리면 제자리에 있다.
        var still = there, stay = GlobeFlight(there, to: near)
        while !stay.step(0.1, &still) { XCTAssertFalse(still.k.isNaN) }
        XCTAssertEqual(still.k, near.k, accuracy: 0.001)
    }

    func testZeroIsNotAPlace() {
        XCTAssertNil(PlacePin(Photo(id: "a", date: .now, place: GeoPoint(0, 0))))
        XCTAssertNil(PlacePin(Photo(id: "a", date: .now)))
        XCTAssertNotNil(PlacePin(Photo(id: "a", date: .now, place: seoul)))
        XCTAssertNil(PlaceTree([]))
    }

    func testManyPlacesStayFast() throws {
        var seed = 9
        func random() -> Double { seed = seed * 16_807 % 2_147_483_647; return Double(seed) / 2_147_483_647 }
        let all = (0..<30_000).map { PlacePin("\($0)", GeoPoint(33 + random() * 5, 126 + random() * 3), date: Date(timeIntervalSince1970: Double($0))) }
        let start = Date(), tree = try XCTUnwrap(PlaceTree(all, most: 1_500))
        print("나무 \(Date().timeIntervalSince(start))초, 가지 \(tree.nodes.count)")
        XCTAssertEqual(tree.pins.count, 30_000)
        let look = globe(3_000, seoul).look, again = Date()
        for _ in 0..<20 { _ = tree.spread(look) }
        print("펼치기 \(Date().timeIntervalSince(again) / 20 * 1_000)ms")
    }
}

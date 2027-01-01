import XCTest
@testable import TidyKit

final class LensTests: XCTestCase {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Seoul")!; return c }
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }
    private func shot(_ id: String, _ lat: Double, _ lon: Double) -> Photo { Photo(id: id, date: .distantPast, place: GeoPoint(lat, lon)) }

    func testAgeGroupsFollowTheBirthday() {
        let days = [day(2026, 6, 1), day(2025, 12, 10), day(2025, 11, 9), day(2025, 5, 20), day(2025, 5, 9)]
        let made = Split.byAge(days.enumerated().map { Photo(id: "\($0.offset)", date: $0.element) }, birthday: day(2025, 5, 10), calendar: calendar)
        XCTAssertEqual(made.map(\.name), ["태어나기 전", "6개월까지", "7~12개월", "1살"])
        XCTAssertEqual(made.map { $0.photos.map(\.id) }, [["4"], ["2", "3"], ["1"], ["0"]])
    }

    func testPlacesAreNamedOffline() {
        let book = PlaceBook.shared
        let spots: [(String, Double, Double)] = [("제주", 33.4996, 126.5312), ("제주", 33.2541, 126.5601), ("부산", 35.1587, 129.1604), ("강릉", 37.7519, 128.8761),
                                                 ("화성", 37.2006, 127.0956), ("평택", 37.0450, 127.0500), ("서울", 37.5665, 126.9780), ("수원", 37.2636, 127.0286),
                                                 ("후쿠오카", 33.5904, 130.4017), ("광주(경기)", 37.4095, 127.2550), ("광주", 35.1595, 126.8526)]
        for (name, lat, lon) in spots { XCTAssertEqual(book.name(of: GeoPoint(lat, lon)), name) }
        XCTAssertNil(book.name(of: GeoPoint(30, -45)))
        // 러시아는 날짜 변경선을 지난다. 같은 위도의 다른 나라가 러시아가 되지 않아야 한다.
        for (land, lat, lon) in [("아이슬란드", 65.68, -18.10), ("핀란드", 66.50, 25.72), ("노르웨이", 67.28, 14.40), ("러시아", 55.75, 37.62), ("러시아", 66.15, -169.81)] {
            XCTAssertEqual(book.land(of: GeoPoint(lat, lon)), land)
        }
    }

    func testPhotosWithoutPlaceGoLast() {
        let photos = [Photo(id: "x", date: .distantPast), Photo(id: "y", date: .distantPast), shot("a", 33.4996, 126.5312), shot("b", 35.1587, 129.1604), shot("c", 35.16, 129.16)]
        let made = Split.byPlace(photos, book: .shared, names: PlaceNames())
        XCTAssertEqual(made.map(\.name), ["부산", "제주", "장소 모름"])
        XCTAssertEqual(made.last?.photos.count, 2)
    }

    func testHomeAndWorkInOneCityCanBeNamed() {
        let photos = [shot("a", 37.2006, 127.0956), shot("b", 37.2010, 127.0950), shot("c", 37.2300, 127.0500)]
        var names = PlaceNames()
        let made = Split.byPlace(photos, book: .shared, names: names)
        XCTAssertEqual(made.map(\.name), ["화성 1", "화성 2"])
        names.set("회사", for: made[0])
        XCTAssertEqual(Split.byPlace(photos, book: .shared, names: names).first?.name, "회사")
    }

    func testSplittingIsOnlyAView() {
        var tree = FolderTree()
        let trip = tree.create("여행", photos: ["a"]), inner = tree.create("바다", in: trip, photos: ["b"])
        let photos = [shot("a", 33.4996, 126.5312), shot("b", 35.1587, 129.1604)]
        func home() -> MapNode? { MapNode.home(tree, photos: photos, title: "", restName: "나머지", looseName: "").find(trip) }
        let before = tree
        tree.look(at: trip, by: .place)
        XCTAssertEqual(home().map { Set($0.kids.map(\.name)) }, ["부산", "제주"])
        XCTAssertEqual(tree.allPhotos(in: trip), before.allPhotos(in: trip))
        tree.look(at: trip, by: nil)
        XCTAssertEqual(tree, before)
        XCTAssertEqual(home()?.kids.first?.id, inner)
    }

    func testOldSavesStillOpen() throws {
        let old = #"{"folders":[{"id":"1","name":"일","photos":["a"]}]}"#
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: Data(old.utf8)).folders.first?.name, "일")
    }
}

/// 한 폴더만 보이기와, 끌다 놓았을 때 붙는 자석.
final class FocusTests: XCTestCase {
    private func map() -> MapNode {
        let kids = ["a", "b", "c"].map { MapNode(id: $0, name: $0, kind: .folder($0), photos: []) }
        let root = MapNode(id: "root", name: "내 사진", kind: .root, photos: [], kids: kids)
        MapLayout.place(root, width: 400, height: 640)
        return root
    }

    func testOnlyTheOpenFolderRemains() {
        let root = map(), a = root.kids[0], s = 400 / a.box.w
        XCTAssertEqual(MapLayout.presence(of: root.kids[1], in: root, x: a.box.midX, y: a.box.midY, scale: s, width: 400), 0, accuracy: 0.001)
        XCTAssertEqual(MapLayout.presence(of: a, in: root, x: a.box.midX, y: a.box.midY, scale: s, width: 400), 1, accuracy: 0.001)
        XCTAssertEqual(MapLayout.presence(of: nil, in: root, x: a.box.midX, y: a.box.midY, scale: s, width: 400), 0, accuracy: 0.001)
        // 가장자리까지 끌면 이웃이 다시 보인다.
        XCTAssertEqual(MapLayout.presence(of: root.kids[1], in: root, x: a.box.midX, y: a.box.midY + a.box.h * 0.45, scale: s, width: 400), 1, accuracy: 0.001)
    }

    func testMagnetTakesTheNearerFolder() {
        let root = map(), b = root.kids[1], c = root.kids[2], s = 400 / b.box.w
        func pull(_ t: Double) -> String? {
            MapLayout.magnet(root, from: root, x: MapLayout.mix(b.box.midX, c.box.midX, t), y: b.box.midY, scale: s, width: 400)?.id
        }
        XCTAssertEqual(pull(0.4), b.id)
        XCTAssertEqual(pull(0.6), c.id)
        XCTAssertNil(MapLayout.magnet(root, from: root, x: 200, y: 320, scale: 1, width: 400))
        // 사진을 가까이 보는 중에는 그 폴더 안에서 자유롭다.
        XCTAssertNil(MapLayout.magnet(root, from: b, x: b.box.midX, y: b.box.midY, scale: s * 1.3, width: 400))
    }
}

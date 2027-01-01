import XCTest
@testable import TidyKit

final class AlbumsTests: XCTestCase {
    func testAlbumsKeepTheirShapeAndAppsAreGathered() {
        var tree = FolderTree()
        let old = tree.create("제주도", photos: ["z"])
        let albums = [Album(id: "1", name: "여행", kids: [Album(id: "2", name: "부산", photos: ["a"]), Album(id: "3", name: "빈 것")]),
                      Album(id: "4", name: "제주도", photos: ["b"]), Album(id: "5", name: "KakaoTalk", photos: ["c"]), Album(id: "6", name: "Instagram", photos: ["d"])]
        tree.adopt(albums)
        XCTAssertEqual(tree.children(of: nil).map(\.name), ["제주도", "여행", "앱에서 저장"])
        XCTAssertEqual(tree[old]?.photos, ["z", "b"])
        XCTAssertEqual(tree.children(of: tree.folders.first { $0.name == "여행" }!.id).map(\.name), ["부산"])
        let once = tree
        tree.adopt(albums)
        XCTAssertEqual(tree, once, "두 번 가져오면 폴더가 늘어난다")
    }

    func testOnlyNewAlbumsAreOffered() {
        var tree = FolderTree()
        let trip = Album(id: "1", name: "제주도", photos: ["a", "b"]), baby = Album(id: "2", name: "아기", photos: ["c"]), app = Album(id: "3", name: "KakaoTalk", photos: ["d"])
        XCTAssertEqual(tree.missing([trip, baby, app, Album(id: "4", name: "빈 것")], seen: []).map(\.name), ["제주도", "아기"])
        XCTAssertEqual(tree.missing([trip, baby], seen: ["2"]).map(\.name), ["제주도"])
        tree.create("제주도", photos: ["a"])
        XCTAssertEqual(tree.missing([trip], seen: []).map(\.name), ["제주도"], "일부만 들어 있으면 아직 권한다")
        tree.adopt([trip])
        XCTAssertEqual(tree.missing([trip], seen: []), [])
    }

    func testAlbumsComeBeforeWhatTheAppFinds() {
        var tree = FolderTree(), answers = Starter.Answers()
        answers.cards = [.food]
        tree.adopt([Album(id: "1", name: "맛집", photos: ["a"])])
        tree.plant(answers.seeds)
        tree.apply(tree.moves([Topic(name: "음식")], photos: ["a", "b"], marks: ["a": "음식", "b": "음식"]))
        XCTAssertEqual(tree.folders.first { $0.name == "음식" }?.photos, ["b"])
    }
}

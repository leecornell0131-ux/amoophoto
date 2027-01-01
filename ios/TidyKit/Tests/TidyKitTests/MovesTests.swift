import XCTest
@testable import TidyKit

final class MovesTests: XCTestCase {
    private let topics = [Topic(name: "아기"), Topic(group: "일상", name: "음식"), Topic(group: "여행", name: "바다"),
                          Topic(group: "스크린샷", name: "화면 캡처", form: true, least: 1), Topic(group: "스크린샷", name: "화면 녹화", form: true, least: 1)]
    private var photos: [PhotoID] = []
    private var marks: [PhotoID: String] = [:]

    override func setUp() { photos = []; marks = [:] }

    /// `kind`가 없으면 살펴보지 못한 사진.
    @discardableResult private func shoot(_ count: Int, _ kind: String?) -> Set<PhotoID> {
        let new = (0..<count).map { "p\(photos.count + $0)" }
        photos += new
        for id in new { marks[id] = kind }
        return Set(new)
    }
    private func moves(_ tree: FolderTree) -> [Move] { tree.moves(topics, photos: photos, marks: marks) }

    func testBabyPhotosGoToTheFolderNamedAfterTheBaby() {
        var tree = FolderTree()
        // 아내 폴더에도 아기 사진이 조금 섞여 있다.
        tree.create("Toto", photos: shoot(100, "").union(shoot(12, "아기")))
        let mina = tree.create("Mina", photos: shoot(40, "아기").union(shoot(50, "")).union(shoot(3, "음식")))
        let new = shoot(319, "아기")
        XCTAssertEqual(moves(tree), [Move(home: mina, name: "Mina", photos: photos.filter(new.contains))])
        let before = tree
        tree.apply(moves(tree))
        XCTAssertTrue(new.isSubset(of: tree[mina]!.photos))
        XCTAssertEqual(tree.folders.map(\.name), before.folders.map(\.name), "새 폴더가 생겼다")
        XCTAssertEqual(moves(tree), [])
    }

    func testMixedFolderIsNotATopic() {
        var tree = FolderTree()
        tree.create("신혼여행", photos: shoot(60, "바다").union(shoot(50, "음식")).union(shoot(90, "")))
        tree.create("새 폴더", photos: shoot(3, "음식"))
        shoot(8, "음식")
        XCTAssertEqual(moves(tree).map(\.name), ["음식"])
        XCTAssertNil(moves(tree).first?.home)
    }

    func testRestingFolderIsLeftAlone() throws {
        var tree = FolderTree()
        let mina = tree.create("Mina", photos: shoot(40, "아기"))
        shoot(30, "아기")
        XCTAssertEqual(moves(tree).map(\.home), [mina])
        XCTAssertEqual(tree.doubts(topics, marks: marks).map(\.folder), [mina])
        tree.setResting(true, of: mina)
        XCTAssertEqual(moves(tree), [], "쉬는 폴더에 권하거나 같은 주제의 새 폴더를 권했다")
        XCTAssertEqual(tree.doubts(topics, marks: marks), [])
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: JSONEncoder().encode(tree)), tree)
        tree.setAbout(About(), of: mina)
        XCTAssertEqual(tree[mina]?.resting, true, "여러 가지라고만 하면 계속 쉰다")
        tree.setAbout(About(topics: ["아기"]), of: mina)
        XCTAssertEqual(moves(tree).map(\.home), [mina], "모으는 것을 알려 주면 다시 권한다")
    }

    func testTopicSplitIntoKidsGoesToTheParent() {
        var tree = FolderTree()
        let mina = tree.create("Mina")
        for name in ["1개월", "2개월", "3개월"] { tree.create(name, in: mina, photos: shoot(10, "아기")) }
        let daily = tree.create("일상"), eat = tree.create("맛집", in: daily, photos: shoot(20, "음식"))
        shoot(6, "아기"); shoot(6, "음식")
        XCTAssertEqual(moves(tree).map(\.home), [mina, eat])
    }

    func testScreenshotsOfOneAppDoNotCallTheRest() {
        var tree = FolderTree()
        tree.create("Hejhome", photos: shoot(30, "화면 캡처"))
        shoot(4, "화면 캡처"); shoot(2, "화면 녹화")
        XCTAssertEqual(moves(tree).map(\.home), [nil, nil])
        tree.apply(moves(tree))
        let made = tree.folders.first { $0.name == "화면 캡처" }!
        XCTAssertEqual(made.photos.count, 4)
        XCTAssertEqual(tree[made.parent!]?.name, "스크린샷")
        shoot(1, "화면 캡처")
        XCTAssertEqual(moves(tree).map(\.home), [made.id])
    }

    func testFewPhotosDoNotMakeAFolderAndLonelyGroupIsSkipped() {
        var tree = FolderTree()
        shoot(4, "아기"); shoot(5, "음식"); shoot(3, nil)
        XCTAssertEqual(moves(tree).map(\.name), ["음식"])
        tree.apply(moves(tree))
        XCTAssertEqual(tree.folders.map(\.name), ["음식"])
    }

    func testPhotosTheUserTookOutAreNotAskedAgain() {
        var tree = FolderTree()
        let mina = tree.create("Mina", photos: shoot(20, "아기"))
        shoot(6, "아기")
        let first = moves(tree), no: Set<PhotoID> = ["p21", "p22"]
        tree.apply(first, without: no)
        XCTAssertEqual(tree[mina]?.photos.count, 24)
        XCTAssertEqual(moves(tree), [])
        tree.take(["p1"], from: mina)
        XCTAssertEqual(moves(tree), [], "사용자가 뺀 사진을 다시 권했다")
    }

    func testWhatAFolderLearnedComesFirst() {
        var tree = FolderTree()
        let work = tree.create("장비", photos: shoot(10, "")), mina = tree.create("Mina", photos: shoot(10, "아기"))
        shoot(3, "아기"); shoot(1, "")
        let all = tree.joining([(work, ["p20", "p23"]), (mina, ["p21"]), ("없앤 폴더", ["p22"])], to: moves(tree))
        XCTAssertEqual(all, [Move(home: work, name: "장비", photos: ["p20", "p23"], learned: true), Move(home: mina, name: "Mina", photos: ["p21", "p22"], learned: true)])
    }

    func testWhatTheUserToldComesBeforeTheGuess() throws {
        var tree = FolderTree()
        let guessed = tree.create("모음", photos: shoot(20, "아기")), mina = tree.create("Mina", photos: shoot(30, ""))
        shoot(6, "아기")
        XCTAssertEqual(moves(tree).map(\.home), [guessed])
        tree.setAbout(About(topics: ["아기"]), of: mina)
        XCTAssertEqual(moves(tree).map(\.home), [mina])
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: JSONEncoder().encode(tree)), tree)
        tree.setAbout(nil, of: mina)
        tree.setAbout(About(words: "친구 아기들"), of: guessed)
        XCTAssertEqual(moves(tree).map(\.home), [nil], "아니라고 한 폴더에 넣자고 했다")
    }

    func testAsksOnlyAboutFoldersItCannotBeSureOf() {
        var tree = FolderTree()
        tree.create("아기", photos: shoot(30, "아기"))
        let mixed = tree.create("신혼여행", photos: shoot(30, "바다").union(shoot(40, "음식")).union(shoot(100, "")).union(shoot(20, "아기")))
        let mina = tree.create("Mina", photos: shoot(8, "아기").union(shoot(60, "")))
        tree.create("서류", photos: shoot(3, ""))
        XCTAssertEqual(tree.doubts(topics, marks: marks), [Doubt(folder: mina, guess: "아기"), Doubt(folder: mixed)])
        XCTAssertEqual(tree.doubts(topics, marks: marks, without: [mina]), [Doubt(folder: mixed)])
        tree.setAbout(About(), of: mixed)
        XCTAssertEqual(tree.doubts(topics, marks: marks).map(\.folder), [mina])
    }
}

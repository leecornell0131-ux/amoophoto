import XCTest
@testable import TidyKit

final class StarterTests: XCTestCase {
    private func answers(_ edit: (inout Starter.Answers) -> Void) -> Starter.Answers { var a = Starter.Answers(); edit(&a); return a }

    func testOnlyChosenCardsBecomeFolders() {
        var tree = FolderTree()
        tree.plant(answers { $0.cards = [.food, .people, .work]; $0.people = ["연인", "친구"]; $0.work = Starter.jobs[0].folders; $0.work[1].on = false }.seeds)
        XCTAssertEqual(tree.children(of: nil).map(\.name), ["사람", "음식", "일"])
        let work = tree.folders.first { $0.name == "일" }!
        XCTAssertEqual(tree.children(of: work.id).map(\.name), ["장비", "측정 화면"])
        XCTAssertEqual(tree.folders.first { $0.name == "장비" }?.start?.lead, "일할 때 찍은 장비 사진을 10장만 넣어 주세요")
        XCTAssertEqual(tree.folders.first { $0.name == "연인" }?.start?.lead, "연인이 나온 사진을 4장만 넣어 주세요")
        XCTAssertEqual(tree.folders.first { $0.name == "친구" }?.start?.ask, "친구가 나온 사진")
    }

    func testSingleKidIsNotNestedAndPlantingTwiceAddsNothing() {
        var tree = FolderTree()
        let seeds = answers { $0.cards = [.hobby, .baby]; $0.hobbies = ["골프"]; $0.babyName = "콩이"; $0.birthday = .distantPast }.seeds
        tree.plant(seeds)
        XCTAssertEqual(tree.folders.map(\.name), ["콩이", "골프"])
        XCTAssertEqual(tree.folders[0].lens, .age)
        let once = tree
        tree.plant(seeds)
        XCTAssertEqual(tree, once)
    }

    func testCardWithoutAnswersMakesNothing() {
        XCTAssertTrue(answers { $0.cards = [.people, .work, .hobby] }.seeds.isEmpty)
    }

    func testRenamedWorkFolderChangesItsGuide() {
        var folder = Starter.jobs[0].folders[2]
        XCTAssertEqual(folder.ask, "측정 결과가 뜬 화면 사진")
        folder.name = "SEM"
        XCTAssertEqual(folder.ask, "SEM 사진")
    }

    func testFillLeavesTheUsersChoicesAlone() {
        var tree = FolderTree()
        let mine = tree.create("내 것", photos: ["a"])
        tree.plant(answers { $0.cards = [.trip, .hobby]; $0.hobbies = ["캠핑"] }.seeds)
        let trip = tree.folders.first { $0.name == "여행" }!.id, camp = tree.folders.first { $0.name == "캠핑" }!.id
        let topics = [Topic(name: "바다"), Topic(name: "캠핑"), Topic(name: "음식")], marks = ["a": "바다", "b": "바다", "c": "바다", "d": "캠핑", "e": "음식"]
        func fill() { tree.apply(tree.moves(topics, photos: ["a", "b", "c", "d", "e"], marks: marks)) }
        fill()
        XCTAssertEqual(tree[mine]?.photos, ["a"])
        XCTAssertEqual(tree[trip]?.photos, ["b", "c"])
        XCTAssertEqual(tree[camp]?.photos, ["d"])
        XCTAssertFalse(tree.filed.contains("e"))
        tree.take(["b"], from: trip)
        fill()
        XCTAssertEqual(tree[trip]?.photos, ["c"], "뺀 사진이 돌아왔다")
    }

    func testShiftLeavesTheOldFolderAndItsKids() {
        var tree = FolderTree()
        let daily = tree.create("일상", photos: ["x"]), food = tree.create("음식", in: daily, photos: ["a", "b"]), baby = tree.create("아기", photos: ["a"]), mine = tree.create("모음", photos: ["b"])
        tree.shift(["a", "b"], from: daily, to: baby)
        XCTAssertEqual(tree.allPhotos(in: daily), ["x"])
        XCTAssertEqual(tree[baby]?.photos, ["a", "b"])
        XCTAssertEqual(tree[mine]?.photos, ["b"], "다른 폴더까지 건드렸다")
        XCTAssertEqual(tree.decisions.removed[daily], ["a", "b"], "바깥 폴더가 배우지 못했다")
        XCTAssertEqual(tree.decisions.removed[food], ["a", "b"])
        tree.shift(["x"], from: daily, to: food)
        XCTAssertEqual(tree[food]?.photos, ["x"], "안쪽 폴더로 옮긴 사진이 사라졌다")
    }

    func testStartSurvivesSavingAndOldFilesStillOpen() throws {
        var tree = FolderTree()
        tree.plant(answers { $0.cards = [.work]; $0.work = Starter.jobs[2].folders }.seeds)
        XCTAssertEqual(try JSONDecoder().decode(FolderTree.self, from: JSONEncoder().encode(tree)), tree)
        let old = Data(#"{"folders":[{"id":"1","name":"음식","photos":["a"]}]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(FolderTree.self, from: old)["1"]?.start)
    }
}

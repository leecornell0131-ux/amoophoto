import XCTest

/// 진짜 손가락 동작으로 처음 설치부터 한 바퀴 돈다. 빌드 서버가 이 동안 화면을 녹화한다.
final class TourTests: XCTestCase {
    private let app = XCUIApplication()
    private let born = Date()

    private func step(_ name: String, _ rest: Double = 0.8, _ act: () -> Void = {}) {
        print(String(format: "TOUR %.1f %@", Date().timeIntervalSince1970, name))
        act()
        usleep(useconds_t(rest * 1_000_000))
        let state = map
        print("TOUR-STATE \(name) \(state)")
        // 한 장 보기가 지도를 덮고 있을 때는 셀 것이 없다. `worst`는 줄지 않으므로 닫은 뒤에 함께 걸린다.
        if let worst = state["worst"].flatMap(Int.init) { XCTAssertEqual(worst, 0, "\(name): 지도에 남은 조각"); if let board = state["board"], board != "-" { XCTAssertEqual(board, state["focus"], "\(name): 격자와 폴더가 다름") } }
        else { XCTAssertTrue(name.hasPrefix("photo-") || name.hasPrefix("place-"), "\(name): 지도가 없음") }
    }

    /// 지도가 알려 주는 것. 폴더 이름마다 화면에서의 자리.
    private var map: [String: String] {
        let view = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'map|'")).firstMatch
        guard view.exists else { return [:] }
        return Dictionary(view.identifier.split(separator: "|").dropFirst().compactMap { part -> (String, String)? in
            let two = part.split(separator: "=", maxSplits: 1).map(String.init)
            return two.count == 2 ? (two[0], two[1]) : nil
        }, uniquingKeysWith: { a, _ in a })
    }

    /// 화면 전체에서 오므리면 손가락이 위아래 단추에서 시작한다. 지도 안에서만 벌리고 오므린다.
    private var sky: XCUIElement {
        let view = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'map|'")).firstMatch
        return view.exists ? view : app
    }
    private var earth: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'earth|'")).firstMatch }
    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .init(dx: x, dy: y)) }
    private func spot(_ name: String) -> XCUICoordinate? {
        let two = (map["@" + name] ?? "").split(separator: ",").compactMap { Double($0) }
        return two.count == 2 ? app.coordinate(withNormalizedOffset: .zero).withOffset(.init(dx: two[0], dy: two[1])) : nil
    }
    private func drag(_ a: XCUICoordinate, _ b: XCUICoordinate, hold: Double = 0.02) { a.press(forDuration: hold, thenDragTo: b, withVelocity: .default, thenHoldForDuration: 0) }
    private func number(_ button: XCUIElement) -> Int { Int(button.label.prefix { $0.isNumber || $0 == "," }.filter(\.isNumber)) ?? 0 }
    private func out() {
        let back = app.buttons.matching(NSPredicate(format: "label ENDSWITH '나가기'")).firstMatch
        if back.exists { back.tap() }
    }

    func testTour() {
        continueAfterFailure = true
        app.launchArguments = ["-skin", "space", "-rude", "YES", "-pretend", "YES", "-album", "YES"]
        app.launch()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 2) { ask.buttons.element(boundBy: ask.buttons.count > 2 ? 1 : 0).tap() }

        // 첫 실행 설문: 바로 찾는 카드 둘, 질문이 열리는 카드 셋.
        let make = app.buttons.matching(NSPredicate(format: "label ENDSWITH '지도 만들기'")).firstMatch
        XCTAssertTrue(app.buttons["건너뛰기"].waitForExistence(timeout: 20), "설문이 뜨지 않음")
        step("ask-open", 3)
        step("ask-albums", 1.6) { app.buttons.matching(NSPredicate(format: "label CONTAINS '아이폰 앨범'")).firstMatch.tap() }
        step("ask-albums-pick", 1.2) { app.buttons.matching(NSPredicate(format: "label ENDSWITH '개 고르기'")).firstMatch.tap() }
        step("ask-food", 0.6) { app.buttons["음식"].firstMatch.tap() }
        step("ask-trip", 0.6) { app.buttons["여행"].firstMatch.tap() }
        step("ask-people", 1.2) { app.buttons["연인·가족·친구"].firstMatch.tap() }
        step("ask-people-pick", 0.6) { app.buttons["연인"].firstMatch.tap(); app.buttons["친구"].firstMatch.tap() }
        step("ask-people-done", 1.0) { app.buttons["완료"].firstMatch.tap() }
        step("ask-baby", 1.4) { app.buttons["아기"].firstMatch.tap() }
        step("ask-baby-close", 1.0) { app.buttons["질문 닫기"].tap() }
        step("ask-work", 1.2) { app.buttons["일"].firstMatch.tap() }
        step("ask-job", 1.2) { app.buttons["반도체·장비"].tap() }
        step("ask-job-done", 1.0) { app.buttons["이 폴더로 할게요"].tap() }
        XCTAssertEqual(make.label, "4개로 지도 만들기")
        step("ask-make", 3) { make.tap() }
        XCTAssertNotNil(spot("일"), "고른 폴더가 지도에 없음")
        XCTAssertNotNil(spot("제주도"), "가져온 앨범이 지도에 없음")
        // 앱이 말없이 넣지 않고, 찾은 사진을 옮길지 먼저 묻는다.
        let see = app.buttons["보기"]
        step("moves-asked", 1) { XCTAssertTrue(see.waitForExistence(timeout: 200), "옮길지 묻지 않음") }
        step("moves", 2) { see.tap() }
        step("moves-open", 1.5) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH '사진 보기'")).firstMatch.tap() }
        // 묻는 창에서도 쓸어서 여러 장을 빼고, 같은 길을 다시 쓸면 돌아온다.
        let move = app.buttons.matching(NSPredicate(format: "label ENDSWITH '장 옮기기'")).firstMatch, all = number(move)
        step("moves-sweep", 1.2) { drag(at(0.15, 0.31), at(0.85, 0.41), hold: 0.1) }
        XCTAssertEqual(number(move), all - 8, "옮기기 창에서 쓸어 빼지 못함")
        step("moves-sweep-back", 1.2) { drag(at(0.15, 0.31), at(0.85, 0.41), hold: 0.1) }
        XCTAssertEqual(number(move), all, "다시 쓸어도 돌아오지 않음")
        step("moves-sweep-edge", 1.2) { at(0.15, 0.71).press(forDuration: 0.1, thenDragTo: at(0.85, 0.785), withVelocity: .default, thenHoldForDuration: 1.2) }
        XCTAssertLessThan(number(move), all - 12, "끝에 손가락을 두어도 넘어가며 고르지 않음")
        step("moves-done", 3) { app.buttons.matching(NSPredicate(format: "label ENDSWITH '장 옮기기'")).firstMatch.tap() }
        step("guide", 2) { _ = app.buttons["넣기"].firstMatch.waitForExistence(timeout: 12); app.buttons["넣기"].firstMatch.tap() }
        step("guide-pick", 1.6) { app.buttons["사진 고르기"].tap() }
        step("guide-sweep", 0.8) { drag(at(0.15, 0.25), at(0.85, 0.42), hold: 0.1); drag(at(0.15, 0.55), at(0.85, 0.72), hold: 0.1) }
        // 달 제목이 끼면 두 번으로는 열 장이 안 될 수 있다. 이미 고른 사진에서 쓸기 시작하면 빠지므로 모자랄 때만 더 고른다.
        let enough = app.buttons.matching(NSPredicate(format: "label ENDSWITH '장 넣기'")).firstMatch
        step("guide-more", 0.8) {
            drag(at(0.5, 0.35), at(0.5, 0.7))
            for y in [0.3, 0.6] where number(enough) < 10 { drag(at(0.15, y), at(0.85, y + 0.2), hold: 0.1); usleep(500_000) }
        }
        step("guide-put", 3) { app.buttons.matching(NSPredicate(format: "label ENDSWITH '장 넣기'")).firstMatch.tap() }
        XCTAssertTrue(app.buttons["이 폴더 학습시키기"].exists, "넣은 뒤 학습 단추가 없음")
        step("guide-home", 1.4) { app.buttons["폴더"].firstMatch.tap() }
        step("first-open", 2.5)
        step("first-drag") { drag(at(0.5, 0.65), at(0.75, 0.5)) }
        step("first-pinch-in") { sky.pinch(withScale: 1.8, velocity: 1.2) }
        step("first-pinch-out") { sky.pinch(withScale: 0.4, velocity: -1.2) }
        step("first-loose-in", 1.6) { spot("정리 전")?.tap() }
        step("first-loose-out", 1.6) { out() }

        step("map-drag") { drag(at(0.5, 0.7), at(0.2, 0.55)) }
        step("map-drag-back") { drag(at(0.4, 0.6), at(0.7, 0.7)) }
        step("slow-pinch-in", 1.2) { sky.pinch(withScale: 2.6, velocity: 0.8) }
        step("slow-pinch-out", 1.2) { sky.pinch(withScale: 0.3, velocity: -0.8) }
        for name in ["사람", "여행", "정리 전"] {
            step("in-" + name, 1.6) { spot(name)?.tap() }
            step("scroll-" + name) { drag(at(0.5, 0.45), at(0.5, 0.7)) }
            step("squeeze-" + name, 1.4) { sky.pinch(withScale: 0.35, velocity: -1.5) }
            step("home-" + name, 1.2) { out(); app.buttons["폴더"].firstMatch.tap() }
        }
        // 배우는 동안에도 나머지 동작이 그대로 되는지 함께 본다.
        // 목록에서 골라 다른 폴더로 옮기면 원래 폴더에서 빠진다.
        step("move-in", 1.6) { spot("여행")?.tap() }
        step("photo-move-list", 1.6) { app.buttons["목록"].firstMatch.tap() }
        step("photo-move-pick", 0.8) { app.buttons["선택"].tap(); drag(at(0.15, 0.5), at(0.85, 0.5), hold: 0.1) }
        step("photo-move-sheet", 1.6) { app.buttons["폴더에 넣기"].firstMatch.tap() }
        step("photo-move-done", 1.0) { app.buttons.matching(NSPredicate(format: "label BEGINSWITH '음식'")).firstMatch.tap() }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '옮겼어요'")).count > 0, "목록에서 옮기지 못함")
        step("photo-move-back", 1.4) { app.buttons["뒤로 돌아가기"].firstMatch.tap() }
        step("move-home", 1.4) { app.buttons["폴더"].firstMatch.tap() }
        step("learn-in", 1.6) { spot("음식")?.tap() }
        step("learn", 2.5) { let learn = app.buttons["이 폴더 학습시키기"]; XCTAssertTrue(learn.waitForExistence(timeout: 3), "학습 단추가 없음"); if learn.exists { learn.tap() } }
        step("learn-sheet", 1.5) { let ring = app.buttons.matching(NSPredicate(format: "label CONTAINS '학습'")).firstMatch; if ring.exists { ring.tap() } }
        step("learn-close", 1.5) { let close = app.buttons["닫고 계속 쓰기"]; if close.exists { close.tap() } }
        step("learn-home", 1.2) { app.buttons["폴더"].firstMatch.tap() }
        step("in-again", 1.6) { spot("정리 전")?.tap() }
        step("title-drag", 1.6) { drag(at(0.3, 0.15), at(0.3, 0.6)) }
        step("side-swipe", 1.4) { drag(at(0.75, 0.5), at(0.15, 0.5)) }
        step("home-again", 1.4) { app.buttons["폴더"].firstMatch.tap() }
        step("in-for-photo", 1.6) { spot("정리 전")?.tap() }
        step("photo-open", 1.4) { at(0.5, 0.5).tap() }
        step("photo-next", 1.0) { drag(at(0.8, 0.5), at(0.2, 0.5)) }
        step("photo-zoom", 0.8) { sky.pinch(withScale: 2.5, velocity: 1.5) }
        step("photo-unzoom", 0.8) { sky.pinch(withScale: 0.3, velocity: -1.5) }
        step("photo-down", 1.4) { drag(at(0.5, 0.45), at(0.5, 0.85)) }
        step("photo-close", 1.0) { let close = app.buttons["닫기"]; if close.exists { close.tap() } }
        step("pick", 0.8) { let pick = app.buttons["고르기"]; if pick.exists { pick.tap() } }
        step("sweep", 0.8) { drag(at(0.15, 0.45), at(0.85, 0.46), hold: 0.1) }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '장'")).count > 0, "쓸어도 골라지지 않음")
        step("carry", 1.6) { at(0.5, 0.45).press(forDuration: 0.7, thenDragTo: at(0.5, 0.3), withVelocity: .slow, thenHoldForDuration: 1.5) }
        step("pick-end", 1.0) { let end = app.buttons["취소"]; if end.exists { end.tap() } }
        step("edge-out", 1.4) { drag(at(0.0, 0.5), at(0.7, 0.5)) }
        step("home-end", 1.2) { app.buttons["폴더"].firstMatch.tap() }
        step("folder-carry", 1.4) { if let from = spot("여행") { from.press(forDuration: 0.7, thenDragTo: at(0.75, 0.75), withVelocity: .slow, thenHoldForDuration: 0.3) } }
        step("hub", 1.6) { spot("내 사진")?.tap() }
        step("hub-scroll", 0.8) { drag(at(0.5, 0.7), at(0.5, 0.3)) }
        step("hub-edge-out", 1.4) { drag(at(0.0, 0.5), at(0.8, 0.5)) }
        for tab in ["정리", "용량", "폴더"] { step("tab-" + tab, 1.3) { app.buttons[tab].firstMatch.tap() } }
        step("place-in", 4) { app.buttons["장소"].firstMatch.tap() }
        XCTAssertTrue(earth.exists, "장소 지도가 없음")
        step("place-near", 2) { earth.pinch(withScale: 3, velocity: 2) }
        step("place-drag", 1.2) { drag(at(0.6, 0.5), at(0.35, 0.45)) }
        step("place-wide", 2.4) { app.buttons["장소"].firstMatch.tap() }
        step("place-out", 2.4) { earth.pinch(withScale: 0.2, velocity: -2) }
        XCTAssertFalse(earth.exists, "끝까지 오므렸는데 우주로 돌아오지 않음")
        step("place-dive", 3) { sky.pinch(withScale: 2.4, velocity: 1.5) }
        step("place-home", 2.4) { app.buttons["폴더"].firstMatch.tap() }
        step("background", 1.5) { XCUIDevice.shared.press(.home); sleep(1); app.activate() }
        step("relaunch", 3) { app.terminate(); app.launch() }
        step("relaunch-pinch", 1.0) { sky.pinch(withScale: 2, velocity: 1) }
        step("relaunch-out", 1.0) { sky.pinch(withScale: 0.4, velocity: -1) }
    }

    /// 배운 결과 창. 위아래로 밀면 넘어가고 옆으로 쓸면 고른다.
    func testTourLearned() {
        continueAfterFailure = true
        app.launchArguments = ["-demo", "YES", "-skin", "space", "-learn", "3"]
        app.launch()
        let put = app.buttons.matching(NSPredicate(format: "label CONTAINS '장 ' AND label ENDSWITH '에 넣기' OR label == '닫기'")).firstMatch
        XCTAssertTrue(put.waitForExistence(timeout: 300), "배운 결과가 없음")
        sleep(2)
        let photos = app.buttons.matching(NSPredicate(format: "label == '사진'")), before = number(put)
        print("TOUR \(Date().timeIntervalSince1970) learned \(photos.count) \(put.label)")
        guard photos.count > 1 else { return XCTFail("고를 사진이 없음") }
        drag(at(0.5, 0.7), at(0.5, 0.5))
        sleep(1)
        XCTAssertEqual(number(put), before, "넘기기만 했는데 골라짐")
        let first = photos.firstMatch.frame, screen = app.frame
        let y = (first.midY / screen.height), x = first.midX / screen.width
        drag(at(x, y), at(x + first.width * 1.1 / screen.width, y), hold: 0.1)
        sleep(1)
        print("TOUR \(Date().timeIntervalSince1970) learned-swept \(put.label)")
        XCTAssertEqual(abs(number(put) - before), 2, "배운 결과 창에서 쓸어지지 않음")
        photos.firstMatch.tap()
        sleep(1)
        XCTAssertEqual(abs(number(put) - before), 1, "눌러서 한 장만 바꾸지 못함")
    }

    /// 겹친 사진: 베스트를 바꾸고, 한 묶음을 더 고르고, 실제로 지운다.
    func testTourTwins() {
        continueAfterFailure = true
        app.launchArguments = ["-demo", "YES", "-skin", "space", "-reset", "YES", "-twins", "2"]
        app.launch()
        XCTAssertTrue(app.staticTexts["베스트만 남기고 지울까요?"].waitForExistence(timeout: 300), "겹친 사진 창이 없음")
        sleep(2)
        let clear = app.buttons.matching(NSPredicate(format: "label CONTAINS '장 지우기, '")).firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5), "사본을 미리 고르지 않음")
        let before = number(clear)
        // 장수가 많은 묶음이 먼저고, 날짜순으로 바꾸면 최근 묶음이 먼저다.
        let top = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '장, 20'")).firstMatch, most = top.label
        app.buttons["날짜순"].tap(); sleep(1)
        print("TOUR \(Date().timeIntervalSince1970) twins-order \(most) / \(top.label)")
        XCTAssertNotEqual(most, top.label, "순서가 바뀌지 않음")
        app.buttons["많은 순"].tap(); sleep(1)
        XCTAssertEqual(most, top.label, "많은 순으로 돌아오지 않음")
        let spare = app.buttons["지울 사진"].firstMatch
        for _ in 0..<15 where !(spare.exists && spare.isHittable) { drag(at(0.5, 0.6), at(0.5, 0.3)) }
        // 지우기로 한 사본을 베스트로 바꿔도 지울 장수는 그대로다.
        spare.tap(); sleep(1)
        app.buttons["베스트로 바꾸기"].firstMatch.tap(); sleep(1)
        print("TOUR \(Date().timeIntervalSince1970) twins-best \(clear.label)")
        XCTAssertEqual(number(clear), before, "베스트를 바꾸니 지울 장수가 달라짐")
        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '베스트만 남기고' AND label ENDSWITH '장 지우기'")).firstMatch
        for _ in 0..<12 where !(more.exists && more.isHittable) { drag(at(0.5, 0.3), at(0.5, 0.6)) }
        let extra = Int(more.label.filter(\.isNumber)) ?? 0
        more.tap(); sleep(1)
        print("TOUR \(Date().timeIntervalSince1970) twins-more \(clear.label)")
        XCTAssertEqual(number(clear), before + extra, "묶음을 골라도 장수가 늘지 않음")
        clear.tap()
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch, own = app.alerts.firstMatch
        let until = Date().addingTimeInterval(15)
        while !ask.exists, !own.exists, Date() < until { usleep(300_000) }
        let box = ask.exists ? ask : own
        XCTAssertTrue(box.exists, "아이폰의 삭제 확인이 없음")
        print("TOUR \(Date().timeIntervalSince1970) twins-ask \(box.label) \(box.buttons.allElementsBoundByIndex.map(\.label))")
        box.buttons.matching(NSPredicate(format: "label IN {'삭제', 'Delete'}")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '\(before + extra)개, '")).firstMatch.waitForExistence(timeout: 15), "지웠다는 알림이 없음")
        sleep(3)
        print("TOUR \(Date().timeIntervalSince1970) twins-done")
    }

    /// 앱이 뒤에 있는 동안에도 살펴보고, 돌아오면 알리고, 지도가 그대로 움직인다.
    func testTourNight() {
        continueAfterFailure = true
        app.launchArguments = ["-skin", "space", "-reset", "YES", "-night", "YES", "-nightCold", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["건너뛰기"].waitForExistence(timeout: 30), "설문이 뜨지 않음")
        step("night-skip", 1.5) { app.buttons["건너뛰기"].tap() }
        XCUIDevice.shared.press(.home)
        sleep(22)
        app.activate()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '충전하는 동안'")).firstMatch.waitForExistence(timeout: 6), "뒤에서 살펴봤다는 알림이 없음")
        step("night-drag", 1.5) { drag(at(0.5, 0.5), at(0.7, 0.6)) }
        step("night-pinch", 1.5) { sky.pinch(withScale: 1.6, velocity: 1) }
        XCTAssertEqual(app.state, .runningForeground, "앱이 꺼짐")
    }

    /// 설문을 건너뛰면 다 살펴본 뒤에 폴더를 제안한다.
    func testUntouched() {
        continueAfterFailure = true
        app.launchArguments = ["-skin", "space", "-pretend", "YES", "-reset", "YES", "-album", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["건너뛰기"].waitForExistence(timeout: 20), "설문이 뜨지 않음")
        step("skip", 1.5) { app.buttons["건너뛰기"].tap() }
        let see = app.buttons["보기"]
        step("wait-sorted", 0.5) {
            let until = Date().addingTimeInterval(200)
            while !see.exists, !app.buttons["확인"].exists, Date() < until { sleep(1) }
            if app.buttons["확인"].exists { app.buttons["확인"].tap() }
        }
        XCTAssertTrue(see.exists, "다 살펴봤다는 알림이 없음")
        step("offers", 1.2) { if see.exists { see.tap() } else { app.buttons.matching(NSPredicate(format: "label BEGINSWITH '옮길 사진'")).firstMatch.tap() } }
        step("make-folders", 2.6) { let make = app.buttons.matching(NSPredicate(format: "label ENDSWITH '장 옮기기'")).firstMatch; if make.waitForExistence(timeout: 3) { make.tap() } }

        XCTAssertNotNil(spot("일상"), "제안한 폴더가 지도에 없음")
        // 가져오지 않은 아이폰 앨범은 지도 아래에서 권한다.
        XCTAssertTrue(app.buttons["가져오기"].waitForExistence(timeout: 8), "앨범 가져오기를 권하지 않음")
        step("albums-offered", 1.2) { app.buttons["가져오기"].firstMatch.tap() }
    }
}

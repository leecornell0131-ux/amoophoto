import SwiftUI
import TidyKit

enum Tab: Int, CaseIterable {
    case folders, tidy, storage, places
    /// 아래 단추의 순서. 장소는 폴더 화면의 우주에서 이어지므로 바로 옆에 둔다.
    static let allCases: [Tab] = [.folders, .places, .tidy, .storage]
    var name: String { ["폴더", "정리", "용량", "장소"][rawValue] }
    var title: String { ["AmooPhoto", "정리", "용량", "장소"][rawValue] }
    var icon: String { ["folder", "rectangle.on.rectangle", "gauge.with.dots.needle.33percent", "globe.asia.australia"][rawValue] }
}

@MainActor @Observable
final class AppModel {
    enum Sheet: Identifiable {
        case newFolder(parent: FolderID?, spot: Spot?)
        case folderMenu(FolderID)
        case photoMenu(PhotoID)
        case choose([PhotoID])
        case merge(FolderID)
        case album(FolderID)
        case faces(FolderID)
        case learn(FolderID)
        case moves
        case twins
        case about(FolderID)
        case albums
        case skins
        var id: String {
            switch self {
            case .newFolder: "new"
            case .folderMenu(let id): "menu" + id
            case .photoMenu(let id): "photo" + id
            case .choose: "choose"
            case .merge(let id): "merge" + id
            case .album(let id): "album" + id
            case .faces(let id): "faces" + id
            case .learn(let id): "learn" + id
            case .moves: "moves"
            case .twins: "twins"
            case .about(let id): "about" + id
            case .albums: "albums"
            case .skins: "skins"
            }
        }
    }
    struct Page: Identifiable {
        enum Source { case all, loose, folder(FolderID), split([PhotoID]), kinds([MediaKind]), short }
        let id = UUID()
        let title: String
        let source: Source
        /// 지울 것을 고르러 들어왔을 때.
        var picking = false
        /// 큰 것부터 볼 때.
        var biggest = false
    }
    /// 지도 위에서 열리는 나누기 칸.
    struct Splitting: Equatable { var folder: FolderID; var lens: Lens; var from: CGRect }
    struct Toast: Equatable { let id = UUID(); let words: String; let old: FolderTree? }

    /// 처음 부를 때 만든다. 앱이 다 켜진 뒤에만 부른다.
    static let shared = AppModel()

    let library = Library()
    let sorter = Sorter()
    let thumbs = Thumbs()
    let faces = FaceFinder()
    let learner = Learner()
    let twins = TwinFinder()
    let tints = Tints()
    let whereabouts = Whereabouts()
    let map: MapView
    let places: Places

    var tab = Tab.folders {
        didSet {
            guard tab != oldValue else { return }
            if tab == .places {
                redraw()
                map.go(to: nil)
                places.enter(library, from: placing)
                placing = nil
            } else if oldValue == .places {
                // 지구가 일식으로 돌아간 뒤에 다음 화면이 된다.
                places.leave { [weak self] from in
                    guard let self else { return }
                    self.redraw()
                    if self.tab == .folders, let from, self.library.tree[from] != nil { self.map.go(to: from) }
                }
            } else if !places.open { redraw() }
        }
    }
    /// 폴더 안에서 "지도로 보기"를 눌렀을 때 그 폴더.
    @ObservationIgnored private var placing: FolderID?
    var focus: MapNode?
    var hint: String?
    var sheet: Sheet?
    var page: Page?
    var toast: Toast?
    var splitting: Splitting?
    /// 첫 실행 설문이 떠 있는지.
    var asking = false
    /// 사진을 골라 넣는 중인 폴더.
    struct Adding: Identifiable { let id: FolderID }
    var adding: Adding?
    /// 다음 폴더 권하기를 껐는지.
    var hushed = UserDefaults.standard.bool(forKey: "hushed") { didSet { UserDefaults.standard.set(hushed, forKey: "hushed") } }
    /// 아직 가져오지 않은 아이폰 앨범. 한 번 고르거나 닫은 앨범은 다시 권하지 않는다.
    private(set) var waiting: [Album] = []
    /// 이미 한 번 물어본 사진. "나중에"를 눌렀거나 살펴보고 닫은 것이라 다시 조르지 않는다.
    private var later = AppModel.asked()
    private static func asked() -> Set<String> {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "reset") { return [] }
        #endif
        return Set(Store.read([String].self, "later") ?? [])
    }
    /// 지도에서 여러 장을 고르는 중.
    var picking = false
    var picks: [PhotoID] = []
    var skin: Skin {
        didSet {
            UserDefaults.standard.set(skin.id, forKey: "skin")
            map.skin = skin
            // 우주, 청자, 전시실은 칸 모양까지 한 벌이다.
            if let home = skin.home { shape = home } else if oldValue.home == shape { shape = .clay }
        }
    }

    var shape: NodeShape {
        didSet {
            UserDefaults.standard.set(shape.rawValue, forKey: "shape")
            map.shape = shape
        }
    }

    init() {
        Trace.note("model start, app \(UIApplication.shared.delegate != nil)")
        #if targetEnvironment(simulator)
        // 처음 설치한 때로 되돌려 검수한다.
        if UserDefaults.standard.bool(forKey: "reset") {
            for name in ["folders", "kinds", "learner", "later", "twinsKept"] { Store.write([String: Int](), name) }
            for key in ["asked", "hushed", "albumsSeen", "aboutSeen", "twinsSeen", "nightLooked"] { UserDefaults.standard.removeObject(forKey: key) }
        }
        #endif
        defer { Trace.note("model made") }
        let first = Skin.choosable ? Skin.named(UserDefaults.standard.string(forKey: "skin") ?? "space") : Skin.named("space")
        skin = first
        shape = !Skin.choosable ? first.home ?? .orb : UserDefaults.standard.string(forKey: "shape").flatMap(NodeShape.init) ?? first.home ?? .clay
        map = MapView(thumbs: thumbs)
        places = Places(over: map, thumbs: thumbs)
        map.skin = first
        map.shape = shape
        map.tints = tints
        thumbs.asset = { [library] in library.assets[$0] }
        learner.finished = { [weak self] in self?.learned($0, $1) }
        map.focusChanged = { [weak self] in
            self?.focus = $0
            if let open = self?.splitting, $0?.folder != open.folder { self?.splitting = nil }
        }
        tints.read = { [weak self] ids in
            guard let self, self.tints.many else { return }
            self.map.filled = Double(self.tints.done) / Double(max(1, self.tints.total))
            if self.tab == .folders { self.map.collect(ids) }
        }
        tints.finished = { [weak self] in self?.map.filled = 1; self?.study() }
        sorter.looked = { [weak self] ids in
            guard let self, !self.asking else { return }
            if self.sorter.many, self.tab == .folders { self.map.examine(ids) }
        }
        whereabouts.changed = { [weak self] in self?.redraw() }
        sorter.waits = { [learner] in learner.running }
        twins.waits = { [weak self] in self.map { $0.learner.running || $0.sorter.working || $0.tints.working } ?? false }
        twins.changed = { [weak self] in self?.redraw() }
        map.photo = { [library] in library.photo($0) }
        map.splitter = { [weak self] in self?.splitter($0) }
        map.tapSplitter = { [weak self] id, frame in
            guard let self, let lens = self.lens(for: id) else { return }
            self.splitting = Splitting(folder: id, lens: lens, from: frame)
        }
        map.hint = { [weak self] in if self?.hint != $0 { self?.hint = $0 } }
        map.tapHub = { [weak self] in self?.open($0) }
        map.openPhoto = { [weak self] node, ids, id, source in
            guard let self, let at = ids.firstIndex(of: id) else { return }
            ViewerHost.open(self, ids, at: at, folder: node.nearestFolder, from: source)
        }
        map.dayWords = { [library] in library.tree.days(for: $0)?.words(on: $1.date) }
        map.tapTag = { [weak self] in self?.swapDays($0) }
        map.holdFolder = { [weak self] in self?.sheet = .folderMenu($0) }
        map.holdPhoto = { [weak self] in self?.sheet = .photoMenu($0) }
        map.pickChanged = { [weak self] in
            guard let self else { return }
            if self.picking != $0 { self.picking = $0 }
            if self.picks != $1 { self.picks = $1 }
        }
        map.newFolder = { [weak self] in self?.sheet = .newFolder(parent: $0, spot: $1) }
        map.drop = { [weak self] in self?.drop($0) }
        map.dive = { [weak self] g in
            guard let self else { return }
            if g.state == .began, self.library.loaded { self.tab = .places }
            self.places.earth.dive(g)
        }
        places.earth.exit = { [weak self] in self?.tab = .folders }
        places.earth.back = { [weak self] in self?.placesBack() }
        places.earth.openPhoto = { [weak self] ids, id, source in
            guard let self, let at = ids.firstIndex(of: id) else { return }
            ViewerHost.open(self, ids, at: at, folder: nil, from: source)
        }
        places.earth.openPile = { [weak self] in self?.openPile($0, $1, from: $2) }
    }

    // MARK: 장소 지도

    /// 폴더 하나의 사진만 지구에서 본다. 돌아오면 그 폴더다.
    func showOnEarth(_ id: FolderID) {
        placing = id
        tab = .places
    }

    /// 가까이 갔으면 먼저 지구로 물러나고, 지구에서는 우주로 나간다.
    func placesBack() { if places.head.deep { places.earth.wide() } else { tab = .folders } }

    func openPile(_ name: String, _ ids: [PhotoID], from source: @escaping () -> UIView?) {
        let own = library.photos(ids).sorted { $0.date > $1.date }.map(\.id)
        PileHost.open(self, name, own, from: source)
    }

    /// 처음 켰을 때 지도 위에 보여 줄 진행 상황. 수는 모두 실제로 끝낸 만큼이다.
    enum Opening: Equatable { case opening, reading(Int, Int), sorting(Int, Int), found(Int) }
    var opening: Opening? {
        #if targetEnvironment(simulator)
        if let staged { return staged }
        #endif
        if library.access != .notDetermined, library.allowed, !library.loaded { return .opening }
        // 폴더가 이미 있으면 지도 아래쪽까지 폴더가 차 있어서, 카드로 가리지 않고 아래 줄에만 적는다.
        guard tab == .folders, library.loaded, library.tree.folders.isEmpty else { return nil }
        if tints.many, tints.working { return .reading(tints.done, tints.total) }
        if sorter.many, sorter.working { return .sorting(sorter.seen, sorter.total) }
        return sorter.fresh ? .found(sorter.moves.count) : nil
    }
    #if targetEnvironment(simulator)
    private var staged: Opening?
    #endif

    // MARK: 첫 실행 설문

    /// 아직 살펴볼 사진이 남았는지.
    var looking: Bool { !library.loaded || sorter.working || tints.working && sorter.seen < sorter.total }

    func answer(_ answers: Starter.Answers, _ albums: [Album]) {
        sorter.fresh = false
        // 폴더만 만든다. 찾은 사진은 옮길지 먼저 묻는다.
        library.change { $0.adopt(albums); $0.plant(answers.seeds) }
        hushed = false
        // 설문에서 앨범을 골랐으면 고르지 않은 것도 이미 본 것이다.
        if !albums.isEmpty { dropAlbums() }
        doneAsking()
    }

    func adopt(_ albums: [Album]) {
        let old = library.change { $0.adopt(albums) }
        dropAlbums()
        say("앨범 \(albums.count)개를 폴더로 가져왔어요", undo: old)
        redraw()
        map.go(to: nil)
    }

    private func lookForAlbums() async {
        let seen = Set(UserDefaults.standard.stringArray(forKey: "albumsSeen") ?? []), found = await Albums.read()
        waiting = library.tree.missing(found, seen: seen)
    }

    /// 지금 권하던 앨범은 그만 권한다.
    func dropAlbums() {
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "albumsSeen") ?? []) + waiting.map(\.id), forKey: "albumsSeen")
        waiting = []
    }

    /// 건너뛰면 살펴본 뒤에 폴더를 제안한다.
    func skipAsking() { doneAsking() }

    private func doneAsking() {
        UserDefaults.standard.set(true, forKey: "asked")
        redraw()
        withAnimation(.easeInOut(duration: 0.45)) { asking = false }
    }

    // MARK: 무슨 폴더인가요?

    /// 이미 물어본 폴더. 답하지 않고 닫아도 다시 묻지 않는다. 폴더 메뉴에서는 언제든 알려 줄 수 있다.
    private var wondered = Set(UserDefaults.standard.stringArray(forKey: "aboutSeen") ?? [])
    /// 앱을 켤 때마다 두 폴더까지만 묻는다.
    private var questions = 0

    /// 지금 물어볼 폴더. 짐작한 것은 옮기자고 하기 전에, 짐작이 안 되는 것은 다른 권할 것이 없을 때 묻는다.
    var doubt: Doubt? {
        guard idle, waiting.isEmpty, questions < 2, !sorter.working, !tints.working else { return nil }
        guard let first = sorter.doubts.first(where: { !wondered.contains($0.folder) && library.tree[$0.folder] != nil }) else { return nil }
        return first.guess != nil || !asksMoves && next == nil ? first : nil
    }

    func wonder(_ id: FolderID) {
        guard wondered.insert(id).inserted else { return }
        questions += 1
        UserDefaults.standard.set(Array(wondered), forKey: "aboutSeen")
    }

    func tell(_ id: FolderID, _ about: About) {
        wonder(id)
        let old = library.change { $0.setAbout(about, of: id) }, name = library.tree[id]?.name ?? ""
        say(about.topics.isEmpty ? "\(name), 기억해 둘게요" : "\(name), \(about.topics.joined(separator: ", ")) 폴더로 기억할게요", undo: old)
        sorter.gather(library)
    }

    // MARK: 옮길까요?

    /// 배운 폴더에서 찾은 결과를 이미 물어봤는지 적어 두는 이름. 다시 배우면 장수가 달라져 새로 묻는다.
    private func key(_ folder: FolderID, _ count: Int) -> String { "learned/\(folder)/\(count)" }

    var movable: Int { sorter.moves.reduce(0) { $0 + $1.photos.count } }

    /// "여기로 옮길까요?"를 띄울 때. 한 번 물어본 뒤에는 새 사진이 스무 장은 모여야 다시 묻는다.
    var asksMoves: Bool {
        guard idle, waiting.isEmpty, !sorter.working, !tints.working else { return false }
        if learner.found.contains(where: { !later.contains(key($0.key, $0.value)) && library.tree[$0.key] != nil }) { return true }
        let new = sorter.moves.reduce(0) { $0 + $1.photos.count { !later.contains($0) } }
        return new >= (later.isEmpty ? 1 : 20)
    }

    /// 지금 권하던 것은 그만 묻는다. 아래 줄의 단추로는 언제든 다시 볼 수 있다.
    func askLater() {
        for move in sorter.moves { later.formUnion(move.photos) }
        for (folder, count) in learner.found { later.insert(key(folder, count)) }
        Store.write(Array(later), "later")
    }

    /// 사용자가 고른 묶음만 옮긴다. `off`는 묶음에서 뺀 사진이다.
    func accept(_ moves: [Move], without off: Set<PhotoID>) {
        sorter.fresh = false
        askLater()
        let count = Set(moves.flatMap(\.photos)).subtracting(off).count
        guard count > 0 else { return }
        let old = library.change { $0.apply(moves, without: off) }
        say(moves.count == 1 ? "\(moves[0].name)에 \(Say.count(count))장 옮겼어요" : "\(Say.count(count))장을 폴더 \(moves.count)개로 옮겼어요", undo: old)
        sorter.gather(library)
    }

    // MARK: 겹친 사진

    /// 마지막으로 물어봤을 때의 장수. 스무 장이 더 모이면 다시 묻는다.
    private var twinsSeen = UserDefaults.standard.integer(forKey: "twinsSeen") { didSet { UserDefaults.standard.set(twinsSeen, forKey: "twinsSeen") } }

    /// "겹친 사진이 있어요"를 띄울 때. 옮길 사진을 먼저 묻고 나서 묻는다.
    var asksTwins: Bool {
        guard idle, waiting.isEmpty, !asksMoves, !twins.working else { return false }
        return twins.extra.count >= (twinsSeen == 0 ? 5 : twinsSeen + 20)
    }

    func twinsLater() { twinsSeen = max(1, twins.extra.count) }

    /// 고른 사진을 지우고, 남긴 한 장이 지운 사진의 폴더를 물려받게 한다.
    /// 묶음마다 한 장은 반드시 남는다.
    func thin(_ ids: Set<PhotoID>) async -> Bool {
        let groups = twins.groups
        let plan = DeletionPlan(selected: groups.flatMap(\.photos).filter { ids.contains($0.id) }, groups: groups, existing: Set(library.assets.keys))
        let gone = Set(plan.photos.map(\.id)), before = library.tree
        guard !gone.isEmpty, await delete(plan.photos.map(\.id), asking: false) else { return false }
        library.change { tree in
            for group in groups {
                let lost = group.photos.filter { gone.contains($0.id) }.map(\.id)
                guard !lost.isEmpty else { continue }
                let heir = group.photos.first { $0.id == group.bestID && !gone.contains($0.id) } ?? group.photos.first { !gone.contains($0.id) }
                guard let heir else { continue }
                for folder in before.folders where !folder.photos.isDisjoint(with: lost) && !folder.photos.contains(heir.id) { tree.put([heir.id], in: folder.id) }
            }
        }
        Trace.note("thinned \(gone.count), left empty \(groups.count { $0.photos.allSatisfy { gone.contains($0.id) } }), folders \(before.folders.filter { !$0.photos.isDisjoint(with: gone) }.map { old in "\(old.photos.count)-\(old.photos.intersection(gone).count)=\(library.tree.folders.first { $0.id == old.id }?.photos.count ?? -1)" })")
        twinsSeen = max(1, twins.extra.count { !gone.contains($0.id) })
        return true
    }

    /// 지도 아래에 권하는 카드를 띄워도 되는 때.
    private var idle: Bool { !asking && tab == .folders && library.loaded && focus == nil && !picking && hint == nil && toast == nil && opening == nil }

    /// 폴더로 가져오자고 권할 앨범. 다음 폴더보다 먼저 권한다.
    var offered: [Album] { idle ? waiting : [] }

    /// 다음에 채우자고 권할 폴더. 예시로 배우는 것부터 권한다.
    var next: Folder? {
        guard !hushed, idle, waiting.isEmpty, !asksMoves, !asksTwins else { return nil }
        let empty = library.tree.folders.filter { $0.photos.isEmpty && $0.start != nil && $0.start?.way != .auto }
        return empty.first { $0.start?.way == .examples } ?? empty.first
    }

    /// 사진을 먼저 다 읽고, 이어서 종류를 살펴본다.
    func study() {
        guard library.loaded else { return }
        tints.gather(library.photos, library.assets)
        map.filled = tints.many && tints.working ? Double(tints.done) / Double(max(1, tints.total)) : 1
        // 설문 카드에 찾은 수를 바로 적으려면 별빛을 다 읽을 때까지 기다릴 수 없다.
        if !tints.working || asking { sorter.look(at: library) }
        if !tints.working, !asking { twins.look(at: library, with: learner) }
    }

    func start() async {
        Trace.note("start")
        await library.start()
        Trace.note("library \(library.photos.count)")
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "album"), await Albums.read().isEmpty { _ = await library.addToAlbum(named: "제주도", library.photos.prefix(12).map(\.id)) }
        #endif
        redraw()
        Trace.note("drawn")
        #if targetEnvironment(simulator)
        let shown = UserDefaults.standard.bool(forKey: "demo") && !UserDefaults.standard.bool(forKey: "ask")
        #else
        let shown = false
        #endif
        if !shown, library.loaded, library.tree.folders.isEmpty, !library.photos.isEmpty, !UserDefaults.standard.bool(forKey: "asked") { asking = true }
        study()
        learner.resume(in: library)
        if !shown, library.loaded { await lookForAlbums() }
        #if targetEnvironment(simulator)
        await rehearse()
        #endif
    }

    #if targetEnvironment(simulator)
    /// 움직임이 멈추고 사진이 다 도착하면 파일을 남긴다. 찍는 쪽은 이 파일을 기다린다.
    private func announceReady() async {
        var calm = 0
        for _ in 0..<400 where calm < 5 {
            try? await Task.sleep(for: .seconds(0.2))
            calm = map.resting && places.earth.resting && thumbs.quiet && !faces.busy && !faces.working ? calm + 1 : 0
        }
        let words = "calm \(calm), strays \(map.strays), early \(thumbs.earlies), photos \(library.photos.count), faces \(faces.seen)/\(faces.total) unread \(faces.away) \(faces.trouble ?? "")"
        var all = words
        if case .faces(let id)? = sheet { all += "\n" + (await faces.report(Array(library.tree.allPhotos(in: id)), in: library)) }
        try? all.write(to: .documentsDirectory.appending(path: "ready.txt"), atomically: true, encoding: .utf8)
    }

    /// 빌드 서버에서 화면을 찍을 때만 쓰는 연습 장면.
    private func rehearse() async {
        let wants = UserDefaults.standard
        guard wants.bool(forKey: "demo") else { return }
        defer { Task { await announceReady() } }
        if wants.bool(forKey: "ask") { asking = true; study(); try? await Task.sleep(for: .seconds(4)); return }
        if library.tree.folders.isEmpty {
            let ids = library.photos.map(\.id), names = ["아기", "일상", "일", "여행", "데이트"]
            library.change { tree in
                for (i, name) in names.enumerated() {
                    let own = ids.enumerated().filter { $0.offset % 7 == i }.map(\.element)
                    let id = tree.create(name, photos: Set(own))
                    if i == 1 { tree.create("음식", in: id, photos: Set(own.prefix(3))); tree.create("고양이", in: id, photos: Set(own.suffix(3))) }
                }
            }
        }
        if wants.bool(forKey: "crowd"), library.tree.folders.count < 10 {
            let ids = library.photos.map(\.id)
            library.change { tree in
                for (name, n) in [("캠핑", 45), ("영수증", 1), ("강아지", 8), ("운동", 3), ("레시피", 2), ("공부", 20), ("친구들", 60)] { tree.create(name, photos: Set(ids.prefix(n))) }
            }
        }
        tab = Tab(rawValue: wants.integer(forKey: "tab")) ?? .folders
        switch wants.integer(forKey: "opening") {
        case 1: staged = .reading(1_240, 6_196); map.filled = 0.2; map.collect(library.photos.map(\.id))
        case 2: staged = .sorting(860, 3_000); map.examine(library.photos.map(\.id))
        case 3: staged = .found(5)
        default: break
        }
        try? await Task.sleep(for: .seconds(1.5))
        if wants.double(forKey: "earth") > 0 {
            for _ in 0..<40 where !places.earth.resting { try? await Task.sleep(for: .seconds(0.25)) }
            places.earth.rehearse(wants.double(forKey: "earth"))
            // 애플 지도가 그림을 받아 올 때까지.
            try? await Task.sleep(for: .seconds(wants.double(forKey: "earth") > 20 ? 8 : 1))
        }
        if wants.string(forKey: "open") != nil { map.go(to: library.tree.folders.first { $0.name == "일상" }?.id) }
        if let words = wants.string(forKey: "split"), let lens = Lens(rawValue: words) {
            let id = library.tree.folders.first { $0.name == (lens == .age ? "아기" : lens == .days ? "데이트" : "여행") }?.id
            if let id {
                if wants.bool(forKey: "done"), lens == .days {
                    let last = library.photos.first?.date ?? .now
                    setDays(Days(met: last.addingTimeInterval(-86_400 * 500), wed: last.addingTimeInterval(-86_400 * 60)), of: id, splitting: !wants.bool(forKey: "whole"))
                    if wants.bool(forKey: "inside") { map.go(to: id) }
                } else if wants.bool(forKey: "done") { split(id, by: lens, birthday: library.photos.last?.date); map.go(to: id) } else { startSplitting(id, by: lens) }
            }
        }
        if wants.bool(forKey: "nudge") { for _ in 0..<3 { map.nudge(); try? await Task.sleep(for: .seconds(0.6)) } }
        if wants.double(forKey: "zoom") > 0 { map.rehearse(wants.double(forKey: "zoom"), on: library.tree.folders.first { $0.name == wants.string(forKey: "on") }?.id) }
        if wants.bool(forKey: "pick"), !wants.bool(forKey: "list") { map.go(to: "loose"); try? await Task.sleep(for: .seconds(1.6)); map.rehearsePicking(carry: wants.bool(forKey: "carry")) }
        if wants.bool(forKey: "list") { page = Page(title: "전체 사진", source: .all, picking: wants.bool(forKey: "pick"), biggest: wants.bool(forKey: "big")) }
        if wants.bool(forKey: "view") {
            let ids = Array(library.photos.map(\.id).reversed()), names = (wants.string(forKey: "in") ?? "").split(separator: ",").map(String.init)
            if !names.isEmpty, let last = ids.last {
                library.change { tree in
                    for old in tree.folders where old.photos.contains(last) { tree.take([last], from: old.id) }
                    for name in names { if let id = tree.folders.first(where: { $0.name == name })?.id { tree.put([last], in: id) } }
                }
            }
            ViewerHost.open(self, ids, at: ids.count - 1, folder: nil, from: { _ in nil })
        }
        if wants.bool(forKey: "panel") { sheet = .skins }
        if let name = wants.string(forKey: "menu"), let id = library.tree.folders.first(where: { $0.name == name })?.id { sheet = .folderMenu(id) }
        if let name = wants.string(forKey: "about"), let id = library.tree.folders.first(where: { $0.name == name })?.id { sheet = .about(id) }
        if wants.integer(forKey: "twins") == 9 { sheet = .twins } else if wants.integer(forKey: "twins") > 0 {
            for _ in 0..<150 where !twins.ready { try? await Task.sleep(for: .seconds(0.5)) }
            Trace.note("twins \(twins.groups.map { "\($0.isCopies ? "same" : "near")\($0.photos.count)" }.joined(separator: " ")), missed \(twins.missed)")
            if wants.integer(forKey: "twins") > 1 { sheet = .twins; try? await Task.sleep(for: .seconds(2)) }
        }
        if wants.integer(forKey: "learn") > 0 { await rehearseLearning(wants.integer(forKey: "learn")) }
        if wants.bool(forKey: "faces") {
            var made: FolderID?
            library.change { tree in
                if let old = tree.folders.first(where: { $0.name == "둘이" }) { tree.remove(old.id) }
                made = tree.create("둘이", photos: Set(library.photos.filter { let own = library.assets[$0.id]; return own?.pixelWidth == 1200 && own?.pixelHeight == 1200 }.prefix(3).map(\.id)))
            }
            if let made { sheet = .faces(made) }
        }
    }
    #endif

    // MARK: 지도

    func redraw() {
        // 화면 없이 깨어났을 때는 그릴 곳이 없다. 앱을 열면 그때 그린다.
        guard library.loaded, !(Night.on && map.window == nil) else { return }
        if map.backdrop.flatMap(library.photo) == nil {
            let stills = library.photos.lazy.filter { $0.kind == .photo || $0.kind == .livePhoto }
            map.backdrop = (stills.first { $0.isFavorite } ?? stills.first)?.id
        }
        let photos = library.photos
        places.gather(library)
        switch tab {
        case .folders, .places:
            let root = MapNode.home(library.tree, photos: photos, title: "내 사진", restName: "나머지", looseName: "정리 전")
            let videos = photos.filter { $0.kind.isVideo }, stills = photos.filter { !$0.kind.isVideo }
            var hub = HubInfo(title: "내 사진")
            hub.lines = [.init(label: "사진", count: Say.count(stills.count) + "장", size: size(stills)),
                         .init(label: "동영상", count: Say.count(videos.count) + "개", size: size(videos))]
            hub.foot = foot(photos)
            hub.fan = [stills.first?.id, videos.first?.id, MapArt.distinct(stills.map(\.id), 2).last].compactMap { $0 }
            hub.videos = Set(videos.prefix(1).map(\.id))
            map.show(.init(root: root, hub: hub, tab: 0, editable: true))
        case .tidy:
            let filed = library.tree.filed
            let kids = [group("loose?", "정리 전", photos.filter { !filed.contains($0.id) }, warns: false),
                        group("twins", "겹친 사진", twins.extra),
                        library.measured ? group("big", "용량 큰 것", Array(Storage.largestFirst(photos).prefix(120)), warns: false) : nil,
                        group("shots", "스크린샷", photos.filter { $0.kind == .screenshot }),
                        group("short", "3초 안 되는 영상", Storage.accidentalVideos(photos)),
                        group("records", "화면 녹화", photos.filter { $0.kind == .screenRecording })].compactMap { $0 }
            var hub = HubInfo(title: "정리할 것")
            // 화면 캡처의 사본처럼 두 묶음에 함께 드는 사진은 한 번만 센다.
            let total = Set(kids.filter(\.warns).flatMap(\.photos)).count
            if total > 0 { hub.lines = [.init(label: "살펴볼 사진", count: Say.count(total) + "장", size: "")] }
            else { hub.big = "깨끗해요"; hub.lines = [.init(label: "", count: "살펴볼 것이 없어요", size: "")] }
            hub.fan = kids.compactMap(\.cover)
            map.show(.init(root: MapNode(id: "@tidy", name: "정리", kind: .root, photos: [], kids: kids), hub: hub, tab: tab.rawValue, editable: false))
        case .storage:
            let kinds: [(String, String, [MediaKind])] = [("video", "영상", [.video]), ("photo", "사진", [.photo]), ("live", "라이브 포토", [.livePhoto]),
                                                          ("record", "화면 녹화", [.screenRecording]), ("shot", "스크린샷", [.screenshot])]
            let kids = kinds.compactMap { key, name, kinds -> MapNode? in
                let own = Storage.largestFirst(photos.filter { kinds.contains($0.kind) })
                guard !own.isEmpty else { return nil }
                var inner: [MapNode] = []
                if key == "video", own.count > 1 {
                    inner = own.prefix(7).map {
                        MapNode(id: "v:" + $0.id, name: Say.size($0.bytes), kind: .single($0.id), photos: [$0.id], caption: Say.time($0.duration))
                    }
                    if own.count > 7 {
                        let rest = own.dropFirst(7)
                        inner.append(MapNode(id: "v:rest", name: "나머지", kind: .group("video"), photos: rest.map(\.id), caption: Say.size(rest.reduce(0) { $0 + $1.bytes })))
                    }
                }
                return MapNode(id: "k:" + key, name: name, kind: .group(key), photos: own.map(\.id), kids: inner, bytes: own.totalBytes)
            }.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) } + whereNodes(photos)
            var hub = HubInfo(title: library.measured ? "전체 용량" : "용량 재는 중")
            hub.big = Say.size(photos.totalBytes)
            hub.lines = [.init(label: "", count: Say.count(photos.count) + "개", size: "")]
            hub.foot = foot(photos)
            map.show(.init(root: MapNode(id: "@disk", name: "용량", kind: .root, photos: [], kids: kids), hub: hub, tab: tab.rawValue, editable: false))
        }
    }

    /// 가운데 맨 아랫줄. 원본이 어디 있는지 끝까지 알아본 뒤에만 숫자를 적는다.
    private func foot(_ photos: [Photo]) -> String? {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "foot") { return "폰 12GB, 클라우드 124GB" }
        #endif
        guard library.measured, !photos.isEmpty else { return nil }
        guard whereabouts.known else { return "폰에 있는 용량 확인 중" }
        let all = Storage.places(photos, here: whereabouts.here)
        return all.cloud == 0 && all.unknown == 0 ? "모두 폰에 있어요" : "폰 \(Say.brief(all.phone)), 클라우드 \(Say.brief(all.cloud))"
    }

    /// 용량 탭에서 폰에 있는 원본과 아이클라우드에만 있는 원본. 누르면 큰 것부터 나온다.
    private func whereNodes(_ photos: [Photo]) -> [MapNode] {
        guard library.measured, whereabouts.known else { return [] }
        let all = Storage.places(photos, here: whereabouts.here)
        let lost = photos.filter { whereabouts.here[$0.id] == nil }
        return [("phone", "폰에 있는 원본", all.onPhone, all.phone), ("cloud", "클라우드에만", all.inCloud, all.cloud), ("lost", "위치 확인 못 함", lost, all.unknown)].compactMap { key, name, own, bytes in
            own.isEmpty ? nil : MapNode(id: "k:" + key, name: name, kind: .group(key), photos: Storage.largestFirst(own).map(\.id), bytes: bytes)
        }
    }

    private func size(_ photos: [Photo]) -> String { photos.contains { $0.bytes > 0 } || photos.isEmpty ? Say.size(photos.totalBytes) : "재는 중" }

    private func group(_ id: String, _ name: String, _ photos: [Photo], warns: Bool = true) -> MapNode? {
        photos.isEmpty ? nil : MapNode(id: "@" + id, name: name, kind: .group(id), photos: photos.map(\.id), warns: warns)
    }

    /// 노드의 사진을 목록으로 연다.
    func open(_ node: MapNode) {
        switch node.kind {
        case .root: page = Page(title: "전체 사진", source: .all, biggest: true)
        case .folder(let id), .rest(let id): page = Page(title: library.tree[id]?.name ?? node.name, source: .folder(id))
        case .split: page = Page(title: node.name, source: .split(node.photos))
        case .loose: page = Page(title: "정리 전", source: .loose)
        case .single(let id): ViewerHost.open(self, [id], at: 0, folder: nil, from: { _ in nil })
        case .group(let key):
            switch key {
            case "twins": sheet = .twins
            case "loose?": page = Page(title: node.name, source: .loose)
            case "shots", "shot": page = Page(title: node.name, source: .kinds([.screenshot]), picking: true)
            case "records", "record": page = Page(title: node.name, source: .kinds([.screenRecording]), picking: true)
            case "big": page = Page(title: "용량 큰 것", source: .all, biggest: true)
            case "short": page = Page(title: node.name, source: .short, picking: true)
            case "video": page = Page(title: "영상", source: .kinds([.video]), biggest: true)
            case "phone", "cloud", "lost": page = Page(title: node.name, source: .split(node.photos), biggest: true)
            case "live": page = Page(title: node.name, source: .kinds([.livePhoto]), biggest: true)
            default: page = Page(title: node.name, source: .kinds([.photo]), biggest: true)
            }
        }
    }

    func ids(for page: Page) -> [PhotoID] {
        let photos = library.photos
        switch page.source {
        case .all: return photos.map(\.id)
        case .loose:
            let filed = library.tree.filed
            return photos.filter { !filed.contains($0.id) }.map(\.id)
        case .folder(let id):
            let own = library.tree.allPhotos(in: id)
            return photos.filter { own.contains($0.id) }.map(\.id)
        case .split(let own): return own.filter { library.photo($0) != nil }
        case .kinds(let kinds):
            let own = photos.filter { kinds.contains($0.kind) }
            return own.map(\.id)
        case .short: return Storage.accidentalVideos(photos).map(\.id)
        }
    }

    // MARK: 바꾸기

    private func say(_ words: String, undo old: FolderTree? = nil) { toast = Toast(words: words, old: old) }

    func undo() {
        if let old = toast?.old { library.restore(old) }
        toast = nil
    }

    private func drop(_ drop: MapView.Drop) {
        switch drop {
        case .photos(let ids, let from, let to):
            let own = Set(ids), source = from.kind == .loose ? nil : from.nearestFolder, target = to.kind == .loose ? nil : to.nearestFolder
            let old = library.change { tree in
                if let source { tree.take(own, from: source) }
                if let target { tree.put(own, in: target) }
            }
            let many = ids.count > 1 ? " \(Say.count(ids.count))장" : ""
            say(target == nil ? "폴더에서\(many) 뺐어요" : "\(library.tree[target!]?.name ?? to.name)에\(many) 넣었어요", undo: old)
        case .folder(let id, let into, let spot):
            let name = library.tree[id]?.name ?? "", same = library.tree[id]?.parent == into
            pin(around: into)
            let old = library.change { tree in
                if same { tree.setSpot(spot, of: id) } else { tree.move(id, into: into, spot: spot) }
            }
            if !same { say(into.flatMap { library.tree[$0]?.name }.map { "\(name), \($0) 안으로 옮겼어요" } ?? "\(name), 맨 바깥으로 꺼냈어요", undo: old) }
        }
    }

    /// 하나를 손으로 놓으면 나머지 형제는 지금 자리에 그대로 둔다.
    private func pin(around parent: FolderID?) {
        guard let home = map.node(parent) else { return }
        library.change { tree in
            for kid in home.kids { if let id = kid.folder, tree[id]?.spot == nil { tree.setSpot(kid.at, of: id) } }
        }
    }

    func makeFolder(_ name: String, in parent: FolderID?, spot: Spot?, photos: Set<PhotoID> = []) {
        if spot != nil { pin(around: parent) }
        let old = library.change { $0.create(name, in: parent, photos: photos, spot: spot) }
        say("\(name) 폴더를 만들었어요", undo: old)
        map.go(to: parent)
    }

    /// `source`가 있으면 거기서 빼서 옮기고, 없으면 넣기만 한다.
    func put(_ ids: [PhotoID], in folder: FolderID, from source: FolderID? = nil) {
        let own = Set(ids), name = library.tree[folder]?.name ?? "", there = library.tree[folder]?.photos.intersection(own).count ?? 0
        let old = library.change { tree in if let source { tree.shift(own, from: source, to: folder) } else { tree.put(own, in: folder) } }
        if there == own.count, source == nil || source == folder { say("이미 \(name)에 있는 사진이에요") }
        else if source != nil { say("\(Say.count(ids.count))장을 \(name) 폴더로 옮겼어요", undo: old) }
        else { say("\(name)에 \(Say.count(ids.count))장 넣었어요", undo: old) }
        map.stopPicking()
    }

    func removeFolder(_ id: FolderID) {
        let name = library.tree[id]?.name ?? ""
        if focus?.folder == id { map.up() }
        say("\(name) 폴더를 없앴어요. 사진은 그대로 있어요", undo: library.change { $0.remove(id) })
    }

    // MARK: 나누어 보기

    /// 폴더 안에 칸을 붙일지. 아기 폴더는 생일, 여행 폴더는 장소가 먼저 나온다.
    private func lens(for id: FolderID) -> Lens? {
        guard let folder = library.tree[id] else { return nil }
        if let lens = folder.lens { return lens }
        if folder.start?.kinds == Starter.Card.baby.kinds || ["아기", "육아", "아가"].contains(where: folder.name.contains) { return .age }
        let love = ["연인", "배우자", "여친", "남친", "여자친구", "남자친구", "애인", "커플", "데이트", "연애", "결혼", "신혼", "아내", "남편", "와이프", "자기야"]
        if folder.days != nil || love.contains(where: folder.name.contains) { return .days }
        return folder.name.contains("여행") ? .place : nil
    }

    private func splitter(_ id: FolderID) -> (icon: String, words: String)? {
        guard let folder = library.tree[id], let lens = lens(for: id), !library.tree.allPhotos(in: id).isEmpty else { return nil }
        switch lens {
        case .age:
            guard folder.lens == .age, let born = folder.birthday else { return ("birthday.cake", "생일 넣기") }
            let months = max(0, Calendar.current.dateComponents([.month], from: born, to: .now).month ?? 0)
            return ("birthday.cake", months < 24 ? "\(months)개월" : "\(months / 12)살")
        case .place: return ("mappin.and.ellipse", folder.lens == .place ? "장소별로 보는 중" : "장소로 나누기")
        case .days:
            guard let days = folder.days, let mark = days.counting, let start = days[mark] else { return ("heart", "기념일 넣기") }
            // 사진만 있는 폴더에는 가운데 카드가 없어 여기에 D+를 적는다.
            if focus?.kids.isEmpty == true, let words = days.words(on: .now) { return ("heart.fill", words) }
            return ("heart.fill", "\(mark == .met ? "사귄 날" : "결혼한 날") \(Say.day(start))")
        }
    }

    /// 폴더 메뉴에서 열 때. 먼저 폴더로 들어가고 그 안에서 칸을 연다.
    func startSplitting(_ id: FolderID, by lens: Lens) {
        map.go(to: id)
        splitting = Splitting(folder: id, lens: lens, from: CGRect(x: map.bounds.midX, y: map.bounds.midY, width: 0, height: 0))
    }

    func setDays(_ days: Days, of id: FolderID, splitting: Bool) {
        let name = library.tree[id]?.name ?? ""
        self.splitting = nil
        let old = library.change { $0.setDays(days, of: id, splitting: splitting) }
        say(days.isEmpty ? "\(name) 기념일을 비웠어요" : "\(name), 오늘 \(Days(met: days.met, wed: days.wed, base: days.base).words(on: .now) ?? "")", undo: old)
    }

    /// 사귄 날과 결혼한 날이 다 있으면 번갈아 보여 주고, 하나뿐이면 기념일 칸을 연다.
    private func swapDays(_ id: FolderID) {
        guard let folder = library.tree[id], var days = folder.days else { return }
        guard days.both else { return startSplitting(id, by: .days) }
        days.base = days.counting == .met ? .wed : .met
        library.change { $0.setDays(days, of: id, splitting: folder.lens == .days) }
        say(days.base == .met ? "사귄 날부터 셌어요" : "결혼한 날부터 셌어요")
    }

    func split(_ id: FolderID, by lens: Lens?, birthday: Date? = nil, names: PlaceNames? = nil) {
        let name = library.tree[id]?.name ?? ""
        splitting = nil
        let old = library.change { tree in
            if let names { tree.places = names }
            tree.look(at: id, by: lens, birthday: birthday)
        }
        say(lens == nil ? "\(name), 내 폴더로 돌아왔어요" : "\(name), \(lens == .age ? "개월수" : "장소")로 나눴어요", undo: old)
    }

    func rename(_ id: FolderID, to name: String) { library.change { $0.rename(id, to: name) } }

    func merge(_ id: FolderID, into other: FolderID) {
        let a = library.tree[id]?.name ?? "", b = library.tree[other]?.name ?? ""
        say("\(a)을(를) \(b)에 합쳤어요", undo: library.change { $0.merge(id, into: other) })
    }

    func resetSpots() { say("자리를 처음대로 놓았어요", undo: library.change { $0.resetSpots() }) }

    @discardableResult
    func delete(_ ids: [PhotoID], asking: Bool = true) async -> Bool {
        if asking { guard await sureToDelete(ids) else { return false } }
        let bytes = library.bytes(of: ids)
        guard await library.delete(ids) else { return false }
        say("\(Say.count(ids.count))개, \(Say.size(bytes))를 최근 삭제된 항목으로 보냈어요. 사진 앱에서 그 항목을 비우면 용량이 늘어나요")
        return true
    }

    /// 한 장이 여러 폴더에 들어 있으면 다른 폴더에서도 사라진다는 것을 먼저 알린다.
    private func sureToDelete(_ ids: [PhotoID]) async -> Bool {
        let own = Set(ids)
        var homes: [PhotoID: Int] = [:]
        for folder in library.tree.folders { for id in folder.photos.intersection(own) { homes[id, default: 0] += 1 } }
        let many = Set(homes.filter { $0.value > 1 }.keys)
        guard !many.isEmpty, let front = frontController() else { return true }
        let names = library.tree.folders.filter { !$0.photos.isDisjoint(with: many) }.map(\.name)
        let list = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " 등 \(names.count)개" : "")
        return await withCheckedContinuation { answer in
            let alert = UIAlertController(title: ids.count == 1 ? "여러 폴더에 있는 사진이에요" : "\(Say.count(many.count))장은 여러 폴더에 있어요",
                                          message: "\(list) 폴더에 함께 들어 있어요. 지우면 모든 폴더에서 사라져요.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "취소", style: .cancel) { _ in answer.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "그래도 지우기", style: .destructive) { _ in answer.resume(returning: true) })
            front.present(alert, animated: true)
        }
    }

    func share(_ ids: [PhotoID]) async {
        let done = await Sharing.share(ids.compactMap { library.assets[$0] })
        if !done { say("사진을 불러오지 못했어요. 인터넷 연결을 확인해 주세요") }
    }

    func sendToAlbum(_ id: FolderID, name: String) async {
        let own = library.tree.allPhotos(in: id)
        let ids = library.photos.filter { own.contains($0.id) }.map(\.id)
        let done = await library.addToAlbum(named: name, ids)
        say(done ? "사진 앱의 ‘\(name)’ 앨범에 \(Say.count(ids.count))장 연결했어요" : "앨범에 추가하지 못했어요. 사진 권한을 확인해 주세요")
    }
}

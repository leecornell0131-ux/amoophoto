import Photos
import SwiftUI
import TidyKit
import UIKit

/// 폴더 학습. 예시 사진을 읽고, 보관함 전체를 살펴 닮은 사진을 찾는다. 모두 이 아이폰 안에서만 한다.
/// 한 번 읽은 사진은 적어 두어서, 도중에 꺼도 이어서 하고 다음 폴더는 금방 끝난다.
@MainActor @Observable
final class Learner {
    enum Phase { case examples, fetching, searching }
    struct Finds: Sendable {
        /// 맞는 것 같아 미리 골라 둔 사진, 물어볼 사진, 맞는 것 같지만 이미 다른 폴더에 있는 사진.
        var sure: [PhotoID] = [], ask: [PhotoID] = [], elsewhere: [PhotoID] = []
        /// 배운 뜻에 가까운 예시부터.
        var typical: [PhotoID] = []
        /// 예시가 너무 제각각이라 찾은 것을 믿기 어렵다.
        var scattered = false
        var count: Int { sure.count + ask.count }
    }
    private struct Notes: Codable { var jobs: [FolderID] = []; var learned = Set<FolderID>(); var found: [FolderID: Int] = [:]; var reports: [FolderID: LessonReport]? = nil }
    private struct Miss { var why: Unread; var code: Int? }

    /// 차례를 기다리는 폴더. 맨 앞이 지금 배우는 폴더다.
    private(set) var jobs: [FolderID] = []
    /// 한 번이라도 배운 폴더.
    private(set) var learned = Set<FolderID>()
    /// 찾았지만 아직 살펴보지 않은 장수.
    private(set) var found: [FolderID: Int] = [:]
    /// 마지막 학습에서 무엇을 보고 무엇을 못 봤는지. 배우지 못한 폴더에도 남는다.
    private(set) var reports: [FolderID: LessonReport] = [:]
    /// 끝났지만 아직 결과를 열어 보지 않은 폴더. 하나도 못 찾았거나 배우지 못했어도 링이 남는다.
    private(set) var news: [FolderID] = []
    private(set) var phase = Phase.examples
    private(set) var seen = 0
    private(set) var total = 0
    private(set) var examples = 0
    private(set) var broken = false
    /// 학습이 끝날 때마다 커진다. 링이 반짝인다.
    private(set) var finishes = 0

    /// 폴더, 찾은 장수. 예시를 읽지 못했으면 nil.
    @ObservationIgnored var finished: (FolderID, Int?) -> Void = { _, _ in }
    @ObservationIgnored private var prints = PhotoPrints(model: PhotoReader.model)
    @ObservationIgnored private var reader: PhotoReader?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// 이번에 읽지 못한 사진과 까닭. 다시 학습시키거나 앱을 다시 켜면 또 해 본다.
    @ObservationIgnored private var blank: [PhotoID: Miss] = [:]
    /// 원본을 내려받아야 한다면 이만큼 모일 때까지만 받는다. 수백 장을 받으면 오래 걸리고 데이터도 쓴다.
    private static let plenty = 60

    init() {
        let notes = Store.read(Notes.self, "learner") ?? Notes()
        jobs = notes.jobs
        learned = notes.learned
        found = notes.found
        reports = notes.reports ?? [:]
    }

    /// 시뮬레이터의 시험 사진 열 장은 아무렇게나 고른 것이라, 결과 화면을 볼 때는 제각각이어도 넘어간다.
    @ObservationIgnored var lenient = false

    var working: Bool { !jobs.isEmpty }
    /// 지금 실제로 읽는 중인지. 충전 중에 배우지 못해 낮으로 미룬 폴더만 남았으면 거짓이다.
    var running: Bool { task != nil }
    var part: Double { total == 0 ? 0 : Double(seen) / Double(total) }

    /// 지난번에 끝내지 못한 학습을 이어서 한다.
    func resume(in library: Library) { if library.loaded, working { run(library) } }

    func teach(_ folder: FolderID, in library: Library) {
        if !jobs.contains(folder) { jobs.append(folder) }
        found[folder] = nil
        reports[folder] = nil
        news.removeAll { $0 == folder }
        // 지난번에 못 읽은 사진도 다시 읽어 본다.
        blank = [:]
        note()
        run(library)
    }

    func stop(_ folder: FolderID, in library: Library) {
        jobs.removeAll { $0 == folder }
        note()
        task?.cancel()
        task = nil
        save()
        if working { run(library) }
    }

    /// 이 폴더는 배우지 않는다. 배우던 것을 멈추고, 배운 것과 찾아 둔 사진을 지운다.
    func rest(_ folder: FolderID, in library: Library) {
        learned.remove(folder)
        found[folder] = nil
        reports[folder] = nil
        opened(folder)
        if jobs.contains(folder) { stop(folder, in: library) } else { note() }
    }

    /// 찾은 사진을 살펴보고 나면 부른다.
    func reviewed(_ folder: FolderID) { found[folder] = nil; opened(folder); note() }

    /// 결과 화면을 열면 부른다.
    func opened(_ folder: FolderID) { news.removeAll { $0 == folder } }
    func scattered(_ folder: FolderID) -> Bool { reports[folder]?.scattered == true }
    func failed(_ folder: FolderID) -> Bool { reports[folder].map { !$0.enough } ?? false }

    private func note() { Store.write(Notes(jobs: jobs, learned: learned, found: found, reports: reports), "learner") }

    // MARK: 배우기

    private func run(_ library: Library) {
        guard task == nil else { return }
        // 쉬는 폴더는 차례에서 뺀다.
        jobs.removeAll { library.tree[$0]?.resting == true }
        guard working else { return note() }
        seen = 0
        total = 0
        phase = .examples
        task = Task {
            await load(library)
            while let folder = jobs.first, !Task.isCancelled {
                let count = reader == nil || library.tree[folder] == nil ? nil : await study(folder, library)
                guard !Task.isCancelled else { return }
                // 밤에는 인터넷이 없어 예시를 못 받았을 수도 있다. 실패로 끝내지 않고 앱을 열 때 다시 배운다.
                if count == nil, Night.on, library.tree[folder] != nil {
                    reports[folder] = nil
                    break
                }
                jobs.removeAll { $0 == folder }
                if let count {
                    learned.insert(folder)
                    found[folder] = count > 0 ? count : nil
                    finishes += 1
                }
                note()
                if library.tree[folder] != nil {
                    if reader != nil { news.append(folder) }
                    finished(folder, count)
                }
            }
            if !Task.isCancelled { task = nil }
        }
    }

    private func load(_ library: Library) async {
        guard !loaded else { return }
        Trace.note("learner loading")
        let alive = Set(library.assets.keys), whole = library.access == .authorized
        let (saved, reader) = await Task.detached(priority: .userInitiated) { () -> (PhotoPrints?, PhotoReader?) in
            var saved = (try? Data(contentsOf: Self.file)).flatMap { PhotoPrints($0, model: PhotoReader.model) }
            if whole { saved?.keep(alive) }
            return (saved, Bundle.main.url(forResource: "SigLIP2", withExtension: "mlmodelc").flatMap { try? PhotoReader(model: $0) })
        }.value
        guard !loaded else { return }
        loaded = true
        Trace.note("learner ready \(reader != nil)")
        if let saved { prints = saved } else if !found.isEmpty {
            // 읽는 방식이 바뀌어 전에 찾은 것은 믿을 수 없다. 다시 학습시키면 새로 찾는다.
            found = [:]
            note()
        }
        self.reader = reader
        broken = reader == nil
    }

    private func study(_ folder: FolderID, _ library: Library) async -> Int? {
        let own = library.tree.allPhotos(in: folder), no = library.tree.decisions.removed[folder] ?? []
        let mine = library.photos.map(\.id).filter { own.contains($0) }
        examples = mine.count
        phase = .examples
        await read(library.photos.map(\.id).filter { own.contains($0) || no.contains($0) }, library)
        guard !Task.isCancelled else { return nil }
        let short = min(Self.plenty, mine.count) - mine.count(where: { prints.has($0) })
        if short > 0 {
            // 아이폰에 남은 것만으로 모자라면 여러 때의 예시를 고루 골라 내려받는다.
            phase = .fetching
            await fetch(mine.filter { !prints.has($0) && blank[$0]?.why != .brain }, short, library)
            guard !Task.isCancelled else { return nil }
        }
        var report = LessonReport()
        for id in mine {
            if prints.has(id) { if library.photo(id)?.kind.isVideo == true { report.videos += 1 } else { report.photos += 1 } }
            else { report.miss(blank[id]?.why ?? .cloud, code: blank[id]?.code) }
        }
        reports[folder] = report
        // 예시를 못 읽었으면 보관함을 다 훑어도 소용없다. 바로 까닭을 알린다.
        guard report.enough else { return nil }
        phase = .searching
        let all = library.photos.map(\.id)
        await read(all, library)
        guard !Task.isCancelled else { return nil }
        report.looked = all.count(where: { prints.has($0) })
        report.skipped = all.count - report.looked
        reports[folder] = report
        guard let finds = await finds(for: folder, in: library) else { return nil }
        #if targetEnvironment(simulator)
        if lenient { return finds.count }
        #endif
        guard finds.scattered else { return finds.count }
        // 제각각인 폴더로 찾은 것은 옮기자고 하지 않는다. 결과 창에서 어떻게 할지 묻는다.
        report.scattered = true
        reports[folder] = report
        return 0
    }

    /// 아이폰에 있는 것만으로 읽는다.
    private func read(_ ids: [PhotoID], _ library: Library) async {
        let todo = ids.filter { !prints.has($0) && blank[$0] == nil }
        total = ids.count
        seen = total - todo.count
        await read(todo, library, cloud: false, until: nil)
    }

    /// 아이클라우드에서 받아 `need`장이 더 읽힐 때까지 읽는다.
    private func fetch(_ ids: [PhotoID], _ need: Int, _ library: Library) async {
        let step = max(1, ids.count / need)
        let spread = ids.enumerated().sorted { ($0.offset % step, $0.offset) < ($1.offset % step, $1.offset) }.map(\.element)
        total = min(need, ids.count)
        seen = 0
        await read(spread, library, cloud: true, until: prints.count + need)
    }

    /// 겹친 사진을 찾을 때 빌려 쓴다. 아이폰에 있는 것만 읽고, 폴더를 배우는 중이면 그 일이 끝나기를 기다린다.
    func lend(_ ids: [PhotoID], in library: Library, progress: (Int, Int) -> Void = { _, _ in }) async -> PhotoPrints {
        await load(library)
        var at = 0
        let todo = ids.filter { !prints.has($0) && blank[$0] == nil }
        if !todo.isEmpty { progress(0, todo.count) }
        while at < todo.count, reader != nil, !Task.isCancelled {
            if running { try? await Task.sleep(for: .seconds(1)); continue }
            let part = Array(todo[at..<min(at + 96, todo.count)])
            at += part.count
            await read(part, library, cloud: false, until: nil)
            progress(at, todo.count)
        }
        return prints
    }

    private func read(_ todo: [PhotoID], _ library: Library, cloud: Bool, until goal: Int?) async {
        guard let reader else { return }
        let assets = library.assets
        var at = 0, unsaved = 0, losses = 0
        while at < todo.count {
            if let goal, prints.count >= goal { break }
            // 내려받기가 줄곧 안 되면 나머지도 안 된다.
            if cloud, losses >= 24 { break }
            await breathe()
            Trace.note("learn batch at \(at) of \(todo.count)")
            guard !Task.isCancelled else { break }
            let part = Array(todo[at..<min(at + (Hands.shared.busy ? 2 : 8), todo.count)])
            at += part.count
            let results = await Task.detached(priority: .utility) { () -> [PhotoID: Result<[Float], Trouble>] in
                var results: [PhotoID: Result<[Float], Trouble>] = [:]
                for id in part {
                    guard let asset = assets[id] else { continue }
                    autoreleasepool {
                        switch Self.picture(of: asset, cloud: cloud) {
                        case .failure(let trouble): results[id] = .failure(trouble)
                        case .success(let picture):
                            do {
                                let value = try reader.read(picture)
                                if let value { results[id] = .success(value) } else { results[id] = .failure(Trouble(why: .brain)) }
                            } catch { results[id] = .failure(Trouble(why: .brain, code: (error as NSError).code)) }
                        }
                        if case .failure(let trouble)? = results[id] { Trace.note("learn missed \(trouble)") }
                    }
                }
                return results
            }.value
            var got = 0
            for id in part {
                switch results[id] {
                case .success(let value)?: 
                    prints.add(id, value)
                    if prints.has(id) { blank[id] = nil; got += 1 } else { blank[id] = Miss(why: .brain) }
                case .failure(let trouble)?: blank[id] = Miss(why: trouble.why, code: trouble.code)
                case nil: blank[id] = Miss(why: .picture)
                }
            }
            guard !Task.isCancelled else { break }
            losses = got > 0 ? 0 : losses + part.count
            Night.count("learn", part.count)
            seen = min(total, seen + (goal == nil ? part.count : got))
            unsaved += part.count
            if unsaved >= 480 { unsaved = 0; save() }
        }
        if unsaved > 0 { save() }
    }

    /// 화면을 만지는 동안에는 천천히, 앱이 뒤로 가 있거나 아이폰이 뜨거우면 쉬었다 한다.
    private func breathe() async {
        while UIApplication.shared.applicationState == .background, !Night.on, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)) }
        var waits = 0
        while Hands.shared.busy, waits < 10, !Task.isCancelled { waits += 1; try? await Task.sleep(for: .milliseconds(100)) }
        if ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue { try? await Task.sleep(for: .seconds(1)) }
    }

    nonisolated private static var file: URL { URL.applicationSupportDirectory.appending(path: "prints.plist") }

    /// 배우는 도중이면 지금까지 읽은 것을 적고, 다 적힐 때까지 기다린다.
    func keep() async { if prints.count > 0, loaded { await save().value } }

    @discardableResult
    private func save() -> Task<Void, Never> {
        let prints = self.prints
        return Task.detached(priority: .utility) {
            guard let data = try? prints.data() else { return }
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? data.write(to: Self.file, options: .atomic)
        }
    }

    // MARK: 찾기

    /// 폴더에 든 사진과 사용자가 뺀 사진으로 다시 고른다. `yes`와 `no`는 방금 답한 사진이다. 예시를 읽지 못했으면 nil.
    func finds(for folder: FolderID, in library: Library, yes: [PhotoID] = [], no: [PhotoID] = []) async -> Finds? {
        await load(library)
        let tree = library.tree, prints = self.prints
        let good = tree.allPhotos(in: folder).union(yes), bad = (tree.decisions.removed[folder] ?? []).union(no).subtracting(good)
        let shift = Double(TimeZone.current.secondsFromGMT())
        let days = Dictionary(uniqueKeysWithValues: good.map { id in (id, Int(((library.photo(id)?.date.timeIntervalSince1970 ?? 0) + shift) / 86_400)) })
        let filed = tree.filed, alive = Set(library.assets.keys)
        return await Task.detached(priority: .userInitiated) { () -> Finds? in
            guard let lesson = Lesson(examples: good.sorted(), rejected: bad.sorted(), prints: prints, day: { days[$0] ?? 0 }) else { return nil }
            var finds = Finds()
            finds.typical = lesson.typical
            finds.scattered = lesson.scattered
            for pick in lesson.search(prints) where alive.contains(pick.id) {
                // 사용자가 이미 다른 폴더에 정리한 사진은 미리 고르거나 묻지 않는다.
                if filed.contains(pick.id) { if pick.sure { finds.elsewhere.append(pick.id) } }
                else if pick.sure { finds.sure.append(pick.id) } else { finds.ask.append(pick.id) }
            }
            return finds
        }.value
    }

    struct Trouble: Error { var why: Unread; var code: Int? = nil }

    /// 바로 세운 작은 사진. 동영상은 대표 장면을 본다.
    /// 아이폰이 만들어 둔 것, 기기에 있는 원본, (`cloud`면) 아이클라우드 차례로 물어 쓸 만한 크기를 찾는다.
    nonisolated static func picture(of asset: PHAsset, cloud: Bool) -> Result<CGImage, Trouble> {
        let full = max(asset.pixelWidth, asset.pixelHeight)
        var best: UIImage?, size = 0, trouble = Trouble(why: .picture)
        var ways: [(PHImageRequestOptionsDeliveryMode, Bool)] = [(.fastFormat, false), (.highQualityFormat, false)]
        if cloud { ways.append((.highQualityFormat, true)) }
        #if targetEnvironment(simulator)
        if !cloud, UserDefaults.standard.bool(forKey: "pretend") { ways = [(.fastFormat, false)] }
        #endif
        for (mode, network) in ways {
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.deliveryMode = mode
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = network
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 400, height: 400), contentMode: .aspectFit, options: options) { image, info in
                if let image, let raw = image.cgImage, max(raw.width, raw.height) > size { best = image; size = max(raw.width, raw.height) }
                if info?[PHImageResultIsInCloudKey] as? Bool == true { trouble.why = .cloud }
                if let error = info?[PHImageErrorKey] as? NSError {
                    trouble.code = error.code
                    if error.domain == NSURLErrorDomain || error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.networkError.rawValue { trouble.why = .offline }
                }
            }
            if size >= min(200, full) { break }
        }
        // 120보다 작으면 AI가 다른 사진으로 볼 만큼 흐리다.
        guard let picture = best, let raw = picture.cgImage, size >= min(120, full) else { return .failure(trouble) }
        guard picture.imageOrientation != .up else { return .success(raw) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = CGSize(width: picture.size.width * picture.scale, height: picture.size.height * picture.scale)
        let turned = UIGraphicsImageRenderer(size: upright, format: format).image { _ in picture.draw(in: CGRect(origin: .zero, size: upright)) }.cgImage
        guard let turned else { return .failure(trouble) }
        return .success(turned)
    }

    #if targetEnvironment(simulator)
    /// 화면을 찍을 때 진행 중인 모습을 멈춰 세운다.
    func stage(_ folder: FolderID) { jobs = [folder]; phase = .searching; examples = 15; seen = 2_300; total = 6_196 }
    #endif
}

// MARK: 앱과 잇기

extension AppModel {
    func teach(_ folder: FolderID) {
        if library.tree[folder]?.resting == true { library.change { $0.setResting(false, of: folder) } }
        let short = Lesson.minimum - library.tree.allPhotos(in: folder).count
        guard short <= 0 else { return toast = Toast(words: "비슷한 사진을 \(short)장만 더 넣으면 학습시킬 수 있어요", old: nil) }
        learner.teach(folder, in: library)
    }

    func learned(_ folder: FolderID, _ count: Int?) {
        let name = library.tree[folder]?.name ?? ""
        let words = learner.broken ? "학습을 시작하지 못했어요. 앱을 다시 설치해도 같으면 알려주세요"
            : learner.scattered(folder) ? "\(name) 사진이 너무 제각각이라 배우기 어려워요. 오른쪽 위 표시를 눌러 보세요"
            : count.map { $0 > 0 ? "\(name) 학습 끝! 비슷한 사진 \(Say.count($0))장을 찾았어요" : "\(name) 학습 끝! 새로 찾은 비슷한 사진은 없어요" }
            ?? learner.reports[folder].map { "\($0.failure). 오른쪽 위 표시를 누르면 까닭을 볼 수 있어요" } ?? "배우지 못했어요. 다시 눌러 주세요"
        toast = Toast(words: words, old: nil)
    }

    /// 이 폴더는 배우지도, 사진을 권하지도 않는다. 든 사진은 그대로다.
    func rest(_ folder: FolderID) {
        let old = library.change { $0.setResting(true, of: folder) }
        learner.rest(folder, in: library)
        sorter.gather(library)
        toast = Toast(words: "\(library.tree[folder]?.name ?? "") 폴더는 학습하지 않을게요. 사진도 권하지 않아요", old: old)
    }

    func wake(_ folder: FolderID) {
        let old = library.change { $0.setResting(false, of: folder) }
        sorter.gather(library)
        toast = Toast(words: "\(library.tree[folder]?.name ?? "") 폴더를 다시 학습시킬 수 있어요", old: old)
    }

    /// 고른 사진은 폴더에 넣고, 아니라고 한 사진은 다음 학습 때 멀리하도록 적어 둔다. 되돌리면 둘 다 돌아온다.
    func finishLesson(_ folder: FolderID, put own: Set<PhotoID>, not wrong: Set<PhotoID>) {
        let old = library.change { tree in
            if !own.isEmpty { tree.put(own, in: folder) }
            if !wrong.isEmpty { tree.decisions.removed[folder, default: []].formUnion(wrong) }
        }
        learner.reviewed(folder)
        guard !own.isEmpty else { return }
        toast = Toast(words: "\(library.tree[folder]?.name ?? "")에 \(Say.count(own.count))장 넣었어요", old: old)
    }

    #if targetEnvironment(simulator)
    /// 1: 버튼, 2: 배우는 중, 3: 실제로 배우고 결과까지, 4: 너무 제각각인 폴더를 배운 결과.
    func rehearseLearning(_ step: Int) async {
        var made: FolderID?
        let gap = max(1, library.photos.count / 24), spread = library.photos.enumerated().filter { $0.offset % gap == 0 }.map(\.element)
        learner.lenient = step == 3
        library.change { tree in
            if let old = tree.folders.first(where: { $0.name == "맛집" }) { tree.remove(old.id) }
            made = tree.create("맛집", photos: Set((step == 4 ? spread : Array(library.photos.prefix(10))).map(\.id)))
        }
        guard let made else { return }
        // 지도가 새 폴더를 그린 뒤에 들어간다.
        redraw()
        map.go(to: made)
        if step == 2 { learner.stage(made); sheet = .learn(made) }
        guard step >= 3 else { return }
        learner.teach(made, in: library)
        for _ in 0..<240 where learner.working { try? await Task.sleep(for: .milliseconds(250)) }
        sheet = .learn(made)
        try? await Task.sleep(for: .seconds(2))
    }
    #endif
}

import AVFoundation
import CoreML
import Photos
import SwiftUI
import TidyKit
import Vision

/// 정리 전 사진을 어느 폴더에 넣으면 좋을지 찾는다. 이 아이폰 안에서만 살펴보고, 옮기는 것은 사용자가 정한다.
@MainActor @Observable
final class Sorter {
    struct Kind: Sendable {
        let group: String?
        let name: String
        let labels: [String]
    }
    /// 애플 Vision이 붙이는 이름표 가운데 폴더로 쓸 것. 기기에 없는 이름표는 건너뛴다.
    /// 일에 쓰는 폴더는 사람마다 달라서 제안하지 않는다. 사용자가 이름을 지어 만든다.
    nonisolated static let kinds = [
        Kind(group: nil, name: "아기", labels: ["baby"]),
        Kind(group: "일상", name: "음식", labels: ["food"]),
        Kind(group: "일상", name: "고양이", labels: ["cat"]),
        Kind(group: "일상", name: "강아지", labels: ["dog"]),
        Kind(group: "일상", name: "꽃", labels: ["flower"]),
        Kind(group: "일상", name: "영수증·문서", labels: ["receipt", "document"]),
        Kind(group: "여행", name: "바다", labels: ["beach", "ocean"]),
        Kind(group: "여행", name: "산", labels: ["mountain", "hill"]),
        Kind(group: "여행", name: "캠핑", labels: ["tent", "camping"]),
    ]

    /// 화면 캡처와 녹화는 한 장만 있어도 묶는다.
    nonisolated static let topics = kinds.map { Topic(group: $0.group, name: $0.name) }
        + ["화면 캡처", "화면 녹화"].map { Topic(group: "스크린샷", name: $0, form: true, least: 1) }

    private(set) var seen = 0
    private(set) var total = 0
    private(set) var working = false
    /// 뒤에서 천천히 살펴볼 지난 사진과 영상이 남은 수.
    private(set) var left = 0
    /// 옮기자고 권할 사진. 이미 어울리는 폴더가 있으면 새 폴더를 권하지 않는다.
    private(set) var moves: [Move] = []
    /// 무슨 폴더인지 물어볼 폴더.
    private(set) var doubts: [Doubt] = []
    /// 아직 폴더에 없는 사진을 종류마다 모은 것. 설문 카드의 수에 쓴다.
    private(set) var piles: [String: Set<PhotoID>] = [:]
    /// 처음 켰을 때처럼 살펴볼 것이 많은지.
    private(set) var many = false
    /// 많은 사진을 막 다 살펴봤는지. 제안을 열어 보면 꺼진다.
    var fresh = false
    @ObservationIgnored var looked: ([PhotoID]) -> Void = { _ in }
    /// 다른 일이 사진을 읽는 중이라 비켜야 하는지.
    @ObservationIgnored var waits: () -> Bool = { false }
    @ObservationIgnored private var marks: [PhotoID: Int] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var retried = false
    /// 살펴보는 동안 보관함이나 폴더가 바뀌었는지.
    @ObservationIgnored private var changed = false
    /// 지난번에 열지 못해 다시 살펴보는 사진.
    @ObservationIgnored private var again = Set<PhotoID>()

    var busy: Bool { task != nil }

    /// 살펴보는 도중이면 지금까지 본 것을 적는다.
    func keep() { if busy, !marks.isEmpty { Store.write(marks, "kinds") } }

    /// 최근 사진부터 살펴본다. 한 번 본 사진은 다시 보지 않는다.
    func look(at library: Library, limit: Int = 3_000) {
        guard library.loaded else { return }
        guard task == nil else { changed = true; return }
        changed = false
        if marks.isEmpty { marks = (Store.read([PhotoID: Int].self, "kinds") ?? [:]).filter { $0.value < Self.kinds.count } } // 없앤 종류로 매긴 사진은 다시 살펴본다.
        if !retried { retried = true; again = Set(marks.filter { $0.value == Self.unread }.keys); for id in again { marks[id] = nil } }
        let stills = library.photos.filter { $0.kind == .photo || $0.kind == .livePhoto }
        // 최근 사진과 폴더마다 몇 장을 먼저 보고 바로 권한다. 지난 사진과 영상은 그 뒤에 천천히 끝까지 본다.
        var recent = Array(stills.prefix(limit))
        let older = stills.dropFirst(limit)
        if !older.isEmpty {
            var picked = Set<PhotoID>()
            for folder in library.tree.folders { picked.formUnion(older.lazy.filter { folder.photos.contains($0.id) }.prefix(40).map(\.id)) }
            recent += older.filter { picked.contains($0.id) }
        }
        let todo = recent.filter { marks[$0.id] == nil }.map(\.id), first = Set(recent.map(\.id))
        // 화면 녹화는 내용으로 나누지 않으므로 보지 않는다.
        let whole = library.photos.filter { $0.kind != .screenshot && $0.kind != .screenRecording }
        let rest = whole.filter { !first.contains($0.id) && marks[$0.id] == nil }.map(\.id)
        let assets = library.assets
        total = recent.count
        seen = total - todo.count
        left = rest.count
        gather(library)
        guard !todo.isEmpty || !rest.isEmpty else { return }
        working = !todo.isEmpty
        many = todo.lazy.filter { !self.again.contains($0) }.count > 100
        task = Task {
            var at = 0, saved = 0
            while at < todo.count, !Task.isCancelled {
                let part = Array(todo[at..<min(at + 24, todo.count)])
                at += part.count
                await examine(part, assets)
                #if targetEnvironment(simulator)
                // 시뮬레이터가 가려내지 못해도 폴더가 있는 화면을 검수하게, 부르면 아무 종류나 붙인다.
                if UserDefaults.standard.bool(forKey: "pretend") {
                    for (i, id) in part.enumerated() where (at + i) % 3 != 0 { marks[id] = (at + i) % Self.kinds.count }
                }
                #endif
                seen += part.count
                gather(library)
                looked(part)
                // 도중에 앱을 꺼도 처음부터 다시 하지 않는다.
                if at - saved >= 120 { saved = at; Store.write(marks, "kinds") }
            }
            if !todo.isEmpty { Store.write(marks, "kinds") }
            working = false
            // 다 살펴본 직후에 사진이 한 장 늘어도 결과 알림이 사라지지 않게 한다.
            if many { fresh = true }
            #if targetEnvironment(simulator)
            let tally = Dictionary(grouping: marks.values) { $0 }.map { "\($0 == Self.unread ? "unread" : $0 < 0 ? "none" : Self.kinds[$0].name)=\($1.count)" }.sorted()
            try? (tally.joined(separator: " ") + " trouble=\(Self.trouble ?? "-")").write(to: .documentsDirectory.appending(path: "sorter.txt"), atomically: true, encoding: .utf8)
            #endif
            await finish(rest, library, assets)
            task = nil
            if changed, !Task.isCancelled { look(at: library, limit: limit) }
        }
    }

    /// 지난 사진과 영상. 앱을 쓰는 데 걸리적거리지 않게 조금씩 보고, 새 사진이 생기면 그것부터 보러 돌아간다.
    private func finish(_ rest: [PhotoID], _ library: Library, _ assets: [PhotoID: PHAsset]) async {
        var at = 0, saved = 0
        while at < rest.count, !changed, !Task.isCancelled {
            guard await breathe() else { continue }
            let part = Array(rest[at..<min(at + 8, rest.count)])
            at += part.count
            await examine(part, assets)
            left = rest.count - at
            if at - saved >= 80 || at == rest.count { saved = at; gather(library); Store.write(marks, "kinds") }
        }
        if at > saved { gather(library); Store.write(marks, "kinds") }
    }

    /// 쉬었다 가야 하면 잠깐 기다리고 false.
    private func breathe() async -> Bool {
        let info = ProcessInfo.processInfo
        // 뜨겁거나 절전 중이거나, 앱이 뒤로 가 있거나, 학습이 사진을 읽고 있으면 오래 쉰다.
        let long = info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue || waits()
            || !Night.on && (info.isLowPowerModeEnabled || UIApplication.shared.applicationState != .active)
        if long { try? await Task.sleep(for: .seconds(3)); return false }
        // 충전 중에 아무도 쓰지 않을 때는 쉬엄쉬엄 할 까닭이 없다.
        if Night.on { await Task.yield(); return true }
        try? await Task.sleep(for: .milliseconds(info.thermalState == .nominal ? 300 : 1_200))
        return !Hands.shared.busy
    }

    private func examine(_ part: [PhotoID], _ assets: [PhotoID: PHAsset]) async {
        let found = await Task.detached(priority: .utility) { () -> [PhotoID: Int] in
            var found: [PhotoID: Int] = [:]
            for id in part {
                guard let asset = assets[id] else { continue }
                if asset.mediaType == .video { found[id] = await Sorter.kind(ofVideo: asset) }
                else { found[id] = autoreleasepool { Sorter.kind(of: asset) } }
            }
            return found
        }.value
        marks.merge(found) { $1 }
        Night.count("kinds", found.count)
    }

    /// 아직 폴더에 없는 사진만 모은다. 사용자가 이미 정리한 사진은 건드리지 않고, 그 폴더가 무슨 폴더인지 아는 데만 쓴다.
    func gather(_ library: Library) {
        var named: [PhotoID: String] = [:]
        for photo in library.photos {
            if photo.kind == .screenshot { named[photo.id] = "화면 캡처" }
            else if photo.kind == .screenRecording { named[photo.id] = "화면 녹화" }
            else if let kind = marks[photo.id], kind != Self.unread { named[photo.id] = kind >= 0 ? Self.kinds[kind].name : "" }
        }
        moves = library.tree.moves(Self.topics, photos: library.photos.map(\.id), marks: named)
        doubts = library.tree.doubts(Self.topics, marks: named)
        let filed = library.tree.filed
        piles = named.reduce(into: [:]) { if !$1.value.isEmpty, !filed.contains($1.key) { $0[$1.value, default: []].insert($1.key) } }
    }

    #if targetEnvironment(simulator)
    nonisolated(unsafe) private static var trouble: String?
    #endif

    /// 사진을 열지 못했다는 표시. 다음에 켤 때 다시 살펴본다.
    nonisolated private static let unread = -2

    /// 확실한 것만 고른다. 확실하지 않으면 -1.
    nonisolated private static func kind(of asset: PHAsset) -> Int {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "pretend") { usleep(5_000); return -1 }
        #endif
        guard let picture = Still.image(of: asset, side: 360)?.cgImage else { return unread }
        return kind(of: picture)
    }

    /// 영상은 고르게 뽑은 장면을 하나씩 보고 정한다. 영상이 아이클라우드에만 있으면 아이폰에 남은 대표 장면만 본다.
    nonisolated private static func kind(ofVideo asset: PHAsset) async -> Int {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "pretend") { return -1 }
        #endif
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .fastFormat
        let film = await withCheckedContinuation { (answer: CheckedContinuation<AVAsset?, Never>) in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { film, _, _ in answer.resume(returning: film) }
        }
        guard let film else { return kind(of: asset) }
        let maker = AVAssetImageGenerator(asset: film)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 360, height: 360)
        // 정확한 때가 아니라 가까운 장면이면 된다. 훨씬 빠르고 덜 뜨거워진다.
        maker.requestedTimeToleranceBefore = CMTime(seconds: 2, preferredTimescale: 600)
        maker.requestedTimeToleranceAfter = CMTime(seconds: 2, preferredTimescale: 600)
        var kinds: [Int] = []
        for second in Scenes.seconds(of: asset.duration) {
            if let picture = try? await maker.image(at: CMTime(seconds: second, preferredTimescale: 600)).image { kinds.append(autoreleasepool { kind(of: picture) }) }
        }
        return kinds.isEmpty ? kind(of: asset) : Scenes.kind(kinds)
    }

    nonisolated private static func kind(of picture: CGImage) -> Int {
        let request = VNClassifyImageRequest()
        #if targetEnvironment(simulator)
        // 시뮬레이터에는 신경망 칩이 없어 CPU로 돌린다.
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(cpu, for: .main) }
        do { try VNImageRequestHandler(cgImage: picture).perform([request]) } catch { trouble = error.localizedDescription; return -1 }
        #else
        if Night.on { request.avoidGPU() }
        // 앱이 막 뒤로 가서 GPU를 빼앗겼을 수 있다. 본 것으로 치지 않고 다음에 켤 때 다시 본다.
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil else { return unread }
        #endif
        let sure = (request.results ?? []).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }
        var best = (kind: -1, confidence: Float(0))
        for (i, kind) in kinds.enumerated() {
            for label in sure where kind.labels.contains(label.identifier) && label.confidence > best.confidence { best = (i, label.confidence) }
        }
        return best.kind
    }
}

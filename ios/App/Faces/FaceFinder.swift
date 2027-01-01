import FaceKit
import Photos
import SwiftUI
import TidyKit

/// 폴더에 넣은 사진에서 사람을 배우고, 보관함에서 그 사람 사진을 찾는다. 모두 이 아이폰 안에서만 한다.
@MainActor @Observable
final class FaceFinder {
    nonisolated static let model = "auraface-v1-8bit"
    /// 실제 폰 사진과 공개 얼굴 사진으로 정했다(docs/FACES.md).
    nonisolated static let limits = FaceLimits(sure: 0.5, ask: 0.4, group: 0.4)

    private(set) var index = FaceIndex(model: model)
    private(set) var rules: [FolderID: FaceRule] = [:]
    private(set) var working = false
    private(set) var seen = 0
    private(set) var total = 0
    /// 원본이 iCloud에만 있어 살펴보지 못한 사진.
    private(set) var away = 0
    private(set) var broken = false
    /// 얼굴을 읽다가 마지막으로 난 잘못.
    private(set) var trouble: String?
    private(set) var busy = false
    /// 얼굴 기록은 민감한 정보라, 처음 쓸 때 허락을 받는다.
    var allowed = UserDefaults.standard.bool(forKey: "facesAllowed") {
        didSet { UserDefaults.standard.set(allowed, forKey: "facesAllowed") }
    }

    @ObservationIgnored private var reader: FaceReader?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var loaded = false

    private func load() async {
        guard !loaded else { return }
        loaded = true
        rules = Store.read([FolderID: FaceRule].self, "faceRules") ?? [:]
        let saved = await Task.detached { Store.read(FaceIndex.self, "faces") }.value
        if let saved, saved.model == Self.model { index = saved } else { rules = [:] }
        reader = await Task.detached {
            Bundle.main.url(forResource: "AuraFace", withExtension: "mlmodelc").flatMap { try? FaceReader(model: $0) }
        }.value
        broken = reader == nil
    }

    /// 폴더 사진만 살펴본다. 끝날 때까지 기다린다.
    func study(_ photos: [PhotoID], in library: Library) async {
        guard allowed else { return }
        busy = true
        defer { busy = false }
        await load()
        stop()
        await run(photos, in: library, cloud: true)
        // 창을 닫아 중간에 멈춰도 "찾는 중"으로 남지 않게 한다.
        working = false
    }

    /// 나머지 사진을 최근 것부터 뒤에서 살펴본다. 창을 닫아도 앱이 켜져 있으면 이어진다.
    func lookEverywhere(in library: Library) {
        guard allowed, task == nil else { return }
        let ids = library.photos.filter { $0.kind == .photo || $0.kind == .livePhoto }.map(\.id)
        task = Task {
            await load()
            await run(ids, in: library, cloud: false)
            if !Task.isCancelled { task = nil }
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        working = false
    }

    private func run(_ ids: [PhotoID], in library: Library, cloud: Bool) async {
        guard let reader else { return }
        let todo = ids.filter { !index.seen($0) }, assets = library.assets
        total = ids.count
        seen = total - todo.count
        away = 0
        guard !todo.isEmpty else { return }
        working = true
        var at = 0, unsaved = 0
        while at < todo.count, !Task.isCancelled {
            let part = Array(todo[at..<min(at + 8, todo.count)])
            at += part.count
            let (found, wrong) = await Task.detached(priority: .utility) { () -> ([PhotoID: [FoundFace]], String?) in
                var found: [PhotoID: [FoundFace]] = [:], wrong: String?
                for id in part {
                    guard let asset = assets[id] else { continue }
                    autoreleasepool {
                        guard let picture = Self.picture(of: asset, cloud: cloud) else { return }
                        do { found[id] = try reader.read(picture) } catch { wrong = "\(error)" }
                    }
                }
                return (found, wrong)
            }.value
            guard !Task.isCancelled else { break }
            if let wrong { trouble = wrong }
            index.add(found)
            seen += part.count
            away += part.count - found.count
            unsaved += found.count
            if unsaved >= 400 { unsaved = 0; save() }
        }
        save()
        if !Task.isCancelled { working = false }
    }

    private func save() {
        let index = self.index
        Task.detached(priority: .utility) { Store.write(index, "faces") }
    }

    func setRule(_ rule: FaceRule?, for folder: FolderID) {
        rules[folder] = rule
        Store.write(rules, "faceRules")
    }

    func answer(_ suggestion: FaceSuggestion, right: Bool, for folder: FolderID) {
        rules[folder]?.learn(suggestion, right: right, index: index)
        Store.write(rules, "faceRules")
    }

    /// 폴더에 넣은 사진에서도 배운다. 예시가 늘수록 묻지 않고 찾는 사진이 많아진다.
    func accept(_ suggestions: [FaceSuggestion], for folder: FolderID) {
        for each in suggestions { rules[folder]?.learn(each, right: true, index: index) }
        Store.write(rules, "faceRules")
    }

    func suggestions(for folder: FolderID, without: Set<PhotoID>) async -> [FaceSuggestion] {
        guard let rule = rules[folder] else { return [] }
        let index = self.index
        return await Task.detached(priority: .userInitiated) { rule.search(index, without: without, limits: Self.limits) }.value
    }

    func guess(_ photos: [PhotoID]) async -> FolderGuess {
        let index = self.index
        return await Task.detached(priority: .userInitiated) { FolderGuess(photos: photos, index: index, limits: Self.limits) }.value
    }

    #if targetEnvironment(simulator)
    /// 화면을 찍을 때 얼굴을 어디까지 읽었는지 남긴다.
    func report(_ photos: [PhotoID], in library: Library) async -> String {
        let index = self.index, assets = library.assets
        return await Task.detached {
            var lines: [String] = []
            for id in photos {
                guard let asset = assets[id], let picture = Self.picture(of: asset, cloud: false) else { lines.append("no picture"); continue }
                lines.append("\(picture.width)x\(picture.height) \(FaceReader.explain(picture)) saved \(index.faces[id]?.map(\.clear) ?? [])")
            }
            let prints = photos.compactMap { index.faces[$0]?.first?.print }
            for a in prints { lines.append(prints.map { String(format: "%.2f", a.likeness($0)) }.joined(separator: " ")) }
            return lines.joined(separator: "\n")
        }.value
    }
    #endif

    /// 얼굴 기록과 배운 사람을 모두 지운다. 사진과 폴더는 그대로다.
    func forgetEverything() {
        stop()
        index = FaceIndex(model: Self.model)
        rules = [:]
        allowed = false
        Store.write(index, "faces")
        Store.write(rules, "faceRules")
    }

    /// 바로 세운 사진. 작은 미리보기밖에 없으면 얼굴을 믿을 수 없어 nil을 준다.
    nonisolated static func picture(of asset: PHAsset, cloud: Bool, side: CGFloat = 1_600) -> CGImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = cloud
        var picture: UIImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { image, _ in
            picture = image
        }
        guard let picture, let raw = picture.cgImage else { return nil }
        guard max(raw.width, raw.height) >= min(700, asset.pixelWidth, asset.pixelHeight) else { return nil }
        guard picture.imageOrientation != .up else { return raw }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: picture.size.width * picture.scale, height: picture.size.height * picture.scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

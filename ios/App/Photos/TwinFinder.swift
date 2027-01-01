import CoreML
import Photos
import SwiftUI
import TidyKit
import Vision

/// 겹친 사진을 찾고 묶음마다 가장 잘 나온 한 장을 고른다. 모두 이 아이폰 안에서만 하고, 지우는 것은 사용자가 정한다.
@MainActor @Observable
final class TwinFinder {
    /// 똑같은 사진이 먼저, 비슷한 사진은 최근 것부터.
    private(set) var groups: [SimilarGroup] = []
    private(set) var working = false
    private(set) var seen = 0
    private(set) var total = 0
    /// 아이폰에 작은 사진조차 없어 보지 못한 장수.
    private(set) var missed = 0
    /// 지금 하는 일과 얼마나 했는지. 창과 아래 줄에 그대로 보여 준다.
    private(set) var doing = "사진 살펴보는 중"
    /// 쉬고 있으면 그 까닭.
    private(set) var pause: String?
    /// 한 번이라도 끝까지 살펴봤는지.
    private(set) var ready = false

    @ObservationIgnored var changed: () -> Void = {}
    /// 다른 일이 사진을 읽는 중이라 비켜야 하는지.
    @ObservationIgnored var waits: () -> Bool = { false }
    /// 사용자가 묶음을 보는 중. 누르려는 단추가 밀려나지 않게 새로 찾은 것은 창을 닫은 뒤에 보여 준다.
    @ObservationIgnored var held = false
    @ObservationIgnored private var looks: [PhotoID: Look] = [:]
    @ObservationIgnored private var marks: [PhotoID: Quality] = [:]
    /// 크게 견주어 본 짝. 같으면 참.
    @ObservationIgnored private var judged: [String: Bool] = [:]
    @ObservationIgnored private var kept: [[PhotoID]] = []
    @ObservationIgnored private var blank = Set<PhotoID>()
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var last: [PhotoID] = []

    /// 지워도 될 만한 장수와 용량. 남길 한 장은 빼고 센다.
    var extra: [Photo] { groups.flatMap(\.preselected) }

    func look(at library: Library, with learner: Learner) {
        guard library.loaded else { return }
        let ids = library.photos.map(\.id)
        guard ids != last else { return }
        // 지운 사진은 다시 찾기를 기다리지 않고 바로 뺀다.
        drop(missingFrom: Set(ids))
        guard task == nil else { again = true; return }
        last = ids
        again = false
        task = Task {
            await find(library, learner)
            working = false
            task = nil
            if again { look(at: library, with: learner) }
        }
    }

    private func drop(missingFrom alive: Set<PhotoID>) {
        guard groups.contains(where: { $0.photos.contains { !alive.contains($0.id) } }) else { return }
        groups = groups.compactMap { $0.keeping(alive) }
        changed()
    }

    /// "모두 남기기". 새 사진이 더해지지 않으면 다시 묻지 않는다.
    func keep(_ group: SimilarGroup) {
        kept.append(group.photos.map(\.id))
        Store.write(kept, "twinsKept")
        groups.removeAll { $0.photos.map(\.id) == group.photos.map(\.id) }
        changed()
    }

    func choose(_ id: PhotoID, in group: SimilarGroup) {
        guard let at = groups.firstIndex(where: { $0.photos.map(\.id) == group.photos.map(\.id) }) else { return }
        groups[at].choose(id)
    }

    // MARK: 찾기

    private struct Saved: Codable { var looks: [PhotoID: Look]; var marks: [PhotoID: Quality]; var judged: [String: Bool] }
    nonisolated private static var file: URL { URL.applicationSupportDirectory.appending(path: "twins.plist") }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        kept = Store.read([[PhotoID]].self, "twinsKept") ?? []
        let saved = await Task.detached(priority: .utility) { (try? Data(contentsOf: Self.file)).flatMap { try? PropertyListDecoder().decode(Saved.self, from: $0) } }.value
        if let saved { looks = saved.looks; marks = saved.marks; judged = saved.judged }
    }

    var busy: Bool { task != nil }

    /// 찾는 도중이면 지금까지 본 것을 적고, 다 적힐 때까지 기다린다.
    func keep() async { if busy, !looks.isEmpty { await save().value } }

    @discardableResult
    private func save(_ alive: Set<PhotoID>? = nil) -> Task<Void, Never> {
        if let alive {
            looks = looks.filter { alive.contains($0.key) }
            marks = marks.filter { alive.contains($0.key) }
            judged = judged.filter { $0.key.split(separator: "|").allSatisfy { alive.contains(String($0)) } }
        }
        let now = Saved(looks: looks, marks: marks, judged: judged)
        return Task.detached(priority: .utility) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(now) else { return }
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? data.write(to: Self.file, options: .atomic)
        }
    }

    private func find(_ library: Library, _ learner: Learner) async {
        await load()
        let photos = library.photos.filter { !$0.kind.isVideo }, assets = library.assets
        let pixels = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, (assets[$0.id]?.pixelWidth ?? 0) * (assets[$0.id]?.pixelHeight ?? 0)) })
        // 1. 한 장씩 아주 작게 줄여 구도를 적어 둔다. 한 번 본 사진은 다시 보지 않는다.
        let todo = photos.map(\.id).filter { looks[$0] == nil && !blank.contains($0) }
        total = photos.count
        seen = total - todo.count
        doing = "사진 살펴보는 중"
        working = !todo.isEmpty
        var at = 0, unsaved = 0
        while at < todo.count {
            guard await breathe() else { if Task.isCancelled { return }; continue }
            let part = Array(todo[at..<min(at + 24, todo.count)])
            at += part.count
            let found = await Task.detached(priority: .utility) { () -> [PhotoID: Look] in
                var found: [PhotoID: Look] = [:]
                for id in part {
                    guard let asset = assets[id] else { continue }
                    autoreleasepool { found[id] = Self.small(asset) }
                }
                return found
            }.value
            looks.merge(found) { $1 }
            Night.count("twins", part.count)
            blank.formUnion(part.filter { found[$0] == nil })
            seen += part.count
            unsaved += part.count
            if unsaved >= 960 { unsaved = 0; save() }
        }
        missed = photos.count { looks[$0.id] == nil }

        // 2. 똑같아 보이는 짝은 크게 다시 견준다.
        let known = looks
        let (pairs, near) = await Task.detached(priority: .utility) { (Twins.twins(photos, known), Twins.candidates(photos, known)) }.value
        let unsure = pairs.filter { judged["\($0.0)|\($0.1)"] == nil }
        if !unsure.isEmpty { step("똑같은 사진 견주는 중", unsure.count) }
        for (a, b) in unsure {
            seen += 1
            while !(await breathe()) { if Task.isCancelled { return } }
            guard let one = assets[a], let two = assets[b] else { continue }
            // 크게 볼 수 없으면 적지 않고 두었다가 다음에 다시 본다.
            if let same = await Task.detached(priority: .utility, operation: { autoreleasepool { Self.same(one, two) } }).value { judged["\(a)|\(b)"] = same }
        }
        let same = Twins.joined(pairs.filter { judged["\($0.0)|\($0.1)"] == true })

        // 3. 이어 찍은 사진만 사진 AI로 읽어 비슷한지 본다.
        let prints = near.isEmpty ? nil : await learner.lend(near, in: library) { [weak self] done, all in
            guard let self else { return }
            if done == 0 { step("비슷한 사진 견주는 중", all) }
            seen = done
        }
        let alike = prints == nil ? [] : await Task.detached(priority: .utility) { Twins.alike(photos, known, prints!) }.value

        // 4. 묶인 사진만 얼마나 잘 나왔는지 잰다.
        let grouped = alike.flatMap { $0.map(\.id) }.filter { marks[$0] == nil }
        if !grouped.isEmpty { step("베스트 고르는 중", grouped.count) }
        for id in grouped {
            seen += 1
            while !(await breathe()) { if Task.isCancelled { return } }
            guard let asset = assets[id] else { continue }
            if let mark = await Task.detached(priority: .utility, operation: { autoreleasepool { Self.judge(asset) } }).value { marks[id] = mark }
        }
        working = false
        pause = nil
        while held, !groups.isEmpty, !Night.on {
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
        }
        // 기다리는 동안 지운 사진은 뺀다.
        let alive = Set(library.assets.keys)
        let graded = alike.map { group in
            // 또렷한 정도는 찍은 것마다 달라서 묶음 안에서 가장 또렷한 사진에 견준다.
            let top = group.compactMap { marks[$0.id]?.sharpness }.max() ?? 0
            return group.filter { alive.contains($0.id) }.map { photo -> Photo in
                var own = library.photo(photo.id) ?? photo
                own.quality = marks[photo.id] ?? Quality()
                own.quality.sharpness = own.quality.sharpness.map { top > 0 ? $0 / top : 0 }
                return own
            }
        }
        let chosen = Dictionary(groups.map { (Set($0.photos.map(\.id)), $0.bestID) }, uniquingKeysWith: { a, _ in a })
        groups = Twins.groups(same: same, alike: graded, photos: library.photos, pixels: pixels, kept: kept.map(Set.init)).map { group in
            // 사용자가 베스트를 바꿔 둔 묶음은 그대로 둔다.
            var group = group
            if let best = chosen[Set(group.photos.map(\.id))] { group.choose(best) }
            return group
        }
        ready = true
        save(library.access == .authorized ? alive : nil)
        changed()
    }

    private func step(_ words: String, _ all: Int) { doing = words; total = all; seen = 0; working = true }

    /// 쉬었다 가야 하면 잠깐 기다리고 false. 사용자가 창을 열고 기다리면 절전 모드여도, 다른 일이 있어도 찾는다.
    private func breathe() async -> Bool {
        let info = ProcessInfo.processInfo, hot = info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        let why = hot ? "아이폰이 뜨거워서 잠깐 쉬어요" : held ? nil : info.isLowPowerModeEnabled && !Night.on ? "저전력 모드라 쉬는 중이에요" : waits() ? "다른 일이 끝나면 찾아요" : nil
        if pause != why { pause = why }
        if why != nil || UIApplication.shared.applicationState != .active && !Night.on {
            try? await Task.sleep(for: .seconds(held ? 0.5 : 2))
            return false
        }
        guard !Hands.shared.busy else { try? await Task.sleep(for: .milliseconds(200)); return false }
        await Task.yield()
        return true
    }

    // MARK: 한 장 보기

    /// 바로 세워 `side`×`side` 칸의 밝기로.
    nonisolated private static func grays(_ picture: UIImage, _ side: Int) -> [UInt8]? {
        // 한 번에 확 줄이면 칸마다 점 몇 개만 보게 된다. 네 배로 먼저 그려 평균을 낸다.
        let wide = side * 4
        var fine = [UInt8](repeating: 0, count: wide * wide)
        let drawn = fine.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: wide, height: wide, bitsPerComponent: 8, bytesPerRow: wide,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: wide, height: wide))
            context.interpolationQuality = .high
            context.translateBy(x: 0, y: CGFloat(wide))
            context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context)
            picture.draw(in: CGRect(x: 0, y: 0, width: wide, height: wide))
            UIGraphicsPopContext()
            return true
        }
        guard drawn else { return nil }
        return (0..<side * side).map { at in
            let top = at / side * 4, left = at % side * 4
            var sum = 0
            for y in top..<top + 4 { for x in left..<left + 4 { sum += Int(fine[y * wide + x]) } }
            return UInt8(sum / 16)
        }
    }

    /// `side`×`side` 칸의 빨강, 초록, 파랑.
    nonisolated private static func colors(_ picture: UIImage, _ side: Int) -> [UInt8]? {
        let wide = side * 4
        var fine = [UInt8](repeating: 0, count: wide * wide * 4)
        let drawn = fine.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: wide, height: wide, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.translateBy(x: 0, y: CGFloat(wide))
            context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context)
            picture.draw(in: CGRect(x: 0, y: 0, width: wide, height: wide))
            UIGraphicsPopContext()
            return true
        }
        guard drawn else { return nil }
        return (0..<side * side * 3).map { at in
            let cell = at / 3, top = cell / side * 4, left = cell % side * 4
            var sum = 0
            for y in top..<top + 4 { for x in left..<left + 4 { sum += Int(fine[(y * wide + x) * 4 + at % 3]) } }
            return UInt8(sum / 16)
        }
    }

    nonisolated private static func small(_ asset: PHAsset) -> Look? {
        guard asset.pixelHeight > 0, let picture = Still.image(of: asset, side: 300), let cells = grays(picture, Look.side) else { return nil }
        return Look(cells: cells, aspect: Double(asset.pixelWidth) / Double(asset.pixelHeight))
    }

    /// 아이폰에 충분히 큰 사진이 없으면 nil.
    nonisolated private static func same(_ a: PHAsset, _ b: PHAsset) -> Bool? {
        func large(_ asset: PHAsset) -> (grays: [UInt8], colors: [UInt8])? {
            guard let picture = still(asset, 640), let cells = grays(picture, Twins.fine), let hues = colors(picture, Twins.hues) else { return nil }
            return (cells, hues)
        }
        guard let one = large(a), let two = large(b) else { return nil }
        return Twins.same(one.grays, two.grays) && !Twins.tinted(one.colors, two.colors)
    }

    /// 작은 것을 먼저 찾고, 모자라면 기기에 있는 원본에서 만든다. 내려받지 않는다.
    nonisolated private static func still(_ asset: PHAsset, _ side: CGFloat) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var picture: UIImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { image, _ in picture = image }
        let need = min(side * 0.8, CGFloat(max(asset.pixelWidth, asset.pixelHeight)) * 0.8)
        return picture.flatMap { max($0.size.width, $0.size.height) * $0.scale >= need ? $0 : nil }
    }

    /// 얼굴이 있으면 표정과 눈을, 없으면 전체 느낌과 또렷함을 본다. 잴 수 없는 것은 비워 둔다.
    nonisolated private static func judge(_ asset: PHAsset) -> Quality? {
        guard let found = still(asset, 1_000) ?? Still.image(of: asset, side: 1_000), let cells = grays(found, 256), let raw = upright(found) else { return nil }
        var quality = Quality(sharpness: sharpness(cells, 256))
        let handler = VNImageRequestHandler(cgImage: raw)
        let taste = VNCalculateImageAestheticsScoresRequest(), faces = VNDetectFaceCaptureQualityRequest(), marks = VNDetectFaceLandmarksRequest()
        #if targetEnvironment(simulator)
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) {
            for request in [taste, faces, marks] as [VNImageBasedRequest] { request.setComputeDevice(cpu, for: .main) }
        }
        #endif
        if Night.on { for request in [taste, faces, marks] as [VNRequest] { request.avoidGPU() } }
        // 하나가 안 되어도 나머지는 잰다.
        for request in [taste, faces, marks] as [VNRequest] { try? handler.perform([request]) }
        if let score = taste.results?.first?.overallScore { quality.overall = (Double(score) + 1) / 2 }
        // 뒤에 지나가는 작은 얼굴은 세지 않는다.
        func main(_ all: [VNFaceObservation]?) -> [VNFaceObservation] {
            let all = all ?? [], widest = all.map(\.boundingBox.width).max() ?? 0
            return all.filter { $0.boundingBox.width >= max(0.04, widest * 0.4) }
        }
        let clear = main(faces.results).compactMap { $0.faceCaptureQuality.map(Double.init) }
        if !clear.isEmpty { quality.face = clear.reduce(0, +) / Double(clear.count) }
        // 한 사람이라도 눈을 감으면 낮아진다.
        let open = main(marks.results).compactMap { face -> Double? in
            guard let marks = face.landmarks, let left = marks.leftEye, let right = marks.rightEye else { return nil }
            return (wide(left, face, raw) + wide(right, face, raw)) / 2
        }
        if quality.face != nil { quality.eyesOpen = open.min() }
        return quality
    }

    nonisolated private static func upright(_ picture: UIImage) -> CGImage? {
        guard picture.imageOrientation != .up else { return picture.cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: picture.size.width * picture.scale, height: picture.size.height * picture.scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    /// 눈의 높이를 너비로 나눈 값을 0...1로. 감으면 0.1쯤, 뜨면 0.3쯤이다.
    nonisolated private static func wide(_ eye: VNFaceLandmarkRegion2D, _ face: VNFaceObservation, _ picture: CGImage) -> Double {
        let points = eye.pointsInImage(imageSize: CGSize(width: picture.width, height: picture.height))
        guard let first = points.first, let far = points.max(by: { hypot($0.x - first.x, $0.y - first.y) < hypot($1.x - first.x, $1.y - first.y) }) else { return 0 }
        // 얼굴이 기울어져 있어도 맞게, 눈 양 끝을 잇는 선에서 잰다.
        let long = hypot(far.x - first.x, far.y - first.y)
        guard long > 0 else { return 0 }
        let off = points.map { ((far.x - first.x) * ($0.y - first.y) - (far.y - first.y) * ($0.x - first.x)) / long }
        let tall = (off.max() ?? 0) - (off.min() ?? 0)
        return min(1, max(0, (Double(tall / long) - 0.1) / 0.2))
    }

    /// 이웃 칸과 얼마나 뚜렷하게 다른지.
    nonisolated private static func sharpness(_ v: [UInt8], _ side: Int) -> Double {
        var sum = 0.0
        for y in 1..<side - 1 {
            for x in 1..<side - 1 {
                let i = y * side + x
                let edge = Double(v[i]) * 4 - Double(v[i - 1]) - Double(v[i + 1]) - Double(v[i - side]) - Double(v[i + side])
                sum += edge * edge
            }
        }
        return sum / Double((side - 2) * (side - 2))
    }
}

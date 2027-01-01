import Photos
import SwiftUI
import TidyKit

/// 원본이 이 아이폰에 있는지, 아이클라우드에만 있는지 뒤에서 천천히 알아본다.
/// 아이폰에는 이것을 바로 묻는 방법이 없다. 인터넷을 막은 채 원본을 달라고 해서, 첫 조각이 오면 있는 것이고
/// 인터넷이 필요하다고 하면 없는 것이다. 첫 조각에서 멈추므로 원본을 다 읽거나 내려받지 않는다.
@MainActor @Observable
final class Whereabouts {
    private struct Record: Codable { var here: [PhotoID: Int64] = [:]; var whole: Date? }

    /// 한 번이라도 끝까지 알아봤는지. 그 전에는 나눈 용량을 보여 주지 않는다.
    private(set) var known = false
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored private var record = Record()
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// 이번에 알아내지 못한 것. 앱을 다시 켜면 또 해 본다.
    @ObservationIgnored private var lost = Set<PhotoID>()

    /// 사진마다 이 아이폰이 갖고 있는 양. 알아보지 못했으면 없다.
    var here: [PhotoID: Int64] { record.here }

    var busy: Bool { task != nil }

    /// 새 사진만 알아본다. 아이폰이 원본을 올리고 비우는 일이 뒤에서 일어나므로 하루가 지나면 전부 다시 본다.
    func look(at library: Library) {
        if !loaded {
            loaded = true
            record = Store.read(Record.self, "here") ?? Record()
            known = record.whole != nil
            if known { changed() }
        }
        guard task == nil, library.measured, !library.photos.isEmpty else { return }
        let stale = record.whole.map { Date().timeIntervalSince($0) > 86_400 } ?? false
        let todo = library.photos.map(\.id).filter { stale || record.here[$0] == nil && !lost.contains($0) }
        let assets = library.assets
        if stale || record.here.count > assets.count { record.here = record.here.filter { assets[$0.key] != nil } }
        guard !todo.isEmpty else { return }
        task = Task {
            var at = 0, saved = 0
            while at < todo.count {
                guard await rest() else { continue }
                let part = Array(todo[at..<min(at + 20, todo.count)])
                at += part.count
                let found = await Task.detached(priority: .utility) { () -> [PhotoID: Int64?] in
                    var found: [PhotoID: Int64?] = [:]
                    for id in part { if let asset = assets[id] { found[id] = await Self.bytes(of: asset) } }
                    return found
                }.value
                for (id, bytes) in found {
                    record.here[id] = bytes
                    if bytes == nil { lost.insert(id) } else { lost.remove(id) }
                }
                if at - saved >= 500 { saved = at; Store.write(record, "here") }
            }
            task = nil
            finish()
        }
    }

    private func finish() {
        // 다 본 날은 전부 다시 볼 때만 새로 적는다.
        if record.whole.map({ Date().timeIntervalSince($0) > 86_400 }) ?? true { record.whole = Date() }
        Store.write(record, "here")
        known = true
        changed()
    }

    private func rest() async -> Bool {
        let info = ProcessInfo.processInfo
        if !Night.on && (UIApplication.shared.applicationState != .active || info.isLowPowerModeEnabled) || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
            try? await Task.sleep(for: .seconds(3))
            return false
        }
        try? await Task.sleep(for: .milliseconds(80))
        return !Hands.shared.busy
    }

    /// 이 아이폰에 있는 파일만 더한 크기. 하나라도 알 수 없으면 nil.
    nonisolated private static func bytes(of asset: PHAsset) async -> Int64? {
        var sum: Int64 = 0
        for file in PHAssetResource.assetResources(for: asset) {
            guard let here = await isHere(file) else { return nil }
            if here { sum += (file.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0 }
        }
        return sum
    }

    nonisolated private static func isHere(_ file: PHAssetResource) async -> Bool? {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false
        var ticket: PHAssetResourceDataRequestID?
        let answer = await withCheckedContinuation { (next: CheckedContinuation<Bool?, Never>) in
            let once = Once(next)
            ticket = PHAssetResourceManager.default().requestData(for: file, options: options) { _ in
                once.answer(true)
            } completionHandler: { error in
                guard let error = error as NSError? else { return once.answer(true) }
                once.answer(error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.networkAccessRequired.rawValue ? false : nil)
            }
            // 대답이 오지 않는 파일 하나 때문에 멈추지 않게 한다.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 10) { once.answer(nil) }
        }
        if let ticket { PHAssetResourceManager.default().cancelDataRequest(ticket) }
        return answer
    }

    /// 여러 번 불려도 처음 대답만 전한다.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var next: CheckedContinuation<Bool?, Never>?
        init(_ next: CheckedContinuation<Bool?, Never>) { self.next = next }
        func answer(_ here: Bool?) {
            lock.lock()
            let waiting = next
            next = nil
            lock.unlock()
            waiting?.resume(returning: here)
        }
    }
}

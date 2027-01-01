import Photos
import SwiftUI
import TidyKit
import UIKit

/// 사진마다 별빛이 될 대표 색. 아주 작은 그림만 뒤에서 차례로 읽고, 한 번 읽은 색은 적어 둔다.
@MainActor @Observable
final class Tints {
    @ObservationIgnored private var colors: [PhotoID: UInt32] = Store.read([PhotoID: UInt32].self, "tints") ?? [:]
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var queue: [PhotoID] = []
    @ObservationIgnored private var assets: [PhotoID: PHAsset] = [:]
    /// 읽어 보았지만 색을 얻지 못한 사진. 아이클라우드에만 있는 사진이 그렇다. 다시 켤 때 또 해 본다.
    @ObservationIgnored private var blank = Set<PhotoID>()
    /// 지난번에도 읽지 못한 사진. 다시 해 보되, 켤 때마다 "읽는 중"을 띄우지는 않는다.
    @ObservationIgnored private var missed: Set<PhotoID> = Store.read(Set<PhotoID>.self, "tintless") ?? []
    /// 색이 새로 들어올 때마다 커진다.
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored var arrived: () -> Void = {}
    /// 한 묶음을 읽을 때마다, 그리고 다 읽었을 때.
    @ObservationIgnored var read: ([PhotoID]) -> Void = { _ in }
    @ObservationIgnored var finished: () -> Void = {}

    private(set) var done = 0
    private(set) var total = 0
    private(set) var working = false
    /// 처음 켰을 때처럼 읽을 것이 많은지. 몇 장 늘어난 정도로는 알리지 않는다.
    private(set) var many = false

    func color(_ id: PhotoID) -> UIColor? { colors[id].map { UIColor(hex: $0) } }

    func gather(_ photos: [Photo], _ assets: [PhotoID: PHAsset]) {
        self.assets = assets
        queue = photos.map(\.id).filter { colors[$0] == nil && !blank.contains($0) }
        total = photos.count
        done = total - queue.count
        guard !queue.isEmpty, work == nil else { return }
        many = queue.lazy.filter { !self.missed.contains($0) }.count > 200
        Trace.note("tints \(queue.count) of \(total)")
        working = true
        work = Task {
            while !queue.isEmpty {
                let ids = Array(queue.prefix(60)), part = ids.compactMap { id in self.assets[id].map { (id, $0) } }
                let found = await Task.detached(priority: .utility) { Self.read(part) }.value
                colors.merge(found) { $1 }
                blank.formUnion(ids.filter { found[$0] == nil })
                let seen = Set(ids)
                queue.removeAll(where: seen.contains)
                done = total - queue.count
                revision += 1
                arrived()
                read(ids)
            }
            Store.write(colors, "tints")
            missed = blank
            Store.write(blank, "tintless")
            Trace.note("tints done, blank \(blank.count)")
            work = nil
            working = false
            finished()
        }
    }

    /// 읽는 도중이면 지금까지 읽은 색을 적는다.
    func keep() { if work != nil, !colors.isEmpty { Store.write(colors, "tints") } }

    nonisolated private static func read(_ part: [(PhotoID, PHAsset)]) -> [PhotoID: UInt32] {
        var found: [PhotoID: UInt32] = [:]
        for (id, asset) in part {
            autoreleasepool {
                guard let color = Still.image(of: asset, side: 32, fill: true).flatMap(Thumbs.tint(of:)) else { return }
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                color.getRed(&r, green: &g, blue: &b, alpha: nil)
                func byte(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, v * 255))) }
                found[id] = byte(r) << 16 | byte(g) << 8 | byte(b)
            }
        }
        return found
    }
}

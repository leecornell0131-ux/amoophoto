import CoreLocation
import Photos
import SwiftUI
import TidyKit

/// 사진 보관함과 우리 폴더. 사진과 분석 결과는 이 기기 밖으로 나가지 않는다.
@MainActor @Observable
final class Library: NSObject {
    private(set) var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// 최신순.
    private(set) var photos: [Photo] = []
    private(set) var loaded = false
    /// 용량을 다 잰 뒤에 참이 된다.
    private(set) var measured = false
    private(set) var tree = FolderTree()
    /// 폴더나 사진이 바뀔 때마다 하나씩 커진다. 지도는 이것을 보고 다시 그린다.
    private(set) var revision = 0

    @ObservationIgnored private var index: [PhotoID: Int] = [:]
    @ObservationIgnored private(set) var assets: [PhotoID: PHAsset] = [:]
    @ObservationIgnored private var sizes: [PhotoID: Int64] = [:]
    @ObservationIgnored private var fetch: PHFetchResult<PHAsset>?
    @ObservationIgnored private var measuring: Task<Void, Never>?
    @ObservationIgnored private var watching = false

    var allowed: Bool { access == .authorized || access == .limited }

    func photo(_ id: PhotoID) -> Photo? { index[id].map { photos[$0] } }
    func photos(_ ids: [PhotoID]) -> [Photo] { ids.compactMap(photo) }
    func bytes(of ids: [PhotoID]) -> Int64 { ids.reduce(0) { $0 + (photo($1)?.bytes ?? 0) } }

    // MARK: 읽기

    func start() async {
        if access == .notDetermined { access = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard allowed else { return }
        if !watching {
            watching = true
            tree = Store.read(FolderTree.self, "folders") ?? FolderTree()
            sizes = Store.read([PhotoID: Int64].self, "sizes") ?? [:]
            PHPhotoLibrary.shared().register(self)
        }
        await reload()
    }

    func reload() async {
        let known = sizes
        let result = await Task.detached(priority: .userInitiated) { () -> (PHFetchResult<PHAsset>, [Photo], [PhotoID: PHAsset]) in
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let fetch = PHAsset.fetchAssets(with: options)
            var photos: [Photo] = [], assets: [PhotoID: PHAsset] = [:]
            photos.reserveCapacity(fetch.count)
            fetch.enumerateObjects { asset, _, _ in
                guard asset.mediaType == .image || asset.mediaType == .video else { return }
                let id = asset.localIdentifier
                assets[id] = asset
                photos.append(Photo(id: id, date: asset.creationDate ?? .distantPast, bytes: known[id] ?? 0,
                                    kind: Library.kind(of: asset), duration: asset.duration, isFavorite: asset.isFavorite,
                                    place: asset.location.map { GeoPoint($0.coordinate.latitude, $0.coordinate.longitude) }))
            }
            return (fetch, photos, assets)
        }.value
        fetch = result.0
        assets = result.2
        set(result.1)
        loaded = true
        if access == .authorized, !photos.isEmpty {
            let before = tree
            tree.forget(missingFrom: Set(assets.keys))
            if tree != before { save() }
        }
        revision += 1
        measure()
    }

    private func set(_ new: [Photo]) {
        photos = new
        index = Dictionary(new.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
    }

    nonisolated static func kind(of asset: PHAsset) -> MediaKind {
        if asset.mediaType == .video {
            // videoScreenRecording. 이름이 생긴 iOS 버전이 달라 값으로 확인한다.
            return asset.mediaSubtypes.contains(PHAssetMediaSubtype(rawValue: 1 << 19)) ? .screenRecording : .video
        }
        if asset.mediaSubtypes.contains(.photoScreenshot) { return .screenshot }
        return asset.mediaSubtypes.contains(.photoLive) ? .livePhoto : .photo
    }

    /// 파일 크기는 한 장씩 물어봐야 해서 뒤에서 재고, 잰 만큼 화면에 보탠다.
    private func measure() {
        measuring?.cancel()
        let missing = photos.map(\.id).filter { sizes[$0] == nil }
        let assets = self.assets
        measured = missing.isEmpty
        guard !missing.isEmpty else { return }
        measuring = Task {
            var at = 0
            while at < missing.count, !Task.isCancelled {
                let part = Array(missing[at..<min(at + 1_000, missing.count)])
                at += part.count
                let found = await Task.detached(priority: .utility) { () -> [PhotoID: Int64] in
                    var found: [PhotoID: Int64] = [:]
                    for id in part {
                        guard let asset = assets[id] else { continue }
                        found[id] = autoreleasepool {
                            PHAssetResource.assetResources(for: asset)
                                .reduce(Int64(0)) { $0 + (($1.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0) }
                        }
                    }
                    return found
                }.value
                guard !Task.isCancelled else { return }
                sizes.merge(found) { $1 }
                var next = photos
                for (id, bytes) in found { if let i = index[id] { next[i].bytes = bytes } }
                photos = next
                revision += 1
            }
            guard !Task.isCancelled else { return }
            measured = true
            Store.write(sizes, "sizes")
        }
    }

    // MARK: 폴더

    /// 폴더를 바꾸고 저장한다. 되돌릴 수 있게 바꾸기 전 값을 준다.
    @discardableResult
    func change(_ edit: (inout FolderTree) -> Void) -> FolderTree {
        let before = tree
        edit(&tree)
        if tree != before { save(); revision += 1 }
        return before
    }

    func restore(_ old: FolderTree) {
        tree = old
        save()
        revision += 1
    }

    private func save() { Store.write(tree, "folders") }

    // MARK: 사진 앱에 쓰기

    /// 아이폰이 확인창을 띄우고, 사용자가 허락해야 지워진다. 취소하면 false.
    func delete(_ ids: [PhotoID]) async -> Bool {
        let targets = ids.compactMap { assets[$0] }
        guard !targets.isEmpty else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(targets as NSArray) }
            return true
        } catch { return false }
    }

    func setFavorite(_ id: PhotoID, _ on: Bool) async {
        guard let asset = assets[id] else { return }
        try? await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).isFavorite = on }
    }

    /// 원본을 앨범에 연결만 한다. 복사본은 생기지 않는다. 같은 이름의 앨범이 있으면 거기에 더한다.
    func addToAlbum(named name: String, _ ids: [PhotoID]) async -> Bool {
        let targets = ids.compactMap { assets[$0] }
        guard !targets.isEmpty else { return false }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", name)
        let old = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = old.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                    ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                request.addAssets(targets as NSArray)
            }
            return true
        } catch { return false }
    }
}

extension Library: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ change: PHChange) {
        Task { @MainActor in
            guard let fetch, change.changeDetails(for: fetch) != nil else { return }
            await reload()
        }
    }
}

/// 앱 안에만 두는 작은 기록.
enum Store {
    private static func url(_ name: String) -> URL { URL.applicationSupportDirectory.appending(path: name + ".json") }

    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// 기록이 없거나, 있으면 읽을 수 있는지. 읽지 못하는데 빈 폴더로 알고 일하면 안 된다.
    static func readable(_ name: String) -> Bool {
        !FileManager.default.fileExists(atPath: url(name).path) || (try? Data(contentsOf: url(name))) != nil
    }

    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: url(name), options: .atomic)
    }
}

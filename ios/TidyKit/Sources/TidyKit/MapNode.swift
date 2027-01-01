import Foundation

public struct Box: Equatable, Sendable {
    public var x, y, w, h: Double
    public init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { self.x = x; self.y = y; self.w = w; self.h = h }
    public var midX: Double { x + w / 2 }
    public var midY: Double { y + h / 2 }
    public func contains(_ px: Double, _ py: Double) -> Bool { px >= x && px <= x + w && py >= y && py <= y + h }
}

/// 마인드맵의 한 칸. 폴더, 정리할 묶음, 용량 묶음이 모두 이 모양이다.
public final class MapNode {
    public enum Kind: Equatable, Sendable {
        case root
        case folder(FolderID)
        /// 하위 폴더가 있는 폴더에 바로 든 사진.
        case rest(FolderID)
        case loose
        /// 개월수나 장소로 나누어 본 묶음. 진짜 폴더가 아니다.
        case split(FolderID)
        /// 정리와 용량 화면의 묶음.
        case group(String)
        case single(PhotoID)
    }

    public let id: String
    public let name: String
    public let kind: Kind
    /// 최신 사진이 먼저다.
    public let photos: [PhotoID]
    public var kids: [MapNode]
    public let cover: PhotoID?
    /// 용량 화면에서는 크기로 노드와 선의 굵기를 정한다.
    public let bytes: Int64?
    public let caption: String?
    public let warns: Bool
    public let wantsSpot: Spot?
    /// 카드 위에 붙는 짧은 글자. "D+123".
    public let tag: String?

    public internal(set) weak var parent: MapNode?
    public internal(set) var box = Box(0, 0, 0, 0)
    public internal(set) var at = Spot(0.5, 0.5)
    public internal(set) var size = 1.0

    public init(id: String, name: String, kind: Kind, photos: [PhotoID], kids: [MapNode] = [], cover: PhotoID? = nil,
                bytes: Int64? = nil, caption: String? = nil, warns: Bool = false, spot: Spot? = nil, tag: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.photos = photos
        self.kids = kids
        self.cover = cover ?? photos.first
        self.bytes = bytes
        self.caption = caption
        self.warns = warns
        wantsSpot = spot
        self.tag = tag
    }

    public var folder: FolderID? { if case .folder(let id) = kind { return id } else { return nil } }

    /// 자기 자신을 포함해 위로 올라가며 처음 만나는 폴더.
    public var nearestFolder: FolderID? {
        var node: MapNode? = self
        while let n = node { if let id = n.folder { return id }; node = n.parent }
        return nil
    }

    public func find(_ id: String) -> MapNode? {
        if self.id == id { return self }
        for kid in kids { if let found = kid.find(id) { return found } }
        return nil
    }
}

public extension MapNode {
    /// 폴더 화면의 나무. `photos`는 최신순이어야 한다.
    static func home(_ tree: FolderTree, photos: [Photo], title: String, restName: String, looseName: String, now: Date = .now) -> MapNode {
        var parents: [FolderID: FolderID] = [:]
        for folder in tree.folders { parents[folder.id] = folder.parent }
        var homes: [PhotoID: [FolderID]] = [:]
        for folder in tree.folders { for id in folder.photos { homes[id, default: []].append(folder.id) } }

        var direct: [FolderID: [PhotoID]] = [:], all: [FolderID: [PhotoID]] = [:], loose: [PhotoID] = []
        for photo in photos {
            guard let own = homes[photo.id] else { loose.append(photo.id); continue }
            var above = Set<FolderID>()
            for id in own {
                direct[id, default: []].append(photo.id)
                var next: FolderID? = id
                while let folder = next, above.insert(folder).inserted { next = parents[folder] }
            }
            for id in above { all[id, default: []].append(photo.id) }
        }

        var children: [FolderID?: [Folder]] = [:]
        for folder in tree.folders { children[folder.parent, default: []].append(folder) }
        var full: [PhotoID: Photo] = [:]
        if tree.folders.contains(where: { $0.lens != nil }) { full = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

        func node(_ folder: Folder) -> MapNode {
            let splits = tree.splits(of: folder, (all[folder.id] ?? []).compactMap { full[$0] })
            if !splits.isEmpty {
                return MapNode(id: folder.id, name: folder.name, kind: .folder(folder.id), photos: all[folder.id] ?? [],
                               kids: splits.map { MapNode(id: folder.id + "~" + $0.name, name: $0.name, kind: .split(folder.id), photos: $0.photos.map(\.id)) },
                               cover: folder.cover.flatMap { cover in homes[cover] == nil ? nil : cover }, spot: folder.spot, tag: folder.days?.words(on: now))
            }
            var kids = (children[folder.id] ?? []).map(node)
            if !kids.isEmpty, let rest = direct[folder.id] {
                kids.append(MapNode(id: folder.id + "/", name: restName, kind: .rest(folder.id), photos: rest))
            }
            let own = all[folder.id] ?? []
            return MapNode(id: folder.id, name: folder.name, kind: .folder(folder.id), photos: own, kids: kids,
                           cover: folder.cover.flatMap { cover in homes[cover] == nil ? nil : cover }, spot: folder.spot, tag: folder.days?.words(on: now))
        }
        var kids = (children[nil] ?? []).map(node)
        if !loose.isEmpty { kids.append(MapNode(id: "loose", name: looseName, kind: .loose, photos: loose)) }
        return MapNode(id: "@home", name: title, kind: .root, photos: photos.map(\.id), kids: kids)
    }
}

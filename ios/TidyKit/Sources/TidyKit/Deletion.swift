import Foundation

/// 삭제 직전에 만드는 최종 목록. 실제 삭제는 이 값만 받는다.
public struct DeletionPlan: Equatable, Sendable {
    public let photos: [Photo]
    /// 묶음에서 전부 지워질 뻔해 남긴 사진.
    public let rescued: [Photo]
    public var count: Int { photos.count }
    public var bytes: Int64 { photos.totalBytes }

    /// 비슷한 사진 묶음마다 최소 한 장을 남긴다.
    /// `existing`은 지금 보관함에 있는 사진이다. 그사이 사라진 사진은 남은 한 장으로 치지 않는다.
    public init(selected: [Photo], groups: [SimilarGroup], existing: Set<PhotoID>) {
        var seen = Set<PhotoID>()
        let live = selected.filter { existing.contains($0.id) && seen.insert($0.id).inserted }
        var ids = Set(live.map(\.id))
        var saved: [Photo] = []
        for group in groups {
            let members = group.photos.filter { existing.contains($0.id) }
            guard !members.isEmpty, members.allSatisfy({ ids.contains($0.id) }) else { continue }
            let keep = members.first { $0.id == group.bestID } ?? BestPick.best(of: members)!
            ids.remove(keep.id)
            saved.append(keep)
        }
        photos = live.filter { ids.contains($0.id) }
        rescued = saved
    }
}

/// 밀어서 정리. 저장했다가 다시 열어도 이어진다.
public struct SwipeSession: Codable, Equatable, Sendable {
    public enum Choice: Codable, Equatable, Sendable {
        case delete, keep
        case folder(FolderID)
    }
    public struct Step: Codable, Equatable, Sendable {
        public let id: PhotoID
        public let choice: Choice
    }

    public private(set) var steps: [Step] = []
    public init() {}

    public mutating func choose(_ choice: Choice, for id: PhotoID) {
        steps.removeAll { $0.id == id }
        steps.append(Step(id: id, choice: choice))
    }

    /// 되돌린 동작을 돌려준다. 폴더에 넣은 동작이면 화면이 앨범에서 다시 뺀다.
    @discardableResult
    public mutating func undo() -> Step? { steps.popLast() }

    public var pendingDeletion: [PhotoID] { steps.filter { $0.choice == .delete }.map(\.id) }

    /// 아직 보지 않은 사진만 남긴다.
    public func remaining(in ids: [PhotoID]) -> [PhotoID] {
        let done = Set(steps.map(\.id))
        return ids.filter { !done.contains($0) }
    }

    /// 실제로 지워진 사진만 목록에서 뺀다. 확인창에서 취소하면 부르지 않는다.
    public mutating func finishDeletion(of ids: Set<PhotoID>) {
        steps.removeAll { $0.choice == .delete && ids.contains($0.id) }
    }
}

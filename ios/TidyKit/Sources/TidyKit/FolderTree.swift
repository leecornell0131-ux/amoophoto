import Foundation

/// 지도에서 사용자가 직접 정한 자리. 부모 폴더 화면을 0...1로 본 좌표다.
public struct Spot: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

public struct Folder: Codable, Equatable, Identifiable, Sendable {
    public var id: FolderID
    public var name: String
    public var parent: FolderID?
    /// 이 폴더에 바로 든 사진. 하위 폴더의 사진은 하위 폴더에만 있다.
    public var photos: Set<PhotoID> = []
    public var spot: Spot?
    public var cover: PhotoID?
    /// 나누어 보는 방식. 꺼도 생일은 남는다.
    public var lens: Lens?
    public var birthday: Date?
    public var days: Days?
    /// 첫 실행 설문에서 만든 폴더가 채워지는 방법.
    public var start: Start?
    /// 무슨 폴더인지 사용자가 알려 준 것. 앱의 짐작보다 먼저다.
    public var about: About?
    /// 사용자가 이 폴더는 배우지 말라고 했으면 참. 사진을 권하지도 않는다.
    public var resting: Bool?

    public init(id: FolderID = UUID().uuidString, name: String, parent: FolderID? = nil,
                photos: Set<PhotoID> = [], spot: Spot? = nil, cover: PhotoID? = nil) {
        self.id = id
        self.name = name
        self.parent = parent
        self.photos = photos
        self.spot = spot
        self.cover = cover
    }
}

/// 폴더와 폴더 안 폴더. 값 타입이라 되돌리기는 이전 값을 다시 넣으면 된다. 사진 원본은 건드리지 않는다.
public struct FolderTree: Codable, Equatable, Sendable {
    public private(set) var folders: [Folder] = []
    public var decisions = Decisions()
    public var places = PlaceNames()

    public init(folders: [Folder] = []) { self.folders = folders }

    /// 예전 판에서 저장한 것도 읽는다. 새 항목이 없으면 기본값으로 둔다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folders = try c.decode([Folder].self, forKey: .folders)
        decisions = try c.decodeIfPresent(Decisions.self, forKey: .decisions) ?? Decisions()
        places = try c.decodeIfPresent(PlaceNames.self, forKey: .places) ?? PlaceNames()
    }

    public subscript(id: FolderID) -> Folder? { folders.first { $0.id == id } }

    public func children(of id: FolderID?) -> [Folder] { folders.filter { $0.parent == id } }

    /// 자기 자신과 그 아래 모든 폴더.
    public func branch(_ id: FolderID) -> [FolderID] {
        var found = [id], next = 0
        while next < found.count {
            for child in children(of: found[next]) where !found.contains(child.id) { found.append(child.id) }
            next += 1
        }
        return found
    }

    /// 하위 폴더까지 합친 사진.
    public func allPhotos(in id: FolderID) -> Set<PhotoID> {
        branch(id).reduce(into: []) { $0.formUnion(self[$1]?.photos ?? []) }
    }

    /// 어느 폴더에든 들어 있는 사진.
    public var filed: Set<PhotoID> { folders.reduce(into: []) { $0.formUnion($1.photos) } }

    @discardableResult
    public mutating func create(_ name: String, in parent: FolderID? = nil, photos: Set<PhotoID> = [], spot: Spot? = nil) -> FolderID {
        let folder = Folder(name: name, parent: parent.flatMap { self[$0]?.id }, spot: spot)
        folders.append(folder)
        if let parent = folder.parent { edit(parent) { $0.lens = nil } }
        put(photos, in: folder.id)
        return folder.id
    }

    public mutating func rename(_ id: FolderID, to name: String) {
        edit(id) { $0.name = name; if $0.start != nil, $0.start?.way != .auto { $0.start?.ask = name + " 사진" } }
    }
    public mutating func setStart(_ start: Start?, of id: FolderID) { edit(id) { $0.start = start } }
    /// 모으는 것을 알려 주면 쉬던 폴더도 다시 권하고 배운다.
    public mutating func setAbout(_ about: About?, of id: FolderID) {
        edit(id) { $0.about = about; if let about, !about.topics.isEmpty || about.words != nil { $0.resting = nil } }
    }
    public mutating func setResting(_ on: Bool, of id: FolderID) { edit(id) { $0.resting = on ? true : nil } }
    public mutating func setCover(_ photo: PhotoID?, of id: FolderID) { edit(id) { $0.cover = photo } }
    public mutating func setSpot(_ spot: Spot?, of id: FolderID) { edit(id) { $0.spot = spot } }

    /// 나누어 보기를 켜거나 끈다. 폴더와 사진은 그대로다.
    public mutating func look(at id: FolderID, by lens: Lens?, birthday: Date? = nil) {
        edit(id) { $0.lens = lens; if let birthday { $0.birthday = birthday } }
    }

    /// 기념일을 넣는다. 다 비우면 기간별 나누기도 풀린다.
    public mutating func setDays(_ days: Days, of id: FolderID, splitting: Bool) {
        edit(id) {
            $0.days = days.isEmpty ? nil : days
            if splitting, !days.isEmpty { $0.lens = .days } else if $0.lens == .days { $0.lens = nil }
        }
    }

    /// 이 폴더에 걸린 기념일. 하위 폴더는 부모의 기념일을 따른다.
    public func days(for id: FolderID) -> Days? {
        var next: FolderID? = id, seen = Set<FolderID>()
        while let now = next, seen.insert(now).inserted, let folder = self[now] {
            if let days = folder.days { return days }
            next = folder.parent
        }
        return nil
    }

    public func splits(of folder: Folder, _ photos: [Photo], calendar: Calendar = .current) -> [Split] {
        switch folder.lens {
        case .age?: return folder.birthday.map { Split.byAge(photos, birthday: $0, calendar: calendar) } ?? []
        case .place?: return Split.byPlace(photos, book: .shared, names: places)
        case .days?: return folder.days.flatMap { $0.isEmpty ? nil : Split.byDays(photos, $0, calendar: calendar) } ?? []
        case nil: return []
        }
    }

    /// 직접 놓은 자리를 모두 지운다.
    public mutating func resetSpots() { for i in folders.indices { folders[i].spot = nil } }

    /// 자기 자신이나 자기 아래로는 옮길 수 없다.
    @discardableResult
    public mutating func move(_ id: FolderID, into parent: FolderID?, spot: Spot? = nil) -> Bool {
        guard self[id] != nil else { return false }
        if let parent { guard self[parent] != nil, !branch(id).contains(parent) else { return false } }
        edit(id) { $0.parent = parent; $0.spot = spot }
        if let parent { edit(parent) { $0.lens = nil } }
        return true
    }

    /// 사진을 넣는다. 사용자가 다시 넣은 것이므로 예전에 뺀 기록은 지운다.
    public mutating func put(_ photos: Set<PhotoID>, in id: FolderID) {
        edit(id) { $0.photos.formUnion(photos) }
        decisions.removed[id]?.subtract(photos)
    }

    /// 폴더와 하위 폴더에서 뺀다. 뺀 폴더에는 자동으로 다시 넣지 않는다.
    public mutating func take(_ photos: Set<PhotoID>, from id: FolderID) {
        for each in branch(id) {
            let out = photos.intersection(self[each]?.photos ?? [])
            guard !out.isEmpty else { continue }
            edit(each) { $0.photos.subtract(out) }
            decisions.removed[each, default: []].formUnion(out)
        }
    }

    /// `from`과 그 하위 폴더에서 빼서 `to`에 넣는다. 다른 폴더에도 든 사진은 거기에 그대로 있다.
    public mutating func shift(_ photos: Set<PhotoID>, from: FolderID, to: FolderID) {
        guard self[to] != nil else { return }
        let here = allPhotos(in: from).intersection(photos)
        take(photos, from: from)
        // 안쪽 폴더에 있던 사진도 바깥 폴더에서 "아니다"로 배운다. 안쪽으로 옮긴 것은 여전히 바깥 폴더의 사진이다.
        if !branch(from).contains(to) { decisions.removed[from, default: []].formUnion(here) }
        put(photos, in: to)
    }

    /// 폴더를 없앤다. 사진은 지우지 않고 정리 전으로 돌아간다.
    public mutating func remove(_ id: FolderID) {
        let gone = Set(branch(id))
        folders.removeAll { gone.contains($0.id) }
        gone.forEach { decisions.removed[$0] = nil }
    }

    /// `id`의 사진과 하위 폴더를 `other`로 옮기고 `id`를 없앤다.
    @discardableResult
    public mutating func merge(_ id: FolderID, into other: FolderID) -> Bool {
        guard id != other, let from = self[id], self[other] != nil, !branch(id).contains(other) else { return false }
        for child in children(of: id) { edit(child.id) { $0.parent = other; $0.spot = nil } }
        folders.removeAll { $0.id == id }
        decisions.removed[id] = nil
        put(from.photos, in: other)
        return true
    }

    /// 보관함에서 사라진 사진을 뺀다.
    public mutating func forget(missingFrom existing: Set<PhotoID>) {
        for i in folders.indices where !folders[i].photos.isSubset(of: existing) {
            folders[i].photos.formIntersection(existing)
        }
    }

    private mutating func edit(_ id: FolderID, _ change: (inout Folder) -> Void) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        change(&folders[i])
    }
}

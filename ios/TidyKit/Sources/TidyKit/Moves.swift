import Foundation

/// 사진 종류 하나. 새 폴더를 만들게 되면 이 이름을 쓴다.
public struct Topic: Equatable, Hashable, Sendable {
    public var group: String?
    public var name: String
    /// 화면 캡처처럼 무엇이 찍혔는지가 아니라 어떻게 생긴 파일인지로 나눈 종류.
    /// 캡처만 모은 폴더가 있어도 다른 캡처까지 거기 어울린다고 볼 수 없어서, 든 사진으로 폴더를 고르지 않는다.
    public var form: Bool
    /// 새 폴더를 권하려면 있어야 하는 장수.
    public var least: Int

    public init(group: String? = nil, name: String, form: Bool = false, least: Int = 5) {
        self.group = group; self.name = name; self.form = form; self.least = least
    }
}

/// 무슨 폴더인지 사용자가 알려 준 답.
public struct About: Codable, Equatable, Hashable, Sendable {
    /// 이 폴더에 모으는 종류. 여러 가지가 섞였거나 종류로 말할 수 없는 폴더면 비어 있다.
    public var topics: [String]
    /// 직접 적은 말.
    public var words: String?
    public init(topics: [String] = [], words: String? = nil) { self.topics = topics; self.words = words }
}

/// 무슨 폴더인지 물어볼 폴더와, 든 사진으로 짐작한 종류. 짐작이 안 되면 nil.
public struct Doubt: Equatable, Sendable {
    public var folder: FolderID
    public var guess: String?
    public init(folder: FolderID, guess: String? = nil) { self.folder = folder; self.guess = guess }
}

/// "이 사진들을 여기로 옮길까요?" 한 묶음. 사용자가 좋다고 하기 전에는 아무것도 옮기지 않는다.
public struct Move: Equatable, Identifiable, Sendable {
    /// 이미 있는 폴더. 없으면 새로 만든다.
    public var home: FolderID?
    public var group: String?
    public var name: String
    /// 최근 사진부터.
    public var photos: [PhotoID]
    /// 배운 폴더에서 찾은 것인지.
    public var learned = false
    public var id: String { home ?? "new/\(group ?? "")/\(name)" }

    public init(home: FolderID? = nil, group: String? = nil, name: String, photos: [PhotoID], learned: Bool = false) {
        self.home = home; self.group = group; self.name = name; self.photos = photos; self.learned = learned
    }
}

public extension FolderTree {
    /// 정리 전 사진을 어디에 넣으면 좋을지 묶는다.
    /// - Parameters:
    ///   - photos: 최근 것부터. 이미 정리한 사진도 넣는다.
    ///   - marks: 살펴본 사진의 종류. 살펴봤지만 어느 종류도 아니면 빈 문자열.
    func moves(_ topics: [Topic], photos: [PhotoID], marks: [PhotoID: String]) -> [Move] {
        let filed = filed, homes = homes(topics, marks: marks)
        var piles: [String: [PhotoID]] = [:]
        for id in photos where !filed.contains(id) { if let mark = marks[id], !mark.isEmpty { piles[mark, default: []].append(id) } }
        var moves: [Move] = []
        for topic in topics {
            guard var pile = piles[topic.name] else { continue }
            guard let home = homes[topic.name], let folder = self[home] else {
                if pile.count >= topic.least { moves.append(Move(group: topic.group, name: topic.name, photos: pile)) }
                continue
            }
            // 쉬는 폴더에는 권하지 않는다. 같은 주제의 새 폴더를 만들자고도 하지 않는다.
            if folder.resting == true { continue }
            // 사용자가 이 폴더에서 뺀 사진은 다시 권하지 않는다.
            let out = decisions.removed[home] ?? []
            pile.removeAll(where: out.contains)
            guard !pile.isEmpty else { continue }
            if let i = moves.firstIndex(where: { $0.home == home }) { moves[i].photos += pile } else { moves.append(Move(home: home, name: folder.name, photos: pile)) }
        }
        return moves.map { move in
            guard move.home != nil, move.photos.count > 1 else { return move }
            var move = move
            let own = Set(move.photos)
            move.photos = photos.filter(own.contains)
            return move
        }
    }

    /// 종류마다 이미 있는 폴더. 폴더 이름이 아니라 든 사진으로 고른다. 아기 사진이 모인 폴더는 이름이 Mina여도 아기 폴더다.
    func homes(_ topics: [Topic], marks: [PhotoID: String]) -> [String: FolderID] {
        let looks = looks(marks)
        var homes: [String: FolderID] = [:]
        for topic in topics {
            // 사용자가 알려 준 폴더가 가장 먼저다. 여러 개면 이 종류가 많은 쪽.
            let told = folders.filter { $0.about?.topics.contains(topic.name) == true }.max {
                (looks[$0.id]?.count[topic.name] ?? 0, -$0.about!.topics.count) < (looks[$1.id]?.count[topic.name] ?? 0, -$1.about!.topics.count)
            }
            if let told { homes[topic.name] = told.id; continue }
            // 설문에서 이 종류를 모으려고 만든 폴더. 좁은 폴더가 먼저다.
            let made = folders.filter { $0.start?.way == .auto && $0.start?.kinds.contains(topic.name) == true }.min { $0.start!.kinds.count < $1.start!.kinds.count }
            if let made { homes[topic.name] = made.id; continue }
            let named = folders.first { $0.about == nil && ($0.name == topic.name || topic.form && $0.name == topic.group && children(of: $0.id).isEmpty) }
            if let named { homes[topic.name] = named.id; continue }
            guard !topic.form else { continue }

            func share(_ id: FolderID) -> Double? {
                // 다른 폴더라고 알려 준 곳에는 짐작으로 넣지 않는다.
                guard self[id]?.about == nil, let look = looks[id], let count = look.count[topic.name], count >= 5 else { return nil }
                // 알아보지 못한 사진이 많아도, 알아본 것 대부분이 이 종류면 같은 주제로 본다.
                let all = Double(count) / Double(look.seen)
                return all >= 0.2 && Double(count) / Double(look.known) >= 0.6 ? all : nil
            }
            let fit = folders.compactMap { folder in share(folder.id).map { (id: folder.id, share: $0, count: looks[folder.id]!.count[topic.name]!, size: branch(folder.id).count) } }
            guard var best = fit.max(by: { ($0.share, $0.count, -$0.size) < ($1.share, $1.count, -$1.size) }) else { continue }
            // 똑같으면 더 안쪽 폴더가 이긴다. 같은 주제를 몇 개로 나눠 담은 폴더면 그 바깥 폴더에 넣는다.
            while let parent = self[best.id]?.parent, let out = fit.first(where: { $0.id == parent }), Double(best.count) < Double(out.count) * 0.8 { best = out }
            homes[topic.name] = best.id
        }
        return homes
    }

    /// 무슨 폴더인지 물어볼 만한 폴더. 짐작한 것을 큰 폴더부터 먼저 묻고, 짐작이 안 되는 것은 큰 폴더만 묻는다.
    /// 이름이 이미 종류와 같거나, 설문에서 만들었거나, 답을 들은 폴더는 묻지 않는다.
    func doubts(_ topics: [Topic], marks: [PhotoID: String], without seen: Set<FolderID> = []) -> [Doubt] {
        let names = Set(topics.flatMap { [$0.name, $0.group ?? $0.name] }), looks = looks(marks)
        var sure: [(Doubt, Int)] = [], vague: [(Doubt, Int)] = []
        for folder in folders where folder.about == nil && folder.start == nil && folder.resting != true && !seen.contains(folder.id) && !names.contains(folder.name) {
            guard let look = looks[folder.id], look.seen >= 5 else { continue }
            let size = allPhotos(in: folder.id).count
            let best = topics.filter { !$0.form }.compactMap { topic in look.count[topic.name].map { (name: topic.name, count: $0) } }.max { $0.count < $1.count }
            // 틀려도 한 번 누르면 바로잡히므로, 바로 넣자고 할 때보다 느슨하게 짐작한다.
            if let best, best.count >= 5, Double(best.count) >= Double(look.seen) * 0.1, Double(best.count) >= Double(look.known) * 0.5 { sure.append((Doubt(folder: folder.id, guess: best.name), size)) }
            else if size >= 20, children(of: folder.id).isEmpty { vague.append((Doubt(folder: folder.id), size)) }
        }
        return (sure.sorted { $0.1 > $1.1 } + vague.sorted { $0.1 > $1.1 }).map(\.0)
    }

    private struct Look { var count: [String: Int] = [:]; var seen = 0; var known = 0 }

    /// 폴더마다 살펴본 사진 가운데 종류별로 몇 장인지.
    private func looks(_ marks: [PhotoID: String]) -> [FolderID: Look] {
        Dictionary(uniqueKeysWithValues: folders.map { folder in
            var look = Look()
            for id in allPhotos(in: folder.id) {
                guard let mark = marks[id] else { continue }
                look.seen += 1
                if !mark.isEmpty { look.known += 1; look.count[mark, default: 0] += 1 }
            }
            return (folder.id, look)
        })
    }

    /// 배운 폴더에서 찾은 사진을 더한다. 배워서 찾은 것이 종류로 짐작한 것보다 먼저다.
    func joining(_ learned: [(folder: FolderID, photos: [PhotoID])], to moves: [Move]) -> [Move] {
        var moves = moves, taken = Set<PhotoID>()
        for find in learned {
            guard let folder = self[find.folder] else { continue }
            let own = find.photos.filter { taken.insert($0).inserted }, mine = Set(own)
            guard !own.isEmpty else { continue }
            for i in moves.indices { moves[i].photos.removeAll(where: mine.contains) }
            if let i = moves.firstIndex(where: { $0.home == find.folder }) { moves[i].photos = own + moves[i].photos; moves[i].learned = true }
            else { moves.insert(Move(home: find.folder, name: folder.name, photos: own, learned: true), at: 0) }
        }
        return moves.filter { !$0.photos.isEmpty }
    }

    /// 사용자가 좋다고 한 것만 넣는다. `off`는 묶음에서 뺀 사진이고, 그 폴더에는 다시 권하지 않는다.
    /// 묶음에 새 폴더가 하나뿐이면 겹치지 않고 바로 만든다.
    mutating func apply(_ moves: [Move], without off: Set<PhotoID> = []) {
        let fresh = moves.filter { $0.home == nil }
        for move in moves {
            let own = Set(move.photos).subtracting(off), no = Set(move.photos).intersection(off)
            guard !own.isEmpty || move.home != nil else { continue }
            var home = move.home
            if home == nil {
                var parent: FolderID?, name = move.name
                if let group = move.group {
                    let old = children(of: nil).first { $0.name == group }
                    if old == nil, fresh.filter({ $0.group == group }).count == 1 { if group == "스크린샷" { name = group } }
                    else { parent = old?.id ?? create(group) }
                }
                home = children(of: parent).first { $0.name == name }?.id ?? create(name, in: parent)
            }
            guard let home, self[home] != nil else { continue }
            put(own, in: home)
            if !no.isEmpty { decisions.removed[home, default: []].formUnion(no) }
        }
    }
}

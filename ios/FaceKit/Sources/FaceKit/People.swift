import Foundation

/// 같은 사람인지 정하는 기준값. 닮은 정도(likeness)로 본다.
public struct FaceLimits: Equatable, Sendable {
    /// 이 이상이면 폴더에 넣을 사진으로 미리 고른다.
    public var sure: Float
    /// 이 이상이면 "이 사람 맞아요?"라고 묻는다.
    public var ask: Float
    /// 폴더 안에서 같은 사람끼리 묶는 기준.
    public var group: Float
    public init(sure: Float, ask: Float, group: Float) { self.sure = sure; self.ask = ask; self.group = group }
}

/// 폴더에 여러 번 나온 한 사람.
public struct FolderPerson: Equatable, Identifiable, Sendable {
    public var id: FaceRef { cover }
    /// 다른 얼굴들과 가장 닮은 얼굴. 화면에 보여준다.
    public let cover: FaceRef
    public let faces: [FaceRef]
    public var photos: Set<String> { Set(faces.map(\.photo)) }
}

/// 폴더에 넣은 사진을 보고 "누구 폴더인지" 짐작한다.
public struct FolderGuess: Equatable, Sendable {
    /// 많이 나온 순서.
    public let people: [FolderPerson]
    /// 먼저 골라서 보여줄 사람. 두 명이면 "둘이 같이 나온 사진"을 뜻한다. 짐작하기 어려우면 비어 있다.
    public let picked: [FolderPerson]

    /// 이만큼은 나와야 우연이 아니라고 본다.
    public static let minimumPhotos = 3
    /// 묶는 계산은 얼굴 수의 세제곱에 비례해 늘어난다.
    static let mostFaces = 240

    public init(photos: [String], index: FaceIndex, limits: FaceLimits) {
        var refs: [FaceRef] = [], withFaces = 0
        for photo in photos {
            let own = (index.faces[photo] ?? []).indices.filter { index.faces[photo]![$0].clear }
            guard !own.isEmpty else { continue }
            guard refs.count + own.count <= Self.mostFaces else { break }
            withFaces += 1
            refs += own.map { FaceRef(photo: photo, index: $0) }
        }
        let found = Self.group(refs, prints: refs.map { index[$0]!.print }, limit: limits.group)
            .filter { $0.photos.count >= Self.minimumPhotos }
            .sorted { ($1.photos.count, $0.cover.photo) < ($0.photos.count, $1.cover.photo) }
        people = found

        let main = found.filter { $0.photos.count * 2 >= withFaces }
        if main.count >= 2 {
            let both = main[0].photos.intersection(main[1].photos).count
            picked = both >= Self.minimumPhotos && both * 2 >= withFaces ? Array(main.prefix(2)) : [main[0]]
        } else {
            picked = main
        }
    }

    /// 평균으로 가장 닮은 두 묶음을 차례로 합친다. 한 사진에 같이 나온 두 얼굴은 다른 사람이므로 합치지 않는다.
    private static func group(_ refs: [FaceRef], prints: [FacePrint], limit: Float) -> [FolderPerson] {
        let n = refs.count
        guard n > 0 else { return [] }
        let like = prints.map { a in prints.map { a.likeness($0) } }
        var sum = like, members = (0..<n).map { [$0] }, alive = Array(0..<n)
        var apart = refs.map { a in refs.map { a.photo == $0.photo } }
        while true {
            var best = (value: limit, i: -1, j: -1)
            for (at, i) in alive.enumerated() {
                for j in alive[(at + 1)...] where !apart[i][j] {
                    let mean = sum[i][j] / Float(members[i].count * members[j].count)
                    if mean >= best.value, best.i < 0 || mean > best.value { best = (mean, i, j) }
                }
            }
            guard best.i >= 0 else { break }
            let (i, j) = (best.i, best.j)
            members[i] += members[j]
            alive.removeAll { $0 == j }
            for k in alive where k != i {
                sum[i][k] += sum[j][k]; sum[k][i] = sum[i][k]
                if apart[j][k] { apart[i][k] = true; apart[k][i] = true }
            }
        }
        return alive.map { i in
            let own = members[i]
            let cover = own.max { a, b in own.reduce(0) { $0 + like[a][$1] } < own.reduce(0) { $0 + like[b][$1] } }!
            return FolderPerson(cover: refs[cover], faces: own.sorted().map { refs[$0] })
        }
    }
}

/// 사용자가 확인한 폴더의 얼굴. 두 명이면 두 사람이 한 사진에 같이 나와야 한다.
public struct FaceRule: Codable, Equatable, Sendable {
    public struct Person: Codable, Equatable, Sendable {
        public var cover: FaceRef
        public var examples: [FacePrint]
        /// "이 사람 아니에요"라고 한 얼굴.
        public var rejected: [FacePrint] = []
    }
    public var people: [Person]

    /// 예시를 끝없이 늘리지 않는다. 오래된 모습과 요즘 모습이 고르게 남도록 건너뛰며 고른다.
    static let mostExamples = 60

    public init?(_ picked: [FolderPerson], index: FaceIndex) {
        guard !picked.isEmpty else { return nil }
        people = picked.map { person in
            Person(cover: person.cover, examples: Self.spread(person.faces.compactMap { index[$0]?.print }))
        }
    }

    static func spread(_ prints: [FacePrint]) -> [FacePrint] {
        guard prints.count > mostExamples else { return prints }
        return (0..<mostExamples).map { prints[$0 * prints.count / mostExamples] }
    }

    /// 확인하는 질문에 "맞아요/아니에요"로 답하면 다음 찾기에 반영한다.
    public mutating func learn(_ suggestion: FaceSuggestion, right: Bool, index: FaceIndex) {
        for (i, ref) in suggestion.faces.enumerated() where people.indices.contains(i) {
            guard let print = index[ref]?.print else { continue }
            if right {
                people[i].rejected.removeAll { $0 == print }
                if !people[i].examples.contains(print) { people[i].examples = Self.spread(people[i].examples + [print]) }
            } else if suggestion.faces.count == 1 || i == suggestion.weakest {
                // 둘 중 한 명만 틀렸을 수 있어, 가장 덜 닮은 얼굴만 틀린 것으로 본다.
                people[i].examples.removeAll { $0 == print }
                if !people[i].rejected.contains(print) { people[i].rejected.append(print) }
            }
        }
    }
}

/// 폴더에 넣자고 권하는 사진 한 장.
public struct FaceSuggestion: Equatable, Identifiable, Sendable {
    public var id: String { photo }
    public let photo: String
    /// 규칙의 사람 순서대로, 그 사람이라고 본 얼굴.
    public let faces: [FaceRef]
    /// 가장 덜 닮은 사람의 닮은 정도.
    public let likeness: Float
    public let weakest: Int
    public let sure: Bool
}

public extension FaceRule {
    /// 살펴본 사진에서 규칙에 맞는 것을 찾는다. 확실한 것부터, 그 안에서는 많이 닮은 순서.
    func search(_ index: FaceIndex, without: Set<String> = [], limits: FaceLimits) -> [FaceSuggestion] {
        index.faces.compactMap { photo, faces in without.contains(photo) ? nil : match(photo, faces, limits) }
            .sorted { a, b in
                if a.sure != b.sure { return a.sure }
                return a.likeness != b.likeness ? a.likeness > b.likeness : a.photo < b.photo
            }
    }

    internal func match(_ photo: String, _ faces: [FoundFace], _ limits: FaceLimits) -> FaceSuggestion? {
        guard faces.count >= people.count else { return nil }
        let table = people.map { person in faces.map { person.likeness($0.print) } }
        guard let best = Self.assign(table), best.low >= limits.ask else { return nil }
        let clear = best.faces.allSatisfy { faces[$0].clear }
        return FaceSuggestion(photo: photo, faces: best.faces.map { FaceRef(photo: photo, index: $0) }, likeness: best.low,
                              weakest: best.weakest, sure: clear && best.low >= limits.sure)
    }

    /// 한 얼굴을 두 사람으로 세지 않으면서, 가장 덜 닮은 사람의 값이 가장 커지게 짝짓는다.
    private static func assign(_ table: [[Float]]) -> (faces: [Int], low: Float, weakest: Int)? {
        var best: (faces: [Int], low: Float, weakest: Int)?
        func go(_ row: Int, _ used: [Int], _ low: Float, _ weakest: Int) {
            if let best, low <= best.low { return }
            guard row < table.count else { best = (used, low, weakest); return }
            for face in table[row].indices where !used.contains(face) {
                let value = table[row][face]
                if value < low { go(row + 1, used + [face], value, row) } else { go(row + 1, used + [face], low, weakest) }
            }
        }
        go(0, [], .infinity, 0)
        return best
    }
}

extension FaceRule.Person {
    /// 가장 닮은 예시 셋의 평균. 한 장만 우연히 닮은 경우를 거른다. 틀렸다고 한 얼굴에 더 가까우면 -1.
    func likeness(_ print: FacePrint) -> Float {
        let near = examples.map { $0.likeness(print) }.sorted(by: >).prefix(3)
        guard let first = near.first else { return -1 }
        if let wrong = rejected.map({ $0.likeness(print) }).max(), wrong >= first { return -1 }
        return near.reduce(0, +) / Float(near.count)
    }
}

import Foundation

/// 사진 한 장을 32×32 칸의 밝기로 줄인 것. 구도가 얼마나 같은지 볼 때 쓴다.
public struct Look: Codable, Equatable, Sendable {
    public static let side = 32
    public let cells: Data
    /// 가로 나누기 세로.
    public let aspect: Float

    public init?(cells: [UInt8], aspect: Double) {
        guard cells.count == Self.side * Self.side, aspect.isFinite, aspect > 0 else { return nil }
        self.cells = Data(cells)
        self.aspect = Float(aspect)
    }

    /// 휴대폰 화면처럼 길쭉하면 다른 폰에서 옮겨 온 화면 캡처이거나 파노라마다.
    var slim: Bool { max(aspect, 1 / aspect) > 1.9 }
    func shaped(like other: Look, within part: Float) -> Bool { abs(log(aspect / other.aspect)) < part }
}

/// 똑같은 사진과 비슷한 사진을 찾는다. 기준값은 실제 폰 사진 1,011장으로 정했다(docs/TWINS.md).
/// 헷갈리면 묶지 않는다. 잘못 묶으면 사진을 잃고, 못 묶으면 자리만 조금 더 차지한다.
public enum Twins {
    /// 비슷한 사진은 이 안에 이어 찍은 것만 묶는다(초).
    static let window: TimeInterval = 90
    /// 사진 AI가 보기에 적어도 이만큼 닮아야 하고, 구도까지 더한 점수가 `enough`를 넘어야 한다.
    static let least: Float = 0.93
    static let weight: Float = 0.15
    static let enough: Float = 1.035
    /// 이보다 구도가 다르면 AI 점수가 1이어도 기준을 넘지 못하므로 AI로 읽지 않는다.
    static let hopeless = (enough - 1) / weight
    /// 똑같은 사진일 수 있는 짝. 마지막 판단은 크게 본 뒤 `same`이 한다.
    static let close: Float = 0.97
    /// 크게 보았을 때 가장 다른 칸의 밝기 차이(0...255). 줄여 다시 저장한 사본은 18까지, 다른 사진은 27부터였다.
    static let limit: Float = 20
    public static let fine = 128

    // MARK: 비슷한 사진

    /// 비슷한지 따져 볼 사진. 화면 캡처는 기록이라서 숫자 하나만 달라도 다른 사진이다.
    private static func shots(_ photos: [Photo], _ looks: [PhotoID: Look]) -> [(photo: Photo, look: Look, cells: [Float])] {
        photos.filter { $0.kind == .photo || $0.kind == .livePhoto }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .compactMap { photo in looks[photo.id].flatMap { $0.slim ? nil : (photo, $0, $0.cells.map(Float.init)) } }
    }

    /// 사진 AI로 읽어 볼 사진. 이어 찍었고 구도가 어느 정도 같은 것만이라 보관함의 일부다.
    public static func candidates(_ photos: [Photo], _ looks: [PhotoID: Look]) -> [PhotoID] {
        let all = shots(photos, looks)
        var found = Set<PhotoID>()
        for i in all.indices {
            var j = i + 1
            while j < all.count, all[j].photo.date.timeIntervalSince(all[i].photo.date) <= window {
                if !(found.contains(all[i].photo.id) && found.contains(all[j].photo.id)), all[i].look.shaped(like: all[j].look, within: 0.1),
                   drift(all[i].cells, all[j].cells) >= hopeless { found.insert(all[i].photo.id); found.insert(all[j].photo.id) }
                j += 1
            }
        }
        return all.map(\.photo.id).filter(found.contains)
    }

    /// 이어 찍은 비슷한 사진. 묶음의 모든 사진과 닮아야 들어가므로, 조금씩 달라진 사진이 줄줄이 딸려 오지 않는다.
    public static func alike(_ photos: [Photo], _ looks: [PhotoID: Look], _ prints: PhotoPrints) -> [[Photo]] {
        let all = shots(photos, looks).filter { prints.has($0.photo.id) }
        var open: [[Int]] = [], done: [[Int]] = []
        for i in all.indices {
            let now = all[i].photo.date
            done += open.filter { now.timeIntervalSince(all[$0.last!].photo.date) > window }
            open.removeAll { now.timeIntervalSince(all[$0.last!].photo.date) > window }
            var best: (at: Int, score: Float)?
            for (at, group) in open.enumerated() {
                var sum: Float = 0, fits = true
                for j in group {
                    guard let score = score(all[i], all[j], prints) else { fits = false; break }
                    sum += score
                }
                let mean = sum / Float(group.count)
                if fits, mean > best?.score ?? 0 { best = (at, mean) }
            }
            if let best { open[best.at].append(i) } else { open.append([i]) }
        }
        return (done + open).filter { $0.count > 1 }.map { $0.map { all[$0].photo } }
    }

    private static func score(_ a: (photo: Photo, look: Look, cells: [Float]), _ b: (photo: Photo, look: Look, cells: [Float]), _ prints: PhotoPrints) -> Float? {
        guard a.look.shaped(like: b.look, within: 0.1), let mind = prints.likeness(a.photo.id, b.photo.id), mind >= least else { return nil }
        let score = mind + weight * drift(a.cells, b.cells)
        return score >= enough ? score : nil
    }

    /// 조금 움직여 겹쳤을 때 구도가 가장 같은 정도(-1...1). 손으로 이어 찍으면 몇 칸씩 밀린다.
    static func drift(_ a: [Float], _ b: [Float], reach: Int = 4) -> Float {
        let side = Look.side
        var best: Float = -1
        a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b in
                for dy in -reach...reach {
                    for dx in -reach...reach {
                        let wide = side - abs(dx), count = Float(wide * (side - abs(dy)))
                        var x: Float = 0, y: Float = 0, xx: Float = 0, yy: Float = 0, xy: Float = 0
                        for row in 0..<(side - abs(dy)) {
                            let p = (row + max(0, dy)) * side + max(0, dx), q = (row + max(0, -dy)) * side + max(0, -dx)
                            for i in 0..<wide {
                                let u = a[p + i] - 128, v = b[q + i] - 128
                                x += u; y += v; xx += u * u; yy += v * v; xy += u * v
                            }
                        }
                        let top = xy - x * y / count, low = max(0, xx - x * x / count) * max(0, yy - y * y / count)
                        best = max(best, top / (low.squareRoot() + 1))
                    }
                }
            }
        }
        return best
    }

    // MARK: 똑같은 사진

    /// 언제 저장했든 똑같아 보이는 짝. 사진이 수천 장이어도 빨리 끝나게 아주 작게 줄인 것부터 견준다.
    /// 몇 초 사이에 이어 찍은 사진은 아무리 닮아도 사본이 아니다. 작은 얼굴의 눈만 다를 수 있어 비슷한 사진으로만 다룬다.
    public static func twins(_ photos: [Photo], _ looks: [PhotoID: Look]) -> [(PhotoID, PhotoID)] {
        let all = photos.filter { !$0.kind.isVideo }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            .compactMap { photo in looks[photo.id].map { (id: photo.id, date: photo.date, look: $0) } }
            .sorted { $0.look.aspect < $1.look.aspect }
        // 밝기가 거의 고른 사진(까만 화면 등)은 모두 서로 같아 보여서 뺀다.
        let kept = all.compactMap { one -> (id: PhotoID, date: Date, look: Look, tiny: [Float], whole: [Float])? in
            let whole = one.look.cells.map(Float.init)
            guard spread(whole) > 8, let full = even(whole), let tiny = even(shrink(whole)) else { return nil }
            return (one.id, one.date, one.look, tiny, full)
        }
        var found: [(PhotoID, PhotoID)] = []
        for i in kept.indices {
            var j = i + 1
            while j < kept.count, kept[i].look.shaped(like: kept[j].look, within: 0.02) {
                let apart = abs(kept[i].date.timeIntervalSince(kept[j].date))
                if apart == 0 || apart > window, Lesson.dot(kept[i].tiny, kept[j].tiny) > 0.96, Lesson.dot(kept[i].whole, kept[j].whole) > close { found.append((kept[i].id, kept[j].id)) }
                j += 1
            }
        }
        return found
    }

    /// 128×128로 크게 본 두 사진이 정말 같은지. 글자 한 줄만 달라도 그 칸에서 걸린다.
    public static func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == fine * fine, a.count == b.count else { return false }
        let shift = a.reduce(Float(0)) { $0 + Float($1) } / Float(a.count) - b.reduce(Float(0)) { $0 + Float($1) } / Float(b.count)
        for top in stride(from: 0, to: fine, by: 4) {
            for left in stride(from: 0, to: fine, by: 4) {
                var sum: Float = 0
                for y in top..<top + 4 { for x in left..<left + 4 { sum += abs(Float(a[y * fine + x]) - Float(b[y * fine + x]) - shift) } }
                if sum / 16 > limit { return false }
            }
        }
        return true
    }

    /// 색을 견줄 때 한 변의 칸 수.
    public static let hues = 32

    /// 색까지 같은지. 흑백이나 필터로 바꾼 사진은 사본이 아니다. `a`, `b`는 빨강, 초록, 파랑이 차례로 든 32×32 칸.
    /// 다시 저장한 사본은 평균 차이가 2.6까지, 옅은 색을 입힌 것은 10부터였다.
    public static func tinted(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == hues * hues * 3, a.count == b.count else { return true }
        var sum = 0
        for i in stride(from: 0, to: a.count, by: 3) {
            let one = (Int(a[i]), Int(a[i + 1]), Int(a[i + 2])), two = (Int(b[i]), Int(b[i + 1]), Int(b[i + 2]))
            sum += abs((one.0 - one.1) - (two.0 - two.1)) + abs((one.2 - one.1) - (two.2 - two.1))
        }
        return Double(sum) / Double(hues * hues * 2) > 4
    }

    /// 확인된 짝을 이어 묶음으로 만든다.
    public static func joined(_ pairs: [(PhotoID, PhotoID)]) -> [Set<PhotoID>] {
        var groups: [Set<PhotoID>] = []
        for (a, b) in pairs {
            let touching = groups.filter { $0.contains(a) || $0.contains(b) }
            groups.removeAll { $0.contains(a) || $0.contains(b) }
            groups.append(touching.reduce([a, b]) { $0.union($1) })
        }
        return groups
    }

    private static func spread(_ v: [Float]) -> Float {
        let mean = v.reduce(0, +) / Float(v.count)
        return (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(v.count)).squareRoot()
    }
    private static func even(_ v: [Float]) -> [Float]? {
        let mean = v.reduce(0, +) / Float(v.count), unit = Lesson.unit(v.map { $0 - mean })
        return unit.contains { $0 != 0 } ? unit : nil
    }
    private static func shrink(_ v: [Float]) -> [Float] {
        (0..<64).map { at in
            var sum: Float = 0
            for y in 0..<4 { for x in 0..<4 { sum += v[(at / 8 * 4 + y) * Look.side + at % 8 * 4 + x] } }
            return sum / 16
        }
    }

    // MARK: 묶음

    public enum Order: String, CaseIterable, Sendable { case most, recent }

    /// 장수가 많은 묶음부터, 또는 최근에 찍은 묶음부터. 장수가 같으면 최근 것이 먼저다.
    /// 날짜는 화면에 적는 첫 사진의 날짜로 본다. 나중에 다시 저장한 사본의 날짜로 보면 적힌 날짜와 순서가 어긋난다.
    public static func sorted(_ groups: [SimilarGroup], by order: Order) -> [SimilarGroup] {
        let keyed = groups.map { (group: $0, count: order == .most ? $0.photos.count : 0, date: $0.photos[0].date) }
        return keyed.sorted { ($0.count, $0.date, $0.group.id) > ($1.count, $1.date, $1.group.id) }.map(\.group)
    }

    /// 화면에 보여 줄 묶음. 똑같은 사진이 먼저고, 비슷한 사진은 최근 것부터다. 한 사진은 한 묶음에만 든다.
    /// `pixels`는 사진의 화소 수, `kept`는 사용자가 모두 남기기로 한 묶음이다.
    public static func groups(same: [Set<PhotoID>], alike: [[Photo]], photos: [Photo], pixels: [PhotoID: Int], kept: [Set<PhotoID>] = []) -> [SimilarGroup] {
        func settled(_ group: [Photo]) -> Bool { kept.contains { $0.isSuperset(of: group.map(\.id)) } }
        var taken = Set<PhotoID>()
        let exact = same.compactMap { ids -> SimilarGroup? in
            let own = photos.filter { ids.contains($0.id) }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            guard !settled(own), let group = SimilarGroup(copies: own, pixels: pixels) else { return nil }
            taken.formUnion(own.map(\.id))
            return group
        }
        let near = alike.compactMap { own -> SimilarGroup? in settled(own) ? nil : SimilarGroup(photos: own.filter { !taken.contains($0.id) }) }
        return exact.sorted { $0.photos[0].date > $1.photos[0].date } + near.sorted { $0.photos[0].date > $1.photos[0].date }
    }
}

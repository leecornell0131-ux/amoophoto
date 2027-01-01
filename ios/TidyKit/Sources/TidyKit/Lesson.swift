import Foundation

/// 폴더에 넣은 예시로 배운 것. 예시들의 가운데를 찾고, 뺀 사진에서는 멀어진다.
/// 기준값은 실제 폰 사진 854장으로 정했다(docs/LEARNING.md).
public struct Lesson: Sendable {
    /// 이만큼 모이면 학습시킬 수 있다.
    public static let minimum = 10
    /// 읽은 예시가 이보다 적으면 배우지 않는다.
    static let least = 3
    /// 이보다 닮으면 미리 골라 두고, `ask`보다 닮으면 묻는다. 1이면 예시들끼리 닮은 만큼 닮았다는 뜻이다.
    static let sure: Float = 0.9
    static let ask: Float = 0.65
    /// 여러 가지가 섞인 폴더는 예시끼리도 덜 닮아서, 기준이 이 밑으로 느슨해지지 않게 한다.
    static let floor: Float = 0.5
    /// 예시끼리 닮은 정도가 보관함의 아무 사진보다 이만큼도 높지 않으면 배울 것이 없는 폴더로 본다.
    static let loose: Float = 0.15
    /// 뺀 사진에서 멀어지는 정도. 한두 장 뺀 것으로 폴더의 뜻이 확 바뀌지 않게, 여덟 장이 될 때까지 조금씩 커진다.
    static let push: Float = 0.4
    static let fullPush = 8

    public struct Pick: Equatable, Sendable, Identifiable {
        public let id: PhotoID
        public let score: Float
        public var sure: Bool { score >= Lesson.sure }
    }

    let aim: [Float]
    let mean: [Float]
    let base: Float
    let span: Float
    /// 예시끼리 얼마나 모여 있는지. 아무 사진이나 섞으면 0에 가깝고, 한 가지만 모으면 0.5쯤 된다.
    public let focus: Float
    /// 사진이 너무 제각각이라 닮은 것을 찾아도 맞지 않는다.
    public var scattered: Bool { focus < Self.loose }
    private let known: Set<PhotoID>
    /// 배운 뜻에 가까운 예시부터. 무엇을 배웠는지 보여 줄 때 쓴다. 같은 날 사진만 늘어서지 않게 날마다 하나씩 먼저 고른다.
    public let typical: [PhotoID]

    /// `day`는 찍은 날. 하루에 몰아 찍은 비슷한 사진이 폴더의 뜻을 차지하지 않게, 날마다 같은 무게로 배운다.
    public init?(examples: [PhotoID], rejected: [PhotoID], prints: PhotoPrints, day: (PhotoID) -> Int) {
        let good = examples.compactMap { id in prints.row(id).map { (id, $0) } }
        guard good.count >= Self.least else { return nil }
        let mean = prints.mean
        func centered(_ row: Int) -> [Float] { Self.unit(zip(prints.values(row), mean).map { $0 - $1 }) }
        let vectors = good.map { centered($0.1) }, days = good.map { day($0.0) }
        let size = prints.size
        let bad = rejected.compactMap { prints.row($0) }.map(centered)
        let away = Self.average(bad, size), push = Self.push * Float(min(bad.count, Self.fullPush)) / Float(Self.fullPush)
        func lean(_ v: [Float]) -> [Float] { away.map { away in zip(v, away).map { $0 - push * $1 } } ?? v }

        var piles: [Int: (sum: [Float], count: Int)] = [:]
        for (vector, day) in zip(vectors, days) {
            var pile = piles[day] ?? ([Float](repeating: 0, count: size), 0)
            for i in 0..<size { pile.sum[i] += vector[i] }
            pile.count += 1
            piles[day] = pile
        }
        var total = [Float](repeating: 0, count: size)
        for pile in piles.values { for i in 0..<size { total[i] += pile.sum[i] / Float(pile.count) } }
        let aim = Self.unit(lean(total.map { $0 / Float(piles.count) }))
        guard aim.contains(where: { $0 != 0 }) else { return nil }

        // 예시 하나를 빼고 배운 뒤 그 예시를 얼마나 알아보는지. 같은 날 사진은 너무 쉬워서 함께 뺀다.
        let own = zip(vectors, days).map { vector, day -> Float in
            let pile = piles[day]!
            var rest = total
            let others = good.count - pile.count
            if others >= 3 {
                for i in 0..<size { rest[i] = (rest[i] - pile.sum[i] / Float(pile.count)) / Float(piles.count - 1) }
            } else if pile.count > 1 {
                for i in 0..<size { rest[i] = (rest[i] - pile.sum[i] / Float(pile.count) + (pile.sum[i] - vector[i]) / Float(pile.count - 1)) / Float(piles.count) }
            } else {
                for i in 0..<size { rest[i] = (rest[i] - vector[i]) / Float(max(1, piles.count - 1)) }
            }
            return Self.dot(vector, Self.unit(lean(rest)))
        }
        self.aim = aim
        self.mean = mean
        known = Set(examples).union(rejected)
        let near = zip(good, zip(vectors, days)).map { (id: $0.0, day: $1.1, likeness: Self.dot($1.0, aim)) }.sorted { ($0.likeness, $0.id) > ($1.likeness, $1.id) }
        var shown = Set<Int>()
        let first = near.filter { shown.insert($0.day).inserted }.map(\.id), early = Set(first)
        typical = first + near.map(\.id).filter { !early.contains($0) }
        base = Self.middle(Self.likeness(prints, aim, mean))
        focus = Self.middle(own) - base
        span = max(focus, Self.floor)
    }

    /// 닮은 것부터. 예시와 뺀 사진, `without`은 나오지 않는다.
    public func search(_ prints: PhotoPrints, without: Set<PhotoID> = []) -> [Pick] {
        let likeness = Self.likeness(prints, aim, mean)
        var found: [Pick] = []
        for (row, id) in prints.ids.enumerated() {
            let score = (likeness[row] - base) / span
            if score >= Self.ask, !known.contains(id), !without.contains(id) { found.append(Pick(id: id, score: score)) }
        }
        return found.sorted { ($0.score, $0.id) > ($1.score, $1.id) }
    }

    /// 평균 사진에서 벗어난 방향이 `aim`과 얼마나 같은지.
    private static func likeness(_ prints: PhotoPrints, _ aim: [Float], _ mean: [Float]) -> [Float] {
        let off = dot(mean, aim), long = dot(mean, mean)
        return prints.dots(aim, mean).map { ($0.a - off) / max(1 - 2 * $0.b + long, 1e-6).squareRoot() }
    }

    static func dot(_ a: [Float], _ b: [Float]) -> Float {
        var sum: Float = 0
        for i in 0..<min(a.count, b.count) { sum += a[i] * b[i] }
        return sum
    }
    static func unit(_ v: [Float]) -> [Float] {
        let length = dot(v, v).squareRoot()
        return length > 1e-6 ? v.map { $0 / length } : v.map { _ in 0 }
    }
    private static func average(_ all: [[Float]], _ size: Int) -> [Float]? {
        guard !all.isEmpty else { return nil }
        var sum = [Float](repeating: 0, count: size)
        for v in all { for i in 0..<size { sum[i] += v[i] } }
        return sum.map { $0 / Float(all.count) }
    }
    private static func middle(_ values: [Float]) -> Float {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let half = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
    }
}

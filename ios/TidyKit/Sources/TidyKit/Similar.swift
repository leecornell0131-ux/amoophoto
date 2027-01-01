import Foundation

public struct SimilarGroup: Equatable, Sendable, Identifiable {
    /// 한 사진은 한 묶음에만 들어서 첫 사진으로 알아본다.
    public var id: PhotoID { photos[0].id }
    public var photos: [Photo]
    public private(set) var bestID: PhotoID
    /// "모두 남기기"를 누른 묶음.
    public var keepsAll = false
    /// 똑같은 사진의 사본들. 비슷한 사진이면 거짓이다.
    public private(set) var isCopies = false

    public init?(photos: [Photo]) {
        guard photos.count > 1, let best = BestPick.best(of: photos) else { return nil }
        self.photos = photos
        bestID = best.id
    }

    /// 똑같은 사진은 잘 나온 것을 고를 필요가 없다. 즐겨찾기, 화소가 많은 것, 찍은 곳이 남은 것, 먼저 저장한 것 차례로 남긴다.
    public init?(copies: [Photo], pixels: [PhotoID: Int]) {
        guard copies.count > 1 else { return nil }
        photos = copies
        isCopies = true
        bestID = copies.min { a, b in
            if a.isFavorite != b.isFavorite { return a.isFavorite }
            let (pa, pb) = (pixels[a.id] ?? 0, pixels[b.id] ?? 0)
            if pa != pb { return pa > pb }
            if (a.place == nil) != (b.place == nil) { return a.place != nil }
            return (a.date, a.id) < (b.date, b.id)
        }!.id
    }

    /// 사용자가 남길 사진을 바꾼다. 묶음에 없는 사진이면 무시한다.
    public mutating func choose(_ id: PhotoID) {
        if photos.contains(where: { $0.id == id }) { bestID = id }
    }

    /// 보관함에 남은 사진만 남긴다. 한 장뿐이면 더는 묶음이 아니다.
    public func keeping(_ alive: Set<PhotoID>) -> SimilarGroup? {
        var next = self
        next.photos = photos.filter { alive.contains($0.id) }
        guard next.photos.count > 1 else { return nil }
        if !alive.contains(bestID) { next.bestID = BestPick.best(of: next.photos)!.id }
        return next
    }

    /// 지울 목록에 미리 넣는 사진. 남길 사진, 즐겨찾기, 편집한 사진은 넣지 않는다.
    public var preselected: [Photo] {
        keepsAll ? [] : photos.filter { $0.id != bestID && !$0.isFavorite && !$0.isEdited }
    }
}

public struct SimilarFinder: Sendable {
    /// 두 값 모두 실제 사진으로 맞춰야 하는 시작값이다(설계서 5.2).
    public var window: TimeInterval
    public var threshold: Double

    public init(window: TimeInterval = 90, threshold: Double) {
        self.window = window
        self.threshold = threshold
    }

    /// 묶음의 첫 사진이 대표다. 직전 사진과 가까워도 대표와 다르면 묶지 않는다.
    public func groups(in photos: [Photo]) -> [SimilarGroup] {
        let sorted = photos
            .filter { !$0.feature.isEmpty && ($0.kind == .photo || $0.kind == .livePhoto) }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        var open: [[Photo]] = []
        var closed: [[Photo]] = []
        for photo in sorted {
            closed += open.filter { photo.date.timeIntervalSince($0.last!.date) > window }
            open.removeAll { photo.date.timeIntervalSince($0.last!.date) > window }
            let nearest = open.indices
                .map { (index: $0, distance: distance(open[$0][0].feature, photo.feature)) }
                .filter { $0.distance <= threshold }
                .min { $0.distance < $1.distance }
            if let nearest { open[nearest.index].append(photo) } else { open.append([photo]) }
        }
        return (closed + open)
            .compactMap(SimilarGroup.init(photos:))
            .sorted { $0.photos[0].date > $1.photos[0].date }
    }
}

public enum BestPick {
    /// 설계서 5.3의 비율. 재지 못한 항목은 빼고 남은 비율로 다시 나눈다.
    public static func score(_ q: Quality) -> Double {
        let parts: [(value: Double?, weight: Double)] = q.face == nil
            ? [(q.overall, 0.70), (q.sharpness, 0.30)]
            : [(q.face, 0.45), (q.eyesOpen, 0.25), (q.overall, 0.20), (q.smile, 0.10)]
        let known = parts.compactMap { part in part.value.map { ($0, part.weight) } }
        let weight = known.reduce(0) { $0 + $1.1 }
        return weight == 0 ? 0 : known.reduce(0) { $0 + $1.0 * $1.1 } / weight
    }

    /// 즐겨찾기가 먼저, 그다음 점수. 점수가 같으면 먼저 찍은 사진.
    public static func best(of photos: [Photo]) -> Photo? {
        photos.min { a, b in
            if a.isFavorite != b.isFavorite { return a.isFavorite }
            let (sa, sb) = (score(a.quality), score(b.quality))
            if sa != sb { return sa > sb }
            return (a.date, a.id) < (b.date, b.id)
        }
    }
}

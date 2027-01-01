import Foundation

public enum Storage {
    public static func largestFirst(_ photos: [Photo]) -> [Photo] {
        photos.sorted { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
    }

    /// 큰 것부터 놓인 사진을 용량 구간으로 나눈다. 빈 구간은 없다.
    public static func tiers(_ sorted: [Photo]) -> [(name: String, photos: [Photo])] {
        let steps: [(String, Int64)] = [("1GB 이상", 1_000_000_000), ("100MB 이상", 100_000_000), ("10MB 이상", 10_000_000), ("10MB 미만", 0)]
        var rest = sorted[...]
        return steps.compactMap { name, least in
            let own = rest.prefix { $0.bytes >= least }
            rest = rest.dropFirst(own.count)
            return own.isEmpty ? nil : (name, Array(own))
        }
    }

    /// 용량을 이 아이폰에 있는 것과 아이클라우드에만 있는 것으로 나눈 것.
    public struct Places: Equatable, Sendable {
        public var phone: Int64 = 0, cloud: Int64 = 0
        /// 어디 있는지 알아내지 못한 용량.
        public var unknown: Int64 = 0
        /// 대부분이 아이폰에 있는 사진, 대부분이 아이클라우드에만 있는 사진.
        public var onPhone: [Photo] = [], inCloud: [Photo] = []
    }

    /// `here`는 사진마다 이 아이폰이 갖고 있는 양이다. 라이브 포토처럼 일부만 있는 사진은 용량을 나눠 더한다.
    public static func places(_ photos: [Photo], here: [PhotoID: Int64]) -> Places {
        var all = Places()
        for photo in photos {
            guard let own = here[photo.id].map({ min(max($0, 0), photo.bytes) }) else { all.unknown += photo.bytes; continue }
            all.phone += own
            all.cloud += photo.bytes - own
            if own * 2 >= photo.bytes { all.onPhone.append(photo) } else { all.inCloud.append(photo) }
        }
        return all
    }

    /// 실수로 찍은 짧은 영상. 길이를 모르는 영상은 넣지 않는다.
    public static func accidentalVideos(_ photos: [Photo], shorterThan seconds: TimeInterval = 3) -> [Photo] {
        photos.filter { $0.kind == .video && $0.duration > 0 && $0.duration < seconds }
    }

    /// 영상에서 분석할 시각. 5초에 한 장, 최대 20장이고 긴 영상은 전체에 고르게 나눈다.
    public static func sampleTimes(duration: TimeInterval, every step: TimeInterval = 5, max limit: Int = 20) -> [TimeInterval] {
        guard duration > 0, step > 0, limit > 0 else { return [] }
        let count = min(limit, max(1, Int((duration / step).rounded(.up))))
        return (0..<count).map { (Double($0) + 0.5) * duration / Double(count) }
    }
}

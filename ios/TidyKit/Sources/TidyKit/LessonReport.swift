import Foundation

/// 사진 한 장을 읽지 못한 까닭.
public enum Unread: String, Codable, Sendable, CaseIterable {
    /// 인터넷이 끊겨 아이클라우드에서 못 받음, 연결은 됐는데 못 받음, 아이폰이 사진을 주지 않음, 사진은 받았는데 AI가 못 읽음.
    case offline, cloud, picture, brain
}

/// 학습 한 번에 무엇을 보고 무엇을 못 봤는지. 사용자에게 그대로 말해 준다.
public struct LessonReport: Codable, Equatable, Sendable {
    /// 배우는 데 쓴 예시.
    public var photos = 0, videos = 0
    /// 읽지 못한 예시.
    public private(set) var unread: [String: Int] = [:]
    /// 아이폰이 알려 준 오류 번호. 가장 최근 것 하나.
    public private(set) var code: Int?
    /// 보관함에서 살펴본 장수와 못 본 장수.
    public var looked = 0, skipped = 0

    /// 예시가 너무 제각각이라 찾은 사진을 권하지 않았으면 참. 예전에 적은 것에는 없다.
    public var scattered: Bool?

    public init() {}

    public mutating func miss(_ why: Unread, code: Int? = nil) {
        unread[why.rawValue, default: 0] += 1
        if let code { self.code = code }
    }

    public var read: Int { photos + videos }
    public var missed: Int { unread.values.reduce(0, +) }
    /// 이만큼은 읽어야 닮은 점을 찾는다.
    public var enough: Bool { read >= Lesson.least }

    /// "사진 12장, 영상 3개"
    public var seen: String {
        [photos > 0 ? "사진 \(photos.formatted())장" : nil, videos > 0 ? "영상 \(videos.formatted())개" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// 배우지 못했을 때 알림에 띄우는 말.
    public var failure: String { "예시 \((read + missed).formatted())개 중 \(missed.formatted())개를 읽지 못해서 배우지 못했어요" }

    /// 왜 못 읽었는지. 까닭이 여럿이면 많은 것부터.
    public var reasons: [String] {
        Unread.allCases.map { ($0, unread[$0.rawValue] ?? 0) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { why, count in
            let count = count.formatted()
            return switch why {
            case .offline: "\(count)개는 원본이 iCloud에 있는데 인터넷이 끊겨 받지 못했어요."
            case .cloud: "\(count)개는 원본이 iCloud에 있는데 내려받지 못했어요. 아이폰 사진 앱에서 열리는지 봐 주세요."
            case .picture: "\(count)개는 아이폰이 사진을 내주지 않았어요."
            case .brain: "\(count)개는 사진 AI가 읽지 못했어요. 앱 쪽 문제예요."
            }
        }
    }
}

import Foundation

public typealias PhotoID = String
public typealias FolderID = String

public enum MediaKind: String, Codable, Sendable {
    case photo, livePhoto, screenshot, video, screenRecording
    public var isVideo: Bool { self == .video || self == .screenRecording }
}

/// Vision 분석 결과. 모든 점수는 0...1로 맞춘 값이고, 재지 못한 값은 nil이다.
public struct Quality: Codable, Equatable, Sendable {
    public var overall: Double?
    public var sharpness: Double?
    public var face: Double?
    public var eyesOpen: Double?
    public var smile: Double?

    public init(overall: Double? = nil, sharpness: Double? = nil, face: Double? = nil,
                eyesOpen: Double? = nil, smile: Double? = nil) {
        self.overall = overall
        self.sharpness = sharpness
        self.face = face
        self.eyesOpen = eyesOpen
        self.smile = smile
    }
}

public struct Photo: Codable, Equatable, Identifiable, Sendable {
    public var id: PhotoID
    public var date: Date
    public var bytes: Int64
    public var kind: MediaKind
    public var duration: TimeInterval
    public var isFavorite: Bool
    public var isEdited: Bool
    public var quality: Quality
    /// 비슷한 사진을 찾는 특징값.
    public var feature: [Float]
    /// 확실하다고 판단한 종류(food, camping 등). 확실하지 않으면 비어 있다.
    public var categories: Set<String>
    /// 이미 들어 있는 폴더.
    public var folders: Set<FolderID>
    /// 찍은 곳. 스크린샷이나 받은 사진에는 없다.
    public var place: GeoPoint?

    public init(id: PhotoID, date: Date, bytes: Int64 = 0, kind: MediaKind = .photo, duration: TimeInterval = 0,
                isFavorite: Bool = false, isEdited: Bool = false, quality: Quality = Quality(),
                feature: [Float] = [], categories: Set<String> = [], folders: Set<FolderID> = [], place: GeoPoint? = nil) {
        self.id = id
        self.date = date
        self.bytes = bytes
        self.kind = kind
        self.duration = duration
        self.isFavorite = isFavorite
        self.isEdited = isEdited
        self.quality = quality
        self.feature = feature
        self.categories = categories
        self.folders = folders
        self.place = place
    }
}

public extension Sequence where Element == Photo {
    var totalBytes: Int64 { reduce(0) { $0 + $1.bytes } }
}

/// 두 특징값 사이의 거리. 길이가 다르거나 비어 있으면 비교할 수 없으므로 무한대다.
func distance(_ a: [Float], _ b: [Float]) -> Double {
    guard !a.isEmpty, a.count == b.count else { return .infinity }
    var sum = 0.0
    for i in a.indices {
        let d = Double(a[i]) - Double(b[i])
        sum += d * d
    }
    return sum.squareRoot()
}

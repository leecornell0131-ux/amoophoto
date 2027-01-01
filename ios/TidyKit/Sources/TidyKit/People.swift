import Foundation

public struct Face: Codable, Equatable, Sendable {
    public var photo: PhotoID
    public var date: Date
    public var feature: [Float]
    public init(photo: PhotoID, date: Date, feature: [Float]) {
        self.photo = photo
        self.date = date
        self.feature = feature
    }
}

public struct Person: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// 시기별 대표 얼굴. 아기는 약 3개월마다 하나씩 둔다.
    public var examples: [Face]
    /// "이 사람 아님"을 누른 얼굴.
    public var rejected: [Face]
    public init(id: String, name: String, examples: [Face], rejected: [Face] = []) {
        self.id = id
        self.name = name
        self.examples = examples
        self.rejected = rejected
    }
}

public enum FaceMatch: Equatable, Sendable {
    /// 폴더에 바로 넣는다.
    case sure(String)
    /// "이 사람 맞아요?"라고 묻는다.
    case ask(String)
    case unknown
}

public struct FaceMatcher: Sendable {
    /// 세 값 모두 실제 사진으로 정한다(설계서 5.4). 그래서 기본값을 두지 않는다.
    public var sureDistance: Double
    public var askDistance: Double
    /// 1등과 2등이 이만큼 차이 나지 않으면 헷갈리는 것으로 보고 묻는다.
    public var margin: Double

    public init(sureDistance: Double, askDistance: Double, margin: Double) {
        self.sureDistance = sureDistance
        self.askDistance = askDistance
        self.margin = margin
    }

    public func match(_ face: Face, people: [Person]) -> FaceMatch {
        let ranked = people.compactMap { person -> (id: String, distance: Double)? in
            let yes = person.examples.map { distance($0.feature, face.feature) }.min() ?? .infinity
            let no = person.rejected.map { distance($0.feature, face.feature) }.min() ?? .infinity
            guard yes <= askDistance, yes < no else { return nil }
            return (person.id, yes)
        }
        .sorted { ($0.distance, $0.id) < ($1.distance, $1.id) }
        guard let first = ranked.first else { return .unknown }
        let clear = ranked.count < 2 || ranked[1].distance - first.distance >= margin
        return first.distance <= sureDistance && clear ? .sure(first.id) : .ask(first.id)
    }
}

/// 사람 정리의 세 묶음(설계서 3.6).
public struct PersonSearch: Equatable, Sendable {
    public var alone: [PhotoID] = []
    public var withOthers: [PhotoID] = []
    public var unsure: [PhotoID] = []
    public var count: Int { alone.count + withOthers.count + unsure.count }
    /// 이 사람만 나온 사진만 미리 고른다.
    public var preselected: [PhotoID] { alone }

    /// `faces`는 사진마다 찾은 얼굴 전부다. 누군지 모르는 얼굴이 하나라도 더 있으면 "다른 사람과 같이"로 본다.
    public init(person: String, faces: [PhotoID: [FaceMatch]]) {
        for (photo, matches) in faces.sorted(by: { $0.key < $1.key }) {
            if matches.contains(.sure(person)) {
                if matches.count == 1 { alone.append(photo) } else { withOthers.append(photo) }
            } else if matches.contains(.ask(person)) {
                unsure.append(photo)
            }
        }
    }
}

public enum Age {
    /// "생후 6개월", "3살". 태어나기 전 사진이면 nil.
    public static func label(on date: Date, birthday: Date, calendar: Calendar = .current) -> String? {
        let from = calendar.startOfDay(for: birthday), to = calendar.startOfDay(for: date)
        guard to >= from, let months = calendar.dateComponents([.month], from: from, to: to).month else { return nil }
        if months < 1 { return "태어난 달" }
        return months < 24 ? "생후 \(months)개월" : "\(months / 12)살"
    }
}

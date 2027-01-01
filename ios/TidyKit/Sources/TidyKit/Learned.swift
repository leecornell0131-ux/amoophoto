import Foundation

/// 사용자가 고른 예시 사진으로 배운 폴더. "우리 집 거실"처럼 이름만으로 알 수 없을 때 쓴다.
public struct ExampleRule: Codable, Equatable, Sendable {
    public var folder: FolderID
    /// 예시로 고른 사진들의 특징값.
    public var examples: [[Float]]
    /// 사용자가 이 폴더에서 뺀 사진들의 특징값.
    public var rejected: [[Float]]

    public static let minimumExamples = 3

    public init?(folder: FolderID, examples: [[Float]], rejected: [[Float]] = []) {
        let usable = examples.filter { !$0.isEmpty }
        guard usable.count >= Self.minimumExamples else { return nil }
        self.folder = folder
        self.examples = usable
        self.rejected = rejected
    }
}

public struct ExampleMatcher: Sendable {
    public enum Match: Equatable, Sendable { case sure, ask, no }

    /// 실제 사진으로 정할 값이라 기본값을 두지 않는다.
    public var sureDistance: Double
    public var askDistance: Double

    public init(sureDistance: Double, askDistance: Double) {
        self.sureDistance = sureDistance
        self.askDistance = askDistance
    }

    /// 가장 가까운 예시로 판단한다. 뺀 사진에 더 가까우면 넣지 않고, 확실하지 않으면 묻는다.
    public func match(_ photo: Photo, _ rule: ExampleRule) -> Match {
        let yes = rule.examples.map { distance($0, photo.feature) }.min() ?? .infinity
        let no = rule.rejected.map { distance($0, photo.feature) }.min() ?? .infinity
        guard yes <= askDistance, yes < no else { return .no }
        return yes <= sureDistance ? .sure : .ask
    }
}

import Foundation

/// 얼굴 하나를 나타내는 값. 같은 사람일수록 방향이 비슷하다.
/// 한 얼굴에 512바이트만 쓰도록 -127...127로 줄여 담는다.
public struct FacePrint: Codable, Equatable, Hashable, Sendable {
    private let bytes: Data
    private let length: Float

    /// 모두 0이거나 숫자가 아닌 값이 섞이면 nil.
    public init?(_ values: [Float]) {
        let peak = values.reduce(Float(0)) { max($0, abs($1)) }
        guard peak > 0, peak.isFinite, !values.contains(where: \.isNaN) else { return nil }
        self.init(bytes: Data(values.map { UInt8(bitPattern: Int8(($0 / peak * 127).rounded())) }))
    }

    private init(bytes: Data) {
        self.bytes = bytes
        var sum: Int32 = 0
        for byte in bytes { let v = Int32(Int8(bitPattern: byte)); sum += v * v }
        length = Float(sum).squareRoot()
    }

    /// 1이면 같은 얼굴, 0이면 관계없는 얼굴. 길이가 다르면 비교할 수 없어 -1.
    public func likeness(_ other: FacePrint) -> Float {
        guard bytes.count == other.bytes.count, length > 0, other.length > 0 else { return -1 }
        let dot = bytes.withUnsafeBytes { a in
            other.bytes.withUnsafeBytes { b -> Int32 in
                let a = a.bindMemory(to: Int8.self), b = b.bindMemory(to: Int8.self)
                var sum: Int32 = 0
                for i in 0..<a.count { sum &+= Int32(a[i]) &* Int32(b[i]) }
                return sum
            }
        }
        return Float(dot) / (length * other.length)
    }

    public init(from decoder: Decoder) throws {
        self.init(bytes: try decoder.singleValueContainer().decode(Data.self))
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(bytes)
    }
}

/// 사진 속 얼굴의 자리. 왼쪽 위가 (0, 0)이고 사진 전체를 0...1로 본다.
public struct FaceBox: Codable, Equatable, Hashable, Sendable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// 사진에서 찾은 얼굴 하나.
public struct FoundFace: Codable, Equatable, Hashable, Sendable {
    public var box: FaceBox
    /// 작거나 흐리거나 많이 돌아간 얼굴이면 false. 이런 얼굴만으로는 확실하다고 하지 않는다.
    public var clear: Bool
    public var print: FacePrint
    public init(box: FaceBox, clear: Bool, print: FacePrint) {
        self.box = box; self.clear = clear; self.print = print
    }
}

/// 어느 사진의 몇 번째 얼굴인지.
public struct FaceRef: Codable, Hashable, Sendable {
    public var photo: String
    public var index: Int
    public init(photo: String, index: Int) { self.photo = photo; self.index = index }
}

/// 살펴본 사진의 얼굴 기록. 얼굴이 없는 사진도 빈 칸으로 남겨 다시 살펴보지 않는다.
public struct FaceIndex: Codable, Equatable, Sendable {
    /// 얼굴 AI가 바뀌면 값끼리 비교할 수 없어 처음부터 다시 살펴본다.
    public let model: String
    public private(set) var faces: [String: [FoundFace]] = [:]

    public init(model: String) { self.model = model }

    public subscript(ref: FaceRef) -> FoundFace? {
        guard let own = faces[ref.photo], own.indices.contains(ref.index) else { return nil }
        return own[ref.index]
    }

    public func seen(_ photo: String) -> Bool { faces[photo] != nil }
    public mutating func add(_ found: [String: [FoundFace]]) { faces.merge(found) { $1 } }
    public mutating func forget(missingFrom existing: Set<String>) { faces = faces.filter { existing.contains($0.key) } }
}

import Foundation

/// 사진마다 AI가 읽은 특징값. 길이가 1인 값을 한 칸에 1바이트로 줄여 둔다(6,000장에 약 5MB).
public struct PhotoPrints: Sendable {
    public let model: String
    public private(set) var ids: [PhotoID] = []
    public private(set) var size = 0
    private var cells: [Int8] = []
    private var steps: [Float] = []
    private var rows: [PhotoID: Int] = [:]
    /// 모든 사진의 합. 평균 사진에서 얼마나 벗어났는지를 볼 때 쓴다.
    private var sum: [Float] = []

    public init(model: String) { self.model = model }

    public var count: Int { ids.count }
    public func has(_ id: PhotoID) -> Bool { rows[id] != nil }
    func row(_ id: PhotoID) -> Int? { rows[id] }

    /// 길이가 다르거나 0인 값은 받지 않는다. 이미 있는 사진은 그대로 둔다.
    public mutating func add(_ id: PhotoID, _ values: [Float]) {
        let length = values.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length.isFinite, length > 0, rows[id] == nil, size == 0 || values.count == size else { return }
        if size == 0 { size = values.count; sum = [Float](repeating: 0, count: size) }
        let unit = values.map { $0 / length }, step = unit.reduce(0) { max($0, abs($1)) } / 127
        rows[id] = ids.count
        ids.append(id)
        steps.append(step)
        for (i, value) in unit.enumerated() {
            let cell = Int8((value / step).rounded())
            cells.append(cell)
            sum[i] += Float(cell) * step
        }
    }

    /// 보관함에서 사라진 사진을 지운다.
    public mutating func keep(_ alive: Set<PhotoID>) {
        guard ids.contains(where: { !alive.contains($0) }) else { return }
        var next = PhotoPrints(model: model)
        for (i, id) in ids.enumerated() where alive.contains(id) { next.add(id, values(i)) }
        self = next
    }

    func values(_ row: Int) -> [Float] { cells[row * size..<(row + 1) * size].map { Float($0) * steps[row] } }
    var mean: [Float] { sum.map { $0 / Float(max(1, count)) } }

    /// 두 사진이 얼마나 닮았는지. 1이면 같다. 읽지 않은 사진이면 nil.
    public func likeness(_ a: PhotoID, _ b: PhotoID) -> Float? {
        guard let a = rows[a], let b = rows[b] else { return nil }
        var sum: Int32 = 0
        for i in 0..<size { sum += Int32(cells[a * size + i]) * Int32(cells[b * size + i]) }
        return Float(sum) * steps[a] * steps[b]
    }

    /// 모든 사진을 한 번에 두 방향과 견준다.
    func dots(_ a: [Float], _ b: [Float]) -> [(a: Float, b: Float)] {
        var found: [(a: Float, b: Float)] = []
        found.reserveCapacity(count)
        cells.withUnsafeBufferPointer { cells in
            a.withUnsafeBufferPointer { a in
                b.withUnsafeBufferPointer { b in
                    for row in 0..<count {
                        var x: Float = 0, y: Float = 0
                        let start = row * size
                        for i in 0..<size {
                            let cell = Float(cells[start + i])
                            x += cell * a[i]
                            y += cell * b[i]
                        }
                        found.append((x * steps[row], y * steps[row]))
                    }
                }
            }
        }
        return found
    }

    // MARK: 저장

    private struct Saved: Codable { var model: String; var size: Int; var ids: [PhotoID]; var steps: [Float]; var cells: Data }

    public func data() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(Saved(model: model, size: size, ids: ids, steps: steps, cells: cells.withUnsafeBytes { Data($0) }))
    }

    /// 다른 AI로 읽은 값이거나 깨진 파일이면 nil.
    public init?(_ data: Data, model: String) {
        guard let saved = try? PropertyListDecoder().decode(Saved.self, from: data), saved.model == model,
              saved.steps.count == saved.ids.count, saved.cells.count == saved.ids.count * saved.size, Set(saved.ids).count == saved.ids.count else { return nil }
        self.model = model
        size = saved.size
        ids = saved.ids
        steps = saved.steps
        cells = saved.cells.map { Int8(bitPattern: $0) }
        rows = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        sum = [Float](repeating: 0, count: size)
        for row in ids.indices { for i in 0..<size { sum[i] += Float(cells[row * size + i]) * steps[row] } }
    }
}

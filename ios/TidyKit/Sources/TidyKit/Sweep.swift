/// 손가락으로 쓸어 여러 장을 한 번에 고르거나 뺀다. 처음 사진이 빠져 있으면 고르기, 골라져 있으면 빼기.
/// 되돌아오면 지나쳤던 사진은 쓸기 전으로 돌아간다.
public struct Sweep<ID: Hashable> {
    public let adding: Bool
    private let order: [ID]
    private let first: Int
    private let before: Set<ID>
    private var last: Int?

    /// `chosen`은 쓸기 전에 골라져 있던 사진.
    public init?(_ order: [ID], from first: Int, chosen: Set<ID>) {
        guard order.indices.contains(first) else { return nil }
        self.order = order
        self.first = first
        before = chosen
        adding = !chosen.contains(order[first])
    }

    /// 손가락이 `at`번째 사진에 왔을 때 새로 고를 사진과 뺄 사진. 바뀐 것이 없으면 nil.
    public mutating func reach(_ at: Int) -> (on: [ID], off: [ID])? {
        let at = min(order.count - 1, max(0, at))
        guard at != last else { return nil }
        let old = last.map { min(first, $0)...max(first, $0) }, new = min(first, at)...max(first, at)
        last = at
        var on: [ID] = [], off: [ID] = []
        for i in new where old?.contains(i) != true && before.contains(order[i]) != adding {
            if adding { on.append(order[i]) } else { off.append(order[i]) }
        }
        for i in old.map(Array.init) ?? [] where !new.contains(i) && before.contains(order[i]) != adding {
            if adding { off.append(order[i]) } else { on.append(order[i]) }
        }
        return (on, off)
    }

    /// 같은 크기의 정사각형 칸이 늘어선 격자에서 손가락 밑이 몇 번째인지. 칸 밖이면 가장 가까운 칸.
    public static func index(x: Double, y: Double, width: Double, columns: Int, gap: Double, count: Int) -> Int? {
        guard count > 0, columns > 0, width > 0 else { return nil }
        let step = (width + gap) / Double(columns), rows = (count + columns - 1) / columns
        let column = min(columns - 1, max(0, Int((x / step).rounded(.down)))), row = min(rows - 1, max(0, Int((y / step).rounded(.down))))
        return min(count - 1, row * columns + column)
    }
}

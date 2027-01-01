/// 달마다 제목이 붙는 사진 격자의 자리. 지도에서 날아오는 사진과 실제 목록이 같은 자리를 쓰도록 여기서만 셈한다.
public struct GridPlan: Equatable, Sendable {
    public struct Cell: Equatable, Sendable { public let section: Int, item: Int; public let box: Box }

    public let columns: Int
    public let side: Double
    public let gap: Double
    public let head: Double
    public let counts: [Int]
    /// 달마다 시작하는 높이.
    public let tops: [Double]
    public let height: Double

    public init(counts: [Int], columns: Int, width: Double, gap: Double = 2, head: Double = 50) {
        let columns = max(1, columns)
        self.columns = columns
        self.gap = gap
        self.head = head
        self.counts = counts
        side = max(1, (width - gap * Double(columns - 1)) / Double(columns))
        var y = 0.0, tops: [Double] = []
        for count in counts {
            tops.append(y)
            y += head + Double((count + columns - 1) / columns) * (side + gap)
        }
        self.tops = tops
        height = y
    }

    public func box(_ section: Int, _ item: Int) -> Box {
        Box(Double(item % columns) * (side + gap), tops[section] + head + Double(item / columns) * (side + gap), side, side)
    }

    /// 그 높이에 걸친 달.
    public func sections(from top: Double, to bottom: Double) -> Range<Int> {
        // 달이 수백 개라도 한 번에 찾는다.
        func first(_ test: (Int) -> Bool) -> Int {
            var low = 0, high = counts.count
            while low < high { let mid = (low + high) / 2; if test(mid) { high = mid } else { low = mid + 1 } }
            return low
        }
        let from = first { ($0 + 1 < tops.count ? tops[$0 + 1] : height) > top }, to = first { tops[$0] >= bottom }
        return from..<max(from, to)
    }

    /// 그 높이에 걸친 사진.
    public func cells(from top: Double, to bottom: Double) -> [Cell] {
        sections(from: top, to: bottom).flatMap { section -> [Cell] in
            let start = tops[section] + head, step = side + gap
            let low = max(0, Int(((top - start) / step).rounded(.down))) * columns
            let high = min(counts[section], max(0, Int(((bottom - start) / step).rounded(.up))) * columns)
            return low < high ? (low..<high).map { Cell(section: section, item: $0, box: box(section, $0)) } : []
        }
    }
}

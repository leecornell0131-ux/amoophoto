import Foundation

/// 두 손가락으로 격자 크기를 바꿀 때의 셈. 칸의 크기는 손가락을 그대로 따라가고, 칸 수는 그 크기에 맞춰 서서히 넘어간다.
public struct GridZoom: Equatable, Sendable {
    /// 칸 수마다의 칸 크기. 큰 것부터.
    public let sides: [Double]

    public init(sides: [Double]) { self.sides = sides }

    /// 그 크기에서 겹쳐 보일 두 배치. `t`가 0이면 `low`만, 1이면 `low + 1`만 보인다.
    public func between(_ side: Double) -> (low: Int, t: Double) {
        guard sides.count > 1 else { return (0, 0) }
        for i in 0..<(sides.count - 1) where side >= sides[i + 1] {
            return (i, MapLayout.clamp(log(sides[i] / side) / log(sides[i] / sides[i + 1]), 0, 1))
        }
        return (sides.count - 2, 1)
    }

    /// 끝에서 더 벌리거나 오므리면 고무줄처럼 덜 움직인다.
    public func held(_ side: Double) -> Double {
        guard let top = sides.first, let end = sides.last else { return side }
        if side > top { return top * pow(side / top, 0.35) }
        if side < end { return end * pow(side / end, 0.35) }
        return side
    }

    /// 손을 뗐을 때 붙을 칸. `speed`는 1초에 커지는 비율(로그)이다.
    public func landing(_ side: Double, speed: Double) -> Int {
        let goal = log(max(1, side)) + MapLayout.clamp(speed, -8, 8) * 0.16
        return sides.indices.min { abs(log(sides[$0]) - goal) < abs(log(sides[$1]) - goal) } ?? 0
    }

    /// 튕기지 않고 붙는 스프링 한 걸음.
    public static func spring(_ x: Double, _ v: Double, to goal: Double, _ dt: Double, rate w: Double = 17) -> (x: Double, v: Double) {
        let d = x - goal, b = v + w * d, e = exp(-w * dt)
        return (goal + (d + b * dt) * e, (v - w * b * dt) * e)
    }
}

import Foundation
import QuartzCore
import TidyKit

/// 손에 든 사진 더미. 맨 위 장이 손가락을 바로 따라오고 아래 장은 조금씩 늦게 따라온다.
struct CardStack {
    struct Spot { var x, y, w, turn, alpha: Double }

    static let side = 104.0
    /// 겹쳐 보이는 장수와, 모일 때 날아오는 장수.
    static let shown = 5, flying = 36
    private static let fan = [-0.05, 0.07, -0.13, 0.15, -0.2]

    /// 든 사진 모두. 그리는 것은 앞쪽 `spots`만큼이다.
    let all: [PhotoID]
    var spots: [Spot]
    private let born: CFTimeInterval
    private var tilt = 0.0
    private var speed = 0.0

    var ids: ArraySlice<PhotoID> { all.prefix(spots.count) }
    var count: Int { all.count }

    init(all: [PhotoID], spots: [Spot], now: CFTimeInterval) {
        self.all = all
        self.spots = spots
        born = now
    }

    mutating func follow(_ x: Double, _ y: Double, _ dt: Double, _ now: CFTimeInterval, calm: Bool) {
        guard let top = spots.first else { return }
        speed += ((x - top.x) / dt * 0.12 - speed) * (1 - exp(-dt * 12))
        tilt += (MapLayout.clamp(speed * 0.0016, -0.3, 0.3) - tilt) * (1 - exp(-dt * 14))
        for i in spots.indices {
            // 차례로 떠올라 손가락 밑으로 모인다.
            let ready = calm ? 1 : MapLayout.smooth(now - born - Double(min(i, 24)) * 0.011, 0, 0.26)
            let level = Double(min(i, Self.shown)), rate = (i == 0 ? 46 : 30 / (1 + 0.32 * level)) * (0.12 + 0.88 * ready)
            let k = calm ? 1 : 1 - exp(-dt * rate), side = i.isMultiple(of: 2) ? 1.0 : -1
            let goalX = x + side * level * 2.4, goalY = y - level * 2.2
            spots[i].x += (goalX - spots[i].x) * k
            spots[i].y += (goalY - spots[i].y) * k
            spots[i].w += (Self.side - spots[i].w) * k
            let turn = i < Self.shown ? Self.fan[i] + tilt * (1 - 0.1 * level) : tilt
            spots[i].turn += (turn - spots[i].turn) * k
            // 다섯 장 뒤는 더미에 닿으면 사라진다.
            if i >= Self.shown { spots[i].alpha = MapLayout.clamp((abs(goalX - spots[i].x) + abs(goalY - spots[i].y) - 8) / 40, 0, 1) }
        }
    }
}

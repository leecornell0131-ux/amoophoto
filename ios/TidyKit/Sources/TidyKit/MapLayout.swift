import Foundation

/// 마인드맵 자리 계산. 폴더 안도 바깥과 같은 비율의 화면이라 몇 겹이든 같은 식으로 들어간다.
public enum MapLayout {
    /// 자식 하나가 부모 화면에서 차지하는 비율과 자리. 여덟 개까지는 동서남북과 모서리, 그 뒤로는 둘레를 채운다.
    public static func slots(_ count: Int) -> (scale: Double, spots: [Spot]) {
        let n = Spot(0.5, 0.148), s = Spot(0.5, 0.865), w = Spot(0.152, 0.5), e = Spot(0.848, 0.5)
        let nw = Spot(0.175, 0.21), ne = Spot(0.825, 0.21), sw = Spot(0.175, 0.79), se = Spot(0.825, 0.79)
        switch count {
        case ...0: return (0.295, [])
        case 1: return (0.295, [n])
        case 2: return (0.295, [n, s])
        case 3: return (0.295, [n, sw, se])
        case 4: return (0.295, [n, e, s, w])
        case 5: return (0.29, [n, e, se, sw, w])
        case 6: return (0.29, [nw, ne, e, se, sw, w])
        case 7: return (0.29, [n, ne, e, se, sw, w, nw])
        case 8: return (0.29, [n, ne, e, se, s, sw, w, nw])
        case 9, 10:
            // 양옆에 네 개씩, 위아래에 하나씩. 가운데 카드와 이름이 서로 닿지 않는다.
            let sides = [0.13, 0.375, 0.625, 0.87]
            let ring = [Spot(0.5, 0.135)] + sides.map { Spot(0.85, $0) } + [Spot(0.5, 0.87)] + sides.reversed().map { Spot(0.15, $0) }
            return (0.255, count == 9 ? ring.filter { $0 != Spot(0.5, 0.87) } : ring)
        default: break
        }
        var cols = 4, rows = 5
        while 2 * cols + 2 * rows - 4 < count {
            rows += 1
            if 2 * cols + 2 * rows - 4 < count { cols += 1 }
        }
        func x(_ i: Int) -> Double { 0.12 + 0.76 * Double(i) / Double(cols - 1) }
        func y(_ i: Int) -> Double { 0.09 + 0.82 * Double(i) / Double(rows - 1) }
        var ring: [Spot] = []
        for i in 0..<cols { ring.append(Spot(x(i), y(0))) }
        for i in 1..<rows { ring.append(Spot(x(cols - 1), y(i))) }
        for i in stride(from: cols - 2, through: 0, by: -1) { ring.append(Spot(x(i), y(rows - 1))) }
        for i in stride(from: rows - 2, to: 0, by: -1) { ring.append(Spot(x(0), y(i))) }
        let total = ring.count
        let picked = ring.enumerated().filter { ($0.offset + 1) * count / total > $0.offset * count / total }.map(\.element)
        return (0.87 / Double(cols), picked)
    }

    /// `root`를 화면 크기에 놓고 아래로 내려가며 모든 자리를 정한다.
    /// `lift`는 맨 바깥 지도에서 아래쪽 폴더를 올릴 높이.
    /// `gathers`면 장수가 적은 폴더를 가운데로 당긴다. 칸이 작은 별 모양에서만 쓴다.
    public static func place(_ root: MapNode, width: Double, height: Double, lift: Double = 0, gathers: Bool = false) {
        root.parent = nil
        place(root, in: Box(0, 0, width, height), lift: lift, gathers: gathers)
    }

    private static func place(_ node: MapNode, in box: Box, lift: Double = 0, gathers: Bool) {
        node.box = box
        guard !node.kids.isEmpty else { return }
        let (scale, spots) = slots(node.kids.count)
        let most = node.kids.map { weight($0) }.max() ?? 1
        var free = spots
        var used = node.kids.compactMap(\.wantsSpot)
        let hasFixed = !used.isEmpty
        for kid in node.kids {
            let share = most > 0 ? weight(kid) / most : 0
            kid.size = kid.bytes == nil ? 0.8 + 0.2 * share : 0.55 + 0.45 * share
            if let spot = kid.wantsSpot { kid.at = spot; continue }
            var pick = 0
            if hasFixed {
                // 사용자가 놓은 자리에서 가장 먼 빈자리.
                pick = free.indices.max { near(free[$0], used) < near(free[$1], used) } ?? 0
            }
            kid.at = free.isEmpty ? Spot(0.5, 0.5) : free.remove(at: pick)
            if hasFixed { used.append(kid.at) }
        }
        let w = box.w * scale, h = box.h * scale
        // 가운데로 당긴 폴더가 섞이면 아래로 갈수록 조금씩 더 올려서, 비켜도 서로 부딪치지 않게 한다.
        func raised(_ y: Double) -> Double { gathers ? lift * clamp((y - 0.6) / 0.19, 0, 1) : y > 0.68 ? lift : 0 }
        if gathers { gather(node.kids, in: box, unit: w / 100, raised) }
        for kid in node.kids {
            kid.parent = node
            place(kid, in: Box(box.x + box.w * kid.at.x - w / 2, box.y + box.h * kid.at.y - h / 2 - raised(kid.at.y), w, h), gathers: gathers)
        }
    }

    /// 별 모양 폴더가 차지하는 자리. 둥근 사진과 별 무리, 그 아래 이름과 장수.
    struct Footprint {
        var x, y, orb, stars, wide, top, bottom: Double

        init(_ kid: MapNode, x: Double, y: Double, unit u: Double) {
            let r = 24 * kid.size * (kid.kind == .loose ? 0.82 : 1)
            self.x = x
            self.y = y - 17 * u
            orb = r * u
            stars = (kid.kind == .loose ? 56 : r + 13 + 17 * min(1, (Double(kid.photos.count) / 500).squareRoot())) * u
            let name = kid.name.unicodeScalars.reduce(0.0) { $0 + ($1.value < 0x2E80 ? 8 : 12) }
            wide = clamp(name, 34, 96) / 2 * u
            top = (r + 5) * u
            bottom = (r + 35) * u
        }

        /// 이름표에서 가장 가까운 곳까지의 거리.
        private func label(_ px: Double, _ py: Double) -> Double {
            hypot(max(0, abs(px - x) - wide), max(0, max(y + top - py, py - y - bottom)))
        }

        /// 가운데 원과 떨어진 거리.
        func room(hub px: Double, _ py: Double, _ r: Double) -> Double { min(hypot(px - x, py - y) - orb - r, label(px, py) - r) }

        /// 다른 폴더와 떨어진 거리. 음수면 겹친다.
        func room(_ o: Footprint) -> Double {
            let dx = abs(x - o.x) - wide - o.wide, dy = max(y + top - o.y - o.bottom, o.y + o.top - y - bottom)
            return min(hypot(x - o.x, y - o.y) - stars - o.stars, label(o.x, o.y) - o.stars, o.label(x, y) - stars, max(dx, dy))
        }
    }

    /// 장수가 적을수록 1. 사진이 조금 늘 때마다 자리가 흔들리지 않게 여덟 단계로 끊는다.
    static func pull(_ share: Double) -> Double { ((1 - smooth(share, 0.03, 0.6)) * 8).rounded() / 8 }

    /// 장수가 적은 폴더부터 가운데로 당긴다. 곧게 가는 길이 막히면 옆으로 조금 돌아간다.
    /// 이웃의 이름이나 별, 가운데 원, 다른 폴더로 가는 선에 닿는 자리는 고르지 않는다.
    private static func gather(_ kids: [MapNode], in box: Box, unit: Double, _ raised: (Double) -> Double) {
        func counted(_ kid: MapNode) -> Bool {
            switch kid.kind {
            case .folder, .rest, .loose, .split: kid.bytes == nil
            default: false
            }
        }
        func mark(_ kid: MapNode, _ at: Spot) -> Footprint {
            Footprint(kid, x: box.x + box.w * at.x, y: box.y + box.h * at.y - raised(at.y), unit: unit)
        }
        /// 가운데에서 `a`로 가는 선이 `b`의 사진이나 이름과 떨어진 거리.
        func line(_ a: Footprint, _ b: Footprint) -> Double {
            (1...16).map { Double($0) / 16 }.map { b.room(hub: mix(box.midX, a.x, $0), mix(box.midY, a.y, $0), 0) }.min() ?? 0
        }
        let most = kids.map { weight($0) }.max() ?? 0, hub = box.w * (74 + 18) / 393
        guard most > 0 else { return }
        var taken = kids.map { mark($0, $0.at) }
        for i in kids.indices.sorted(by: { (weight(kids[$0]), $0) < (weight(kids[$1]), $1) }) where kids[i].wantsSpot == nil && counted(kids[i]) {
            let kid = kids[i], want = pull(weight(kid) / most), home = taken[i], others = kids.indices.filter { $0 != i }
            guard want > 0 else { continue }
            func linked(_ k: Int) -> Bool { kids[k].kind != .loose }
            // 처음부터 닿아 있던 사이는 더 가까워지지만 않으면 된다.
            let before = others.map { k in
                (min(4 * unit, home.room(taken[k])), linked(i) ? min(2, line(home, taken[k])) : -.infinity, linked(k) ? min(2, line(taken[k], home)) : -.infinity)
            }
            let dx = (kid.at.x - 0.5) * box.w, dy = (kid.at.y - 0.5) * box.h
            func step(_ turn: Double, _ t: Double) -> Spot {
                Spot(0.5 + (dx * cos(turn) - dy * sin(turn)) * (1 - t) / box.w, 0.5 + (dx * sin(turn) + dy * cos(turn)) * (1 - t) / box.h)
            }
            func clear(_ at: Spot) -> Bool { mark(kid, at).room(hub: box.midX, box.midY, hub) >= 0 }
            var best = (cost: 1.0, at: kid.at, mark: home)
            for side in -6...6 {
                let turn = Double(side) * 0.11
                guard let touch = (0...60).map({ Double($0) / 60 }).last(where: { clear(step(turn, $0)) }) else { continue }
                for n in stride(from: 40, to: 0, by: -1) {
                    let t = touch * want * Double(n) / 40, cost = 1 - t + abs(turn) * 0.3, at = step(turn, t)
                    if cost >= best.cost - 1e-9 { break }
                    guard at.x >= 0.12, at.x <= 0.88, at.y >= 0.09, at.y <= 0.91, clear(at) else { continue }
                    let here = mark(kid, at)
                    let fits = zip(others, before).allSatisfy { k, was in
                        here.room(taken[k]) >= was.0 && (!linked(i) || line(here, taken[k]) >= was.1) && (!linked(k) || line(taken[k], here) >= was.2)
                    }
                    guard fits else { continue }
                    best = (cost, at, here)
                    break
                }
            }
            kid.at = best.at
            taken[i] = best.mark
        }
    }

    private static func weight(_ node: MapNode) -> Double { Double(max(0, node.bytes ?? Int64(node.photos.count))).squareRoot() }

    private static func near(_ spot: Spot, _ others: [Spot]) -> Double {
        others.map { hypot($0.x - spot.x, ($0.y - spot.y) * 1.2) }.min() ?? 0
    }

    /// 손으로 놓은 자리가 이웃이나 가운데와 겹치면 살짝 비켜 놓는다.
    public static func apart(_ spot: Spot, from others: [Spot], count: Int) -> Spot {
        let k = slots(count).scale, hub = Spot(0.5, 0.5)
        var a = spot
        for round in 0..<14 {
            var touched = false
            for (index, other) in (others + [hub]).enumerated() {
                let isHub = index == others.count
                let mx = k * (isHub ? 1.1 : 0.96), my = k * (isHub ? 1.05 : 0.94)
                let dx = a.x - other.x, dy = a.y - other.y
                guard abs(dx) < mx, abs(dy) < my else { continue }
                touched = true
                let ex = mx - abs(dx), ey = my - abs(dy)
                if (ex < ey) != (round > 8) { a.x += (dx < 0 ? -ex : ex) * 1.02 } else { a.y += (dy < 0 ? -ey : ey) * 1.02 }
            }
            a.x = min(0.86, max(0.14, a.x))
            a.y = min(0.9, max(0.1, a.y))
            if !touched { break }
        }
        return a
    }

    public static func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
    public static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, v)) }
    public static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    /// a에서 b까지 가는 동안 0에서 1로 부드럽게.
    public static func smooth(_ v: Double, _ a: Double, _ b: Double) -> Double {
        let k = clamp((v - a) / (b - a), 0, 1)
        return k * k * (3 - 2 * k)
    }

    /// 도착 직전에 살짝 넘쳤다가 돌아온다.
    public static func pop(_ k: Double) -> Double { k <= 0 ? 0 : k >= 1 ? 1 : 1 + 1.9 * pow(k - 1, 3) + 0.9 * pow(k - 1, 2) }

    /// 0이면 닫힌 카드, 1이면 펼친 폴더. 화면 폭의 36%에서 열리기 시작해 86%에서 다 열린다.
    public static func openness(_ node: MapNode, scale: Double, width: Double) -> Double {
        node.parent == nil ? 1 : clamp((node.box.w * scale / width - 0.36) / 0.5, 0, 1)
    }

    /// 화면 가운데가 들어가 있는 가장 깊은 폴더.
    public static func deepest(_ root: MapNode, x: Double, y: Double, scale: Double, width: Double) -> MapNode {
        var node = root
        while let next = node.kids.filter({ openness($0, scale: scale, width: width) > 0.5 && $0.box.contains(x, y) })
            .min(by: { hypot($0.box.midX - x, $0.box.midY - y) < hypot($1.box.midX - x, $1.box.midY - y) }) { node = next }
        return node
    }

    /// 화면 가운데가 폴더 안쪽에 있을수록 1. 끌어서 가장자리로 가면 0이 된다.
    public static func hold(_ node: MapNode, x: Double, y: Double, scale: Double, width: Double) -> Double {
        let away = max(abs(x - node.box.midX) / node.box.w, abs(y - node.box.midY) / node.box.h)
        return smooth(openness(node, scale: scale, width: width), 0.25, 0.8) * (1 - smooth(away, 0.12, 0.42))
    }

    /// 들어가 있는 폴더 곁의 다른 것들이 얼마나 보이는지. `kid`가 nil이면 부모의 가운데 카드와 선.
    /// 한 폴더에 들어가면 0이 되어 그 폴더만 남고, 끌고 나가는 동안 이웃이 다시 비친다.
    public static func presence(of kid: MapNode?, in node: MapNode, x: Double, y: Double, scale: Double, width: Double) -> Double {
        1 - (node.kids.filter { $0 !== kid }.map { hold($0, x: x, y: y, scale: scale, width: width) }.max() ?? 0)
    }

    /// 끌다가 손을 뗐을 때 붙을 폴더. `x`, `y`는 밀던 힘까지 더한 화면 가운데다.
    /// 전체 지도에서는 붙지 않고, 사진을 가까이 보는 중에는 그 폴더 안에서 자유롭다.
    public static func magnet(_ root: MapNode, from here: MapNode, x: Double, y: Double, scale: Double, width: Double) -> MapNode? {
        if here.parent != nil, here.kids.isEmpty, here.box.w * scale / width > 1.1, here.box.contains(x, y) { return nil }
        var best: (away: Double, node: MapNode)?
        func look(_ node: MapNode) {
            for kid in node.kids {
                let share = kid.box.w * scale / width
                if share > 0.5, share < 1.36 {
                    let away = hypot((x - kid.box.midX) / kid.box.w, (y - kid.box.midY) / kid.box.h)
                    if away < best?.away ?? .infinity { best = (away, kid) }
                }
                look(kid)
            }
        }
        look(root)
        return best?.node
    }

    public struct Hit {
        /// 손가락이 있는, 펼쳐진 폴더.
        public let open: MapNode
        /// 그 안의 닫힌 카드.
        public let card: MapNode?
        public let onHub: Bool
    }

    public static func hit(_ root: MapNode, x: Double, y: Double, scale: Double, width: Double, ignoring: String? = nil) -> Hit {
        var node = root
        while !node.kids.isEmpty {
            let near = node.kids
                .filter { $0.id != ignoring && abs(x - $0.box.midX) < $0.box.w / 2 && abs(y - $0.box.midY) < $0.box.h / 2 }
                .min { abs(x - $0.box.midX) + abs(y - $0.box.midY) < abs(x - $1.box.midX) + abs(y - $1.box.midY) }
            // 가운데 원에 바짝 붙은 폴더가 있어도 원 안을 누르면 원이다. 이미 펼쳐 들어간 폴더는 그대로 둔다.
            let u = node.box.w / 393, round = hypot(x - node.box.midX, y - node.box.midY) < 74 * u
            guard let near, !round || openness(near, scale: scale, width: width) >= 0.5 else {
                return Hit(open: node, card: nil, onHub: abs(x - node.box.midX) < 74 * u && abs(y - node.box.midY) < (node.tag == nil ? 95 : 102) * u)
            }
            if openness(near, scale: scale, width: width) < 0.5 { return Hit(open: node, card: near, onHub: false) }
            node = near
        }
        return Hit(open: node, card: nil, onHub: false)
    }

    /// 두 화면 사이를 날아가는 중간 모습. 확대하면서 옮겨도 목적지가 곧게 다가온다.
    public static func flight(from a: (s: Double, x: Double, y: Double), to b: (s: Double, x: Double, y: Double),
                              progress k: Double, gliding: Bool = false) -> (s: Double, x: Double, y: Double) {
        let zooms = abs(log(b.s / a.s)) > 0.02
        // 손을 떼며 이어지는 움직임은 멈칫하지 않고 바로 나아가다 잦아든다.
        let e = zooms && !gliding ? ease(k) : 1 - pow(1 - k, 3)
        let s = a.s * pow(b.s / a.s, e)
        let q = zooms ? (1 / s - 1 / a.s) / (1 / b.s - 1 / a.s) : e
        return (s, mix(a.x, b.x, q), mix(a.y, b.y, q))
    }
}

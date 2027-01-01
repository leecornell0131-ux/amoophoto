import Foundation

/// 지도에 올릴 사진 한 장.
public struct PlacePin: Equatable, Sendable {
    public var id: PhotoID
    public var point: GeoPoint
    public var date: Date
    public var isFavorite: Bool
    public init(_ id: PhotoID, _ point: GeoPoint, date: Date, isFavorite: Bool = false) { self.id = id; self.point = point; self.date = date; self.isFavorite = isFavorite }

    public init?(_ photo: Photo) {
        // 위치를 못 잡은 카메라가 적는 0,0은 위치가 없는 것으로 본다.
        guard let point = photo.place, abs(point.lat) <= 90, abs(point.lon) <= 180, abs(point.lat) + abs(point.lon) > 0.001 else { return nil }
        self.init(photo.id, point, date: photo.date, isFavorite: photo.isFavorite)
    }
}

extension GeoPoint {
    /// 반지름 1인 지구 위의 자리.
    public var onGlobe: SIMD3<Double> {
        let a = lat * .pi / 180, b = lon * .pi / 180
        return SIMD3(cos(a) * cos(b), cos(a) * sin(b), sin(a))
    }

    public init(onGlobe v: SIMD3<Double>) {
        let l = max(1e-12, (v * v).sum().squareRoot())
        self.init(asin(MapLayout.clamp(v.z / l, -1, 1)) * 180 / .pi, atan2(v.y, v.x) * 180 / .pi)
    }
}

/// 가까운 사진부터 차례로 이어 둔 나무. 화면에서는 두 가지 사이가 벌어진 만큼만 갈라 그리므로,
/// 확대 비율이 조금 바뀌면 사진도 조금만 움직인다. 단계가 없다.
public final class PlaceTree: Sendable {
    public struct Node: Sendable {
        /// 갈라지는 두 가지. 앞의 것이 더 크다.
        public let kids: (Int, Int)?
        /// `pins`에서 이 가지에 든 사진.
        public let pins: Range<Int>
        public let at: SIMD3<Double>
        /// 두 가지 사이의 거리. 지구 반지름이 1이다.
        public let gap: Double
        /// `pins`에서 대표 사진의 자리.
        public let cover: Int
        let leaves: Range<Int>
    }
    /// 이름의 자세함. 멀리서는 나라, 다음은 도시, 가까이에서는 사용자가 붙인 이름.
    public enum Detail: Int, Sendable { case land, city, spot }

    public let pins: [PlacePin]
    public let nodes: [Node]
    public let root: Int
    private struct Leaf: Sendable { var at: SIMD3<Double>; var pins: Range<Int>; var names: [String?] }
    private let leaves: [Leaf]
    private let lands: [String: Int]

    /// `most`는 한 번에 다루는 자리 수. 사진이 아무리 많아도 이만큼만 이어 보므로 늘 금방 끝난다.
    public init?(_ all: [PlacePin], names: PlaceNames = PlaceNames(), book: PlaceBook = .shared, most: Int = 4_000) {
        guard !all.isEmpty else { return nil }
        // 20m 안의 사진은 한자리로 본다. 자리가 너무 많으면 조금씩 넓힌다.
        struct Key: Hashable { var row, column: Int }
        var cell = 20.0, piles: [Key: [Int]] = [:]
        while true {
            piles.removeAll(keepingCapacity: true)
            for (i, pin) in all.enumerated() {
                let row = (pin.point.lat * 111_320 / cell).rounded(.down), wide = max(0.01, cos(row * cell / 111_320 * .pi / 180))
                piles[Key(row: Int(row), column: Int((pin.point.lon * 111_320 * wide / cell).rounded(.down))), default: []].append(i)
            }
            if piles.count <= max(1, most) { break }
            cell *= 1.6
        }
        let spots = piles.values.map { own in own.sorted { all[$0].date > all[$1].date } }.sorted { $0[0] < $1[0] }
        let places = spots.map { own -> SIMD3<Double> in
            let sum = own.reduce(SIMD3<Double>()) { $0 + all[$1].point.onGlobe }
            return sum / max(1e-12, (sum * sum).sum().squareRoot())
        }
        let covers = spots.map { own in own.first { all[$0].isFavorite } ?? own[0] }

        struct Branch { var kids: (Int, Int)?; var count: Int; var at: SIMD3<Double>; var gap: Double; var cover: Int }
        var branches = places.indices.map { Branch(kids: nil, count: spots[$0].count, at: places[$0], gap: 0, cover: covers[$0]) }
        var home = Array(places.indices), top = home
        func find(_ i: Int) -> Int {
            var i = i
            while home[i] != i { home[i] = home[home[i]]; i = home[i] }
            return i
        }
        for (a, b) in Self.links(places) {
            let a = find(a), b = find(b)
            var one = top[a], two = top[b]
            if (branches[one].count, two) < (branches[two].count, one) { swap(&one, &two) }
            let p = branches[one], q = branches[two], sum = p.at * Double(p.count) + q.at * Double(q.count), away = p.at - q.at
            branches.append(Branch(kids: (one, two), count: p.count + q.count, at: sum / max(1e-12, (sum * sum).sum().squareRoot()),
                                   gap: max((away * away).sum().squareRoot(), p.gap, q.gap), cover: p.cover))
            home[b] = a
            top[a] = branches.count - 1
        }

        // 가지마다 제 사진이 한 줄로 이어지도록 늘어놓는다. 가지가 아주 깊을 수 있어 되부르지 않고 쌓아 가며 돈다.
        var pins: [PlacePin] = [], leaves: [Leaf] = [], place = [Int](repeating: 0, count: all.count)
        pins.reserveCapacity(all.count)
        var from = [Int](repeating: 0, count: branches.count), first = from, last = from, until = from
        var stack = [(branches.count - 1, false)], lands: [String: Int] = [:]
        while let (i, done) = stack.popLast() {
            if done { until[i] = pins.count; last[i] = leaves.count; continue }
            from[i] = pins.count
            first[i] = leaves.count
            stack.append((i, true))
            if let (a, b) = branches[i].kids { stack.append((b, false)); stack.append((a, false)); continue }
            for j in spots[i] { place[j] = pins.count; pins.append(all[j]) }
            let point = GeoPoint(onGlobe: places[i]), area = book.name(of: point), land = book.land(of: point)
            let city = area.map { names.areas[$0] ?? $0 }
            leaves.append(Leaf(at: places[i], pins: from[i]..<pins.count, names: [land ?? city, city ?? land, names.mark(near: point)?.name ?? city ?? land]))
            if let land { lands[land, default: 0] += spots[i].count }
        }
        self.pins = pins
        self.leaves = leaves
        self.lands = lands
        nodes = branches.indices.map { i in
            Node(kids: branches[i].kids, pins: from[i]..<until[i], at: branches[i].at, gap: branches[i].gap, cover: place[branches[i].cover], leaves: first[i]..<last[i])
        }
        root = nodes.count - 1
    }

    /// 모든 자리를 잇는 가장 짧은 선들. 짧은 것부터.
    private static func links(_ places: [SIMD3<Double>]) -> [(Int, Int)] {
        let n = places.count
        guard n > 1 else { return [] }
        var near = [Double](repeating: .infinity, count: n), from = [Int](repeating: 0, count: n), left = Array(1..<n), made: [(d: Double, a: Int, b: Int)] = []
        made.reserveCapacity(n - 1)
        var now = 0
        places.withUnsafeBufferPointer { places in
            near.withUnsafeMutableBufferPointer { near in
                from.withUnsafeMutableBufferPointer { from in
                    left.withUnsafeMutableBufferPointer { left in
                        var count = n - 1
                        while count > 0 {
                            var best = 0, least = Double.infinity
                            let here = places[now]
                            for s in 0..<count {
                                let j = left[s], v = places[j] - here, d = v.x * v.x + v.y * v.y + v.z * v.z
                                if d < near[j] { near[j] = d; from[j] = now }
                                if near[j] < least { least = near[j]; best = s }
                            }
                            now = left[best]
                            made.append((least, from[now], now))
                            count -= 1
                            left[best] = left[count]
                        }
                    }
                }
            }
        }
        return made.sorted { ($0.d, $0.b) < ($1.d, $1.b) }.map { ($0.a, $0.b) }
    }

    public func ids(_ node: Int) -> [PhotoID] { pins[nodes[node].pins].map(\.id) }

    /// 가지에 든 자리들. 화면에 맞출 때 쓴다.
    public func points(_ node: Int) -> [GeoPoint] { leaves[nodes[node].leaves].map { GeoPoint(onGlobe: $0.at) } }

    // MARK: 이름

    /// "서울", "서울 외 1곳". 여러 가지를 한꺼번에 부를 수도 있다. 한 나라의 사진을 다 품고 있으면 나라 이름으로 부른다.
    public func name(_ own: [Int], _ detail: Detail) -> String? {
        func tally(_ detail: Detail) -> [(name: String, count: Int)] {
            var counts: [String: Int] = [:]
            for i in own { for leaf in leaves[nodes[i].leaves] { if let name = leaf.names[detail.rawValue] { counts[name, default: 0] += leaf.pins.count } } }
            return counts.map { ($0.key, $0.value) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
        }
        func say(_ all: [(name: String, count: Int)]) -> String? { all.first.map { all.count == 1 ? $0.name : "\($0.name) 외 \(all.count - 1)곳" } }
        let land = tally(.land)
        guard land.count == 1, detail != .land else { return say(land) }
        let city = tally(.city)
        if city.count > 1 { return lands[land[0].name] == land[0].count ? land[0].name : say(city) }
        guard detail == .spot else { return say(city) }
        let spot = tally(.spot)
        return spot.count == 1 ? spot[0].name : say(city)
    }

    // MARK: 펼치기

    public struct Item: Sendable {
        public var node: Int
        public var x, y: Double
        /// 핀 한 변.
        public var w: Double
        /// 이쪽 면에 보이는 정도.
        public var on: Double
        /// 여기 묶인 사진 수.
        public var count: Int
    }

    /// 두 가지 사이가 화면에서 이만큼 벌어지면 갈라지기 시작해서, 이만큼이면 다 갈라진다.
    public static let parting = (from: 72.0, to: 92.0)
    public static func width(_ count: Int) -> Double { 42 + min(20, log10(Double(max(1, count))) * 8.5) }

    /// 나무를 내려가며 벌어진 만큼만 가른다. 다 갈라지기 전까지 두 가지는 한자리에서 미끄러져 나온다.
    public func spread(_ look: GlobeLook) -> [Item] {
        var made: [Item] = []
        func item(_ i: Int) -> Item {
            let p = look.project(nodes[i].at), n = nodes[i].pins.count
            return Item(node: i, x: p.x, y: p.y, w: Self.width(n), on: p.on, count: n)
        }
        var stack = [(item(root), 1.0)]
        while let (o, alpha) = stack.popLast() {
            let node = nodes[o.node], u = node.kids == nil ? 0 : MapLayout.smooth(node.gap * look.scale, Self.parting.from, Self.parting.to)
            guard u > 0, let (a, b) = node.kids else {
                if o.on * alpha > 0 { var o = o; o.on *= alpha; made.append(o) }
                continue
            }
            for (kid, fresh) in [(a, false), (b, true)] {
                var t = item(kid)
                t.x = MapLayout.mix(o.x, t.x, u)
                t.y = MapLayout.mix(o.y, t.y, u)
                t.w = MapLayout.mix(o.w, t.w, u)
                t.on = MapLayout.mix(o.on, t.on, u)
                stack.append((t, alpha * (fresh ? MapLayout.smooth(u, 0, 0.18) : 1)))
            }
        }
        return made
    }

    /// 더 다가가면 갈라지는 묶음인지.
    public func parts(_ node: Int, _ globe: Globe) -> Bool { nodes[node].kids != nil && nodes[node].gap * globe.scale(at: Globe.most * 0.86) > Self.parting.from + 16 }

    /// 묶음이 갈라져 보이도록 다가갈 자리.
    public func approach(_ node: Int, _ globe: Globe) -> Globe.Goal {
        var goal = globe.fit(points(node), fill: 0.56)
        let split = Self.parting.to / max(1e-12, nodes[node].gap * globe.scale(at: 1)) * 0.95
        goal.k = MapLayout.clamp(max(goal.k, globe.k * 1.7, split), Globe.whole, Globe.most * 0.86)
        return goal
    }
}

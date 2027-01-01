import Foundation

/// 우주 한가운데의 일식이 지구가 되고 동네까지 이어서 확대되는 카메라.
/// 확대 비율 `k` 하나가 처음부터 끝까지를 정한다. 1이 일식, 2.6이 지구, 수천이면 도시, 수만이면 골목이다.
public struct Globe: Sendable {
    public struct Goal: Equatable, Sendable {
        public var lat, lon, k: Double
        public init(lat: Double, lon: Double, k: Double) { self.lat = lat; self.lon = lon; self.k = k }
    }

    public static let home = 1.0, whole = 2.6, most = 60_000.0
    /// 여기까지 오므리고 손을 떼면 우주로 돌아간다.
    public static let exit = 1.32
    /// 둥근 지구를 납작한 지도로 펴는 구간. 그 뒤로는 애플 지도와 점 하나까지 같은 자리다.
    public static let flattening = (from: 9.0, to: 20.0)

    public private(set) var width, height: Double
    /// 우주 가운데 원의 반지름. 지구는 정확히 이 크기에서 시작한다.
    public private(set) var disc: Double
    public var k = 1.0
    public var lat = 30.0, lon = 127.0
    /// 공을 그릴 수 없을 때는 처음부터 납작한 지도로 본다.
    public var paper = false

    public init(width: Double, height: Double, disc: Double) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.disc = max(1, disc)
    }

    /// 눈에서 화면까지. 클수록 지구가 덜 둥글어 보인다.
    private var eye: Double { width * 2.5 }
    /// `k`에서 지구 반지름이 화면 몇 점인지. 지도의 축척이다.
    public func scale(at k: Double) -> Double {
        let q = eye / disc
        return eye / ((1 + q * q).squareRoot() - 1) * k
    }

    /// 0이면 우주, 1이면 지구. 손가락을 그대로 따라오므로 오므리면 되감긴다.
    public static func dive(_ k: Double) -> Double {
        let u = MapLayout.clamp(log(max(k, 0.01) / 1.03) / log(2.45 / 1.03), 0, 1)
        return MapLayout.mix(u, MapLayout.smooth(u, 0, 1), 0.35)
    }
    public var dive: Double { Self.dive(k) }

    public var look: GlobeLook {
        let away = 1 - dive, s = scale(at: k)
        // 들어오는 동안 지구가 돌며 목적지가 앞으로 온다.
        return GlobeLook(width: width, height: height, eye: eye, scale: s,
                         lat: lat * (1 - away * away * 0.6), lon: lon - away * away * 78,
                         flat: paper ? 1 : MapLayout.smooth(log(k), log(Self.flattening.from), log(Self.flattening.to)))
    }

    /// 동쪽으로 몇 도 돌아야 하는지. 날짜 변경선을 넘는 쪽이 가까우면 그쪽으로 간다.
    public static func turn(_ a: Double, _ b: Double) -> Double {
        let d = (b - a + 540).truncatingRemainder(dividingBy: 360)
        return (d < 0 ? d + 360 : d) - 180
    }

    private mutating func seat() {
        lat = MapLayout.clamp(lat, -78, 78)
        lon = Self.turn(0, lon)
    }

    /// 손가락 아래의 땅이 손가락을 따라온다. `a`에서 `b`로 옮기며 `zoom`배 확대한다.
    public mutating func grip(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), zoom: Double = 1) {
        let before = look.pick(a.x, a.y)
        k = MapLayout.clamp(k * zoom, 0.86, Self.most)
        let now = look, held = MapLayout.smooth(k, 1.15, 2)
        if let before, now.pick(b.x, b.y) != nil {
            // 공 위에서는 한 번에 딱 맞지 않아 몇 번 다가간다.
            var there = self
            for _ in 0..<4 {
                guard let after = there.look.pick(b.x, b.y) else { break }
                there.lon += Self.turn(after.lon, before.lon)
                there.lat = MapLayout.clamp(there.lat + before.lat - after.lat, -78, 78)
            }
            lon += Self.turn(lon, there.lon) * held
            lat += (there.lat - lat) * held
        } else {
            // 지구 밖의 하늘을 잡고 끌면 지구가 공처럼 돈다.
            let p = held / now.scale * 180 / .pi
            lon -= (b.x - a.x) * p
            lat += (b.y - a.y) * p
        }
        seat()
    }

    /// 자리들이 한눈에 들어오는 곳. 지구 여기저기에 흩어져 있으면 지구 전체를 본다.
    public func fit(_ points: [GeoPoint], fill: Double = 0.62) -> Goal {
        let space = Goal(lat: 30, lon: 127, k: Self.whole)
        guard let first = points.first else { return space }
        var south = first.lat, north = south, west = 0.0, east = 0.0
        for p in points {
            let l = Self.turn(first.lon, p.lon)
            south = min(south, p.lat); north = max(north, p.lat); west = min(west, l); east = max(east, l)
        }
        let middle = (south + north) / 2, about = Self.turn(0, first.lon + (west + east) / 2)
        if max(east - west, north - south) > 48 { return Goal(lat: MapLayout.clamp(middle, -35, 35), lon: about, k: Self.whole) }
        let w = (east - west) * .pi / 180 * cos(middle * .pi / 180), h = (north - south) * .pi / 180
        let s = min(width * fill / max(w, 1e-9), max(80, height - 170) * 0.92 / max(h, 1e-9))
        return Goal(lat: middle, lon: about, k: MapLayout.clamp(s / scale(at: 1), Self.whole, Self.most * 0.12))
    }
}

/// 어느 한 순간의 지구. 땅과 화면을 서로 바꾼다.
public struct GlobeLook: Sendable {
    public let width, height, eye, scale, lat, lon: Double
    /// 0이면 둥근 지구, 1이면 납작한 지도.
    public let flat: Double
    /// 화면의 오른쪽, 위, 앞이 지구에서 어느 쪽인지.
    public let east, north, up: SIMD3<Double>
    /// 눈에서 땅까지와, 눈에서 지구 한가운데까지. 지구 반지름이 1이다.
    public let near, deep: Double
    /// 화면에 보이는 지구의 반지름.
    public let radius: Double
    /// 납작한 지도에서 가운데의 자리와 한 단위의 크기. 애플 지도가 실제로 놓인 자리로 바꿔 끼울 수 있다.
    public var sheet: Sheet
    public struct Sheet: Equatable, Sendable {
        public var x, y, unit: Double
        public init(x: Double, y: Double, unit: Double) { self.x = x; self.y = y; self.unit = unit }
    }

    init(width: Double, height: Double, eye: Double, scale: Double, lat: Double, lon: Double, flat: Double) {
        self.width = width
        self.height = height
        self.eye = eye
        self.scale = scale
        self.lat = lat
        self.lon = lon
        self.flat = flat
        let a = lat * .pi / 180, b = lon * .pi / 180
        east = SIMD3(-sin(b), cos(b), 0)
        north = SIMD3(-sin(a) * cos(b), -sin(a) * sin(b), cos(a))
        up = SIMD3(cos(a) * cos(b), cos(a) * sin(b), sin(a))
        near = eye / scale
        deep = 1 + near
        radius = eye / (near * (2 + near)).squareRoot()
        sheet = Sheet(x: b, y: Self.rise(a), unit: scale * cos(a))
    }

    private func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
    /// 메르카토르 지도에서 위도의 높이.
    static func rise(_ lat: Double) -> Double { asinh(tan(MapLayout.clamp(lat, -1.48, 1.48))) }

    public func project(_ v: SIMD3<Double>) -> (x: Double, y: Double, on: Double) {
        var x = 0.0, y = 0.0, on = 0.0
        if flat < 1 {
            let z = dot(v, up), w = eye / max(1e-9, deep - z)
            x = width / 2 + dot(v, east) * w
            y = height / 2 - dot(v, north) * w
            on = MapLayout.smooth(z - 1 / deep, 0, 0.1 * min(1, near))
        }
        guard flat > 0 else { return (x, y, on) }
        var across = atan2(v.y, v.x) - sheet.x
        across -= (across / (2 * .pi)).rounded() * 2 * .pi
        let u = width / 2 + across * sheet.unit, t = height / 2 - (Self.rise(asin(MapLayout.clamp(v.z, -1, 1))) - sheet.y) * sheet.unit
        // 지구 뒷면에 있던 곳은 지도로 펴지는 동안 멀리서 끌려오지 않게 바로 제자리에서 나타난다.
        if on == 0 { return (u, t, MapLayout.smooth(flat, 0.8, 1)) }
        return (MapLayout.mix(x, u, flat), MapLayout.mix(y, t, flat), MapLayout.mix(on, 1, flat))
    }

    /// 화면의 점이 가리키는 땅. 하늘이면 nil.
    public func pick(_ px: Double, _ py: Double) -> GeoPoint? {
        guard var land = guess(px, py) else { return nil }
        // 펴지는 동안은 두 모습을 섞은 값이라 몇 번 되짚어 손가락 바로 아래로 맞춘다.
        if flat > 0, flat < 1 {
            var x = px, y = py
            for _ in 0..<3 {
                let seen = project(land.onGlobe)
                x += px - seen.x
                y += py - seen.y
                guard let next = guess(x, y) else { break }
                land = next
            }
        }
        return land
    }

    private func guess(_ px: Double, _ py: Double) -> GeoPoint? {
        let a = (px - width / 2) / eye, b = (height / 2 - py) / eye
        var round: SIMD3<Double>?
        if flat < 1 {
            let l = (a * a + b * b + 1).squareRoot(), reach = deep / l, k = reach * reach - near * (2 + near)
            if k >= 0 {
                let t = (reach - k.squareRoot()) / l
                round = east * (a * t) + north * (b * t) + up * (deep - t)
            }
        }
        guard flat > 0 else { return round.map(GeoPoint.init(onGlobe:)) }
        let lon = sheet.x + (px - width / 2) / sheet.unit, lat = atan(sinh(sheet.y - (py - height / 2) / sheet.unit))
        let sheet = SIMD3(cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        guard let round else { return GeoPoint(onGlobe: sheet) }
        return GeoPoint(onGlobe: round * (1 - flat) + sheet * flat)
    }
}

/// 먼 곳으로 갈 때는 한 번 물러났다가 다가간다.
public struct GlobeFlight: Sendable {
    let from, to: Globe.Goal
    let rise: Double
    public let time: Double
    private(set) public var t = 0.0

    public init(_ globe: Globe, to goal: Globe.Goal, time: Double? = nil) {
        from = Globe.Goal(lat: globe.lat, lon: globe.lon, k: globe.k)
        to = goal
        let east = Globe.turn(from.lon, to.lon) * cos(to.lat * .pi / 180), way = hypot(east, to.lat - from.lat) * .pi / 180 * globe.scale(at: 1), least = min(from.k, to.k)
        let wanted = globe.dive > 0.5 ? max(0, log(max(1e-9, way * least / (globe.width * 1.4)))) : 0
        rise = min(wanted, max(0, log(least / 1.9)))
        self.time = time ?? MapLayout.clamp(0.7 + abs(log(to.k / from.k)) * 0.23 + rise * 0.26, 0.7, 3)
    }

    /// 다 왔으면 참.
    public mutating func step(_ dt: Double, _ globe: inout Globe) -> Bool {
        t = min(1, t + dt / max(0.01, time))
        // 우주를 드나들 때는 처음과 끝을 더 천천히 한다.
        let e = from.k < 1.8 || to.k < 1.8 ? MapLayout.mix(t, 0.5 - cos(.pi * t) / 2, 0.7) : MapLayout.ease(t)
        globe.k = exp(MapLayout.mix(log(from.k), log(to.k), e) - rise * 4 * e * (1 - e))
        let steady = rise > 0.01 || abs(log(to.k / from.k)) < 0.05
        let u = steady ? e : (1 / from.k - 1 / globe.k) / (1 / from.k - 1 / to.k)
        let w = from.k < 1.8 ? MapLayout.smooth(e, 0, 0.8) : to.k < 1.8 ? MapLayout.smooth(e, 0, 1) : u
        globe.lon = Globe.turn(0, from.lon + Globe.turn(from.lon, to.lon) * w)
        globe.lat = MapLayout.mix(from.lat, to.lat, w)
        return t >= 1
    }
}

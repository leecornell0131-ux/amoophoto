import Foundation

public struct GeoPoint: Codable, Equatable, Hashable, Sendable {
    public var lat: Double
    public var lon: Double
    public init(_ lat: Double, _ lon: Double) { self.lat = lat; self.lon = lon }

    /// 킬로미터.
    public func distance(to other: GeoPoint) -> Double {
        let r = Double.pi / 180, a = sin((other.lat - lat) * r / 2), b = sin((other.lon - lon) * r / 2)
        return 12_742 * asin(min(1, (a * a + cos(lat * r) * cos(other.lat * r) * b * b).squareRoot()))
    }
}

/// 폴더를 나누어 보는 방식. 폴더를 새로 만들지 않고 보는 모양만 바꾸므로 끄면 그대로 돌아온다.
public enum Lens: String, Codable, Sendable { case age, place, days }

/// 사용자가 장소에 붙인 이름. "집", "회사".
public struct PlaceNames: Codable, Equatable, Sendable {
    public struct Mark: Codable, Equatable, Sendable { public var name: String; public var point: GeoPoint }
    /// 지역 이름을 바꾼 것.
    public var areas: [String: String] = [:]
    /// 한 지점에 붙인 이름. 이 근처 사진은 지역 이름보다 이 이름이 먼저다.
    public var marks: [Mark] = []
    public init() {}

    static let reach = 0.8

    func mark(near point: GeoPoint) -> Mark? {
        marks.map { ($0, $0.point.distance(to: point)) }.filter { $0.1 <= Self.reach }.min { $0.1 < $1.1 }?.0
    }

    public mutating func set(_ name: String, for split: Split) {
        switch split.place {
        case .area(let area)?: areas[area] = name == area ? nil : name
        case .spot(let point)?:
            marks.removeAll { $0.point.distance(to: point) <= Self.reach }
            marks.append(Mark(name: name, point: point))
        case nil: break
        }
    }
}

/// 나눈 묶음 하나.
public struct Split: Equatable, Sendable {
    public enum Place: Equatable, Sendable { case area(String), spot(GeoPoint) }
    public var name: String
    /// 이름을 바꿀 수 있는 장소.
    public var place: Place?
    /// 받은 순서 그대로.
    public var photos: [Photo]

    public static let unknownPlace = "장소 모름"

    /// 생일을 기준으로 나눈다. 어린 순서.
    public static func byAge(_ photos: [Photo], birthday: Date, calendar: Calendar = .current) -> [Split] {
        let born = calendar.startOfDay(for: birthday)
        var piles: [Int: [Photo]] = [:]
        for photo in photos {
            let day = calendar.startOfDay(for: photo.date)
            let months = calendar.dateComponents([.month], from: born, to: day).month ?? 0
            piles[day < born ? -2 : months < 7 ? -1 : months < 12 ? 0 : months / 12, default: []].append(photo)
        }
        return piles.sorted { $0.key < $1.key }.map { key, own in
            Split(name: key == -2 ? "태어나기 전" : key == -1 ? "6개월까지" : key == 0 ? "7~12개월" : "\(key)살", place: nil, photos: own)
        }
    }

    /// 찍은 곳으로 나눈다. 많은 순서이고, 여덟 묶음을 넘으면 나머지를 합친다. 위치가 없는 사진은 맨 뒤다.
    public static func byPlace(_ photos: [Photo], book: PlaceBook, names: PlaceNames) -> [Split] {
        var known: [String: Split] = [:], lost: [Photo] = []
        for photo in photos {
            guard let point = photo.place else { lost.append(photo); continue }
            if let mark = names.mark(near: point) {
                known[mark.name, default: Split(name: mark.name, place: .spot(mark.point), photos: [])].photos.append(photo)
            } else if let area = book.name(of: point) {
                let name = names.areas[area] ?? area
                known[name, default: Split(name: name, place: .area(area), photos: [])].photos.append(photo)
            } else { lost.append(photo) }
        }
        var made = Array(known.values)
        // 모두 한 도시라면 도시 안에서 가까운 곳끼리 나눈다. 집과 회사가 같은 도시일 때 쓸모 있다.
        if made.count == 1, case .area? = made[0].place { made = near(made[0]) }
        made.sort { ($1.photos.count, $0.name) < ($0.photos.count, $1.name) }
        if made.count + (lost.isEmpty ? 0 : 1) > 8 {
            let rest = Set(made[6...].flatMap(\.photos).map(\.id))
            made = Array(made[..<6]) + [Split(name: "다른 곳", place: nil, photos: photos.filter { rest.contains($0.id) })]
        }
        if !lost.isEmpty { made.append(Split(name: unknownPlace, place: nil, photos: lost)) }
        return made
    }

    private static func near(_ city: Split) -> [Split] {
        var piles: [(at: GeoPoint, photos: [Photo])] = []
        for photo in city.photos {
            guard let point = photo.place else { continue }
            if let i = piles.firstIndex(where: { $0.at.distance(to: point) <= 1.5 }) { piles[i].photos.append(photo) } else { piles.append((point, [photo])) }
        }
        guard piles.count > 1 else { return [city] }
        return piles.sorted { $0.photos.count > $1.photos.count }.enumerated().map {
            Split(name: "\(city.name) \($0.offset + 1)", place: .spot($0.element.at), photos: $0.element.photos)
        }
    }
}

/// 위치를 지역 이름으로 바꾼다. 앱에 든 표만 보므로 위치가 밖으로 나가지 않는다.
public final class PlaceBook: @unchecked Sendable {
    private struct Area { var name: String; var box: (Double, Double, Double, Double); var line: [Double] }
    private struct City { var name: String; var at: GeoPoint; var weight: Double; var land: String? }
    private struct File: Decodable {
        var areas: [Pair], cities: [Row], lands: [String]
        struct Pair: Decodable {
            var name: String, lines: [[Double]]
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                name = try c.decode(String.self)
                lines = try c.decode([[Double]].self)
            }
        }
        struct Row: Decodable {
            var name: String, lat: Double, lon: Double, people: Double, land: Int
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                name = try c.decode(String.self)
                lat = try c.decode(Double.self)
                lon = try c.decode(Double.self)
                people = try c.decode(Double.self)
                land = try c.decode(Int.self)
            }
        }
    }

    public static let shared = PlaceBook()

    private var areas: [Area] = [], cities: [City] = []
    private var known: [Int: (name: String?, land: String?)] = [:]
    private let lock = NSLock()

    init() {
        guard let url = Bundle.module.url(forResource: "places", withExtension: "json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        for pair in file.areas {
            for line in pair.lines {
                var box = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
                for i in stride(from: 0, to: line.count - 1, by: 2) {
                    box = (min(box.0, line[i]), min(box.1, line[i + 1]), max(box.2, line[i]), max(box.3, line[i + 1]))
                }
                areas.append(Area(name: pair.name, box: box, line: line))
            }
        }
        cities = file.cities.map { City(name: $0.name, at: GeoPoint($0.lat / 1000, $0.lon / 1000), weight: log10(max(1_000, $0.people)) - 2, land: file.lands.indices.contains($0.land) ? file.lands[$0.land] : nil) }
    }

    /// "부산", "화성", "후쿠오카". 바다 한가운데처럼 가까운 곳이 없으면 nil.
    public func name(of point: GeoPoint) -> String? { find(point).name }

    /// "대한민국", "일본".
    public func land(of point: GeoPoint) -> String? { find(point).land }

    private func find(_ point: GeoPoint) -> (name: String?, land: String?) {
        lock.lock()
        defer { lock.unlock() }
        // 200m쯤으로 뭉쳐 기억한다. 사진이 수만 장이어도 실제로 찾는 곳은 많지 않다.
        let key = Int((point.lat + 90) * 500) * 1_000_000 + Int((point.lon + 180) * 500)
        if let hit = known[key] { return hit }
        let home = korea(point), city = home == nil ? world(point) : nil
        let found = home == nil ? (city?.name, city?.land) : (home, "대한민국")
        known[key] = found
        return found
    }

    private func korea(_ p: GeoPoint) -> String? {
        guard (32.8...38.7).contains(p.lat), (124.4...132).contains(p.lon) else { return nil }
        let x = p.lon * 1000, y = p.lat * 1000
        for a in areas where x >= a.box.0 && x <= a.box.2 && y >= a.box.1 && y <= a.box.3 {
            var inside = false, j = a.line.count - 2
            for i in stride(from: 0, to: a.line.count - 1, by: 2) {
                let xi = a.line[i], yi = a.line[i + 1], xj = a.line[j], yj = a.line[j + 1]
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { inside.toggle() }
                j = i
            }
            if inside { return a.name }
        }
        // 해안선을 줄여 그려서 바닷가는 살짝 벗어날 수 있다. 가장 가까운 경계로 본다.
        var best = (name: String?.none, d: 6.0)
        for a in areas where x > a.box.0 - 80 && x < a.box.2 + 80 && y > a.box.1 - 80 && y < a.box.3 + 80 {
            for i in stride(from: 0, to: a.line.count - 1, by: 2) {
                let d = GeoPoint(a.line[i + 1] / 1000, a.line[i] / 1000).distance(to: p)
                if d < best.d { best = (a.name, d) }
            }
        }
        return best.name
    }

    /// 큰 도시일수록 조금 더 멀리까지 그 도시로 본다.
    private func world(_ p: GeoPoint) -> City? {
        var best = (city: City?.none, score: Double.infinity)
        for city in cities where abs(city.at.lat - p.lat) < 1.4 {
            let d = city.at.distance(to: p)
            if d < 120, d / city.weight < best.score { best = (city, d / city.weight) }
        }
        return best.city
    }
}

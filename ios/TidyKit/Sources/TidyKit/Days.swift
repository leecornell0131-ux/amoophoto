import Foundation

/// 폴더에 넣는 기념일. 사귄 날과 결혼한 날을 둘 다 넣을 수 있고, 첫날을 1일로 센다.
public struct Days: Codable, Equatable, Sendable {
    public enum Mark: String, Codable, CaseIterable, Sendable { case met, wed }

    public var met: Date?
    public var wed: Date?
    /// 숫자로 보여 줄 날.
    public var base = Mark.met
    public var shown = true

    public init(met: Date? = nil, wed: Date? = nil, base: Mark = .met, shown: Bool = true) {
        self.met = met
        self.wed = wed
        self.base = base
        self.shown = shown
    }

    public subscript(mark: Mark) -> Date? {
        get { mark == .met ? met : wed }
        set { if mark == .met { met = newValue } else { wed = newValue } }
    }

    public var isEmpty: Bool { met == nil && wed == nil }
    public var both: Bool { met != nil && wed != nil }

    /// 실제로 세는 날. 고른 날이 비었으면 있는 쪽을 쓴다.
    public var counting: Mark? { self[base] != nil ? base : met != nil ? .met : wed != nil ? .wed : nil }

    /// 첫날이 1이다. 그 전은 0과 음수.
    public static func number(of date: Date, from start: Date, calendar: Calendar = .current) -> Int {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: date)).day ?? 0
        return days + 1
    }

    /// "D+123". 기념일 전 사진은 며칠 전인지 "D-5".
    public func words(on date: Date, calendar: Calendar = .current) -> String? {
        guard shown, date > .distantPast, let mark = counting, let start = self[mark] else { return nil }
        let n = Self.number(of: date, from: start, calendar: calendar)
        return n > 0 ? "D+\(n)" : "D-\(1 - n)"
    }
}

public extension Split {
    /// 기념일을 기준으로 나눈다. 오래된 순서. 결혼한 날이 있으면 그날부터는 결혼으로 센다.
    static func byDays(_ photos: [Photo], _ days: Days, calendar: Calendar = .current) -> [Split] {
        func years(_ start: Date, _ date: Date) -> Int { calendar.dateComponents([.year], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: date)).year ?? 0 }
        var piles: [Int: [Photo]] = [:]
        for photo in photos {
            let day = calendar.startOfDay(for: photo.date), key: Int
            if let wed = days.wed, day >= calendar.startOfDay(for: wed) { key = 1_000 + years(wed, day) }
            else if let met = days.met {
                let n = Days.number(of: day, from: met, calendar: calendar)
                key = n < 1 ? -1 : n <= 100 ? 0 : 1 + years(met, day)
            } else { key = -1 }
            piles[key, default: []].append(photo)
        }
        return piles.sorted { $0.key < $1.key }.map { key, own in
            let name = key == -1 ? (days.met == nil ? "결혼 전" : "만나기 전") : key == 0 ? "100일까지" : key == 1 ? "1주년까지"
                : key < 1_000 ? "\(key - 1)주년부터" : key == 1_000 ? "결혼하고 1년" : "결혼 \(key - 999)년째"
            return Split(name: name, place: nil, photos: own)
        }
    }
}

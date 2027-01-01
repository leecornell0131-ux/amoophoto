import Foundation

public struct FolderRule: Codable, Equatable, Sendable {
    public var folder: FolderID
    public var category: String
    public init(folder: FolderID, category: String) {
        self.folder = folder
        self.category = category
    }
}

/// 사용자가 직접 정한 것. 자동 분류가 덮어쓰지 않는다.
public struct Decisions: Codable, Equatable, Sendable {
    /// 폴더에서 직접 뺀 사진. 다시 넣자고 하지 않는다.
    public var removed: [FolderID: Set<PhotoID>] = [:]
    /// "묻지 않기"를 누른 종류.
    public var mutedCategories: Set<String> = []
    public init() {}
}

public struct FolderSuggestion: Equatable, Sendable {
    public let category: String
    public let photos: [Photo]
    public let days: Int
}

public struct MonthlyPlan: Equatable, Sendable {
    public struct Filing: Equatable, Sendable {
        public let folder: FolderID
        public var photos: [Photo]
    }

    public let newPhotos: [Photo]
    public var filings: [Filing]
    /// 확실하지 않아 "이 사진도 맞아요?"라고 물을 사진. 미리 넣지 않는다.
    public let questions: [Filing]
    public let suggestions: [FolderSuggestion]
    public var similar: [SimilarGroup]
    public let screenshots: [Photo]
    /// 사용자가 스크린샷에서 고른 사진. 처음에는 항상 비어 있다.
    public var chosenScreenshots: Set<PhotoID> = []

    public var selectedForDeletion: [Photo] {
        similar.flatMap(\.preselected) + screenshots.filter { chosenScreenshots.contains($0.id) }
    }

    /// 곧 지울 사진은 폴더에 넣지 않는다.
    public var filingsToApply: [Filing] {
        let deleting = Set(selectedForDeletion.map(\.id))
        return filings.compactMap { filing in
            let left = filing.photos.filter { !deleting.contains($0.id) }
            return left.isEmpty ? nil : Filing(folder: filing.folder, photos: left)
        }
    }
}

public struct MonthlyPlanner: Sendable {
    public var finder: SimilarFinder
    public var examples: ExampleMatcher?
    public var minimumPhotos = 20
    public var minimumDays = 2
    public var calendar: Calendar

    public init(finder: SimilarFinder, examples: ExampleMatcher? = nil, calendar: Calendar = .current) {
        self.finder = finder
        self.examples = examples
        self.calendar = calendar
    }

    /// `lastTidied` 뒤에 찍은 사진만 본다. 건너뛴 달도 한 번에 들어온다. 처음이면 nil로 전부 본다.
    public func plan(library: [Photo], since lastTidied: Date?, rules: [FolderRule],
                     exampleRules: [ExampleRule] = [], decisions: Decisions) -> MonthlyPlan {
        let new = library
            .filter { photo in lastTidied.map { photo.date > $0 } ?? true }
            .sorted { ($0.date, $0.id) > ($1.date, $1.id) }

        var folders: [FolderID] = []
        for id in rules.map(\.folder) + exampleRules.map(\.folder) where !folders.contains(id) { folders.append(id) }

        var filings: [MonthlyPlan.Filing] = []
        var questions: [MonthlyPlan.Filing] = []
        for folder in folders {
            let categories = Set(rules.filter { $0.folder == folder }.map(\.category))
            let learned = exampleRules.filter { $0.folder == folder }
            let removed = decisions.removed[folder] ?? []
            var sure: [Photo] = [], ask: [Photo] = []
            for photo in new where !photo.folders.contains(folder) && !removed.contains(photo.id) {
                let matches = learned.compactMap { examples?.match(photo, $0) }
                if !photo.categories.isDisjoint(with: categories) || matches.contains(.sure) {
                    sure.append(photo)
                } else if matches.contains(.ask) {
                    ask.append(photo)
                }
            }
            if !sure.isEmpty { filings.append(.init(folder: folder, photos: sure)) }
            if !ask.isEmpty { questions.append(.init(folder: folder, photos: ask)) }
        }

        return MonthlyPlan(
            newPhotos: new,
            filings: filings,
            questions: questions,
            suggestions: suggestions(in: library, rules: rules, decisions: decisions),
            similar: finder.groups(in: new),
            screenshots: new.filter { $0.kind == .screenshot }
        )
    }

    /// 같은 종류가 충분히 쌓였고 서로 다른 날에 찍혔을 때만 새 폴더를 묻는다.
    public func suggestions(in library: [Photo], rules: [FolderRule], decisions: Decisions) -> [FolderSuggestion] {
        let covered = Set(rules.map(\.category)).union(decisions.mutedCategories)
        var piles: [String: [Photo]] = [:]
        for photo in library where photo.folders.isEmpty {
            for category in photo.categories.subtracting(covered) { piles[category, default: []].append(photo) }
        }
        return piles.compactMap { category, photos in
            let days = Set(photos.map { calendar.startOfDay(for: $0.date) }).count
            guard photos.count >= minimumPhotos, days >= minimumDays else { return nil }
            return FolderSuggestion(category: category, photos: photos.sorted { $0.date > $1.date }, days: days)
        }
        .sorted { ($1.photos.count, $0.category) < ($0.photos.count, $1.category) }
    }
}

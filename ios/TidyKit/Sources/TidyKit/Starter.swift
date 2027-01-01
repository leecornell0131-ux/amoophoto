import Foundation

/// 설문에서 만든 폴더가 어떻게 채워지는지. 빈 폴더 안내도 이것을 보고 적는다.
public struct Start: Codable, Equatable, Hashable, Sendable {
    public enum Way: String, Codable, Sendable {
        /// 예시 없이 앱이 찾는다. 넣기 전에 묻는다.
        case auto
        /// 예시로 배운다.
        case examples
        case faces
        /// 사진만 보고는 가를 수 없어 사용자가 넣는다.
        case hand
    }
    public var way: Way
    /// `auto`일 때 모을 종류. Sorter가 붙이는 이름과 같다.
    public var kinds: [String]
    /// 안내에 넣을 말. "일할 때 찍은 장비 사진".
    public var ask: String

    public init(_ way: Way, _ ask: String, kinds: [String] = []) { self.way = way; self.ask = ask; self.kinds = kinds }
}

/// 만들 폴더 하나.
public struct Seed: Equatable, Sendable {
    public var name: String
    public var start: Start?
    public var birthday: Date?
    public var kids: [Seed]
    public init(_ name: String, _ start: Start? = nil, birthday: Date? = nil, kids: [Seed] = []) {
        self.name = name; self.start = start; self.birthday = birthday; self.kids = kids
    }
}

/// 첫 실행 설문에 나오는 카드와 목록. 폴더 제안을 바꾸려면 이 파일만 고친다.
public enum Starter {
    public enum Card: String, CaseIterable, Sendable {
        case baby, people, food, trip, pet, hobby, work, paper
        public var name: String {
            switch self {
            case .baby: "아기"
            case .people: "연인·가족·친구"
            case .food: "음식"
            case .trip: "여행"
            case .pet: "강아지·고양이"
            case .hobby: "운동·취미"
            case .work: "일"
            case .paper: "영수증·캡처"
            }
        }
        /// 누르면 질문이 열리는 카드.
        public var asks: Bool { [.baby, .people, .hobby, .work].contains(self) }
        public var kinds: [String] {
            switch self {
            case .baby: ["아기"]
            case .food: ["음식"]
            case .trip: ["바다", "산", "캠핑"]
            case .pet: ["강아지", "고양이"]
            case .paper: ["영수증·문서", "화면 캡처"]
            default: []
            }
        }
    }

    public static let people = ["연인", "배우자", "부모님", "아이", "친구", together]
    public static let together = "둘이 찍은 것"
    public static let hobbies = ["헬스", "골프", "등산", "캠핑", "낚시", "자전거", "자동차", "공연", "그림", "식물"]

    public struct Job: Equatable, Sendable {
        public let name: String
        public let folders: [WorkFolder]
    }
    public struct WorkFolder: Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var way: Start.Way
        public var on = true
        /// 목록에 있던 이름과 그때의 안내. 이름을 바꾸면 안내도 새 이름을 따른다.
        private let first: (name: String, ask: String)
        public init(_ name: String, _ way: Start.Way = .examples, _ ask: String? = nil) {
            id = UUID(); self.name = name; self.way = way; first = (name, ask ?? name + " 사진")
        }
        public var ask: String { name == first.name ? first.ask : name + " 사진" }
        public static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.name == b.name && a.on == b.on && a.way == b.way }
    }

    /// 직업마다 폴더 이름, 채우는 방법, 안내에 들어갈 말. 앞뒤나 정상과 불량처럼 사진만으로 못 가르는 것은 직접 넣는다.
    public static let jobs: [Job] = [
        Job(name: "반도체·장비", folders: [.init("장비"), .init("시료"), .init("측정 화면", .examples, "측정 결과가 뜬 화면 사진")]),
        Job(name: "제조·생산", folders: [.init("설비"), .init("제품", .examples, "만든 제품 사진"), .init("불량", .hand, "불량이 보이는 사진")]),
        Job(name: "건설·인테리어", folders: [.init("시공 전", .hand, "시공하기 전 사진"), .init("시공 후", .hand, "시공이 끝난 사진"), .init("자재"), .init("도면")]),
        Job(name: "부동산", folders: [.init("매물 내부", .examples, "매물 안쪽 사진"), .init("건물 외관", .examples, "건물 바깥 사진"), .init("계약 서류")]),
        Job(name: "음식점·카페", folders: [.init("우리 메뉴", .examples, "가게에서 만든 메뉴 사진"), .init("매장"), .init("거래명세서")]),
        Job(name: "미용·뷰티", folders: [.init("시술 전", .hand, "시술하기 전 사진"), .init("시술 후", .hand, "시술이 끝난 사진"), .init("참고 스타일", .examples, "참고하려고 모은 스타일 사진")]),
        Job(name: "쇼핑몰·판매", folders: [.init("상품", .examples, "파는 상품 사진"), .init("포장·발송", .examples, "포장한 상자 사진"), .init("참고 캡처", .examples, "참고하려고 캡처한 화면")]),
        Job(name: "교육·보육", folders: [.init("수업 활동", .examples, "수업하는 모습 사진"), .init("교구·자료", .examples, "교구와 자료 사진"), .init("판서", .examples, "칠판이나 화이트보드 사진")]),
        Job(name: "병원·약국", folders: [.init("의료기기"), .init("근무표"), .init("교육 자료")]),
        Job(name: "사무직", folders: [.init("화이트보드", .examples, "회의 때 찍은 화이트보드 사진"), .init("발표 화면"), .init("명함")]),
        Job(name: "디자인·촬영", folders: [.init("작업물", .hand, "내가 만든 작업물 사진"), .init("참고 자료", .examples, "참고하려고 모은 사진"), .init("촬영 현장")]),
        Job(name: "운동 지도", folders: [.init("운동 자세", .examples, "회원의 운동 자세 사진"), .init("식단", .examples, "회원이 보낸 식단 사진"), .init("운동 기구")]),
        Job(name: "운송·배달", folders: [.init("배송 완료", .examples, "문 앞에 놓은 물건 사진"), .init("차량"), .init("계기판")]),
        Job(name: "농업·원예", folders: [.init("작물"), .init("농기계"), .init("병충해", .hand, "병든 잎이나 벌레 사진")]),
        Job(name: "학생", folders: [.init("판서", .examples, "칠판이나 화이트보드 사진"), .init("필기·교재", .examples, "필기와 교재 사진"), .init("과제", .hand, "과제로 낼 사진")]),
    ]

    public struct Answers: Equatable, Sendable {
        public var cards = Set<Card>()
        public var babyName = ""
        public var birthday: Date?
        public var people: [String] = []
        public var hobbies: [String] = []
        public var job = ""
        public var work: [WorkFolder] = []
        public init() {}

        public var seeds: [Seed] {
            Card.allCases.filter(cards.contains).compactMap { card in
                switch card {
                case .baby: return Seed(babyName.isEmpty ? card.name : babyName, Start(.auto, "아기 사진", kinds: card.kinds), birthday: birthday)
                case .people:
                    return group("사람", people.map { Seed($0, Start(.faces, $0 == Starter.together ? "둘이 함께 나온 사진" : Say.subject($0) + " 나온 사진")) })
                case .hobby:
                    return group(card.name, hobbies.map { Seed($0, $0 == "캠핑" ? Start(.auto, "캠핑 사진", kinds: ["캠핑"]) : Start(.examples, $0 + " 사진")) })
                case .work:
                    return group(card.name, work.filter(\.on).map { Seed($0.name, Start($0.way, "일할 때 찍은 " + $0.ask)) })
                case .paper: return group(card.name, card.kinds.map { Seed($0, Start(.auto, $0, kinds: [$0])) })
                case .food, .trip, .pet: return Seed(card.name, Start(.auto, card.name + " 사진", kinds: card.kinds))
                }
            }
        }
        private func group(_ name: String, _ kids: [Seed]) -> Seed? { kids.isEmpty ? nil : Seed(name, kids: kids) }
    }

    enum Say {
        static func closed(_ word: String) -> Bool {
            guard let last = word.unicodeScalars.last?.value, (0xAC00..<0xD7A4).contains(last) else { return false }
            return (last - 0xAC00) % 28 != 0
        }
        static func subject(_ word: String) -> String { word + (closed(word) ? "이" : "가") }
        static func object(_ word: String) -> String { word + (closed(word) ? "을" : "를") }
    }
}

public extension Start {
    /// 몇 장부터 찾을 수 있는지. 직접 넣는 폴더는 정해진 수가 없다.
    var need: Int { way == .examples ? Lesson.minimum : way == .faces ? 4 : 0 }

    var lead: String {
        switch way {
        case .auto: "아직 찾은 사진이 없어요"
        case .examples, .faces: "\(Starter.Say.object(ask)) \(need)장만 넣어 주세요"
        case .hand: "\(Starter.Say.object(ask)) 직접 넣어 주세요"
        }
    }
    var tip: String {
        switch way {
        case .auto: "사진을 찾으면 옮길지 먼저 물어볼게요. 직접 넣어도 돼요."
        case .examples: "비슷한 사진은 제가 찾아올게요. 날짜와 각도가 다르면 더 잘 찾아요."
        case .faces: "얼굴이 또렷한 사진이 좋아요. 나머지는 얼굴로 찾아요."
        case .hand: "사진만 보고는 AI가 구분하기 어려운 폴더예요."
        }
    }
}

public extension FolderTree {
    /// 고른 대로 폴더를 심는다. 같은 이름이 있으면 그 폴더를 쓰고, 묶음에 하나뿐이면 겹치지 않고 바로 만든다.
    mutating func plant(_ seeds: [Seed]) {
        for seed in seeds {
            let old = children(of: nil).first { $0.name == seed.name }
            if seed.kids.count == 1, old == nil { plant(seed.kids[0], in: nil) }
            else {
                let home = plant(seed, in: nil)
                for kid in seed.kids { plant(kid, in: home) }
            }
        }
    }

    @discardableResult
    private mutating func plant(_ seed: Seed, in parent: FolderID?) -> FolderID {
        let id = children(of: parent).first { $0.name == seed.name }?.id ?? create(seed.name, in: parent)
        if let start = seed.start { setStart(start, of: id) }
        if let birthday = seed.birthday { look(at: id, by: .age, birthday: birthday) }
        return id
    }
}

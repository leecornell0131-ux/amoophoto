import SwiftUI
import TidyKit

/// 처음 켰을 때 묻는 화면. 카드를 고르는 동안 뒤에서는 이미 사진을 살펴보고 있고, 카드의 수는 실제로 찾은 만큼이다.
struct FirstRun: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @State private var answers = Starter.Answers()
    @State private var asked: Starter.Card?
    /// 질문이 펼쳐진 카드의 자리.
    @State private var from = CGRect.zero
    @State private var wide = false
    @State private var frames: [Starter.Card: CGRect] = [:]
    /// 아이폰에 이미 있는 앨범과, 그 가운데 가져오기로 한 것.
    @State private var albums: [Album] = []
    @State private var chosen: [Album]?
    @State private var choosing = false
    @State private var covers: [Starter.Card: PhotoID] = [:]

    private var skin: Skin { app.skin }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                FirstRunTitle(words: "주로 어떤 사진을 찍으세요?", note: "고른 것만 폴더로 만들어요. 여러 개 골라도 돼요.").padding(.top, 22)
                if !albums.isEmpty { albumRow.padding(.top, 14) }
                cards.padding(.top, albums.isEmpty ? 18 : 10)
                foot.padding(.top, 14)
            }
            .padding(.horizontal, 18).padding(.bottom, 6)
            .accessibilityHidden(asked != nil)
            if let asked {
                CardQuestion(card: asked, answers: answers, close: shut) { answers = $0; shut() }
                    .background(skin.top.ui.ignoresSafeArea())
                    .mask { hole.ignoresSafeArea() }
                    .zIndex(1)
            }
        }
        .foregroundStyle(skin.ink.ui)
        .background { LinearGradient(colors: [skin.top.ui, skin.bottom.ui], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: answers.cards)
        .onChange(of: app.sorter.seen, initial: true) { findCovers() }
        .onChange(of: app.sorter.total) { findCovers() }
        .task { let found = await Albums.read(); withAnimation(.snappy(duration: 0.3)) { albums = found } }
        .sheet(isPresented: $choosing) { AlbumImport(before: chosen, button: "고르기") { chosen = $0 }.environment(app).environment(library) }
    }

    private var albumRow: some View {
        let picked = chosen ?? []
        return Button { choosing = true } label: {
            HStack(spacing: 11) {
                Image(systemName: "rectangle.stack").font(.system(size: 19, weight: .semibold)).foregroundStyle(skin.accent.ui)
                Text(picked.isEmpty ? "아이폰 앨범 \(albums.count)개가 있어요" : "앨범 \(picked.count)개를 폴더로 가져와요").font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(picked.isEmpty ? "가져오기" : "바꾸기").font(.system(size: 15, weight: .bold)).foregroundStyle(skin.accent.ui)
            }
            .padding(.horizontal, 15).frame(height: 52)
            .background(skin.card.ui, in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
        }
        .transition(.opacity)
    }

    /// 카드 자리에서 화면 전체로 커지는 창.
    private var hole: some View {
        GeometryReader { room in
            let all = room.frame(in: .global), now = wide ? all : from
            RoundedRectangle(cornerRadius: wide ? 0 : 20, style: .continuous)
                .frame(width: max(1, now.width), height: max(1, now.height))
                .position(x: now.midX - all.minX, y: now.midY - all.minY)
        }
    }

    private var cards: some View {
        let all = Starter.Card.allCases
        return VStack(spacing: 10) {
            ForEach(Array(stride(from: 0, to: all.count, by: 2)), id: \.self) { row in
                HStack(spacing: 10) { ForEach(all[row..<min(row + 2, all.count)], id: \.self, content: card) }
            }
        }
    }

    private func card(_ card: Starter.Card) -> some View {
        let on = answers.cards.contains(card)
        return Button { tap(card) } label: {
            ZStack(alignment: .bottomLeading) {
                CardArt(card: card)
                if let cover = covers[card] { ThumbCell(id: cover).transition(.opacity) }
                LinearGradient(colors: [.clear, .black.opacity(0.78)], startPoint: .init(x: 0.5, y: 0.3), endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.name).font(.system(size: 17, weight: .bold))
                    Text(line(card)).font(.system(size: 14)).monospacedDigit().opacity(0.85).lineLimit(1).contentTransition(.numericText())
                }
                .padding(.horizontal, 13).padding(.bottom, 11)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? skin.accent.ui : skin.edge.ui.opacity(0.35), lineWidth: on ? 3 : 1))
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(skin.onAccent.ui, skin.accent.ui).padding(9).transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[card] = $0 }
        .animation(.snappy(duration: 0.22), value: on)
        .animation(.easeOut(duration: 0.4), value: covers[card])
        .accessibilityLabel(card.name).accessibilityValue(line(card)).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tap(_ card: Starter.Card) {
        guard card.asks else { if answers.cards.remove(card) == nil { answers.cards.insert(card) }; return }
        from = frames[card] ?? .zero
        wide = false
        asked = card
        // 카드 자리에 한 번 그려진 다음부터 커진다.
        DispatchQueue.main.async { withAnimation(.snappy(duration: 0.42)) { wide = true } }
    }

    private func shut() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.snappy(duration: 0.36)) { wide = false } completion: { if !wide { asked = nil } }
    }

    private func line(_ card: Starter.Card) -> String {
        let on = answers.cards.contains(card)
        switch card {
        case .baby where on: return answers.babyName.isEmpty ? answers.birthday == nil ? "나중에 답하기" : "개월수로 나눠요" : answers.babyName
        case .people where on: return answers.people.joined(separator: ", ")
        case .hobby where on: return answers.hobbies.joined(separator: ", ")
        case .work where on: return answers.work.filter(\.on).map(\.name).joined(separator: ", ")
        case .baby, .people, .hobby, .work: return "질문 하나"
        case .food, .trip, .pet, .paper:
            let count = card.kinds.reduce(0) { $0 + (app.sorter.piles[$1]?.count ?? 0) }
            return count > 0 ? "\(Say.count(count))장 찾음" : app.looking ? "찾는 중" : "아직 없어요"
        }
    }

    private func findCovers() {
        let missing = Starter.Card.allCases.filter { covers[$0] == nil && !$0.kinds.isEmpty }
        for card in missing {
            let own = card.kinds.reduce(into: Set<PhotoID>()) { $0.formUnion(app.sorter.piles[$1] ?? []) }
            if !own.isEmpty { covers[card] = library.photos.first { own.contains($0.id) }?.id }
        }
    }

    private var foot: some View {
        let sorter = app.sorter, count = answers.cards.count, none = count == 0 && (chosen ?? []).isEmpty, part = sorter.total == 0 ? 0 : CGFloat(sorter.seen) / CGFloat(sorter.total)
        return VStack(spacing: 10) {
            VStack(spacing: 7) {
                HStack {
                    Text(app.looking ? "사진 살펴보는 중" : app.sorter.left > 0 ? "최근 사진을 살펴봤어요" : "사진을 다 살펴봤어요").fontWeight(.semibold)
                    Spacer()
                    if sorter.total > 0 { Text("\(Say.count(sorter.seen)) / \(Say.count(sorter.total))").foregroundStyle(skin.sub.ui).contentTransition(.numericText(value: Double(sorter.seen))) }
                }
                .font(.system(size: 14)).monospacedDigit()
                GeometryReader { room in
                    Capsule().fill(skin.edge.ui.opacity(0.3)).overlay(alignment: .leading) { Capsule().fill(skin.accent.ui).frame(width: room.size.width * part) }
                }
                .frame(height: 5)
            }
            .animation(.easeOut(duration: 0.4), value: sorter.seen)
            .accessibilityElement(children: .combine)
            Button(none ? "카드를 골라 주세요" : count == 0 ? "앨범으로 지도 만들기" : "\(count)개로 지도 만들기") { app.answer(answers, chosen ?? []) }
                .buttonStyle(SkinButton(skin: skin)).disabled(none).opacity(none ? 0.45 : 1)
            Button("건너뛰기") { app.skipAsking() }
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(skin.sub.ui).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
    }
}

struct FirstRunTitle: View {
    @Environment(AppModel.self) private var app
    let words: String
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(words).font(app.skin.serif ? Font(app.skin.font(27, .bold)) : .system(size: 27, weight: .heavy)).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.system(size: 16)).foregroundStyle(app.skin.sub.ui) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 고른 배경을 따르는 큰 단추.
struct SkinButton: ButtonStyle {
    let skin: Skin
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .bold)).frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(skin.onAccent.ui).background(skin.accent.ui, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// 사진을 찾기 전까지 카드에 있는 그림. 사람과 운동은 별자리로 그린다.
private struct CardArt: View {
    let card: Starter.Card

    private static let pair: [(Double, Double, Double)] = [(68, 26, 6), (112, 32, 6), (68, 48, 2.5), (112, 53, 2.5), (48, 66, 3), (90, 68, 4), (132, 70, 3), (58, 96, 2.5), (78, 96, 2.5), (104, 98, 2.5), (122, 98, 2.5)]
    private static let pairLines = [[0, 2, 4], [2, 5, 3, 1], [3, 6], [2, 7], [2, 8], [3, 9], [3, 10]]
    private static let bell: [(Double, Double, Double)] = [(40, 40, 4), (40, 80, 4), (56, 30, 5), (56, 90, 5), (56, 60, 3), (124, 60, 3), (124, 30, 5), (124, 90, 5), (140, 40, 4), (140, 80, 4)]
    private static let bellLines = [[0, 1], [2, 3], [4, 5], [6, 7], [8, 9], [0, 2], [1, 3], [8, 6], [9, 7]]

    var body: some View {
        ZStack {
            Color(uiColor: UIColor(hex: 0x161C33))
            switch card {
            case .people: stars(Self.pair, Self.pairLines)
            case .hobby: stars(Self.bell, Self.bellLines)
            default: Image(systemName: symbol).font(.system(size: 36, weight: .light)).foregroundStyle(UIColor(hex: 0xFFDFB2).ui).padding(.bottom, 34)
            }
        }
    }

    private var symbol: String {
        switch card {
        case .baby: "teddybear"
        case .food: "fork.knife"
        case .trip: "airplane"
        case .pet: "pawprint"
        case .work: "briefcase"
        default: "doc.text"
        }
    }

    private func stars(_ points: [(Double, Double, Double)], _ lines: [[Int]]) -> some View {
        Canvas { canvas, size in
            let s = size.height * 0.5 / 84
            func at(_ i: Int) -> CGPoint { CGPoint(x: size.width / 2 + (points[i].0 - 90) * s, y: 10 + (points[i].1 - 20) * s) }
            for line in lines { canvas.stroke(Path { $0.addLines(line.map(at)) }, with: .color(UIColor(hex: 0x8A93B8).ui), lineWidth: 1) }
            for i in points.indices {
                for (r, glow) in [(points[i].2 * 2.6 * s, 0.16), (points[i].2 * s, 1.0)] {
                    canvas.fill(Path(ellipseIn: CGRect(x: at(i).x - r, y: at(i).y - r, width: r * 2, height: r * 2)), with: .color(UIColor(hex: 0xFFE8C8).ui.opacity(glow)))
                }
            }
        }
    }
}

/// 카드 안의 질문 하나. 닫으면 고치기 전으로 돌아간다.
private struct CardQuestion: View {
    @Environment(AppModel.self) private var app
    let card: Starter.Card
    let close: () -> Void
    let done: (Starter.Answers) -> Void
    @State private var draft: Starter.Answers
    @State private var day: Date
    @State private var typed = ""

    init(card: Starter.Card, answers: Starter.Answers, close: @escaping () -> Void, done: @escaping (Starter.Answers) -> Void) {
        self.card = card; self.close = close; self.done = done
        _draft = State(initialValue: answers)
        _day = State(initialValue: answers.birthday ?? Calendar.current.startOfDay(for: .now))
    }

    private var skin: Skin { app.skin }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                let back = card == .work && !draft.job.isEmpty
                Button { if back { draft.job = ""; draft.work = []; typed = "" } else { close() } } label: {
                    Image(systemName: back ? "chevron.left" : "xmark").font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44).background(skin.card.ui, in: Circle()).contentShape(Circle())
                }
                .accessibilityLabel(back ? "직업 다시 고르기" : "질문 닫기")
                Spacer()
            }
            .padding(.top, 8)
            question.padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
        .animation(.snappy(duration: 0.25), value: draft.job)
    }

    @ViewBuilder private var question: some View {
        switch card {
        case .baby: baby
        case .people: words("누구 사진을 모을까요?", Starter.people, $draft.people, "그 사람이 나온 사진 몇 장을 넣으면 얼굴로 나머지를 찾아요. 얼굴 정보는 아이폰 밖으로 나가지 않아요.")
        case .hobby: words("어떤 운동이나 취미예요?", Starter.hobbies, $draft.hobbies, "예시 사진 10장을 넣으면 비슷한 사진을 찾아요.")
        default: if draft.job.isEmpty { jobs } else { folders }
        }
    }

    private func finish(_ change: (inout Starter.Answers) -> Void = { _ in }) {
        var next = draft
        change(&next)
        next.cards.insert(card)
        done(next)
    }

    /// 다시 연 카드는 뺄 수 있다.
    @ViewBuilder private var remove: some View {
        if draft.cards.contains(card) {
            quiet("이 카드 빼기") {
                var next = draft
                next.cards.remove(card)
                switch card {
                case .baby: next.babyName = ""; next.birthday = nil
                case .people: next.people = []
                case .hobby: next.hobbies = []
                default: next.job = ""; next.work = []
                }
                done(next)
            }
        }
    }

    private func quiet(_ words: String, _ act: @escaping () -> Void) -> some View {
        Button(words, action: act).font(.system(size: 16, weight: .semibold)).foregroundStyle(skin.sub.ui).frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
    }

    private var baby: some View {
        VStack(spacing: 14) {
            FirstRunTitle(words: "아기 생일을 알려 주세요", note: "개월수로 나눠서 보여 드려요.")
            DatePicker("생일", selection: $day, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.wheel).labelsHidden().environment(\.locale, Locale(identifier: "ko_KR")).colorScheme(scheme)
            entry("이름은 적지 않아도 돼요", $draft.babyName) {}
            Spacer(minLength: 0)
            Button("완료") { finish { $0.birthday = day; $0.babyName = clean($0.babyName) } }.buttonStyle(SkinButton(skin: skin))
            if draft.cards.contains(card) { remove } else { quiet("나중에 답하기") { finish { $0.birthday = nil; $0.babyName = clean($0.babyName) } } }
        }
    }

    private var scheme: ColorScheme { skin.dark.map { $0 ? .dark : .light } ?? (UITraitCollection.current.userInterfaceStyle == .dark ? .dark : .light) }

    private func words(_ title: String, _ list: [String], _ picked: Binding<[String]>, _ tip: String) -> some View {
        VStack(spacing: 14) {
            FirstRunTitle(words: title)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Wrap(spacing: 9) {
                        ForEach(list + picked.wrappedValue.filter { !list.contains($0) }, id: \.self) { word in
                            let on = picked.wrappedValue.contains(word)
                            Button(word) { if on { picked.wrappedValue.removeAll { $0 == word } } else { picked.wrappedValue.append(word) } }
                                .font(.system(size: 17, weight: .semibold)).padding(.horizontal, 17).frame(height: 48)
                                .foregroundStyle((on ? skin.onAccent : skin.ink).ui).background((on ? skin.accent : skin.card).ui, in: Capsule())
                                .contentShape(Capsule()).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    adding("직접 적기") { if !picked.wrappedValue.contains($0) { picked.wrappedValue.append($0) } }
                    Text(tip).font(.system(size: 15)).foregroundStyle(skin.sub.ui).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 6)
            }
            .scrollDismissesKeyboard(.interactively)
            Button("완료") { finish() }.buttonStyle(SkinButton(skin: skin)).disabled(picked.wrappedValue.isEmpty).opacity(picked.wrappedValue.isEmpty ? 0.45 : 1)
            remove
        }
        .sensoryFeedback(.selection, trigger: picked.wrappedValue)
    }

    private var jobs: some View {
        VStack(spacing: 14) {
            FirstRunTitle(words: "어떤 일을 하세요?", note: "일에 맞는 폴더를 제안해 드려요.")
            ScrollView {
                VStack(spacing: 14) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible())], spacing: 9) {
                        ForEach(Starter.jobs, id: \.name) { job in
                            Button { draft.job = job.name; draft.work = job.folders; typed = "" } label: {
                                Text(job.name).font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 52)
                                    .background(skin.card.ui, in: RoundedRectangle(cornerRadius: 15, style: .continuous)).contentShape(Rectangle())
                            }
                        }
                    }
                    adding("여기 없으면 직접 적기", "다음") { draft.job = $0; draft.work = [] }
                }
                .padding(.top, 6)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var folders: some View {
        let none = !draft.work.contains { $0.on && !clean($0.name).isEmpty }
        return VStack(spacing: 14) {
            FirstRunTitle(words: "\(draft.job) 폴더", note: draft.work.isEmpty ? "일할 때 찍는 사진을 폴더 이름으로 적어 주세요." : "필요한 것만 남기고, 이름을 눌러 바꿔 보세요.")
            ScrollView {
                VStack(spacing: 9) {
                    ForEach($draft.work) { $folder in
                        HStack(spacing: 4) {
                            Button { folder.on.toggle() } label: {
                                Image(systemName: folder.on ? "checkmark.circle.fill" : "circle").font(.system(size: 25)).foregroundStyle((folder.on ? skin.accent : skin.sub).ui)
                                    .frame(width: 50, height: 58).contentShape(Rectangle())
                            }
                            .accessibilityLabel("\(folder.name) 쓰기").accessibilityAddTraits(folder.on ? .isSelected : [])
                            TextField("폴더 이름", text: $folder.name).font(.system(size: 18, weight: .semibold)).frame(height: 58)
                            Text(folder.way == .hand ? "직접 넣어요" : "예시 10장").font(.system(size: 14)).foregroundStyle(skin.sub.ui).padding(.trailing, 15)
                        }
                        .opacity(folder.on ? 1 : 0.5)
                        .background(skin.card.ui, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    adding(draft.work.isEmpty ? "예: 현장, 견적서" : "폴더 더하기") { draft.work.append(.init($0)) }
                }
                .padding(.top, 6)
            }
            .scrollDismissesKeyboard(.interactively)
            Button("이 폴더로 할게요") {
                finish { next in
                    for i in next.work.indices { next.work[i].name = clean(next.work[i].name) }
                    next.work.removeAll { $0.name.isEmpty }
                }
            }
            .buttonStyle(SkinButton(skin: skin)).disabled(none).opacity(none ? 0.45 : 1)
            remove
        }
    }

    private func clean(_ words: String) -> String { String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16)) }

    private func entry(_ label: String, _ text: Binding<String>, _ submit: @escaping () -> Void) -> some View {
        TextField("", text: text, prompt: Text(label).foregroundStyle(skin.sub.ui)).font(.system(size: 17)).padding(.horizontal, 16).frame(height: 52)
            .background(skin.card.ui, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(skin.edge.ui.opacity(0.4), lineWidth: 1))
            .tint(skin.accent.ui).submitLabel(.done).onSubmit(submit).accessibilityLabel(label)
    }

    private func adding(_ label: String, _ button: String = "추가", _ act: @escaping (String) -> Void) -> some View {
        let word = clean(typed)
        func add() { guard !word.isEmpty else { return }; act(word); typed = "" }
        return HStack(spacing: 9) {
            entry(label, $typed, add)
            Button(button, action: add).font(.system(size: 16, weight: .bold)).padding(.horizontal, 17).frame(height: 52)
                .background(skin.card.ui, in: RoundedRectangle(cornerRadius: 15, style: .continuous)).contentShape(Rectangle())
                .disabled(word.isEmpty).opacity(word.isEmpty ? 0.45 : 1)
        }
    }
}

/// 넘치면 다음 줄로 내려가는 줄.
private struct Wrap: Layout {
    let spacing: CGFloat

    private func place(_ width: CGFloat, _ views: Subviews) -> (spots: [CGPoint], height: CGFloat) {
        var spots: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += tall + spacing; tall = 0 }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            tall = max(tall, size.height)
        }
        return (spots, y + tall)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: place(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(bounds.width, subviews).spots) { view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified) }
    }
}

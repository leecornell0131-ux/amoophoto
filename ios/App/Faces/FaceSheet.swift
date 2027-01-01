import FaceKit
import SwiftUI
import TidyKit

/// "이 사람 사진 모으기". 폴더에 넣은 사진을 보고 누구 폴더인지 짐작한 뒤, 한 번 확인받고 나머지를 찾는다.
struct FaceSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let folder: FolderID

    private enum Step { case consent, reading, who, results }
    @State private var step = Step.reading
    @State private var guess: FolderGuess?
    @State private var chosen = Set<FaceRef>()
    @State private var found: [FaceSuggestion] = []
    @State private var off = Set<PhotoID>()
    @State private var yes: [PhotoID] = []
    @State private var turn = 0

    private var finder: FaceFinder { app.faces }
    private var name: String { library.tree[folder]?.name ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case .consent: consent
            case .reading: reading
            case .who: who
            case .results: results
            }
        }
        .padding(20)
        .animation(.snappy(duration: 0.25), value: step)
        .presentationDetents([.large])
        .task { if finder.allowed { await begin() } else { step = .consent } }
    }

    // MARK: 단계

    private var consent: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("얼굴로 사진을 모을까요?", "폴더에 넣은 사진에서 얼굴을 찾아, 같은 사람이 나온 다른 사진을 보여드려요.")
            point("iphone", "이 아이폰 안에서만 찾아요. 사진과 얼굴 정보는 밖으로 나가지 않아요.")
            point("hand.tap", "찾은 사진은 먼저 보여드리고, 고른 사진만 폴더에 넣어요.")
            point("trash", "얼굴 정보는 언제든 지울 수 있어요.")
            Spacer()
            Button("동의하고 시작하기") { finder.allowed = true; Task { await begin() } }.buttonStyle(BigButton())
            Button("다음에 하기") { dismiss() }.buttonStyle(BigButton(quiet: true))
        }
    }

    private var reading: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView(value: Double(finder.seen), total: Double(max(finder.total, 1))).tint(Theme.accent.ui).frame(maxWidth: 220)
            Text("\(name) 사진에서 얼굴을 찾고 있어요").font(.system(size: 17, weight: .semibold))
            Text("\(Say.count(finder.seen)) / \(Say.count(finder.total))").font(.system(size: 15)).foregroundStyle(Theme.sub.ui).monospacedDigit()
            Spacer()
        }
    }

    @ViewBuilder private var who: some View {
        let people = Array((guess?.people ?? []).prefix(12))
        if finder.broken {
            empty("얼굴 찾기를 켜지 못했어요", "앱을 다시 설치한 뒤에도 같으면 알려주세요.")
        } else if finder.total > 0, finder.away == finder.total {
            empty("사진을 읽지 못했어요", "원본이 iCloud에 있으면 인터넷에 연결한 뒤 다시 눌러 주세요.")
        } else if people.isEmpty {
            empty("아직 누구인지 모르겠어요", "같은 사람이 또렷하게 나온 사진을 \(FolderGuess.minimumPhotos)장 넘게 넣고 다시 눌러 주세요.")
        } else {
            title("누구 사진을 모을까요?", "얼굴을 눌러 고르세요. 두 명을 고르면 둘이 같이 나온 사진만 모아요.")
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 20) {
                    ForEach(people) { person in
                        let on = chosen.contains(person.id)
                        Button { if on { chosen.remove(person.id) } else { chosen.insert(person.id) } } label: {
                            VStack(spacing: 7) {
                                FaceCircle(ref: person.cover).frame(width: 92, height: 92)
                                    .overlay(Circle().strokeBorder(on ? Theme.accent.ui : .clear, lineWidth: 4).padding(-6))
                                    .overlay(alignment: .bottomTrailing) {
                                        if on {
                                            Image(systemName: "checkmark.circle.fill").font(.system(size: 26, weight: .semibold))
                                                .foregroundStyle(Theme.onAccent.ui, Theme.accent.ui)
                                        }
                                    }
                                Text("\(Say.count(person.photos.count))장").font(.system(size: 14, weight: .semibold)).foregroundStyle((on ? Theme.accent : Theme.sub).ui)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(person.photos.count)장에 나온 사람")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 22).padding(.horizontal, 6)
            }
            Button(chosen.count > 1 ? "\(chosen.count == 2 ? "둘이" : "\(chosen.count)명이") 같이 나온 사진 찾기" : "이 사람 사진 찾기", action: pick)
                .buttonStyle(BigButton()).disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.45 : 1)
        }
    }

    @ViewBuilder private var results: some View {
        let sure = found.filter(\.sure), ask = found.filter { !$0.sure && !yes.contains($0.photo) }
        let picked = sure.map(\.photo).filter { !off.contains($0) } + yes
        HStack(spacing: 10) {
            HStack(spacing: -14) {
                ForEach(finder.rules[folder]?.people.map(\.cover) ?? [], id: \.self) {
                    FaceCircle(ref: $0).frame(width: 46, height: 46).overlay(Circle().strokeBorder(Theme.page.ui, lineWidth: 2))
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(sure.isEmpty && ask.isEmpty ? (finder.working ? "찾고 있어요" : "더 찾은 사진이 없어요") : "\(Say.count(found.count))장 찾았어요").font(.system(size: 20, weight: .bold))
                Text(progress).font(.system(size: 14)).foregroundStyle(Theme.sub.ui).monospacedDigit()
            }
            Spacer()
            Menu {
                Button("사람 다시 고르기", systemImage: "person.crop.circle") { finder.setRule(nil, for: folder); Task { await begin() } }
                Button("얼굴 정보 모두 지우기", systemImage: "trash", role: .destructive) { finder.forgetEverything(); dismiss() }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 24)).frame(width: 44, height: 44) }
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let next = ask.first { question(next, left: ask.count) }
                if !sure.isEmpty {
                    let ids = sure.map(\.photo), set: ([PhotoID], Bool) -> Void = { if $1 { off.subtract($0) } else { off.formUnion($0) } }
                    PickHead(title: "맞는 것 같은 사진", ids: ids, has: { !off.contains($0) }, set: set)
                    PickGrid(ids: ids, has: { !off.contains($0) }, set: set)
                }
            }
            .padding(.vertical, 16)
        }
        .task(id: "\(finder.seen / 200) \(finder.working) \(turn)") { await refresh() }
        Button(picked.isEmpty ? "닫기" : "\(Say.count(picked.count))장 \(name)에 넣기") { finish(picked, sure) }.buttonStyle(BigButton())
    }

    private func question(_ item: FaceSuggestion, left: Int) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("이 사진도 맞아요?").font(.system(size: 17, weight: .bold))
                Spacer()
                Text("\(Say.count(left))장 남음").font(.system(size: 14)).foregroundStyle(Theme.sub.ui).monospacedDigit()
            }
            ThumbCell(id: item.photo).frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: -10) {
                        ForEach(item.faces, id: \.self) { FaceCircle(ref: $0).frame(width: 64, height: 64).overlay(Circle().strokeBorder(.white, lineWidth: 2.5)) }
                    }
                    .padding(10)
                }
            HStack(spacing: 10) {
                Button("아니에요") { finder.answer(item, right: false, for: folder); found.removeAll { $0.photo == item.photo }; turn += 1 }.buttonStyle(BigButton(quiet: true))
                Button("맞아요") { finder.answer(item, right: true, for: folder); yes.append(item.photo); turn += 1 }.buttonStyle(BigButton())
            }
        }
        .padding(14)
        .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var progress: String {
        if finder.working { return "사진 \(Say.count(finder.seen)) / \(Say.count(finder.total))장 살펴봄" }
        return finder.away > 0 ? "iCloud에만 있는 \(Say.count(finder.away))장은 못 봤어요" : "사진을 모두 살펴봤어요"
    }

    // MARK: 움직임

    private func begin() async {
        step = .reading
        let ids = own()
        await finder.study(ids, in: library)
        if finder.rules[folder] != nil { return search() }
        let next = await finder.guess(ids)
        guess = next
        chosen = Set(next.picked.map(\.id))
        step = .who
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "facesPick") { pick() }
        #endif
    }

    private func own() -> [PhotoID] {
        let inside = library.tree.allPhotos(in: folder)
        return library.photos.filter { inside.contains($0.id) && !$0.kind.isVideo }.map(\.id)
    }

    private func pick() {
        guard let guess, let rule = FaceRule(guess.people.filter { chosen.contains($0.id) }, index: finder.index) else { return }
        finder.setRule(rule, for: folder)
        search()
    }

    private func search() {
        step = .results
        finder.lookEverywhere(in: library)
        turn += 1
    }

    /// 이미 폴더에 있거나 사용자가 이 폴더에서 뺀 사진은 권하지 않는다.
    private func refresh() async {
        let skip = library.tree.allPhotos(in: folder).union(library.tree.decisions.removed[folder] ?? [])
        let next = await finder.suggestions(for: folder, without: skip)
        guard !Task.isCancelled else { return }
        found = next.filter { library.photo($0.photo) != nil }
    }

    private func finish(_ picked: [PhotoID], _ sure: [FaceSuggestion]) {
        // 체크를 푼 사진은 얼굴은 맞지만 넣기 싫은 것일 수도 있어, 틀렸다고 배우지는 않는다.
        finder.accept(sure.filter { !off.contains($0.photo) }, for: folder)
        dismiss()
        if !picked.isEmpty { app.put(Array(Set(picked)), in: folder) }
    }

    // MARK: 조각

    private func title(_ words: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(words).font(.system(size: 22, weight: .bold))
            Text(note).font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func point(_ icon: String, _ words: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.accent.ui).frame(width: 28)
            Text(words).font(.system(size: 16)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func empty(_ words: String, _ note: String) -> some View {
        VStack {
            title(words, note)
            Spacer()
            Button("닫기") { dismiss() }.buttonStyle(BigButton(quiet: true))
        }
    }
}

/// 사진에서 얼굴만 동그랗게.
private struct FaceCircle: View {
    @Environment(AppModel.self) private var app
    let ref: FaceRef
    @State private var image: UIImage?

    var body: some View {
        Theme.soft.ui
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(Circle())
            .task(id: ref) {
                guard let box = app.faces.index[ref]?.box, let asset = app.library.assets[ref.photo] else { return }
                image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    guard let picture = FaceFinder.picture(of: asset, cloud: false) else { return nil }
                    let w = Double(picture.width), h = Double(picture.height), side = max(box.width * w, box.height * h) * 1.5
                    let square = CGRect(x: (box.x + box.width / 2) * w - side / 2, y: (box.y + box.height / 2) * h - side / 2, width: side, height: side)
                    return picture.cropping(to: square.intersection(CGRect(x: 0, y: 0, width: w, height: h))).map { UIImage(cgImage: $0) }
                }.value
            }
            .accessibilityHidden(true)
    }
}

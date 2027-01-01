import SwiftUI
import TidyKit

/// 빈 폴더에 들어갔을 때. 무엇을 몇 장 넣으면 되는지 알려 준다.
struct EmptyGuide: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library

    /// 지금 들어와 있는 빈 폴더. 설문에서 만들지 않은 폴더도 예시로 배울 수 있다.
    private var folder: (id: FolderID, start: Start)? {
        guard app.tab == .folders, library.loaded, let id = app.focus?.folder, let folder = library.tree[id],
              library.tree.children(of: id).isEmpty, folder.photos.isEmpty else { return nil }
        return (id, folder.start ?? Start(.examples, folder.name + " 사진"))
    }

    var body: some View {
        ZStack {
            if let folder { card(folder.id, folder.start).transition(.scale(scale: 0.94).combined(with: .opacity)) }
        }
        .animation(.snappy(duration: 0.3), value: folder?.id)
    }

    private func card(_ id: FolderID, _ start: Start) -> some View {
        let finding = start.way == .auto && app.looking, found = app.sorter.moves.first { $0.home == id }?.photos.count ?? 0
        return VStack(spacing: 18) {
            if start.need > 0 {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 7), count: min(5, start.need)), spacing: 7) {
                    ForEach(0..<start.need, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(app.skin.edge.ui.opacity(0.7), style: .init(lineWidth: 1.5, dash: [4, 4])).frame(height: 44)
                    }
                }
                .accessibilityHidden(true)
            } else if finding { ProgressView().tint(app.skin.ink.ui) }
            VStack(spacing: 7) {
                Text(found > 0 ? "넣을 만한 사진 \(Say.count(found))장을 찾았어요" : finding ? "사진을 찾는 중이에요" : start.lead).font(.system(size: 20, weight: .bold))
                Text(found > 0 ? "보고 아닌 것만 빼면 돼요" : start.tip).font(.system(size: 15)).foregroundStyle(app.skin.sub.ui)
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if found > 0 { Button("찾은 사진 보기") { app.sheet = .moves }.buttonStyle(SkinButton(skin: app.skin)) }
            Button("사진 고르기") { app.adding = .init(id: id) }.buttonStyle(SkinButton(skin: app.skin))
        }
        .padding(22)
        .foregroundStyle(app.skin.ink.ui)
        .background(app.skin.card.ui, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(app.skin.edge.ui.opacity(0.45), lineWidth: 1))
        .padding(.horizontal, 26)
    }
}

/// 지도 아래에서 다음에 채울 폴더 하나를 권한다.
struct NextCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let albums = app.offered
        ZStack {
            if let first = albums.first {
                card(albums.count > 1 ? "아이폰 앨범 \(albums.count)개가 있어요" : "아이폰 앨범 \"\(first.name)\"", "고른 앨범을 폴더로 가져와요", "가져오기", "앨범 그만 권하기") {
                    app.sheet = .albums
                } stop: { app.dropAlbums() }
            } else if let doubt = app.doubt, let name = app.library.tree[doubt.folder]?.name {
                if let guess = doubt.guess {
                    card("\(name), \(guess) 폴더인가요?", "맞으면 비슷한 사진을 여기로 권해요", "맞아요", nil, other: "아니에요") {
                        app.tell(doubt.folder, About(topics: [guess]))
                    } stop: { app.sheet = .about(doubt.folder) }
                } else {
                    card("\(name), 어떤 폴더예요?", "알려 주면 맞는 사진을 찾아요", "알려주기", "그만 묻기") {
                        app.sheet = .about(doubt.folder)
                    } stop: { app.wonder(doubt.folder) }
                }
            } else if app.asksMoves {
                let moves = app.sorter.moves, names = moves.prefix(3).map { "\($0.name) \(Say.count($0.photos.count))" }.joined(separator: ", ")
                card(moves.isEmpty ? "배운 대로 사진을 찾았어요" : "사진 \(Say.count(app.movable))장을 옮길까요?", moves.isEmpty ? "보고 아닌 것만 빼면 돼요" : names, "보기", nil) {
                    app.sheet = .moves
                } stop: { app.askLater() }
            } else if app.asksTwins {
                card("겹친 사진 \(Say.count(app.twins.extra.count))장이 있어요", "베스트만 남기면 \(Say.size(app.twins.extra.totalBytes))가 비어요", "보기", nil) {
                    app.sheet = .twins
                } stop: { app.twinsLater() }
            } else if let next = app.next, let start = next.start {
                card("\(next.name), 어떤 사진이에요?",
                     start.way == .hand ? "직접 넣어 주세요" : start.way == .faces ? "얼굴이 나온 사진 \(start.need)장을 넣어 주세요" : "예시 \(start.need)장이면 나머지를 찾아요", "넣기", "그만 권하기") {
                    app.map.go(to: next.id)
                } stop: { app.hushed = true }
            }
        }
        // 카드가 맨 아래 폴더의 이름을 가리지 않게 그 줄을 조금 올린다.
        .onChange(of: !albums.isEmpty || app.doubt != nil || app.asksMoves || app.asksTwins || app.next != nil, initial: true) { app.map.lifted = $1 }
        .animation(.snappy(duration: 0.3), value: app.next?.id)
        .animation(.snappy(duration: 0.3), value: albums.isEmpty)
        .animation(.snappy(duration: 0.3), value: app.asksMoves)
        .animation(.snappy(duration: 0.3), value: app.asksTwins)
        .animation(.snappy(duration: 0.3), value: app.doubt)
    }

    private func card(_ title: String, _ note: String, _ button: String, _ closing: String?, other: String = "나중에", act: @escaping () -> Void, stop: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                Text(note).font(.system(size: 14)).foregroundStyle(app.skin.sub.ui).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            Button(button, action: act).buttonStyle(Chip(skin: app.skin, strong: true))
            Button { withAnimation(.snappy(duration: 0.3), stop) } label: {
                Group {
                    if closing != nil { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).frame(width: 40, height: 44) }
                    else { Text(other).font(.system(size: 15, weight: .semibold)).fixedSize().padding(.horizontal, 8).frame(height: 44) }
                }
                .foregroundStyle(app.skin.sub.ui).contentShape(Rectangle())
            }
            .accessibilityLabel(closing ?? other)
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
        .foregroundStyle(app.skin.ink.ui)
        .background(app.skin.card.ui.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(app.skin.edge.ui.opacity(0.45), lineWidth: 1))
        .padding(.horizontal, 16).padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// 폴더에 넣을 사진을 쓸어서 고른다.
struct AddPhotos: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let folder: FolderID

    @State private var all = false
    @State private var months: [PhotoGrid.Month] = []
    @State private var picked = Set<PhotoID>()
    @State private var ready = false

    private var need: Int {
        let start = library.tree[folder]?.start ?? Start(.examples, "")
        return max(0, start.need - library.tree.allPhotos(in: folder).count)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("취소") { dismiss() }.font(.system(size: 17)).frame(minWidth: 60, minHeight: 48, alignment: .leading)
                Spacer()
                Text("\(library.tree[folder]?.name ?? "")에 넣기").font(.system(size: 17, weight: .bold)).lineLimit(1)
                Spacer()
                Color.clear.frame(width: 60, height: 1)
            }
            .padding(.horizontal, 16)
            Picker("보기", selection: $all) { Text("정리 전").tag(false); Text("전체 사진").tag(true) }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 8)
            PhotoGrid(months: months, revision: library.revision, picking: .constant(true), picked: $picked, photo: library.photo, thumbs: app.thumbs, fromEnd: true, peeks: false,
                      open: { _, _ in }, act: { _, _ in })
                .id(all)
                .ignoresSafeArea(edges: .bottom)
                .overlay { if ready, months.isEmpty { Text(all ? "사진이 없어요" : "정리 전 사진이 없어요. 전체 사진에서 골라 주세요").foregroundStyle(Theme.sub.ui) } }
        }
        .foregroundStyle(Theme.ink.ui)
        .background(Theme.page.ui.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Text(picked.isEmpty ? "옆으로 쓸면 여러 장을 한 번에 골라요" : need > picked.count ? "\(need - picked.count)장 더 고르면 비슷한 사진을 찾을 수 있어요" : "\(Say.count(picked.count))장 골랐어요")
                    .font(.system(size: 15)).monospacedDigit().foregroundStyle(Theme.sub.ui)
                Button(picked.isEmpty ? "사진을 골라 주세요" : "\(Say.count(picked.count))장 넣기", action: put)
                    .buttonStyle(BigButton()).disabled(picked.isEmpty).opacity(picked.isEmpty ? 0.45 : 1)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background { Rectangle().fill(.bar).ignoresSafeArea() }
        }
        .onAppear { load(); if months.isEmpty { all = true } }
        .onChange(of: all) { load() }
        .onChange(of: library.revision) { load() }
    }

    private func load() {
        let own = library.tree.allPhotos(in: folder), filed = all ? own : library.tree.filed
        // 아이폰 사진 앱처럼 최근 사진이 아래에 온다.
        let ids = Array(library.photos.lazy.map(\.id).filter { !filed.contains($0) }.reversed())
        months = PhotoGrid.months(ids, library.photo)
        picked = picked.filter { library.photo($0) != nil && !own.contains($0) }
        ready = true
    }

    private func put() {
        let ids = library.photos.map(\.id).filter(picked.contains)
        dismiss()
        app.put(ids, in: folder)
        // 들어온 사진이 보이게 폴더를 다시 펼친다.
        app.redraw()
        app.map.go(to: folder)
    }
}

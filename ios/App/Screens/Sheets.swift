import SwiftUI
import TidyKit

struct SheetView: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let sheet: AppModel.Sheet

    var body: some View {
        Group {
            switch sheet {
            case .newFolder(let parent, let spot): NewFolder(parent: parent, spot: spot)
            case .folderMenu(let id): FolderMenu(id: id)
            case .photoMenu(let id): PhotoMenu(id: id)
            case .choose(let ids): PutPicker(ids: ids, source: app.focus?.kind == .loose ? nil : app.focus?.nearestFolder)
            case .merge(let id): FolderPicker(title: "어느 폴더와 합칠까요?", without: Set(library.tree.branch(id))) { app.merge(id, into: $0) }
            case .album(let id): AlbumSheet(id: id)
            case .faces(let id): FaceSheet(folder: id)
            case .learn(let id): LearnSheet(folder: id)
            case .moves: MovesSheet()
            case .twins: TwinsSheet()
            case .about(let id): AboutSheet(id: id)
            case .albums: AlbumImport { app.adopt($0) }
            case .skins: SkinSheet()
            }
        }
        .foregroundStyle(Theme.ink.ui)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
    }
}

private struct SheetTitle: View {
    let words: String
    var note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(words).font(.system(size: 22, weight: .bold))
            if let note { Text(note).font(.system(size: 15)).foregroundStyle(Theme.sub.ui).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Field: View {
    let label: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        TextField(label, text: $text)
            .font(.system(size: 18)).padding(.horizontal, 16).frame(height: 54)
            .background(Theme.soft.ui, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent.ui, lineWidth: 2))
            .focused($focused)
            .onAppear { focused = true }
    }
}

private struct NewFolder: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let parent: FolderID?
    let spot: Spot?
    @State private var name = ""

    var body: some View {
        VStack(spacing: 14) {
            SheetTitle(words: parent.flatMap { library.tree[$0]?.name }.map { "\($0) 안에 새 폴더" } ?? "새 폴더", note: "만든 뒤 사진을 골라 넣거나 끌어다 넣어요.")
            Field(label: "폴더 이름", text: $name)
            Button("만들기", action: make).buttonStyle(BigButton()).disabled(clean.isEmpty).opacity(clean.isEmpty ? 0.45 : 1)
            if parent == nil { Button("아이폰 앨범 가져오기") { app.sheet = .albums }.buttonStyle(BigButton(quiet: true)) }
            if parent == nil { Button("추천받아 만들기") { dismiss(); withAnimation(.easeInOut(duration: 0.35)) { app.asking = true } }.buttonStyle(BigButton(quiet: true)) }
        }
        .onSubmit(make)
        .padding(20)
        .presentationDetents([.height(parent == nil ? 402 : 270)])
    }

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func make() {
        guard !clean.isEmpty else { return }
        dismiss()
        app.makeFolder(clean, in: parent, spot: spot)
    }
}

private struct MenuRow: View {
    let title: String
    let icon: String
    var red = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack { Text(title).font(.system(size: 17, weight: .medium)); Spacer(); Image(systemName: icon).font(.system(size: 18, weight: .semibold)) }
                .frame(minHeight: 52).contentShape(Rectangle())
        }
        .foregroundStyle((red ? Theme.red : Theme.ink).ui)
    }
}

private struct FolderMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let id: FolderID
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(words: library.tree[id]?.name ?? "", note: "\(Say.count(library.tree.allPhotos(in: id).count))장").padding(.bottom, 8)
            if renaming {
                Field(label: "폴더 이름", text: $name).padding(.vertical, 10)
                Button("이름 바꾸기", action: rename).buttonStyle(BigButton())
                Spacer()
            } else {
                MenuRow(title: "안에 새 폴더", icon: "plus") { app.sheet = .newFolder(parent: id, spot: nil) }
                if !library.tree.allPhotos(in: id).isEmpty {
                    MenuRow(title: "생일로 나누기", icon: "birthday.cake") { dismiss(); app.startSplitting(id, by: .age) }
                    MenuRow(title: library.tree[id]?.days == nil ? "기념일 넣기" : "기념일 고치기", icon: "heart") { dismiss(); app.startSplitting(id, by: .days) }
                    MenuRow(title: "장소로 나누기", icon: "mappin.and.ellipse") { dismiss(); app.startSplitting(id, by: .place) }
                }
                if !library.tree.allPhotos(in: id).isEmpty {
                    if library.tree[id]?.resting == true {
                        MenuRow(title: "학습 다시 켜기", icon: "sparkles") { dismiss(); app.wake(id) }
                    } else {
                        MenuRow(title: "이 폴더 학습시키기", icon: "sparkles") {
                            if app.learner.found[id] != nil || app.learner.jobs.contains(id) { app.sheet = .learn(id) } else { dismiss(); app.teach(id) }
                        }
                        MenuRow(title: "이 폴더는 학습 안 함", icon: "moon.zzz") { dismiss(); app.rest(id) }
                    }
                    MenuRow(title: "얼굴로 사진 모으기", icon: "person.crop.circle.badge.plus") { app.sheet = .faces(id) }
                }
                MenuRow(title: library.tree[id]?.about == nil ? "무슨 폴더인지 알려 주기" : "무슨 폴더인지 고치기", icon: "questionmark.bubble") { app.sheet = .about(id) }
                MenuRow(title: "아이폰 앨범으로 보내기", icon: "square.and.arrow.up") { app.sheet = .album(id) }
                MenuRow(title: "이름 바꾸기", icon: "pencil") { name = library.tree[id]?.name ?? ""; renaming = true }
                MenuRow(title: "다른 폴더와 합치기", icon: "arrow.triangle.merge") { app.sheet = .merge(id) }
                MenuRow(title: "폴더 없애기", icon: "xmark", red: true) { dismiss(); app.removeFolder(id) }
            }
        }
        .onSubmit(rename)
        .padding(20)
        .presentationDetents([.height(760)])
    }

    private func rename() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        app.rename(id, to: clean)
        dismiss()
    }
}

private struct PhotoMenu: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let id: PhotoID

    var body: some View {
        let favorite = library.photo(id)?.isFavorite == true
        VStack(spacing: 0) {
            ThumbCell(id: id).frame(width: 150, height: 150).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.vertical, 12)
            MenuRow(title: favorite ? "즐겨찾기 해제" : "즐겨찾기", icon: favorite ? "heart.slash" : "heart") { dismiss(); Task { await library.setFavorite(id, !favorite) } }
            MenuRow(title: "폴더에 넣기", icon: "folder.badge.plus") { app.sheet = .choose([id]) }
            MenuRow(title: "지우기", icon: "trash", red: true) { dismiss(); Task { await app.delete([id]) } }
        }
        .padding(20)
        .presentationDetents([.height(390)])
    }
}

/// 고른 사진을 넣을 폴더. 폴더 안에서 골랐으면 그 폴더에서 빼서 옮긴다.
struct PutPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    let ids: [PhotoID]
    let source: FolderID?
    var done: () -> Void = {}
    @State private var keeps = false

    var body: some View {
        let home = source.flatMap { library.tree[$0] }
        FolderPicker(title: "\(Say.count(ids.count))장을 \(home == nil || keeps ? "넣을" : "옮길") 폴더", keep: home.map { ("\($0.name)에도 그대로 두기", $keeps) }) {
            app.put(ids, in: $0, from: keeps ? nil : home?.id)
            done()
        }
    }
}

struct FolderPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let title: String
    var without: Set<FolderID> = []
    /// 원래 폴더에도 남길지 묻는 스위치.
    var keep: (words: String, on: Binding<Bool>)?
    let pick: (FolderID) -> Void
    @State private var name = ""
    @State private var making = false

    private var rows: [(folder: Folder, depth: Int)] {
        func list(_ parent: FolderID?, _ depth: Int) -> [(folder: Folder, depth: Int)] {
            library.tree.children(of: parent).filter { !without.contains($0.id) }.flatMap { [($0, depth)] + list($0.id, depth + 1) }
        }
        return list(nil, 0)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                SheetTitle(words: title).padding(.bottom, 10)
                if let keep {
                    Toggle(keep.words, isOn: keep.on).font(.system(size: 17)).tint(.green).frame(minHeight: 52)
                }
                if without.isEmpty {
                    if making {
                        Field(label: "폴더 이름", text: $name).padding(.vertical, 6).onSubmit(make)
                        Button("만들고 넣기", action: make).buttonStyle(BigButton()).padding(.bottom, 8)
                    } else {
                        MenuRow(title: "새 폴더", icon: "plus") { making = true }.foregroundStyle(Theme.accent.ui)
                    }
                }
                ForEach(rows, id: \.folder.id) { row in
                    Button { dismiss(); pick(row.folder.id) } label: {
                        HStack(spacing: 12) {
                            Group {
                                if let cover = row.folder.cover ?? row.folder.photos.first ?? library.tree.allPhotos(in: row.folder.id).first { ThumbCell(id: cover) } else { Theme.soft.ui }
                            }
                            .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            Text(row.folder.name).font(.system(size: 17, weight: .semibold))
                            Spacer()
                            Text(Say.count(library.tree.allPhotos(in: row.folder.id).count)).font(.system(size: 15)).foregroundStyle(Theme.sub.ui)
                        }
                        .padding(.leading, CGFloat(row.depth) * 24).frame(minHeight: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func make() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var made: FolderID?
        library.change { made = $0.create(clean) }
        dismiss()
        if let made { pick(made) }
    }
}

private struct AlbumSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let id: FolderID
    @State private var name = ""

    var body: some View {
        let nested = !library.tree.children(of: id).isEmpty
        VStack(spacing: 14) {
            SheetTitle(words: "앨범 이름", note: (nested ? "하위 폴더 사진도 이 앨범 하나에 모아요. " : "") + "원본을 연결만 해서 사진이 두 배로 늘지 않아요.")
            Field(label: "앨범 이름", text: $name)
            Button("\(Say.count(library.tree.allPhotos(in: id).count))장 앨범에 추가", action: send).buttonStyle(BigButton())
        }
        .onSubmit(send)
        .onAppear { name = library.tree[id]?.name ?? "" }
        .padding(20)
        .presentationDetents([.height(290)])
    }

    private func send() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        dismiss()
        Task { await app.sendToAlbum(id, name: clean) }
    }
}

private struct SkinSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.self) private var environment
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SheetTitle(words: "모습", note: "우주, 청자, 전시실은 칸 모양까지 한 벌로 바뀌어요")
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Skin.all) { skin in
                        choice(skin.name, on: skin.id == app.skin.id) { app.skin = skin } picture: {
                            back(skin).overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(skin.card.ui).frame(width: 30, height: 38)
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(skin.edge.ui, lineWidth: 2.5))
                            }
                        }
                    }
                }
                SheetTitle(words: "칸 모양").padding(.top, 6)
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(NodeShape.allCases) { shape in
                        choice(shape.name, on: shape == app.shape) { app.shape = shape } picture: {
                            back(app.skin).overlay { Image(uiImage: sample(shape)) }
                        }
                    }
                }
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    private func choice(_ name: String, on: Bool, _ pick: @escaping () -> Void, @ViewBuilder picture: () -> some View) -> some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                picture()
                    .frame(height: 70)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Theme.accent.ui : Theme.line.ui, lineWidth: on ? 3.5 : 1))
                Text(name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle((on ? Theme.accent : Theme.ink).ui)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func back(_ skin: Skin) -> some View {
        LinearGradient(colors: skin.back.map(\.ui), startPoint: .top, endPoint: .bottom)
            .overlay { if let picture = skin.picture { Image(uiImage: picture).resizable().scaledToFill() } }
            .overlay { if skin.pattern == .photo, let id = app.map.backdrop { ThumbCell(id: id) } }
    }

    private func sample(_ shape: NodeShape) -> UIImage {
        let traits = UITraitCollection(userInterfaceStyle: environment.colorScheme == .dark ? .dark : .light)
        let hues: [UInt32] = [0xF0B679, 0x5E9C84, 0x8A8A86, 0xE08A5B, 0x4F8FD0, 0x53A86B, 0xC76AA0, 0xE0A92E, 0x7D76D6]
        let edge = UIColor(hex: hues[NodeShape.allCases.firstIndex(of: shape) ?? 0]), tone = shape.tone(edge, app.skin, traits)
        return UIGraphicsImageRenderer(size: CGSize(width: 72, height: 68)).image { context in
            shape.draw(context.cgContext, CGRect(x: 15, y: 12, width: 42, height: 44), shape.radius * 0.5, tone, 0.62)
            edge.setFill()
            UIBezierPath(roundedRect: CGRect(x: 20, y: 17, width: 32, height: 24), cornerRadius: shape.radius * 0.34).fill()
            tone.ink.setFill()
            UIBezierPath(roundedRect: CGRect(x: 26, y: 46, width: 20, height: 4), cornerRadius: 2).fill()
        }
    }
}

import SwiftUI
import TidyKit

/// 장소 지도에 무엇을 보여 줄지. 나무는 뒤에서 미리 만들어 두어 누르면 바로 들어간다.
@MainActor @Observable
final class Places {
    /// 지도가 화면에 올라와 있는지. 우주로 다 돌아온 뒤에 거짓이 된다.
    private(set) var open = false
    private(set) var head = EarthView.Head()
    /// 이 폴더의 사진만 본다. nil이면 전체.
    private(set) var folder: FolderID?
    /// 위치가 있는 사진이 든 폴더.
    private(set) var folders = Set<FolderID>()
    /// 지금 보는 사진 가운데 위치가 없는 것. 최신순.
    private(set) var lost: [PhotoID] = []
    /// 위치가 있는 사진이 하나도 없는지.
    private(set) var none = false

    @ObservationIgnored let earth: EarthView
    /// 폴더 안에서 들어왔으면 나갈 때 그 폴더로 돌아간다.
    @ObservationIgnored private var from: FolderID?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var made: Reading?

    private struct Reading: Sendable {
        var folder: FolderID?
        var pins: [PlacePin]
        var names: PlaceNames
        var tree: PlaceTree?
        var lost: [PhotoID]
        var folders: Set<FolderID>
    }

    init(over map: MapView, thumbs: Thumbs) {
        earth = EarthView(over: map, thumbs: thumbs)
        earth.headChanged = { [weak self] in self?.head = $0 }
    }

    nonisolated private static func read(_ photos: [Photo], _ tree: FolderTree, _ folder: FolderID?, last: Reading?) -> Reading {
        var located = Set<PhotoID>(), pins: [PlacePin] = [], lost: [PhotoID] = []
        let own = folder.map { tree.allPhotos(in: $0) }
        for photo in photos {
            let pin = PlacePin(photo)
            if pin != nil { located.insert(photo.id) }
            guard own?.contains(photo.id) ?? true else { continue }
            if let pin { pins.append(pin) } else { lost.append(photo.id) }
        }
        // 사진이 그대로면 나무도 그대로 써서 핀이 흔들리지 않는다.
        let same = last.flatMap { $0.pins == pins && $0.names == tree.places ? $0.tree : nil }
        return Reading(folder: folder, pins: pins, names: tree.places, tree: same ?? PlaceTree(pins, names: tree.places), lost: lost,
                       folders: Set(tree.folders.map(\.id).filter { !tree.allPhotos(in: $0).isDisjoint(with: located) }))
    }

    /// 사진이나 폴더가 바뀌면 다시 읽는다. 지도를 보고 있지 않을 때는 다른 일이 끝나기를 잠깐 기다린다.
    func gather(_ library: Library) {
        guard library.loaded else { return }
        let photos = library.photos, tree = library.tree, last = made, patient = !open
        if let folder, tree[folder] == nil { self.folder = nil }
        let folder = folder
        work?.cancel()
        work = Task { [weak self] in
            if patient { try? await Task.sleep(for: .seconds(0.8)) }
            guard !Task.isCancelled else { return }
            let new = await Task.detached(priority: patient ? .utility : .userInitiated) { Self.read(photos, tree, folder, last: last) }.value
            guard !Task.isCancelled, let self else { return }
            let moved = self.made?.folder != folder
            self.made = new
            if self.folders != new.folders { self.folders = new.folders }
            if self.lost != new.lost { self.lost = new.lost }
            if self.none != (new.tree == nil) { self.none = new.tree == nil }
            self.earth.show(new.tree, flying: moved)
        }
    }

    func enter(_ library: Library, from: FolderID?) {
        self.from = from
        let ready = made != nil && made?.folder == from && folder == from
        folder = from
        open = true
        earth.enter(waiting: !ready)
        if !ready { gather(library) }
    }

    /// 우주로 다 돌아오면 `done`에 돌아갈 폴더를 준다.
    func leave(_ done: @escaping (FolderID?) -> Void) {
        earth.leave { [weak self] in
            guard let self else { return }
            let from = self.from
            self.from = nil
            self.open = false
            done(from)
        }
    }

    func pick(_ id: FolderID?, _ library: Library) {
        guard id != folder else { return }
        folder = id
        from = nil
        gather(library)
    }

    /// 돌아갈 곳의 이름.
    func home(_ library: Library) -> String { head.deep ? "지구" : from.flatMap { library.tree[$0]?.name } ?? "우주" }
}

struct EarthHost: UIViewRepresentable {
    let view: EarthView
    func makeUIView(context: Context) -> EarthView { view }
    func updateUIView(_ uiView: EarthView, context: Context) {}
}

/// 장소 지도 위에 뜨는 것. 보이는 사진을 한꺼번에 펼치는 단추와, 사진이 없을 때의 안내.
struct PlaceOverlay: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let places = app.places
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            if places.open, app.tab == .places, places.head.count > 0 {
                Button { places.earth.openShown() } label: { Label("사진 보기", systemImage: "square.grid.2x2") }
                    .buttonStyle(Chip(skin: app.skin)).padding(12)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
                    .transition(.opacity)
            }
            if places.none, places.open, app.tab == .places {
                VStack(spacing: 7) {
                    Text("위치가 담긴 사진이 없어요").font(.system(size: 19, weight: .bold))
                    Text("카메라의 위치 접근을 켜고 찍은 사진은 여기 지도에 나와요").font(.system(size: 15)).foregroundStyle(app.skin.sub.ui)
                }
                .multilineTextAlignment(.center)
                .padding(20)
                .foregroundStyle(app.skin.ink.ui)
                .background(app.skin.card.ui, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: places.head.count > 0)
        .animation(.easeOut(duration: 0.2), value: places.none)
    }
}

/// 장소 지도의 아래 줄. 돌아가기와, 어느 폴더의 사진을 볼지.
struct PlaceRail: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library

    var body: some View {
        let places = app.places, home = places.home(library)
        HStack(spacing: 7) {
            Button { app.placesBack() } label: { HStack(spacing: 5) { Image(systemName: "chevron.left"); Text(home).frame(maxWidth: 90) }.font(.system(size: 15, weight: .bold)) }
                .buttonStyle(Chip(skin: app.skin)).accessibilityLabel("\(home)(으)로 돌아가기")
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    chip(nil, "전체")
                    ForEach(shown) { chip($0.id, $0.name) }
                    if !places.lost.isEmpty {
                        Button("위치 없음 \(Say.count(places.lost.count))") { app.openPile("위치 없는 사진", places.lost, from: { nil }) }.buttonStyle(Chip(skin: app.skin))
                    }
                }
                .padding(.trailing, 12)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.leading, 12)
    }

    /// 맨 바깥 폴더만 늘어놓는다. 안쪽 폴더에서 들어왔으면 그 폴더도 앞에 보인다.
    private var shown: [Folder] {
        let places = app.places, tops = library.tree.children(of: nil).filter { places.folders.contains($0.id) }
        guard let now = places.folder, !tops.contains(where: { $0.id == now }), let own = library.tree[now] else { return tops }
        return [own] + tops
    }

    private func chip(_ id: FolderID?, _ name: String) -> some View {
        let on = app.places.folder == id
        return Button(name) { app.places.pick(id, library) }
            .buttonStyle(Chip(skin: app.skin, strong: on))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

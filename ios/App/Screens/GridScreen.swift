import SwiftUI
import TidyKit

struct ThumbCell: View {
    @Environment(AppModel.self) private var app
    let id: PhotoID
    var size = Thumbs.Size.card
    /// 잘라 채우지 않고 사진 전체를 보여 준다.
    var whole = false
    @State private var image: UIImage?

    var body: some View {
        Theme.soft.ui
            .overlay { if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: whole ? .fit : .fill) } }
            .clipped()
            .contentShape(Rectangle())
            .task(id: id) {
                image = app.thumbs.image(id, size)
                // 도착할 때까지 잠깐씩 다시 본다. 창고가 이미 불러오고 있다.
                var tries = 0
                while !Task.isCancelled, tries < 60, image == nil || tries < 4 {
                    try? await Task.sleep(for: .milliseconds(tries < 10 ? 60 : 400))
                    if let next = app.thumbs.image(id, size), next !== image { image = next }
                    tries += 1
                }
            }
    }
}

/// 지도의 핀이 커지며 열리는 사진 목록. 왼쪽 끝에서 밀거나 단추를 누르면 핀으로 돌아간다.
final class PileHost: UIHostingController<AnyView> {
    static func open(_ app: AppModel, _ title: String, _ ids: [PhotoID], from source: @escaping () -> UIView?) {
        guard !ids.isEmpty, let front = frontController(), !(front is PileHost), !front.isBeingPresented else { return }
        let host = PileHost(rootView: AnyView(GridScreen(page: .init(title: title, source: .split(ids)), home: "지구").environment(app).environment(app.library)))
        host.modalPresentationStyle = .fullScreen
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { $0.willBegin && $0.location.x < 44 && $0.velocity.dx > abs($0.velocity.dy) }
        host.preferredTransition = .zoom(options: options) { _ in source() }
        front.present(host, animated: true)
    }
}

/// 사진 목록. 월별로 나누고, 여러 장을 골라 폴더에 넣거나 지운다.
struct GridScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let page: AppModel.Page
    /// 핀에서 펼쳐진 목록이면 어디로 돌아가는지. 돌아가는 움직임은 아이폰이 맡는다.
    var home: String?

    @State private var ids: [PhotoID] = []
    @State private var months: [PhotoGrid.Month] = []
    @State private var picking = false
    @State private var picked = Set<PhotoID>()
    @State private var choosing: [PhotoID]?
    @State private var sharing = false
    @State private var bySize = false
    @State private var kind = 0
    @State private var slide: CGFloat = 0
    @State private var width: CGFloat = 400

    private var folder: FolderID? { if case .folder(let id) = page.source { id } else { nil } }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if bySize, mixed {
                Picker("종류", selection: $kind) {
                    Text("전체").tag(0)
                    Text("동영상").tag(1)
                    Text("사진").tag(2)
                }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.bottom, 8)
            }
            PhotoGrid(months: months, revision: library.revision, picking: $picking, picked: $picked, photo: library.photo, thumbs: app.thumbs, fromEnd: !bySize, weighs: bySize, leave: home == nil ? leave : nil,
                      open: { id, source in if let at = ids.firstIndex(of: id) { ViewerHost.open(app, ids, at: at, folder: folder, from: source) } },
                      act: act)
                // 순서를 바꾸면 처음 자리에서 새로 연다.
                .id(bySize)
                .ignoresSafeArea(edges: .bottom)
                .overlay { if ids.isEmpty { Text("아직 사진이 없어요").foregroundStyle(Theme.sub.ui) } }
        }
        .background(Theme.page.ui.ignoresSafeArea())
        .foregroundStyle(Theme.ink.ui)
        .safeAreaInset(edge: .bottom, spacing: 0) { if picking { actions.transition(.move(edge: .bottom)) } }
        .animation(.snappy(duration: 0.22), value: picking)
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, picking ? 64 : 0) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .offset(x: slide)
        // 밀어서 돌아갈 때 뒤에 지도가 보인다.
        .presentationBackground(.clear)
        .onAppear { picking = page.picking; bySize = page.biggest; load() }
        .onChange(of: kind) { load() }
        .onChange(of: library.revision) { load() }
        .onChange(of: picking) { if !picking { picked = [] } }
        .sheet(isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })) {
            let own = choosing ?? []
            PutPicker(ids: own, source: folder) { picked = []; picking = page.picking }
                .environment(app).environment(library)
        }
    }

    /// 왼쪽 끝에서 밀면 화면이 손가락을 따라오고, 반을 넘겼거나 빨랐으면 지도로 돌아간다.
    private func leave(_ x: CGFloat, _ speed: CGFloat?) {
        guard let speed else { return slide = x }
        guard x + speed * 0.2 > width / 2 else { return withAnimation(.snappy(duration: 0.25)) { slide = 0 } }
        withAnimation(.snappy(duration: 0.25)) { slide = width } completion: {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { app.page = nil }
        }
    }

    /// 폴더 안에서 연 목록은 그 폴더로 돌아가므로 "처음으로"라고 하지 않는다.
    private var back: String { home ?? (app.focus == nil ? "처음으로" : "뒤로") }

    private var bar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: {
                HStack(spacing: 4) { Image(systemName: "chevron.left"); Text(back) }
                    .font(.system(size: 16, weight: .bold)).padding(.leading, 11).padding(.trailing, 14).frame(height: 40)
                    .foregroundStyle(Theme.onAccent.ui).background(Theme.accent.ui, in: Capsule())
                    .frame(height: 52).contentShape(Rectangle())
            }
            .accessibilityLabel(home.map { "\($0)로 돌아가기" } ?? "\(back) 돌아가기").padding(.trailing, 6)
            Text(page.title).font(.system(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
            Text(bySize ? Say.size(library.bytes(of: ids)) : Say.count(ids.count)).font(.system(size: 15)).lineLimit(1).foregroundStyle(Theme.sub.ui)
            Spacer()
            Menu {
                Picker("순서", selection: Binding(get: { bySize }, set: { bySize = $0; kind = 0; load() })) {
                    Label("날짜순", systemImage: "calendar").tag(false)
                    Label("용량 큰 것부터", systemImage: "arrow.down.circle").tag(true)
                }
            } label: { Image(systemName: "arrow.up.arrow.down").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 48) }
                .accessibilityLabel("순서")
            Button(picking ? "취소" : "선택") { picking.toggle() }
                .font(.system(size: 16, weight: .semibold)).frame(minWidth: 60, minHeight: 48).foregroundStyle(Theme.accent.ui)
        }
        .padding(.horizontal, 6)
        .buttonStyle(.plain)
    }

    /// 고른 사진으로 할 일. 단추 자리는 아이폰 사진 앱을 따른다.
    private var actions: some View {
        let own = ids.filter(picked.contains)
        return HStack(spacing: 0) {
            if sharing { ProgressView().frame(width: 56, height: 50) } else {
                tool("square.and.arrow.up", "공유") { sharing = true; Task { await app.share(own); sharing = false } }
            }
            tool("folder.badge.plus", "폴더에 넣기") { choosing = own }
            Spacer(minLength: 0)
            VStack(spacing: 1) {
                Text(own.isEmpty ? "쓸어서 골라요" : "\(Say.count(own.count))장 골랐어요").font(.system(size: 15, weight: .semibold))
                if !own.isEmpty { Text(Say.size(library.bytes(of: own))).font(.system(size: 12)).foregroundStyle(Theme.sub.ui) }
            }
            .monospacedDigit()
            Spacer(minLength: 0)
            Color.clear.frame(width: 56, height: 1)
            tool("trash", "지우기") { Task { if await app.delete(own) { picked = [] } } }
        }
        .padding(.horizontal, 6)
        .buttonStyle(.plain)
        .background { Rectangle().fill(.bar).ignoresSafeArea() }
        .overlay(alignment: .top) { Divider() }
    }

    private func tool(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 20)).frame(width: 56, height: 50).contentShape(Rectangle()) }
            .foregroundStyle((picked.isEmpty ? Theme.sub : Theme.accent).ui)
            .disabled(picked.isEmpty).accessibilityLabel(label)
    }

    private func act(_ act: PhotoGrid.Act, _ id: PhotoID) {
        switch act {
        case .favorite: if let photo = library.photo(id) { Task { await library.setFavorite(id, !photo.isFavorite) } }
        case .share: Task { await app.share([id]) }
        case .folder: choosing = [id]
        case .select: picking = true; picked = [id]
        case .delete: Task { await app.delete([id]) }
        }
    }

    /// 동영상과 사진이 섞여 있을 때만 거르기를 보여 준다.
    private var mixed: Bool {
        guard case .kinds = page.source else { return true }
        return false
    }

    private func load() {
        ids = app.ids(for: page)
        if bySize {
            let own = Storage.largestFirst(ids.compactMap(library.photo).filter { kind == 0 || $0.kind.isVideo == (kind == 1) })
            ids = own.map(\.id)
            months = Storage.tiers(own).map { .init(name: $0.name, ids: $0.photos.map(\.id)) }
        } else {
            // 아이폰 사진 앱처럼 최근 사진이 아래에 온다.
            ids.reverse()
            months = PhotoGrid.months(ids, library.photo)
        }
        picked.formIntersection(ids)
    }
}

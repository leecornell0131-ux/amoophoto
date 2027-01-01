import AVFoundation
import Photos
import SwiftUI
import TidyKit

/// 한 장 보기가 지금 보여 주는 것.
@MainActor @Observable
final class ViewerState {
    var ids: [PhotoID]
    var index: Int
    let folder: FolderID?
    /// 사진만 남기고 단추를 모두 숨긴 상태.
    var bare = false
    @ObservationIgnored var zoomed = false

    var player: AVPlayer?
    var isPlaying = false
    var time = 0.0
    var length = 0.0
    var muted = true { didSet { applyMute() } }
    @ObservationIgnored var scrubbing = false

    var id: PhotoID? { ids.indices.contains(index) ? ids[index] : nil }

    init(ids: [PhotoID], index: Int, folder: FolderID?) {
        self.ids = ids
        self.index = index
        self.folder = folder
    }

    func applyMute() {
        // 소리를 켜면 무음 스위치와 상관없이 들린다. 꺼 두면 듣던 음악을 끊지 않는다.
        try? AVAudioSession.sharedInstance().setCategory(muted ? .ambient : .playback)
        player?.isMuted = muted
    }

    func togglePlay() {
        isPlaying.toggle()
        if isPlaying { player?.play() } else { player?.pause() }
    }

    func seek(_ to: Double) {
        time = to
        player?.seek(to: CMTime(seconds: to, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// 보던 사진이 없어지면 다음 사진이 자리를 채운다. 남은 사진이 없으면 false.
    func remove(_ id: PhotoID) -> Bool {
        ids.removeAll { $0 == id }
        index = min(index, ids.count - 1)
        return !ids.isEmpty
    }
}

/// 사진이 있던 자리에서 커지며 열리고, 끌어내리면 그 자리로 돌아간다. 움직임은 아이폰이 가진 것을 그대로 쓴다.
final class ViewerHost: UIHostingController<AnyView> {
    private var closed: () -> Void = {}

    static func open(_ app: AppModel, _ ids: [PhotoID], at index: Int, folder: FolderID?, from source: @escaping (PhotoID) -> UIView?, closed: @escaping () -> Void = {}) {
        guard ids.indices.contains(index), let front = frontController(), !(front is ViewerHost), !front.isBeingPresented else { return closed() }
        let state = ViewerState(ids: ids, index: index, folder: folder)
        let host = ViewerHost(rootView: AnyView(ViewerScreen(state: state).environment(app).environment(app.library)))
        host.closed = closed
        host.modalPresentationStyle = .fullScreen
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { context in
            context.willBegin && !state.zoomed && context.velocity.dy > abs(context.velocity.dx)
        }
        options.alignmentRectProvider = { context in
            guard let id = state.id, let asset = app.library.assets[id] else { return nil }
            let size = context.zoomedViewController.view.bounds.size, fit = PhotoPage.fit(asset, in: size)
            return CGRect(x: (size.width - fit.width) / 2, y: (size.height - fit.height) / 2, width: fit.width, height: fit.height)
        }
        host.preferredTransition = .zoom(options: options) { _ in state.id.flatMap(source) }
        front.present(host, animated: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { closed(); closed = {} }
    }
}

/// 사진 한 장 크게 보기. 단추 자리는 아이폰 사진 앱을 따른다.
struct ViewerScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Bindable var state: ViewerState
    @State private var putting: Putting?
    @State private var informing = false
    @State private var sharing = false

    private var photo: Photo? { state.id.flatMap(library.photo) }

    var body: some View {
        ZStack {
            (state.bare ? Color.black : Theme.page.ui).ignoresSafeArea()
            Pager(state: state, ids: state.ids, index: state.index, library: library, thumbs: app.thumbs)
                .ignoresSafeArea()
            if !state.bare { chrome.transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.2), value: state.bare)
        .foregroundStyle(Theme.ink.ui)
        .tint(Theme.accent.ui)
        .statusBarHidden(state.bare)
        .persistentSystemOverlays(state.bare ? .hidden : .automatic)
        .overlay(alignment: .bottom) { if !state.bare { ToastView().padding(.bottom, 120) } }
        .sheet(item: $putting) { PutPicker(ids: [$0.photo], source: $0.from).environment(app).environment(library) }
        .sheet(isPresented: $informing) {
            if let photo { InfoSheet(photo: photo, folder: state.folder).environment(app).environment(library) }
        }
    }

    private var chrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                button("chevron.left", "닫기") { dismiss() }
                Spacer(minLength: 0)
                if let photo {
                    VStack(spacing: 1) {
                        Text(photo.date, format: .dateTime.year().month().day()).font(.system(size: 15, weight: .semibold))
                        HStack(spacing: 6) {
                            Text(photo.date, format: .dateTime.hour().minute()).foregroundStyle(Theme.sub.ui)
                            if let folder = state.folder, let words = library.tree.days(for: folder)?.words(on: photo.date) {
                                Text(words).fontWeight(.bold).foregroundStyle(Theme.accent.ui)
                            }
                        }
                        .font(.system(size: 12)).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
                button("folder.badge.plus", "폴더에 넣기") { put(from: state.folder) }
            }
            .padding(.horizontal, 4)
            .background { Rectangle().fill(.bar).ignoresSafeArea() }
            HStack(alignment: .top, spacing: 10) {
                if photo?.kind == .livePhoto {
                    Label("라이브", systemImage: "livephoto").font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 5).background(.thinMaterial, in: Capsule())
                        .allowsHitTesting(false)
                }
                Spacer(minLength: 0)
                if let photo { HomeCards(photo: photo.id, put: put) }
            }
            .padding(10)
            Spacer()
            VStack(spacing: 0) {
                if photo?.kind.isVideo == true { film } else { Strip(state: state, ids: state.ids, index: state.index, thumbs: app.thumbs).frame(height: 40).padding(.top, 8) }
                HStack {
                    if sharing { ProgressView().frame(width: 52, height: 50) } else { button("square.and.arrow.up", "공유", share) }
                    Spacer()
                    button(photo?.isFavorite == true ? "heart.fill" : "heart", photo?.isFavorite == true ? "즐겨찾기 해제" : "즐겨찾기") {
                        if let photo { Task { await library.setFavorite(photo.id, !photo.isFavorite) } }
                    }
                    Spacer()
                    button("info.circle", "정보") { informing = true }
                    Spacer()
                    button("trash", "지우기", delete)
                }
                .padding(.horizontal, 10)
            }
            .background { Rectangle().fill(.bar).ignoresSafeArea() }
        }
        .buttonStyle(.plain)
    }

    /// 영상일 때 사진 띠 대신 나오는 재생 막대.
    private var film: some View {
        HStack(spacing: 4) {
            button(state.isPlaying ? "pause.fill" : "play.fill", state.isPlaying ? "멈추기" : "재생") { state.togglePlay() }
            Slider(value: Binding(get: { min(state.time, state.length) }, set: { state.seek($0) }), in: 0...max(state.length, 0.1)) { state.scrubbing = $0 }
                .accessibilityLabel("재생 위치")
            Text(Say.time(max(0, state.length - state.time))).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.sub.ui).frame(width: 46)
            button(state.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", state.muted ? "소리 켜기" : "소리 끄기") { state.muted.toggle() }
        }
        .padding(.horizontal, 8).padding(.top, 4)
        .disabled(state.player == nil)
    }

    private func button(_ name: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 20)).contentTransition(.symbolEffect(.replace)).frame(width: 52, height: 50).contentShape(Rectangle()) }
            .accessibilityLabel(label)
    }

    private func put(from folder: FolderID?) { putting = state.id.map { Putting(photo: $0, from: folder) } }

    private func share() {
        guard let id = state.id else { return }
        sharing = true
        Task { await app.share([id]); sharing = false }
    }

    private func delete() {
        guard let id = state.id else { return }
        Task { if await app.delete([id]), !state.remove(id) { dismiss() } }
    }
}

/// 옮길 사진과 빼낼 폴더. 빼낼 폴더가 없으면 넣기만 한다.
private struct Putting: Identifiable {
    let photo: PhotoID
    let from: FolderID?
    var id: String { photo + (from ?? "") }
}

/// 이 사진이 든 폴더를 오른쪽 위에 보여 준다. 누르면 그 폴더에서 다른 폴더로 옮긴다.
private struct HomeCards: View {
    @Environment(Library.self) private var library
    let photo: PhotoID
    let put: (FolderID?) -> Void

    var body: some View {
        let homes = library.tree.folders.filter { $0.photos.contains(photo) }
        VStack(alignment: .trailing, spacing: 6) {
            if homes.isEmpty {
                card("tray", "정리 전", label: "정리 전 사진, 폴더 고르기") { put(nil) }
            } else if homes.count <= 3 {
                ForEach(homes) { home in folder(home) }
            } else {
                ForEach(homes.prefix(2)) { home in folder(home) }
                Menu {
                    ForEach(homes.dropFirst(2)) { home in Button(home.name) { put(home.id) } }
                } label: { face("folder", "폴더 \(homes.count - 2)개 더") }
            }
        }
    }

    private func folder(_ home: Folder) -> some View {
        let above = home.parent.flatMap { library.tree[$0]?.name }
        return card("folder.fill", home.name, above: above, label: "\(home.name) 폴더에 있음, 다른 폴더로 옮기기") { put(home.id) }
    }

    private func card(_ icon: String, _ name: String, above: String? = nil, label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { face(icon, name, above: above) }.accessibilityLabel(label)
    }

    private func face(_ icon: String, _ name: String, above: String? = nil) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Theme.accent.ui)
            VStack(alignment: .leading, spacing: 0) {
                if let above { Text(above).font(.system(size: 11)).foregroundStyle(Theme.sub.ui) }
                Text(name).font(.system(size: 14, weight: .semibold))
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 36)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .frame(maxWidth: 210, alignment: .trailing)
        .contentShape(Rectangle())
    }
}

/// 사진 정보. 장소 이름은 앱에 든 표에서만 찾는다.
private struct InfoSheet: View {
    @Environment(Library.self) private var library
    let photo: Photo
    let folder: FolderID?

    var body: some View {
        let asset = library.assets[photo.id], homes = library.tree.folders.filter { $0.photos.contains(photo.id) }.map(\.name)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text(photo.date.formatted(.dateTime.locale(Locale(identifier: "ko_KR")).year().month().day().weekday(.wide).hour().minute())).font(.system(size: 19, weight: .bold))
                if let asset, let name = PHAssetResource.assetResources(for: asset).first?.originalFilename {
                    Text(name).font(.system(size: 15)).foregroundStyle(Theme.sub.ui)
                }
            }
            if let asset {
                row("photo", "\(asset.pixelWidth) × \(asset.pixelHeight)" + (photo.bytes > 0 ? ", \(Say.size(photo.bytes))" : "") + (photo.kind.isVideo ? ", \(Say.time(photo.duration))" : ""))
            }
            if let place = photo.place.flatMap({ PlaceBook.shared.name(of: $0) }) { row("mappin.and.ellipse", place) }
            if let folder, let words = library.tree.days(for: folder)?.words(on: photo.date) { row("heart", words) }
            row("folder", homes.isEmpty ? "아직 폴더에 넣지 않았어요" : homes.joined(separator: ", "))
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .presentationDetents([.height(300), .medium])
        .presentationDragIndicator(.visible)
    }

    private func row(_ icon: String, _ words: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent.ui).frame(width: 26)
            Text(words).font(.system(size: 16)).monospacedDigit()
        }
    }
}

// MARK: 넘기기

private struct Pager: UIViewControllerRepresentable {
    let state: ViewerState
    let ids: [PhotoID]
    let index: Int
    let library: Library
    let thumbs: Thumbs

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 20])
        pages.dataSource = context.coordinator
        pages.delegate = context.coordinator
        pages.view.backgroundColor = .clear
        if let first = context.coordinator.page(index) { pages.setViewControllers([first], direction: .forward, animated: false) }
        return pages
    }

    /// 아래 띠에서 고르거나 사진을 지워 볼 사진이 바뀌면 따라간다.
    func updateUIViewController(_ pages: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        guard ids.indices.contains(index), let now = pages.viewControllers?.first as? PhotoPage, now.id != ids[index], let next = context.coordinator.page(index) else { return }
        let gone = !ids.contains(now.id)
        pages.setViewControllers([next], direction: .forward, animated: gone)
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: Pager
        init(_ parent: Pager) { self.parent = parent }

        func page(_ index: Int) -> PhotoPage? {
            guard parent.ids.indices.contains(index), let asset = parent.library.assets[parent.ids[index]] else { return nil }
            let page = PhotoPage(id: parent.ids[index], asset: asset, thumbs: parent.thumbs, state: parent.state)
            page.tapped = { [state = parent.state] in state.bare.toggle() }
            return page
        }

        private func beside(_ controller: UIViewController, _ step: Int) -> UIViewController? {
            guard let page = controller as? PhotoPage else { return nil }
            let near = parent.state.index, ids = parent.ids
            let at = ids.indices.contains(near) && ids[near] == page.id ? near : ids.firstIndex(of: page.id)
            return at.flatMap { self.page($0 + step) }
        }

        func pageViewController(_ pages: UIPageViewController, viewControllerBefore controller: UIViewController) -> UIViewController? { beside(controller, -1) }
        func pageViewController(_ pages: UIPageViewController, viewControllerAfter controller: UIViewController) -> UIViewController? { beside(controller, 1) }

        func pageViewController(_ pages: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            guard transitionCompleted, let now = pages.viewControllers?.first as? PhotoPage, let at = parent.ids.firstIndex(of: now.id) else { return }
            parent.state.index = at
        }
    }
}

// MARK: 아래 사진 띠

/// 앞뒤 사진이 작게 늘어선 띠. 밀면 큰 사진이 따라 바뀐다.
private struct Strip: UIViewRepresentable {
    let state: ViewerState
    let ids: [PhotoID]
    let index: Int
    let thumbs: Thumbs
    static let item = CGSize(width: 26, height: 38), step: CGFloat = 28

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> StripView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = Self.item
        layout.minimumLineSpacing = Self.step - Self.item.width
        let strip = StripView(frame: .zero, collectionViewLayout: layout)
        strip.backgroundColor = .clear
        strip.showsHorizontalScrollIndicator = false
        strip.decelerationRate = .fast
        strip.register(StripCell.self, forCellWithReuseIdentifier: "cell")
        strip.dataSource = context.coordinator
        strip.delegate = context.coordinator
        strip.laidOut = { [weak coordinator = context.coordinator] in coordinator?.settle($0, animated: false) }
        strip.isAccessibilityElement = false
        strip.accessibilityElementsHidden = true
        let coordinator = context.coordinator
        coordinator.token = thumbs.watch { [weak strip, weak coordinator] id in
            guard let strip, let coordinator else { return }
            for case let cell as StripCell in strip.visibleCells where cell.id == id { cell.picture.image = coordinator.parent.thumbs.image(id, .tile) }
        }
        return strip
    }

    func updateUIView(_ strip: StripView, context: Context) {
        let coordinator = context.coordinator, changed = coordinator.parent.ids.count != ids.count
        coordinator.parent = self
        if changed { strip.reloadData(); strip.layoutIfNeeded() }
        if !strip.isDragging, !strip.isDecelerating { coordinator.settle(strip, animated: strip.window != nil) }
    }

    static func dismantleUIView(_ strip: StripView, coordinator: Coordinator) { coordinator.parent.thumbs.unwatch(coordinator.token) }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: Strip
        var token = 0
        init(_ parent: Strip) { self.parent = parent }

        func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { parent.ids.count }

        func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            let cell = view.dequeueReusableCell(withReuseIdentifier: "cell", for: path) as! StripCell
            cell.id = parent.ids[path.item]
            cell.picture.image = parent.thumbs.image(cell.id, .tile)
            return cell
        }

        func settle(_ view: UICollectionView, animated: Bool) {
            let x = CGFloat(parent.index) * Strip.step - view.contentInset.left
            if abs(view.contentOffset.x - x) > 0.5 { view.setContentOffset(CGPoint(x: x, y: 0), animated: animated) }
            spread(view)
        }

        /// 가운데 사진 양옆을 조금 벌려 지금 보는 것이 드러나게 한다.
        private func spread(_ view: UICollectionView) {
            let middle = view.bounds.midX
            for cell in view.visibleCells {
                let off = cell.center.x - middle, k = max(-1, min(1, off / Strip.step)), near = 1 - abs(k)
                cell.transform = CGAffineTransform(translationX: k * 9, y: 0).scaledBy(x: 1 + near * 0.16, y: 1 + near * 0.05)
            }
        }

        func scrollViewDidScroll(_ scroll: UIScrollView) {
            guard let view = scroll as? UICollectionView else { return }
            spread(view)
            guard scroll.isDragging || scroll.isDecelerating, !parent.ids.isEmpty else { return }
            let at = max(0, min(parent.ids.count - 1, Int(((scroll.contentOffset.x + scroll.contentInset.left) / Strip.step).rounded())))
            if parent.state.index != at { parent.state.index = at }
        }

        func scrollViewWillEndDragging(_ scroll: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
            let inset = scroll.contentInset.left
            target.pointee.x = ((target.pointee.x + inset) / Strip.step).rounded() * Strip.step - inset
        }

        func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) { parent.state.index = path.item }
    }
}

final class StripView: UICollectionView {
    var laidOut: (UICollectionView) -> Void = { _ in }
    private var width: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != width else { return }
        width = bounds.width
        let side = (width - Strip.item.width) / 2
        contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        laidOut(self)
    }
}

private final class StripCell: UICollectionViewCell {
    let picture = UIImageView()
    var id: PhotoID = ""
    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.frame = contentView.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 3
        picture.backgroundColor = Theme.soft
        contentView.addSubview(picture)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

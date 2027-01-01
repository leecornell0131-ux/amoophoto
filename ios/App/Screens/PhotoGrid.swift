import Photos
import SwiftUI
import TidyKit

/// 아이폰의 사진 격자. 누르기, 길게 눌러 미리 보기, 넘기기는 아이폰 것을 그대로 쓴다.
struct PhotoGrid: UIViewRepresentable {
    struct Month: Equatable { let name: String; let ids: [PhotoID] }
    enum Act { case favorite, share, folder, select, delete }

    let months: [Month]
    let revision: Int
    @Binding var picking: Bool
    @Binding var picked: Set<PhotoID>
    let photo: (PhotoID) -> Photo?
    let thumbs: Thumbs
    /// 최근 사진이 아래에 있어 맨 아래에서 시작한다.
    var fromEnd = false
    var steps = [2, 3, 5, 9]
    /// 길게 누르면 미리 보기를 연다. 지도에서는 대신 사진을 집어 든다.
    var peeks = true
    /// 사진 위에 적을 글. D+ 같은 것.
    var note: (PhotoID) -> String? = { _ in nil }
    var ink = Theme.ink, sub = Theme.sub
    /// 칸마다 용량을 적는다. 큰 것부터 볼 때.
    var weighs = false
    /// 가장 작은 칸에서 더 오므리는 동안 지도에 넘긴다. 배율, 손가락 자리, 손을 뗀 순간에만 속도.
    var squeeze: ((Double, CGPoint, Double?) -> Void)?
    /// 화면 왼쪽 끝에서 밀어 돌아간다. 민 거리, 손을 뗀 순간에만 속도.
    var leave: ((CGFloat, CGFloat?) -> Void)?
    let open: (PhotoID, @escaping (PhotoID) -> UIView?) -> Void
    let act: (Act, PhotoID) -> Void

    /// 달마다 나눈다. `ids`는 이미 날짜순이어야 한다.
    static func months(_ ids: [PhotoID], _ photo: (PhotoID) -> Photo?) -> [Month] {
        let calendar = Calendar.current
        var months: [Month] = [], start = 0, last: DateComponents?, edge = DateInterval(start: .distantFuture, duration: 0)
        func close(_ end: Int) { if let last, start < end { months.append(Month(name: (last.year ?? 0) < 1900 ? "날짜 없음" : "\(last.year ?? 0)년 \(last.month ?? 0)월", ids: Array(ids[start..<end]))) } }
        for (i, id) in ids.enumerated() {
            let date = photo(id)?.date ?? .distantPast
            // 같은 달이면 달력을 다시 묻지 않는다.
            if last != nil, date >= edge.start, date < edge.end { continue }
            let month = calendar.dateComponents([.year, .month], from: date)
            edge = calendar.dateInterval(of: .month, for: date) ?? DateInterval(start: date, duration: 0)
            if last != month { close(i); start = i; last = month }
        }
        close(ids.count)
        return months
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICollectionView { context.coordinator.make() }

    func updateUIView(_ view: UICollectionView, context: Context) { context.coordinator.update(self) }

    static func dismantleUIView(_ view: UICollectionView, coordinator: Coordinator) { coordinator.parent.thumbs.unwatch(coordinator.token) }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
        var parent: PhotoGrid
        var token = 0
        private(set) var columns = 3
        private(set) var view: UICollectionView!
        private var source: UICollectionViewDiffableDataSource<Int, PhotoID>!
        private var shown: [Month] = []
        private var revision = -1
        private let bump = UIImpactFeedbackGenerator(style: .light)

        init(_ parent: PhotoGrid) { self.parent = parent }

        private var size: Thumbs.Size { Self.size(columns) }
        private static func size(_ columns: Int) -> Thumbs.Size { columns == 2 ? .wide : columns == 3 ? .card : .tile }

        private lazy var edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(leaving))

        /// 격자가 손가락을 따라 움직이므로 거리는 창 기준으로 잰다.
        @objc private func leaving(_ g: UIScreenEdgePanGestureRecognizer) {
            let x = max(0, g.translation(in: view.window).x)
            switch g.state {
            case .began, .changed: parent.leave?(x, nil)
            case .ended: parent.leave?(x, g.velocity(in: view.window).x)
            case .cancelled, .failed: parent.leave?(0, 0)
            default: break
            }
        }

        // 쓸어 고르기. 아이폰 사진 앱처럼 옆으로 쓸면 처음 사진부터 손가락이 있는 사진까지 한 줄로 이어 고른다.
        private lazy var sweep = UIPanGestureRecognizer(target: self, action: #selector(swept))
        private struct Sweep { let order: [PhotoID]; let first: Int; let base: Set<PhotoID>; let adding: Bool; var last: Int }
        private var sweeping: Sweep?
        private var roll: CADisplayLink?
        private let tick = UISelectionFeedbackGenerator()

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard g === sweep else { return true }
            let v = sweep.velocity(in: view)
            return view.isEditing && stage == nil && abs(v.x) > abs(v.y) * 1.2
        }

        /// 손가락 밑 사진이 몇 번째인지. 칸 사이나 끝줄의 빈 곳이면 가장 가까운 사진.
        private func order(at p: CGPoint) -> Int? {
            guard let path = view.indexPathForItem(at: p) ?? view.indexPathsForVisibleItems.min(by: { away($0, p) < away($1, p) }) else { return nil }
            return shown.prefix(path.section).reduce(0) { $0 + $1.ids.count } + path.item
        }

        @objc private func swept(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                let now = g.location(in: view), gone = g.translation(in: view), order = shown.flatMap(\.ids)
                guard let first = self.order(at: CGPoint(x: now.x - gone.x, y: now.y - gone.y)), order.indices.contains(first) else { return }
                let base = selection()
                sweeping = Sweep(order: order, first: first, base: base, adding: !base.contains(order[first]), last: -1)
                tick.prepare()
                reach()
                let roll = CADisplayLink(target: self, selector: #selector(rolled))
                roll.add(to: .main, forMode: .common)
                self.roll = roll
            case .changed: reach()
            default:
                roll?.invalidate()
                roll = nil
                sweeping = nil
            }
        }

        /// 처음 사진부터 지금 손가락이 있는 사진까지 고른다. 되돌아오면 지나쳤던 사진은 원래대로 돌아간다.
        private func reach() {
            guard var now = sweeping, let at = order(at: sweep.location(in: view)), at != now.last, now.order.indices.contains(at) else { return }
            now.last = at
            sweeping = now
            let run = Set(now.order[min(now.first, at)...max(now.first, at)]), next = now.adding ? now.base.union(run) : now.base.subtracting(run)
            mark(next)
            tick.selectionChanged()
            tell()
        }

        /// 위아래 끝에 손가락을 두면 그쪽으로 넘어가며 계속 고른다.
        @objc private func rolled(_ clock: CADisplayLink) {
            let y = sweep.location(in: view.superview).y - view.frame.minY, room = view.bounds.height, zone: CGFloat = 70
            let pull = y < zone ? (y - zone) / zone : y > room - zone ? (y - room + zone) / zone : 0
            guard pull != 0 else { return }
            let low = -view.adjustedContentInset.top, high = max(low, view.contentSize.height + view.adjustedContentInset.bottom - room)
            view.contentOffset.y = min(high, max(low, view.contentOffset.y + min(1, max(-1, pull)) * 900 * CGFloat(clock.duration)))
            reach()
        }

        private func mark(_ next: Set<PhotoID>) {
            let now = selection()
            for id in now.subtracting(next) { if let path = source.indexPath(for: id) { view.deselectItem(at: path, animated: false) } }
            for id in next.subtracting(now) { if let path = source.indexPath(for: id) { view.selectItem(at: path, animated: false, scrollPosition: []) } }
        }

        /// 왼쪽 끝에서 시작한 손가락은 넘기기나 쓸어 고르기보다 돌아가기가 먼저다. 다른 자리에서는 바로 양보한다.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { g === edge }

        // 두 손가락 확대
        private var stage: GridStage?
        private var level = 0
        private var speed = 0.0
        private var from = (side: 0.0, y: 0.0, finger: 0.0)
        private var squeezing: Double?
        private var landing: (level: Int, y: Double, v: Double, vy: Double, last: CFTimeInterval)?
        private var clock: CADisplayLink?

        func make() -> UICollectionView {
            view = UICollectionView(frame: .zero, collectionViewLayout: layout())
            view.backgroundColor = .clear
            view.alwaysBounceVertical = true
            view.allowsMultipleSelectionDuringEditing = true
            view.delegate = self
            view.prefetchDataSource = self
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
            pinch.delegate = self
            view.addGestureRecognizer(pinch)
            sweep.maximumNumberOfTouches = 1
            sweep.delegate = self
            view.addGestureRecognizer(sweep)
            view.panGestureRecognizer.require(toFail: sweep)
            if parent.leave != nil {
                edge.edges = .left
                edge.delegate = self
                view.addGestureRecognizer(edge)
            }
            let cell = UICollectionView.CellRegistration<GridCell, PhotoID> { [weak self] cell, _, id in self?.fill(cell, id) }
            let head = UICollectionView.SupplementaryRegistration<MonthHead>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] head, _, path in
                guard let self, self.shown.indices.contains(path.section) else { return }
                head.show(self.shown[path.section].name, Say.count(self.shown[path.section].ids.count), self.parent.ink, self.parent.sub)
            }
            source = .init(collectionView: view) { view, path, id in view.dequeueConfiguredReusableCell(using: cell, for: path, item: id) }
            source.supplementaryViewProvider = { view, _, path in view.dequeueConfiguredReusableSupplementary(using: head, for: path) }
            token = parent.thumbs.watch { [weak self] id in
                guard let self else { return }
                self.stage?.arrived(id)
                for case let cell as GridCell in self.view.visibleCells where cell.id == id { cell.picture.image = self.parent.thumbs.image(id, self.size) }
            }
            return view
        }

        private func fill(_ cell: GridCell, _ id: PhotoID) {
            cell.id = id
            cell.contentView.alpha = 1
            cell.picture.image = parent.thumbs.image(id, size)
            let photo = parent.photo(id)
            cell.note.text = columns > 3 ? nil : parent.note(id)
            let big = (photo?.bytes ?? 0) > 100_000_000
            cell.words.text = parent.weighs && columns <= 5 ? photo.map { $0.bytes > 0 ? Say.size($0.bytes) : "" } : columns > 5 || photo?.kind.isVideo != true ? nil : photo.map { big ? Say.size($0.bytes) : Say.time($0.duration) }
            cell.heart.isHidden = columns > 5 || photo?.isFavorite != true
            cell.small = columns > 5
            cell.accessibilityLabel = photo.map { ($0.kind.isVideo ? "영상, " : "사진, ") + Say.day($0.date) }
        }

        func update(_ next: PhotoGrid) {
            parent = next
            if shown != next.months {
                let first = shown.isEmpty
                shown = next.months
                var all = NSDiffableDataSourceSnapshot<Int, PhotoID>()
                for (i, month) in shown.enumerated() {
                    all.appendSections([i])
                    all.appendItems(month.ids, toSection: i)
                }
                arrange()
                if first {
                    source.applySnapshotUsingReloadData(all)
                    if next.fromEnd { toEnd = true; view.layoutIfNeeded(); settleEnd() }
                } else {
                    source.apply(all, animatingDifferences: true)
                    // 달 이름과 장수도 새로 쓴다.
                    for path in view.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) where shown.indices.contains(path.section) {
                        (view.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path) as? MonthHead)?
                            .show(shown[path.section].name, Say.count(shown[path.section].ids.count), parent.ink, parent.sub)
                    }
                }
            }
            if revision != next.revision {
                revision = next.revision
                for case let cell as GridCell in view.visibleCells { fill(cell, cell.id) }
            }
            if view.isEditing != next.picking { view.isEditing = next.picking }
            // 밖에서 바꾼 선택만 맞춘다. 쓸어 고르는 중에는 격자가 먼저 안다.
            if selection() != next.picked { mark(next.picked) }
        }

        private func selection() -> Set<PhotoID> { Set((view.indexPathsForSelectedItems ?? []).compactMap { source.itemIdentifier(for: $0) }) }

        // MARK: 배치와 크기

        private var toEnd = false

        private func arrange() { (view.collectionViewLayout as? PlanLayout)?.counts = shown.map(\.ids.count) }

        /// 처음에는 가장 최근 사진이 보이게 맨 아래에서 시작한다.
        fileprivate func settleEnd() {
            guard toEnd, view.bounds.height > 0, view.contentSize.height > 0 else { return }
            toEnd = false
            view.contentOffset.y = max(-view.adjustedContentInset.top, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom)
        }

        /// 지도 위 격자를 새 폴더로 바꾼다.
        func restart(_ next: PhotoGrid, columns: Int, y: Double?) {
            drop()
            shown = []
            revision = -1
            self.columns = columns
            view.setCollectionViewLayout(layout(), animated: false)
            update(next)
            guard let y else { return }
            toEnd = false
            view.layoutIfNeeded()
            let bottom = max(0, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
            view.contentOffset.y = min(CGFloat(y), bottom)
        }

        var plan: GridPlan? { (view.collectionViewLayout as? PlanLayout)?.plan }
        var months: [Month] { shown }

        private func layout() -> PlanLayout {
            let layout = PlanLayout()
            layout.columns = columns
            layout.counts = shown.map(\.ids.count)
            layout.laid = { [weak self] in self?.settleEnd() }
            return layout
        }

        // MARK: 두 손가락 확대

        /// 한 손가락으로 넘기던 중에 두 번째 손가락이 닿아도 바로 확대로 이어진다.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g !== edge && g !== sweep && other === view.panGestureRecognizer }

        /// 칸은 손가락을 그대로 따라 커지고 작아진다. 손을 떼면 하던 속도대로 가까운 칸 수에 가서 붙는다.
        @objc private func pinched(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began:
                g.scale = 1
                speed = 0
                squeezing = nil
                if stage == nil { raise(g.location(in: view)) }
                guard let stage else { return }
                clock?.invalidate()
                clock = nil
                landing = nil
                from = (stage.side, stage.y, Double(g.location(in: view.superview).y))
            case .changed:
                // 한 손가락을 먼저 떼면 중심이 튀므로 그때부터는 움직이지 않는다.
                guard g.numberOfTouches > 1, g.scale > 0 else { return }
                speed = Double(g.velocity / g.scale)
                let k = Double(g.scale)
                if let base = squeezing { return parent.squeeze?(min(1, k / base), g.location(in: view.superview), nil) ?? () }
                guard let stage, let end = stage.zoom.sides.last else { return }
                let side = from.side * k
                if parent.squeeze != nil, side < end * 0.985 {
                    // 가장 작은 칸보다 더 오므리면 지도가 이어받는다.
                    squeezing = k
                    level = parent.steps.count - 1
                    settle(level, stage.anchor(level).y - stage.y)
                    return
                }
                stage.move(side: stage.zoom.held(side), y: from.y + Double(g.location(in: view.superview).y) - from.finger)
            default:
                if let base = squeezing {
                    squeezing = nil
                    parent.squeeze?(min(1, Double(g.scale) / base), g.location(in: view.superview), speed)
                    return
                }
                guard let stage else { return }
                let next = stage.zoom.landing(stage.side, speed: speed)
                if next != level { bump.impactOccurred(intensity: 0.6) }
                level = next
                let plan = plan(parent.steps[next]), room = Double(view.bounds.height - view.adjustedContentInset.bottom)
                let top = min(max(-Double(view.adjustedContentInset.top), stage.anchor(next).y - stage.y), max(-Double(view.adjustedContentInset.top), plan.height - room))
                if UIAccessibility.isReduceMotionEnabled { return settle(next, top) }
                landing = (next, stage.anchor(next).y - top, MapLayout.clamp(speed, -8, 8), 0, CACurrentMediaTime())
                let clock = CADisplayLink(target: self, selector: #selector(land))
                clock.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                clock.add(to: .main, forMode: .common)
                self.clock = clock
            }
        }

        private func plan(_ columns: Int) -> GridPlan { PlanLayout.plan(shown.map(\.ids.count), columns, Double(view.bounds.width)) }

        /// 진짜 격자를 감추고 같은 모습의 무대를 올린다.
        private func raise(_ p: CGPoint) {
            guard let home = view.superview, let at = parent.steps.firstIndex(of: columns), !shown.isEmpty,
                  let path = view.indexPathForItem(at: p) ?? view.indexPathsForVisibleItems.min(by: { away($0, p) < away($1, p) }),
                  let box = view.layoutAttributesForItem(at: path)?.frame else { return }
            level = at
            let inside = CGPoint(x: (p.x - box.minX) / box.width, y: (p.y - box.minY) / box.height), parent = parent, shown = shown, wide = view.bounds.width
            let made = GridStage(frame: view.frame, plans: parent.steps.map(plan), sizes: parent.steps.map(Self.size), months: shown, thumbs: parent.thumbs,
                                 dim: view.isEditing ? selection() : [], level: at, at: (path.section, path.item), inside: inside,
                                 y: Double(p.y - view.contentOffset.y)) { MonthHead.picture(shown[$0], wide, parent.ink, parent.sub) }
            home.insertSubview(made, aboveSubview: view)
            stage = made
            view.isScrollEnabled = false
            view.alpha = 0
        }

        @objc private func land(_ clock: CADisplayLink) {
            guard let stage, var l = landing else { return drop() }
            let now = clock.targetTimestamp, dt = min(0.05, max(0.001, now - l.last)), goal = log(stage.zoom.sides[l.level])
            l.last = now
            let (x, v) = GridZoom.spring(log(stage.side), l.v, to: goal, dt), (y, vy) = GridZoom.spring(stage.y, l.vy, to: l.y, dt)
            l.v = v
            l.vy = vy
            landing = l
            if abs(x - goal) < 0.0015, abs(y - l.y) < 0.4 { return settle(l.level, stage.anchor(l.level).y - l.y) }
            stage.move(side: exp(x), y: y)
        }

        /// 무대를 걷고 같은 자리에 진짜 격자를 놓는다.
        private func settle(_ level: Int, _ top: Double) {
            columns = parent.steps[level]
            view.setCollectionViewLayout(layout(), animated: false)
            view.layoutIfNeeded()
            view.contentOffset.y = CGFloat(top)
            view.layoutIfNeeded()
            for case let cell as GridCell in view.visibleCells { fill(cell, cell.id) }
            drop()
        }

        /// 붙으러 가던 중이면 바로 끝낸다.
        func finish() {
            guard let stage else { return }
            settle(level, landing.map { stage.anchor(level).y - $0.y } ?? Double(view.contentOffset.y))
        }

        private func drop() {
            clock?.invalidate()
            clock = nil
            landing = nil
            guard let stage else { return }
            stage.removeFromSuperview()
            self.stage = nil
            view.isScrollEnabled = true
            view.alpha = 1
        }

        private func away(_ path: IndexPath, _ p: CGPoint) -> CGFloat {
            guard let c = view.layoutAttributesForItem(at: path)?.center else { return .infinity }
            return hypot(c.x - p.x, c.y - p.y)
        }

        func collectionView(_ view: UICollectionView, prefetchItemsAt paths: [IndexPath]) {
            for path in paths { if let id = source.itemIdentifier(for: path) { _ = parent.thumbs.image(id, size) } }
        }

        // MARK: 누르기와 고르기

        func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
            if view.isEditing { return tell() }
            view.deselectItem(at: path, animated: false)
            if let id = source.itemIdentifier(for: path) { parent.open(id) { [weak self] in self?.picture(of: $0) } }
        }
        func collectionView(_ view: UICollectionView, didDeselectItemAt path: IndexPath) { if view.isEditing { tell() } }

        private func tell() {
            let now = selection()
            if now != parent.picked { parent.picked = now }
        }

        /// 닫힐 때 돌아갈 자리. 화면 밖이면 그 사진이 보이게 옮겨 놓는다.
        func picture(of id: PhotoID) -> UIView? {
            guard let path = source.indexPath(for: id) else { return nil }
            if !view.indexPathsForVisibleItems.contains(path) {
                view.scrollToItem(at: path, at: .centeredVertically, animated: false)
                view.layoutIfNeeded()
            }
            return (view.cellForItem(at: path) as? GridCell)?.picture
        }

        // MARK: 지도와 주고받기

        func photo(at p: CGPoint, in other: UIView) -> PhotoID? {
            let own = other.convert(p, to: view)
            return view.bounds.contains(own) ? view.indexPathForItem(at: own).flatMap { source.itemIdentifier(for: $0) } : nil
        }

        /// 지금 보이는 사진들의 자리.
        func frames(in other: UIView) -> [PhotoID: CGRect] {
            var all: [PhotoID: CGRect] = [:]
            for case let cell as GridCell in view.visibleCells { all[cell.id] = view.convert(cell.frame, to: other) }
            return all
        }

        /// 손에 든 사진은 격자에서 자리만 남긴다.
        func hide(_ ids: Set<PhotoID>) { for case let cell as GridCell in view.visibleCells { cell.contentView.alpha = ids.contains(cell.id) ? 0 : 1 } }

        // MARK: 길게 누르기

        func collectionView(_ view: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
            guard parent.peeks, !view.isEditing, paths.count == 1, let id = source.itemIdentifier(for: paths[0]), let asset = parent.thumbs.asset(id) else { return nil }
            let loves = parent.photo(id)?.isFavorite == true, thumbs = parent.thumbs
            return UIContextMenuConfiguration(identifier: id as NSString, previewProvider: { PeekController(id, asset, thumbs) }) { [weak self] _ in
                func item(_ title: String, _ icon: String, _ act: Act, _ attributes: UIMenuElement.Attributes = []) -> UIAction {
                    UIAction(title: title, image: UIImage(systemName: icon), attributes: attributes) { _ in self?.parent.act(act, id) }
                }
                return UIMenu(children: [item("공유", "square.and.arrow.up", .share), item(loves ? "즐겨찾기 해제" : "즐겨찾기", loves ? "heart.slash" : "heart", .favorite),
                                         item("폴더에 넣기", "folder.badge.plus", .folder), item("선택", "checkmark.circle", .select),
                                         UIMenu(options: .displayInline, children: [item("지우기", "trash", .delete, .destructive)])])
            }
        }

        func collectionView(_ view: UICollectionView, willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration, animator: any UIContextMenuInteractionCommitAnimating) {
            guard let id = configuration.identifier as? String else { return }
            animator.addCompletion { [weak self] in self?.parent.open(id) { self?.picture(of: $0) } }
        }
    }
}

/// `GridPlan`이 정한 자리에 그대로 놓는 배치.
final class PlanLayout: UICollectionViewLayout {
    var columns = 3
    var counts: [Int] = [] { didSet { if counts != oldValue { plan = nil; invalidateLayout() } } }
    var laid: () -> Void = {}
    private(set) var plan: GridPlan?
    private var width: CGFloat = 0

    static func plan(_ counts: [Int], _ columns: Int, _ width: Double) -> GridPlan { GridPlan(counts: counts, columns: columns, width: width, gap: columns > 5 ? 1 : 2) }

    override func prepare() {
        super.prepare()
        guard let view = collectionView, view.bounds.width > 0, plan == nil || width != view.bounds.width else { return }
        width = view.bounds.width
        plan = Self.plan(counts, columns, Double(width))
        DispatchQueue.main.async { [weak self] in self?.laid() }
    }

    override var collectionViewContentSize: CGSize { CGSize(width: width, height: CGFloat(plan?.height ?? 0)) }
    override func shouldInvalidateLayout(forBoundsChange next: CGRect) -> Bool { next.width != width }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard let plan else { return nil }
        let top = Double(rect.minY), bottom = Double(rect.maxY)
        return plan.sections(from: top, to: bottom).compactMap { layoutAttributesForSupplementaryView(ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: $0)) }
            + plan.cells(from: top, to: bottom).map { make(IndexPath(item: $0.item, section: $0.section), $0.box) }
    }

    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard let plan, counts.indices.contains(path.section), path.item < counts[path.section] else { return nil }
        return make(path, plan.box(path.section, path.item))
    }

    override func layoutAttributesForSupplementaryView(ofKind kind: String, at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard let plan, plan.tops.indices.contains(path.section) else { return nil }
        let own = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: kind, with: path)
        own.frame = CGRect(x: 0, y: plan.tops[path.section], width: Double(width), height: plan.head)
        return own
    }

    private func make(_ path: IndexPath, _ box: Box) -> UICollectionViewLayoutAttributes {
        let own = UICollectionViewLayoutAttributes(forCellWith: path)
        own.frame = CGRect(x: box.x, y: box.y, width: box.w, height: box.h)
        return own
    }

}

private final class MonthHead: UICollectionReusableView {
    private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        label.frame = CGRect(x: 16, y: 14, width: bounds.width - 32, height: 28)
        label.autoresizingMask = .flexibleWidth
        label.accessibilityTraits = .header
        addSubview(label)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    func show(_ name: String, _ count: String, _ ink: UIColor, _ sub: UIColor) {
        label.attributedText = Self.words(name, count, ink, sub)
    }
    /// 크기를 바꾸는 동안 쓸 그림.
    static func picture(_ month: PhotoGrid.Month, _ width: CGFloat, _ ink: UIColor, _ sub: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: width, height: 50)).image { _ in
            let words = words(month.name, Say.count(month.ids.count), ink, sub), size = words.size()
            words.draw(at: CGPoint(x: 16, y: 28 - size.height / 2))
        }
    }
    private static func words(_ name: String, _ count: String, _ ink: UIColor, _ sub: UIColor) -> NSAttributedString {
        let words = NSMutableAttributedString(string: name, attributes: [.font: UIFont.systemFont(ofSize: 20, weight: .bold), .foregroundColor: ink])
        words.append(NSAttributedString(string: "  " + count, attributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: sub]))
        return words
    }
}

final class GridCell: UICollectionViewCell {
    let picture = UIImageView(), words = UILabel(), note = UILabel(), heart = UIImageView(image: UIImage(systemName: "heart.fill"))
    private let veil = UIView(), check = UIImageView()
    var id: PhotoID = ""
    var small = false { didSet { setNeedsUpdateConfiguration() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.backgroundColor = Theme.soft
        words.font = .systemFont(ofSize: 12, weight: .semibold)
        words.textColor = .white
        words.textAlignment = .right
        heart.tintColor = .white
        heart.contentMode = .scaleAspectFit
        veil.backgroundColor = UIColor.white.withAlphaComponent(0.32)
        check.contentMode = .scaleAspectFit
        note.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        note.textColor = .white
        for view in [words, note, heart, check] {
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.45
            view.layer.shadowRadius = 2
            view.layer.shadowOffset = .zero
        }
        for view in [picture, veil, words, note, heart, check] { contentView.addSubview(view) }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds, side: CGFloat = small ? 15 : 24
        picture.frame = b
        veil.frame = b
        words.frame = CGRect(x: 4, y: b.height - 21, width: b.width - 10, height: 16)
        note.frame = CGRect(x: 6, y: 5, width: b.width - 12, height: 15)
        heart.frame = CGRect(x: 6, y: b.height - 20, width: 14, height: 14)
        check.frame = CGRect(x: b.width - side - (small ? 2 : 5), y: b.height - side - (small ? 2 : 5), width: side, height: side)
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        let on = state.isEditing && state.isSelected
        picture.alpha = state.isHighlighted && !state.isEditing ? 0.75 : 1
        veil.isHidden = !on
        check.isHidden = !on
        words.isHidden = on
        if on, check.image == nil {
            check.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(paletteColors: [Theme.onAccent, Theme.accent]))
        }
        accessibilityTraits = on ? [.button, .selected] : .button
        setNeedsLayout()
    }
}

/// 길게 눌렀을 때 커지는 미리 보기.
private final class PeekController: UIViewController {
    init(_ id: PhotoID, _ asset: PHAsset, _ thumbs: Thumbs) {
        super.init(nibName: nil, bundle: nil)
        let picture = UIImageView(image: thumbs.image(id, .card)), room = UIScreen.main.bounds.size
        picture.contentMode = .scaleAspectFill
        view = picture
        preferredContentSize = PhotoPage.fit(asset, in: CGSize(width: room.width - 32, height: room.height * 0.6))
        thumbs.full(asset, side: max(room.width, room.height) * 2) { [weak picture] in picture?.image = $0 }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

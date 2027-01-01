import SwiftUI
import TidyKit
import UIKit

/// 손으로 만지는 마인드맵. 확대와 이동은 아이폰 스크롤뷰가 맡아 관성과 튕김이 다른 앱과 같다.
@MainActor
final class MapView: UIView, UIGestureRecognizerDelegate {
    struct Scene {
        var root: MapNode
        var hub: HubInfo
        /// 탭 번호. 바뀌면 노드가 돌면서 새 화면이 된다.
        var tab: Int
        /// 폴더를 만들고 옮길 수 있는 화면.
        var editable: Bool
    }
    enum Drop {
        case photos([PhotoID], from: MapNode, to: MapNode)
        case folder(FolderID, into: FolderID?, spot: Spot?)
    }

    var focusChanged: (MapNode?) -> Void = { _ in }
    var hint: (String?) -> Void = { _ in }
    var tapHub: (MapNode) -> Void = { _ in }
    /// 사진을 크게 볼 때. 보는 순서와, 사진마다 열리고 닫힐 자리.
    var openPhoto: (MapNode, [PhotoID], PhotoID, @escaping (PhotoID) -> UIView?) -> Void = { _, _, _, _ in }
    var holdFolder: (FolderID) -> Void = { _ in }
    var holdPhoto: (PhotoID) -> Void = { _ in }
    /// 고르는 중인지와 고른 사진.
    var pickChanged: (Bool, [PhotoID]) -> Void = { _, _ in }
    var newFolder: (FolderID?, Spot?) -> Void = { _, _ in }
    var drop: (Drop) -> Void = { _ in }
    /// 폴더 안에 붙는 나누기 칸. 아이콘과 글자.
    var splitter: (FolderID) -> (icon: String, words: String)? = { _ in nil }
    /// 가운데 카드의 D+ 표시를 눌렀을 때.
    var tapTag: (FolderID) -> Void = { _ in }
    /// 사진 위에 적을 D+ 글자.
    var dayWords: (FolderID, Photo) -> String? = { _, _ in nil }
    var tapSplitter: (FolderID, CGRect) -> Void = { _, _ in }
    var photo: (PhotoID) -> Photo? = { _ in nil }
    /// 한가운데 원을 두 손가락으로 벌리면 장소 지도로 들어간다.
    var dive: (UIPinchGestureRecognizer) -> Void = { _ in }
    private var chip: (folder: FolderID, frame: CGRect)?

    let thumbs: Thumbs
    private(set) var focus: MapNode?
    /// 이름 줄 아래, 사진 격자가 시작하는 높이.
    static let gridTop = 62.0

    private let scroll = UIScrollView(), zoomer = UIView()
    private let stage = CALayer(), dots = CALayer(), wash = CAGradientLayer(), blurred = CALayer()
    /// 배경 무늬 한 장의 크기.
    private var tileSide = 32.0
    var skin = Skin.all[0] { didSet { if skin != oldValue { dress(); repaintAll() } } }
    var shape = NodeShape.clay { didSet { if shape != oldValue { repaintAll() } } }
    /// '내 사진' 스킨에 깔 사진.
    var backdrop: PhotoID? { didSet { if backdrop != oldValue { paintBack() } } }
    private var scene: Scene?
    private var size = CGSize.zero
    private var cam = (s: 1.0, x: 0.0, y: 0.0)

    private var layers: [String: CALayer] = [:]
    private var used = Set<String>()
    private var waiting: [PhotoID: Set<String>] = [:]
    private var painters: [String: () -> CGImage?] = [:]
    private var stale: [String] = []
    /// 펼친 폴더에서 화면에 보이는 사진과 그 자리.
    private var cells: [String: (ids: [PhotoID], boxes: [Box])] = [:]
    /// 폴더에 다 들어왔을 때 지도 위에 놓이는 진짜 격자. 날아온 사진과 똑같은 자리에 놓여 바뀌는 줄 모른다.
    private var board: String?
    /// 격자를 걷을 때 보던 칸 수와 높이. 돌아오면 그대로 잇는다.
    private var resume: (id: String, columns: Int, y: Double)?
    private var stamp = 0
    private var grid: PhotoGrid.Coordinator?
    private lazy var leaving = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(left))
    private lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid))
    private lazy var diver = UIPinchGestureRecognizer(target: self, action: #selector(dived))

    private var clock: CADisplayLink?
    private var flight: (from: (s: Double, x: Double, y: Double), to: (s: Double, x: Double, y: Double), start: CFTimeInterval, time: Double, gliding: Bool)?
    private var morph: Morph?
    private var driving = false
    /// 손을 떼면 붙을 폴더.
    private var pulled: MapNode?

    private struct Place { var x, y, w: Double; var node: MapNode }
    private struct Morph {
        var hub: String
        var from: [String: Place]
        var gone: [Place]
        var oldHub: (MapNode, HubInfo?)?
        var swirl: Bool
        var way: Double
        var start: CFTimeInterval
        var time: Double
        var k = 0.0
    }

    private struct Drag {
        var node: MapNode?
        /// 손에 든 사진들. 첫 장이 맨 위다.
        var photos: Set<PhotoID> = []
        var photo: PhotoID?
        var from: MapNode
        var start: CGPoint
        var at: CGPoint
        var moved = false
        var target: MapNode?
        var waitKey = ""
        var waitFrom = 0.0
    }
    private var drag: Drag?
    /// 더하기 단추를 끌고 있을 때.
    private var aiming: MapNode?

    // 쓸어 고르고 한꺼번에 끌기
    private var picking: String?
    private(set) var picks: [PhotoID] = []
    private var picked = Set<PhotoID>()
    private var stack: CardStack?
    private var landing: (to: String, name: MapNode, from: MapNode, spots: [CardStack.Spot], start: CFTimeInterval)?
    private var swell: [String: Double] = [:]
    private var bounce: (id: String, start: CFTimeInterval)?
    private var back: (id: String, at: CFTimeInterval)?
    private var last = 0.0

    // 우주
    private let stars = StarField()
    var tints: Tints? { didSet { tints?.arrived = { [weak self] in self?.starsArrived = true } } }
    private var starsArrived = false, photosArrived = false
    private var sparks: [StarField.Spark] = []
    private var clouds: [String: (wave: Int, stars: [StarField.Star], at: [PhotoID: Int])] = [:]
    private var drawn = 0.0
    #if targetEnvironment(simulator)
    private var worst = 0, told = 0.0
    #endif
    /// 다른 자리로 날아가는 별. 읽은 사진은 정리 전으로 모이고, 정리한 사진은 폴더로 간다.
    private struct Fly { var from, to: End; var light: SIMD3<Float>; var start, time, bend: Double }
    private enum End { case node(String, Double, Double), point(Double, Double) }
    private var flies: [Fly] = []
    /// 처음 읽는 동안 정리 전 별구름이 얼마나 찼는지.
    var filled = 1.0 { didSet { if filled != oldValue { starsArrived = true } } }
    private var tail: CGPoint?
    private var slideFrom = CGPoint.zero
    /// 오므리는 동안 손가락 아래에 붙잡아 둔 지도의 자리.
    private var pinned: (Double, Double)?
    private var zoomSpeed = 0.0
    private var trail = (x: 0.0, y: 0.0)

    private let tap = UIImpactFeedbackGenerator(style: .light), thud = UIImpactFeedbackGenerator(style: .medium)

    init(thumbs: Thumbs) {
        self.thumbs = thumbs
        super.init(frame: .zero)
        clipsToBounds = true
        layer.addSublayer(wash)
        layer.addSublayer(blurred)
        blurred.contentsGravity = .resizeAspectFill
        blurred.opacity = 0.75
        layer.addSublayer(dots)
        if let stars { layer.addSublayer(stars.layer) }
        layer.addSublayer(stage)
        dots.anchorPoint = .zero

        scroll.delegate = self
        scroll.backgroundColor = .clear
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.alwaysBounceHorizontal = true
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 6
        scroll.scrollsToTop = false
        zoomer.backgroundColor = .clear
        scroll.addSubview(zoomer)
        addSubview(scroll)
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
        hold.minimumPressDuration = 0.36
        hold.allowableMovement = 8
        addGestureRecognizer(hold)
        slide.maximumNumberOfTouches = 1
        slide.delegate = self
        addGestureRecognizer(slide)
        leaving.edges = .left
        addGestureRecognizer(leaving)
        diver.delegate = self
        addGestureRecognizer(diver)
        scroll.pinchGestureRecognizer?.require(toFail: diver)
        // 왼쪽 끝에서 시작하면 옆 폴더나 쓸어 고르기가 아니라 밖으로 나간다.
        slide.require(toFail: leaving)

        isAccessibilityElement = false
        thumbs.arrived = { [weak self] id in self?.photoArrived(id) }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MapView, _) in view.repaintAll() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 밝고 어두움은 창 전체에 한 번만 정한다. 화면마다 따로 정하면 한 장 보기가 열리는 순간 지도까지 밝기가 뒤집혀 격자를 새로 깐다.
    private func dress() {
        Theme.own = (skin.accent, skin.onAccent)
        window?.overrideUserInterfaceStyle = skin.style
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        dress()
        Trace.note("map in window \(window != nil)")
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        clock?.invalidate()
        clock = nil
        guard newWindow != nil else { return }
        // CADisplayLink는 대상을 붙잡으므로 창을 떠날 때 끊는다.
        let clock = CADisplayLink(target: self, selector: #selector(tick))
        clock.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        clock.add(to: .main, forMode: .common)
        self.clock = clock
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != size else { return }
        closeBoard()
        size = bounds.size
        flight = nil
        scroll.frame = bounds
        stars?.resize(bounds, scale: traitCollection.displayScale)
        scroll.zoomScale = 1
        zoomer.frame = CGRect(origin: .zero, size: size)
        scroll.contentSize = size
        paintBack()
        relayout()
        if diving != .gone { look(at: view(of: focus)) }
    }

    private var W: Double { Double(size.width) }
    /// 옮기는 중에는 놓을 곳이 다 보여야 하므로 이웃을 물리지 않는다.
    private var alone: Bool { drag == nil && aiming == nil }
    private func presence(of kid: MapNode?, in node: MapNode) -> Double {
        alone ? MapLayout.presence(of: kid, in: node, x: cam.x + W / 2 / cam.s, y: cam.y + H / 2 / cam.s, scale: cam.s, width: W) : 1
    }
    private var H: Double { Double(size.height) }

    // MARK: 장면

    func show(_ next: Scene) {
        let old = scene, oldFocus = focus
        scene = next
        if let id = picking {
            // 폴더로 보냈거나 지운 사진은 고른 것에서 빠진다.
            let left = Set(next.root.find(id)?.photos ?? [])
            if left.isEmpty || old?.tab != next.tab { stopPicking() } else if !picked.isSubset(of: left) { choose(picked.intersection(left)) }
        }
        relayout()
        clouds = [:]
        stamp += 1
        if let board {
            // 사진이 옮겨지거나 지워지면 격자에서 바로 빠진다.
            if let node = next.root.find(board), node.kids.isEmpty, !node.photos.isEmpty, old?.tab == next.tab { grid?.update(sheet(for: node)) } else { closeBoard() }
        }
        for key in Array(layers.keys) where !key.hasPrefix("tile") { retire(key) }
        guard size.width > 0 else { return }
        let root = next.root
        if let old, old.tab != next.tab {
            focus = nil
            let from = Dictionary(uniqueKeysWithValues: zip(root.kids, old.root.kids).map { ($0.id, place(of: $1)) })
            start(Morph(hub: root.id, from: from, gone: old.root.kids.dropFirst(root.kids.count).map(place), oldHub: (old.root, old.hub),
                        swirl: true, way: next.tab > old.tab ? 1 : -1, start: CACurrentMediaTime(), time: 0.85))
            if cam.s != 1 { fly(to: (1, 0, 0), 0.42) }
        } else if let old {
            focus = oldFocus.flatMap { root.find($0.id) }
            settleStars(from: old.root, to: root)
            if oldFocus != nil, focus == nil { fly(to: (1, 0, 0)) }
            let here = focus ?? root
            if let before = old.root.find(here.id), !here.kids.isEmpty {
                let from = Dictionary(before.kids.map { ($0.id, place(of: $0)) }, uniquingKeysWith: { a, _ in a })
                let moved = before.kids.count != here.kids.count || here.kids.contains { kid in
                    guard let was = from[kid.id] else { return true }
                    return abs(was.x - kid.box.midX) + abs(was.y - kid.box.midY) > 0.5
                }
                if moved {
                    let gone = before.kids.filter { kid in !here.kids.contains { $0.id == kid.id } }.map(place)
                    start(Morph(hub: here.id, from: from, gone: gone, oldHub: nil, swirl: false, way: 1, start: CACurrentMediaTime(), time: 0.6))
                }
            }
        }
        focusChanged(focus)
        render()
    }

    /// 지도 아래에 카드가 떠 있는지. 맨 아래 폴더들이 비켜 준다.
    var lifted = false
    private var lift = 0.0

    /// 폴더 안을 보거나 움직이는 동안 자리를 바꾸면 화면이 어긋나므로, 지도가 처음 모습으로 가만히 있을 때만 비킨다.
    private func makeRoom() {
        let want = lifted ? 30.0 : 0
        guard lift != want, let root = scene?.root, focus == nil, flight == nil, morph == nil, drag == nil, board == nil, abs(cam.s - 1) < 0.001, size.width > 0 else { return }
        let from = Dictionary(root.kids.map { ($0.id, place(of: $0)) }, uniquingKeysWith: { a, _ in a })
        lift = want
        relayout()
        start(Morph(hub: root.id, from: from, gone: [], oldHub: nil, swirl: false, way: 1, start: CACurrentMediaTime(), time: 0.35))
        render()
    }

    private func start(_ new: Morph) { morph = UIAccessibility.isReduceMotionEnabled ? nil : new }

    private func relayout() {
        guard let scene, size.width > 0 else { return }
        MapLayout.place(scene.root, width: W, height: H, lift: scene.tab == 0 ? lift : 0, gathers: shape == .orb)
        cells.removeAll()
    }

    private func place(of node: MapNode) -> Place { Place(x: node.box.midX, y: node.box.midY, w: node.box.w, node: node) }

    /// 폴더로 날아간다. nil이면 맨 바깥.
    func go(to id: String?) {
        guard let scene else { return }
        let node = id.flatMap { scene.root.find($0) }
        if board != nil, board != node?.id { closeBoard() }
        focus = node?.parent == nil ? nil : node
        back = nil
        leavePicking()
        focusChanged(focus)
        // 사진이 날아와 앉는 것이 눈에 보이도록 조금 천천히 들어간다.
        fly(to: view(of: focus), focus.map { $0.kids.isEmpty && !$0.photos.isEmpty } == true ? 0.85 : 0.54)
    }

    #if targetEnvironment(simulator)
    /// 지도가 잊어버린 채 화면에 남은 조각. 늘 0이어야 한다.
    var strays: Int { (stage.sublayers?.count ?? 0) - layers.count }

    /// 손가락 동작으로 검수할 때 폴더가 화면 어디에 있는지와 남은 조각의 최댓값을 알려 준다.
    private func tell(_ now: CFTimeInterval) {
        worst = max(worst, strays)
        guard now - told > 0.25, let window, let scene else { return }
        told = now
        let from = convert(CGPoint.zero, to: window), nodes = [scene.root] + scene.root.kids + (focus?.kids ?? [])
        accessibilityIdentifier = (["map", "worst=\(worst)", "early=\(thumbs.earlies)", "layers=\(layers.count)", "scale=\(cam.s)", "focus=\(focus?.name ?? "-")", "board=\(board.flatMap { scene.root.find($0)?.name } ?? "-")"] + nodes.map {
            "@\($0.name)=\(Int(Double(from.x) + X($0.box.midX))),\(Int(Double(from.y) + Y($0.box.midY) - ($0 === scene.root ? 0 : $0.box.w * cam.s * 0.17)))"
        }).joined(separator: "|")
    }

    /// 사진을 모두 다시 불러오며 새로 그리고, 지도를 옆으로 민다. 겹쳐 남은 것이 있으면 드러난다.
    func nudge() {
        thumbs.forget()
        if let scene { show(scene) }
        look(at: (1, 70, 50))
    }

    var resting: Bool { flight == nil && morph == nil && landing == nil && flies.isEmpty && scene != nil }

    /// 화면을 찍을 때 펼쳐지는 중간 모습에서 멈춘다. `q`는 폴더 폭이 화면에서 차지하는 비율.
    func rehearse(_ q: Double, on id: String?) {
        guard let node = id.flatMap({ scene?.root.find($0) }) ?? scene?.root.find("loose") else { return }
        flight = nil
        closeBoard()
        let s = W * q / node.box.w
        if q == 1 { focus = node; focusChanged(node) }
        look(at: (s, node.box.midX - W / 2 / s, node.box.midY - H / 2 / s))
    }

    /// 여러 장을 고른 모습과, 들고 폴더 위에 온 모습.
    func rehearsePicking(carry: Bool) {
        startPicking()
        guard let node = focus, node.photos.count > 4 else { return }
        grid?.view.isEditing = true
        choose(Set(node.photos[1...min(9, node.photos.count - 2)]))
        syncBoard()
        guard carry else { return }
        lift(node, node.photos[2], CGPoint(x: W * 0.5, y: H * 0.5))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            drag?.moved = true
            go(to: nil)
            if let to = scene?.root.kids.first(where: { $0.name == "여행" }) { drag?.at = CGPoint(x: to.box.midX, y: to.box.midY + 18) }
        }
    }
    #endif

    func up() { go(to: focus?.parent?.id) }

    /// 지금 화면에 있는 폴더 노드. nil이면 맨 바깥.
    func node(_ folder: FolderID?) -> MapNode? { folder == nil ? scene?.root : scene?.root.find(folder!) }

    /// 화면 점(지도 기준)이 어느 폴더의 어디인지.
    private func spot(in node: MapNode, _ p: CGPoint) -> Spot {
        let (x, y) = world(p)
        return Spot(MapLayout.clamp((x - node.box.x) / node.box.w, 0.1, 0.9), MapLayout.clamp((y - node.box.y) / node.box.h, 0.08, 0.92))
    }

    /// 이웃과 겹치지 않게 다듬은 자리.
    private func freeSpot(in node: MapNode, _ p: CGPoint, moving id: String?) -> Spot {
        let others = node.kids.filter { $0.id != id }.map(\.at)
        return MapLayout.apart(spot(in: node, p), from: others, count: others.count + 1)
    }

    // MARK: 장소 지도와 이어지기

    /// 장소 지도로 넘어간 별 하나. 자리는 확대하지 않은 우주에서의 화면 점이다.
    struct Ember { var id: PhotoID; var x, y, size, lag: Double; var phase: Float; var light: SIMD3<Float> }
    private enum Dive { case none, going, gone }
    private var diving = Dive.none

    /// 한가운데 원의 화면 반지름. 지구가 이 크기에서 시작한다.
    var disc: Double { (shape == .orb ? 74 : shape == .jade ? 84 : 72) * max(1, W) / 393 }
    /// 맨 바깥에서 아무것도 움직이지 않는지.
    var settled: Bool { scene != nil && flight == nil && morph == nil && flies.isEmpty && focus == nil && abs(cam.s - 1) < 0.001 }

    /// 폴더마다 흩어져 있는 별.
    func embers() -> [Ember] {
        guard let root = scene?.root else { return [] }
        return root.kids.flatMap { kid -> [Ember] in
            let k = kid.box.w / 100
            return stars(of: kid).stars.map { Ember(id: $0.id, x: kid.box.midX + $0.x * k, y: kid.box.midY + $0.y * k - kid.box.w * 0.17, size: 8.4 * $0.size * MapLayout.clamp(k, 0.55, 1.7), lag: $0.lag, phase: $0.phase, light: $0.light) }
        }
    }

    /// 지구가 `zoom`배로 커지는 만큼 우주도 한가운데에서 함께 커진다. 별은 장소 지도가 이어서 그리고, 다 덮이면 쉰다.
    func dive(_ zoom: Double, _ depth: Double) {
        guard W > 0 else { return }
        if depth >= 0.45 { diving = .gone; return }
        diving = .going
        flight = nil
        look(at: (zoom, W / 2 - W / 2 / zoom, H / 2 - H / 2 / zoom))
    }

    /// 우주로 돌아왔다.
    func surface() {
        guard diving != .none else { return }
        diving = .none
        look(at: (1, 0, 0))
    }

    @objc private func dived(_ g: UIPinchGestureRecognizer) {
        if g.state == .began {
            grabbed()
            // 같은 손가락으로 우주까지 밀리지 않게 한다.
            scroll.panGestureRecognizer.isEnabled = false
            scroll.panGestureRecognizer.isEnabled = true
            look(at: (1, 0, 0))
        }
        dive(g)
    }

    /// 두 손가락이 한가운데 원 둘레에 있고 벌리는 중일 때만.
    private var divable: Bool {
        guard let scene, scene.tab == 0, scene.editable, diving != .gone, focus == nil, cam.s < 1.03, board == nil, drag == nil, picking == nil, landing == nil, morph == nil, diver.numberOfTouches > 1, diver.velocity > 0 else { return false }
        return (0..<2).allSatisfy { let p = diver.location(ofTouch: $0, in: self); return hypot(Double(p.x) - W / 2, Double(p.y) - H / 2) < disc * 1.75 }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g === diver && other === scroll.panGestureRecognizer }

    // MARK: 카메라

    private func view(of node: MapNode?) -> (s: Double, x: Double, y: Double) {
        guard let node, node.parent != nil else { return (1, 0, 0) }
        let s = W / node.box.w
        return (s, node.box.x, node.box.y)
    }

    private func world(_ p: CGPoint) -> (Double, Double) { (cam.x + Double(p.x) / cam.s, cam.y + Double(p.y) / cam.s) }
    private func X(_ x: Double) -> Double { (x - cam.x) * cam.s }
    private func Y(_ y: Double) -> Double { (y - cam.y) * cam.s }

    private func look(at c: (s: Double, x: Double, y: Double)) {
        driving = true
        if scroll.maximumZoomScale < c.s { scroll.maximumZoomScale = c.s }
        scroll.zoomScale = c.s
        scroll.contentOffset = CGPoint(x: c.x * c.s, y: c.y * c.s)
        driving = false
        cam = c
        render()
    }

    private func fly(to c: (s: Double, x: Double, y: Double), _ time: Double = 0.54, gliding: Bool = false) {
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        if UIAccessibility.isReduceMotionEnabled { look(at: c); settle(); return }
        flight = (cam, c, CACurrentMediaTime(), time, gliding)
    }

    private var deepest: MapNode? {
        scene.map { MapLayout.deepest($0.root, x: cam.x + W / 2 / cam.s, y: cam.y + H / 2 / cam.s, scale: cam.s, width: W) }
    }

    /// 안에 폴더가 있는 자리에서는 폴더 쪽으로만 깊이 들어간다. 빈 곳을 확대해 길을 잃지 않게 한다.
    private func limit(for node: MapNode) -> Double {
        if let least = node.kids.map(\.box.w).min() {
            var p = CGPoint(x: size.width / 2, y: size.height / 2)
            if let pinch = scroll.pinchGestureRecognizer, pinch.state == .began || pinch.state == .changed { p = pinch.location(in: self) }
            let (x, y) = world(p)
            let near = node.kids.contains { abs(x - $0.box.midX) < $0.box.w * 0.62 && abs(y - $0.box.midY) < $0.box.h * 0.6 }
            return near ? W / least * 1.6 : W / node.box.w * 1.25
        }
        return W / node.box.w * 1.12
    }

    private func refocus() {
        guard let node = deepest else { return }
        let next = node.parent == nil ? nil : node
        if next?.id != focus?.id {
            if flight == nil, scroll.isZooming { tap.impactOccurred(intensity: 0.7) }
            focus = next
            leavePicking()
            focusChanged(next)
        }
        let limit = limit(for: node)
        if scroll.maximumZoomScale != limit { scroll.maximumZoomScale = max(limit, scroll.zoomScale) }
    }

    /// 손을 뗀 뒤. 폴더에 거의 맞으면 자석처럼 붙고, 사진 한 장이 화면을 채우면 크게 보기로 이어진다.
    private func settle(snapping: Bool = false) {
        refocus()
        let speed = MapLayout.clamp(zoomSpeed, -8, 8)
        zoomSpeed = 0
        guard snapping, let scene else { return }
        // 빠르게 벌리거나 오므리면 그 속도로 가 닿을 폴더까지 이어서 간다.
        let quick = abs(speed) > 1.2, goal = max(1, cam.s * exp(speed * 0.16))
        let p = quick && speed > 0 ? scroll.pinchGestureRecognizer?.location(in: self) ?? center : CGPoint(x: size.width / 2, y: size.height / 2), (x, y) = world(p)
        let node = MapLayout.deepest(scene.root, x: x, y: y, scale: quick ? goal : cam.s, width: W)
        guard node.parent != nil else {
            if quick, speed < 0, cam.s > 1 { go(to: nil) }
            return
        }
        let q = (quick ? goal : cam.s) * node.box.w / W
        guard q > 0.6, q < 1.3 || quick && node.kids.isEmpty else { return }
        if node.id != focus?.id {
            focus = node
            leavePicking()
            focusChanged(node)
        }
        fly(to: view(of: node), 0.4, gliding: quick)
    }

    // MARK: 매 프레임

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = MapLayout.clamp(now - last, 0.001, 0.05)
        last = now
        if diving == .gone { return }
        var dirty = animatePicks(dt, now)
        if let f = flight {
            let k = min(1, (now - f.start) / f.time)
            look(at: MapLayout.flight(from: f.from, to: f.to, progress: k, gliding: f.gliding))
            if k >= 1 { flight = nil; refocus() }
        }
        makeRoom()
        if var m = morph {
            m.k = min(1, (now - m.start) / m.time)
            morph = m.k >= 1 ? nil : m
            dirty = true
        }
        if drag?.moved == true { dwell(now); dirty = true }
        if let next = back, now > next.at { back = nil; go(to: next.id) }
        if !stale.isEmpty {
            // 한 번에 몰아 그리면 끊기므로 프레임마다 조금씩.
            for key in stale.prefix(3) { layers[key]?.contents = painters[key]?() }
            stale.removeFirst(min(3, stale.count))
        }
        if !flies.isEmpty { flies.removeAll { now > $0.start + $0.time }; dirty = true }
        if starsArrived || photosArrived { starsArrived = false; photosArrived = false; dirty = true }
        if board == nil, pinned == nil, flight == nil, morph == nil, !scroll.isTracking, !scroll.isDecelerating, slide.state == .possible { openBoard() }
        #if targetEnvironment(simulator)
        tell(now)
        #endif
        if dirty { render() }
        // 가만히 있을 때는 반짝임만, 배터리를 아껴 천천히 그린다.
        else if shape == .orb, twinkles, now - drawn > 1.0 / 24 {
            drawn = now
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stars?.draw(nil, twinkling: true)
            CATransaction.commit()
        }
    }

    private func photoArrived(_ id: PhotoID) {
        if id == backdrop, skin.pattern == .photo { paintBack() }
        for key in waiting[id] ?? [] where layers[key] != nil {
            if key.hasPrefix("tile") {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layers[key]?.contents = painters[key]?()
                CATransaction.commit()
            } else if !stale.contains(key) { stale.append(key) }
        }
        // 여러 장이 한꺼번에 와도 다음 프레임에 한 번만 그린다.
        photosArrived = true
    }

    private func repaintAll() {
        closeBoard()
        paintBack()
        for key in Array(layers.keys) { retire(key) }
        // 칸 모양에 따라 폴더 자리가 다르다.
        relayout()
        render()
    }

    private func retire(_ key: String) {
        layers.removeValue(forKey: key)?.removeFromSuperlayer()
        painters[key] = nil
    }

    private var art: MapArt { MapArt(thumbs: thumbs, traits: traitCollection, screenScale: traitCollection.displayScale, skin: skin, shape: shape) }

    // MARK: 그리기

    private func paintBack() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wash.frame = bounds
        wash.colors = skin.back.map { $0.resolvedColor(with: traitCollection).cgColor }
        blurred.frame = bounds.insetBy(dx: -20, dy: -20)
        blurred.contents = nil
        let picture = skin.picture
        blurred.isHidden = skin.pattern != .photo && picture == nil
        blurred.opacity = picture == nil ? 0.75 : 1
        if let picture {
            blurred.contents = picture.cgImage
            // 은하수는 지도보다 훨씬 천천히 움직이므로 여유 있게 깐다.
            if skin.pattern == .space { blurred.bounds = CGRect(x: 0, y: 0, width: max(size.width, size.height) * 1.25, height: max(size.width, size.height) * 1.25) } else { blurred.frame = bounds }
        }
        stars?.layer.isHidden = shape != .orb
        clouds = [:]
        if skin.pattern == .photo, let backdrop, let image = thumbs.image(backdrop, .tile) {
            // 아주 작게 줄였다가 늘리면 부드럽게 흐려진다.
            blurred.contents = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: 8, height: 8))
            }.cgImage
        }
        let tile = skin.tile(traitCollection)
        dots.isHidden = tile == nil
        if let tile {
            tileSide = Double(tile.size.width)
            dots.backgroundColor = UIColor(patternImage: tile).cgColor
            dots.bounds = CGRect(x: 0, y: 0, width: size.width * 1.3 + tile.size.width * 2, height: size.height * 1.3 + tile.size.height * 2)
        }
        CATransaction.commit()
    }

    private func render() {
        guard let scene, size.width > 0, diving != .gone else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        used.removeAll(keepingCapacity: true)
        // 확대해도 무늬 간격은 늘 비슷하게. 별은 멀리 있는 것처럼 천천히 움직인다.
        let far = skin.pattern == .stars || skin.pattern == .space, power = log2(cam.s)
        let k = far ? 1 : pow(2, power - power.rounded(.down)) * 0.8, slow = far ? 0.12 : 1, step = tileSide * k
        dots.transform = CATransform3DMakeScale(k, k, 1)
        dots.position = CGPoint(x: -(cam.x * cam.s * slow).truncatingRemainder(dividingBy: step) - step, y: -(cam.y * cam.s * slow).truncatingRemainder(dividingBy: step) - step)

        if skin.pattern == .space { blurred.position = CGPoint(x: size.width / 2 - (cam.x + W / 2 / cam.s - W / 2) * 0.08, y: size.height / 2 - (cam.y + H / 2 / cam.s - H / 2) * 0.08) }
        chip = nil
        sparks.removeAll(keepingCapacity: true)
        inside(scene.root, 1, 1, 0)
        splitChip()
        ghost()
        flying()
        if shape == .orb, let stars {
            stars.draw(diving == .none ? sparks : [], twinkling: twinkles)
            drawn = CACurrentMediaTime()
        }
        for (key, layer) in layers where !used.contains(key) { layer.isHidden = true }
        if layers.count > 420 { for key in layers.keys.filter({ !used.contains($0) }) { retire(key) } }
        CATransaction.commit()
    }

    /// 있으면 다시 쓰고 없으면 만든다.
    private func sprite(_ key: String, _ z: Int, _ size: CGSize, _ paint: @escaping () -> CGImage?) -> CALayer {
        used.insert(key)
        if let layer = layers[key] {
            layer.isHidden = false
            if layer.zPosition != CGFloat(z) { layer.zPosition = CGFloat(z) }
            return layer
        }
        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.zPosition = CGFloat(z)
        layer.minificationFilter = .trilinear
        painters[key] = paint
        // 그리는 도중에 같은 조각을 또 만들어 하나가 화면에 남는 일이 없도록 먼저 적어 둔다.
        layers[key] = layer
        stage.addSublayer(layer)
        layer.contents = paint()
        return layer
    }

    private func put(_ layer: CALayer, _ x: Double, _ y: Double, scale: Double, alpha: Double, turn: Double = 0) {
        layer.position = CGPoint(x: x, y: y)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: turn).scaledBy(x: scale, y: scale))
        layer.opacity = Float(alpha)
    }

    private func expect(_ id: PhotoID, for key: String) { waiting[id, default: []].insert(key) }

    private func card(_ node: MapNode, _ x: Double, _ y: Double, _ w: Double, _ alpha: Double, _ z: Int, tag: String = "card:", badges: Bool = true, starry: Bool = true) {
        if starry, shape == .orb { cloud(node, x, y, w, alpha) }
        guard alpha > 0.01, w > 6 else { return }
        let key = (badges ? "" : "plain") + tag + node.id
        let layer = sprite(key, z, MapArt.cardSize) { [weak self] in
            guard let self else { return nil }
            return self.art.card(node, badges: badges) { self.expect($0, for: key) }
        }
        var x = x, y = y, w = w
        if let k = swell[node.id], let at = drag?.at ?? landing?.spots.first.map({ CGPoint(x: $0.x, y: $0.y) }) {
            // 사진을 든 손이 오면 카드가 부풀며 손 쪽으로 살짝 끌려온다.
            x += MapLayout.clamp(Double(at.x) - x, -60, 60) * 0.12 * k
            y += MapLayout.clamp(Double(at.y) - y, -60, 60) * 0.12 * k
            w *= 1 + 0.16 * k
        }
        if let bounce, bounce.id == node.id {
            let t = CACurrentMediaTime() - bounce.start
            w *= 1 + 0.13 * exp(-6 * t) * cos(19 * t)
        }
        put(layer, x, y, scale: w / 100, alpha: alpha)
        if shape == .orb, (drag?.target ?? aiming) === node {
            let spot = face(of: node, x, y, w), d = spot.z * 1.3
            return ring(spot.x + spot.z / 2, spot.y + spot.z / 2, d, d, z + 1, round: true)
        }
        if (drag?.target ?? aiming) === node { ring(x, y, w * (0.8 * node.size + 0.11), w * (0.8 * node.size + 0.45), z + 1) }
    }

    private func ring(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ z: Int, round: Bool = false) {
        used.insert("ring")
        let ring = layers["ring"] as? CAShapeLayer ?? {
            let new = CAShapeLayer()
            new.fillColor = nil
            new.lineWidth = 4
            stage.addSublayer(new)
            layers["ring"] = new
            return new
        }()
        ring.isHidden = false
        ring.zPosition = CGFloat(z)
        ring.strokeColor = skin.accent.resolvedColor(with: traitCollection).cgColor
        ring.path = UIBezierPath(roundedRect: CGRect(x: x - w / 2 - 4, y: y - h / 2 - 4, width: w + 8, height: h + 8), cornerRadius: round ? w / 2 + 4 : w * shape.radius / 100 + 4).cgPath
    }

    private func hub(_ node: MapNode, _ info: HubInfo?, _ alpha: Double, _ grow: Double, _ z: Int, tag: String = "hub:") {
        guard alpha > 0.01 else { return }
        let key = tag + node.id
        let layer = sprite(key, z, art.hubSize) { [weak self] in
            guard let self else { return nil }
            return self.art.hub(node, info) { self.expect($0, for: key) }
        }
        put(layer, X(node.box.midX), Y(node.box.midY), scale: node.box.w * cam.s / 393 * grow, alpha: alpha)
    }

    private func link(_ key: String, _ a: (Double, Double), _ b: (Double, Double), _ color: UIColor, _ width: Double, _ alpha: Double, _ z: Int) {
        guard alpha > 0.01 else { return }
        let key = "link:" + key
        used.insert(key)
        let line = layers[key] as? CAShapeLayer ?? {
            let new = CAShapeLayer()
            new.fillColor = nil
            new.lineCap = .round
            stage.addSublayer(new)
            layers[key] = new
            return new
        }()
        line.isHidden = false
        line.zPosition = CGFloat(z)
        let dx = b.0 - a.0, dy = b.1 - a.1, path = CGMutablePath()
        var color = color, width = width, alpha = alpha
        path.move(to: CGPoint(x: a.0, y: a.1))
        line.shadowOpacity = 0
        if shape == .orb {
            path.addLine(to: CGPoint(x: b.0, y: b.1))
            width = min(1.4, max(0.8, width * 0.35))
            alpha *= 0.6
        } else if shape == .jade {
            // 상감으로 새긴 흰 덩굴. 위에 가는 그늘이 붙는다.
            path.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: (a.0 + b.0) / 2 + dy * 0.09, y: (a.1 + b.1) / 2 - dx * 0.09))
            color = UIColor.white.withAlphaComponent(0.96)
            width = min(3, max(1.4, width * 0.6))
            line.shadowOpacity = 0.4
            line.shadowRadius = 0
            line.shadowOffset = CGSize(width: 0, height: -1)
            line.shadowColor = UIColor(hex: 0x1E483A).cgColor
        } else if shape == .frame {
            path.addLine(to: CGPoint(x: b.0, y: a.1))
            path.addLine(to: CGPoint(x: b.0, y: b.1))
            color = skin.ink
            width = 1
            alpha *= 0.42
        } else if abs(dy) * 0.9 > abs(dx) {
            path.addCurve(to: CGPoint(x: b.0, y: b.1), control1: CGPoint(x: a.0, y: a.1 + dy * 0.55), control2: CGPoint(x: b.0, y: b.1 - dy * 0.45))
        } else {
            path.addCurve(to: CGPoint(x: b.0, y: b.1), control1: CGPoint(x: a.0 + dx * 0.55, y: a.1), control2: CGPoint(x: b.0 - dx * 0.45, y: b.1))
        }
        line.path = path
        line.strokeColor = color.resolvedColor(with: traitCollection).cgColor
        line.lineWidth = width
        line.opacity = Float(alpha)
    }

    private struct Pose { var x, y, w, alpha: Double; var old: MapNode?; var blend = 1.0 }

    /// 자리가 바뀌는 동안의 위치. 탭을 바꾸면 가운데를 중심으로 돈다.
    private func pose(_ node: MapNode, in open: MapNode) -> Pose {
        let x = node.box.midX, y = node.box.midY, w = node.box.w
        guard let m = morph, m.hub == open.id else { return Pose(x: x, y: y, w: w, alpha: 1) }
        let t = MapLayout.ease(m.k), cx = open.box.midX, cy = open.box.midY
        guard let o = m.from[node.id] else {
            return Pose(x: MapLayout.mix(cx, x, t), y: MapLayout.mix(cy, y, t), w: w * MapLayout.mix(0.2, 1, t), alpha: t)
        }
        guard m.swirl else { return Pose(x: MapLayout.mix(o.x, x, t), y: MapLayout.mix(o.y, y, t), w: MapLayout.mix(o.w, w, t), alpha: 1) }
        let a0 = atan2(o.y - cy, o.x - cx)
        var a1 = atan2(y - cy, x - cx)
        while a1 < a0 - 0.01 { a1 += .pi * 2 }
        if a1 - a0 < 0.5, m.way > 0 { a1 += .pi * 2 }
        if m.way < 0 { a1 -= .pi * 2 }
        let r = MapLayout.mix(hypot(o.x - cx, o.y - cy), hypot(x - cx, y - cy), t) * (1 - 0.32 * sin(.pi * t)), a = MapLayout.mix(a0, a1, t)
        return Pose(x: cx + cos(a) * r, y: cy + sin(a) * r, w: MapLayout.mix(o.w, w, t), alpha: 1, old: o.node, blend: t)
    }

    private func smooth(_ v: Double, _ a: Double, _ b: Double) -> Double { MapLayout.smooth(v, a, b) }

    /// 닫힌 카드의 사진 자리(화면 좌표). `z`는 한 변이다.
    private func face(of node: MapNode, _ x: Double, _ y: Double, _ w: Double) -> (x: Double, y: Double, z: Double) {
        let z = w * 0.8 * node.size * Double(shape.face) * (shape == .orb && node.kind == .loose ? 0.82 : 1)
        return (x - z / 2, y - w * 0.17 - z / 2, z)
    }

    /// 펼쳐지는 폴더. `t`는 진하기, `p`는 펼쳐진 정도(0이면 닫힌 카드, 1이면 다 열림).
    /// 카드가 줄어 가운데로 모이는 동안 안에 든 폴더가 작은 사진 자리에서 하나씩 튀어나온다.
    private func inside(_ node: MapNode, _ t: Double, _ p: Double, _ depth: Int) {
        guard !node.kids.isEmpty else { return photos(node, t, p, depth) }
        let cx = X(node.box.midX), cy = Y(node.box.midY), z = depth * 10, u = node.box.w * cam.s, still = p >= 1
        let info = node.parent == nil ? scene?.hub : nil
        let narrow = MapLayout.mix(1, shape.hub / (0.8 * node.size * Double(shape.face) + 2 * Double(shape.pad) / 100), smooth(p, 0, 0.62)), cw = u * narrow
        let spot = face(of: node, cx, cy, cw)
        let marked = still ? [] : MapArt.inner(node), shown = min(3, marked.count), calm = still ? presence(of: nil, in: node) : 1
        for (i, kid) in node.kids.enumerated() where kid.id != drag?.node?.id {
            let q = pose(kid, in: node), open = still ? MapLayout.openness(kid, scale: cam.s, width: W) : 0
            var x = X(q.x), y = Y(q.y), w = q.w * cam.s, a = t * q.alpha * (still ? presence(of: kid, in: node) : 1), out = 1.0
            guard a > 0.01 else { continue }
            if !still {
                let e = spot.z * 0.27, order = Double(min(marked.firstIndex { $0 === kid } ?? shown - 1, shown - 1))
                let fromX = shown > 0 ? spot.x + spot.z - e * 1.12 - (Double(shown - 1) - order) * e * 1.1 + e / 2 : cx
                let fromY = shown > 0 ? spot.y + spot.z - e * 0.62 : cy
                out = MapLayout.clamp((p - 0.1 - 0.3 * Double(i) / Double(node.kids.count)) / 0.6, 0, 1)
                let k = MapLayout.pop(out)
                x = MapLayout.mix(fromX, x, k)
                y = MapLayout.mix(fromY, y, k)
                w = MapLayout.mix(e / 0.8 / Double(shape.face), w, k)
                a *= MapLayout.clamp(out * 8, 0, 1)
            }
            let color = kid.kind == .loose ? skin.edge : kid.cover.flatMap(thumbs.tint) ?? skin.edge
            let wide = u / W * (kid.bytes == nil ? 3.4 : 3 + 14 * kid.size * kid.size)
            link(kid.id, (cx, cy), (x, y), color, MapLayout.clamp(wide, 1, 20), a * smooth(out, 0.05, 0.5) * (1 - smooth(open, 0.12, 0.6)) * (shape == .orb && kid.kind == .loose ? 0 : 0.9), z)
            guard x + w > 0, y + w > 0, x - w < W, y - w * 1.2 < H else { continue }
            if let old = q.old {
                let k = MapLayout.clamp((q.blend - 0.3) / 0.4, 0, 1)
                card(old, x, y, w, a * (1 - k), z + 3, tag: "old:")
                card(kid, x, y, w, a * k, z + 3)
            } else if open > 0 { inside(kid, a, open, depth + 1) } else {
                // 닫힌 폴더는 다음에 다시 최근 사진부터 펼친다.
                if kid.id != picking {
                    cells[kid.id] = nil
                    if resume?.id == kid.id { resume = nil }
                }
                card(kid, x, y, w, a, z + 3)
            }
        }
        if let m = morph, m.hub == node.id {
            let q = MapLayout.ease(m.k)
            for gone in m.gone {
                let x = MapLayout.mix(X(gone.x), cx, q), y = MapLayout.mix(Y(gone.y), cy, q)
                link("gone:" + gone.node.id, (cx, cy), (x, y), skin.edge, 3, 1 - q, z)
                card(gone.node, x, y, gone.w * cam.s * (1 - q * 0.7), 1 - q, z + 1, tag: "old:")
            }
            if let old = m.oldHub {
                if m.k < 0.5 { hub(old.0, old.1, t, 1 - m.k * 0.5, z + 2, tag: "oldhub:") } else { hub(node, info, t, 0.5 + m.k * 0.5, z + 2) }
                return
            }
        }
        // 안쪽 폴더로 들어가면 가운데 카드는 물러난다.
        if p > 0.6 { hub(node, info, t * calm * (1 - smooth(u / W, 1.35, 2.5)), 1, still ? z + 2 : z + 5) }
        if !still {
            card(node, cx, cy, cw, t * (1 - smooth(p, 0.62, 0.76)), z + 6, badges: p <= 0.1, starry: false)
            if shape == .orb { cloud(node, cx, cy, u, t * (1 - smooth(p, 0.25, 0.85)), spread: 1 + p * 0.9) }
        }
    }

    // MARK: 별

    /// 폴더에 딸린 별. 한 번 뿌린 자리는 사진이나 색이 바뀔 때까지 그대로다.
    private func stars(of node: MapNode) -> (wave: Int, stars: [StarField.Star], at: [PhotoID: Int]) {
        let wave = tints?.revision ?? 0
        if let known = clouds[node.id], known.wave == wave { return known }
        let made = StarField.cloud(node, orb: 80 * node.size * Double(shape.face), light: { tints?.color($0) ?? thumbs.tint($0) }, photo: photo)
        let cloud = (wave, made, Dictionary(made.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a }))
        clouds[node.id] = cloud
        return cloud
    }

    private func spark(_ s: StarField.Star, _ x: Double, _ y: Double, _ w: Double, _ alpha: Double, _ spread: Double) {
        let k = w / 100, px = x + (s.x + trail.x / k * s.lag) * k * spread, py = y + (s.y + trail.y / k * s.lag) * k * spread
        guard px > -20, py > -20, px < W + 20, py < H + 20 else { return }
        sparks.append(.init(at: SIMD2(Float(px), Float(py)), size: Float(8.4 * s.size * MapLayout.clamp(k, 0.55, 1.7)), phase: s.phase, light: SIMD4(s.light, Float(alpha))))
    }

    private func cloud(_ node: MapNode, _ x: Double, _ y: Double, _ w: Double, _ alpha: Double, spread: Double = 1, without: Set<PhotoID> = []) {
        guard alpha > 0.02, w > 6, stars != nil, x + w > -W * 0.2, x - w < W * 1.2, y + w > -H * 0.2, y - w < H * 1.2 else { return }
        let all = stars(of: node).stars
        for s in node.kind == .loose && filled < 1 ? all.prefix(Int(Double(all.count) * filled)) : all[...] where !without.contains(s.id) { spark(s, x, y - w * 0.17, w, alpha, spread) }
    }

    private var looseNode: MapNode? { scene?.root.kids.first { $0.kind == .loose } }
    /// 별이 날아다닐 수 있는 때. 지도를 가까이 들여다보는 중에는 방해하지 않는다.
    private var flyable: Bool { shape == .orb && cam.s < 1.3 && board == nil && !UIAccessibility.isReduceMotionEnabled && window != nil }

    /// 방금 읽은 사진이 화면 밖에서 정리 전으로 모인다.
    func collect(_ ids: [PhotoID]) {
        guard flyable, let loose = looseNode else { return }
        launch(ids, most: 40, over: 0.9) { _ in
            let a = Double.random(in: 0..<(2 * .pi)), r = max(W, H) * 0.62
            return (.point(W / 2 + cos(a) * r, H / 2 + sin(a) * r), Self.around(loose.id))
        }
    }

    /// 살펴본 사진이 정리 전에서 아래쪽 진행 카드로 내려간다.
    func examine(_ ids: [PhotoID]) {
        guard flyable, let loose = looseNode else { return }
        launch(ids, most: 14, over: 0.8) { _ in (Self.around(loose.id), .point(W / 2 + .random(in: -90...90), H - 50)) }
    }

    /// 정리 전에 있던 사진이 새 폴더로 날아가 자리를 잡는다.
    private func settleStars(from old: MapNode, to new: MapNode) {
        guard flyable, let was = old.kids.first(where: { $0.kind == .loose }), looseNode != nil || !new.kids.isEmpty else { return }
        let before = Set(was.photos), home = looseNode.map { Self.around($0.id) }
        for kid in new.kids where kid.kind != .loose {
            let own = kid.photos.filter(before.contains)
            guard own.count > 1 else { continue }
            launch(own, most: 70, over: 0.7) { _ in (home ?? .point(W / 2, H / 2), Self.around(kid.id)) }
        }
    }

    private static func around(_ id: String) -> End { .node(id, .random(in: -34...34), .random(in: -34...34)) }

    private func launch(_ ids: [PhotoID], most: Int, over spread: Double, _ way: (PhotoID) -> (End, End)) {
        let now = CACurrentMediaTime()
        guard flies.count < 700 else { return }
        for id in ids.prefix(most) {
            let (from, to) = way(id)
            flies.append(Fly(from: from, to: to, light: StarField.glow(tints?.color(id)), start: now + .random(in: 0...spread), time: .random(in: 0.7...1.1), bend: .random(in: -0.22...0.22)))
        }
    }

    private func spot(of end: End) -> (Double, Double)? {
        switch end {
        case .point(let x, let y): return (x, y)
        case .node(let id, let dx, let dy):
            guard let node = scene?.root.find(id) else { return nil }
            let k = node.box.w * cam.s / 100
            return (X(node.box.midX) + dx * k, Y(node.box.midY) + (dy - 17) * k)
        }
    }

    private func flying() {
        guard !flies.isEmpty, flyable else { return }
        let now = CACurrentMediaTime()
        for f in flies where now >= f.start {
            guard let a = spot(of: f.from), let b = spot(of: f.to) else { continue }
            let k = min(1, (now - f.start) / f.time), e = MapLayout.ease(k), side = sin(.pi * e) * f.bend
            let x = MapLayout.mix(a.0, b.0, e) - (b.1 - a.1) * side, y = MapLayout.mix(a.1, b.1, e) + (b.0 - a.0) * side
            sparks.append(.init(at: SIMD2(Float(x), Float(y)), size: Float(9 + 7 * sin(.pi * k)), phase: 0, light: SIMD4(f.light, Float(smooth(k, 0, 0.15) * (1 - smooth(k, 0.85, 1))))))
        }
    }

    private var twinkles: Bool { !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled }

    // MARK: 날짜순 격자

    /// 격자에 놓이는 순서. 오래된 사진이 위, 최근 사진이 아래다. 용량 화면은 큰 것부터 위에서 시작한다.
    private func months(of node: MapNode) -> [PhotoGrid.Month] {
        bySize(node) ? Storage.tiers(node.photos.compactMap(photo)).map { .init(name: $0.name, ids: $0.photos.map(\.id)) } : PhotoGrid.months(node.photos.reversed(), photo)
    }

    private func bySize(_ node: MapNode) -> Bool {
        if case .group("big") = node.kind { return true }
        return node.bytes != nil
    }

    /// 폴더를 펼쳤을 때 화면에 보일 사진과 자리. 격자가 떠 있었으면 보던 자리 그대로다.
    private func tiles(_ node: MapNode) -> (ids: [PhotoID], boxes: [Box]) {
        if let known = cells[node.id] { return known }
        guard W > 0, !node.photos.isEmpty else { return ([], []) }
        let was = resume?.id == node.id ? resume : nil
        let months = months(of: node), plan = GridPlan(counts: months.map(\.ids.count), columns: was?.columns ?? 3, width: W)
        let bottom = max(0, plan.height + 10 - (H - Self.gridTop))
        let made = window(of: node, months, plan, was.map { min($0.y, bottom) } ?? (bySize(node) ? 0 : bottom))
        cells[node.id] = made
        return made
    }

    private func window(of node: MapNode, _ months: [PhotoGrid.Month], _ plan: GridPlan, _ y: Double) -> (ids: [PhotoID], boxes: [Box]) {
        let k = node.box.w / W, seen = plan.cells(from: y, to: y + H - Self.gridTop)
        return (seen.map { months[$0.section].ids[$0.item] },
                seen.map { Box(node.box.x + $0.box.x * k, node.box.y + ($0.box.y - y + Self.gridTop) * k, $0.box.w * k, $0.box.h * k) })
    }

    private func sheet(for node: MapNode) -> PhotoGrid {
        PhotoGrid(months: months(of: node), revision: stamp,
                  picking: Binding(get: { [weak self] in self?.picking != nil }, set: { [weak self] in if $0 { self?.startPicking() } else { self?.stopPicking() } }),
                  picked: Binding(get: { [weak self] in self?.picked ?? [] }, set: { [weak self] in self?.choose($0) }),
                  photo: photo, thumbs: thumbs,
                  fromEnd: !bySize(node), steps: [2, 3, 5], peeks: false,
                  note: { [weak self] id in node.nearestFolder.flatMap { folder in self?.photo(id).flatMap { self?.dayWords(folder, $0) } } },
                  ink: skin.ink, sub: skin.sub, weighs: bySize(node), squeeze: { [weak self] in self?.squeezed($0, $1, $2) },
                  open: { [weak self] id, source in
                      guard let self, let node = self.scene?.root.find(self.board ?? "") else { return }
                      self.openPhoto(node, self.months(of: node).flatMap(\.ids), id, source)
                  },
                  act: { _, _ in })
    }

    /// 사진 폴더에 다 들어왔으면 진짜 격자로 바꾼다.
    private func openBoard() {
        guard board == nil, drag == nil, landing == nil, let node = focus, node.kids.isEmpty, !node.photos.isEmpty,
              abs(cam.s * node.box.w / W - 1) < 0.02, abs(X(node.box.x)) < 2, abs(Y(node.box.y)) < 2 else { return }
        let sheet = sheet(for: node), grid = self.grid ?? {
            let made = PhotoGrid.Coordinator(sheet), view = made.make()
            view.contentInset.bottom = 10
            addSubview(view)
            self.grid = made
            return made
        }()
        board = node.id
        grid.view.frame = CGRect(x: 0, y: Self.gridTop, width: W, height: H - Self.gridTop)
        let was = resume?.id == node.id ? resume : nil
        grid.restart(sheet, columns: was?.columns ?? 3, y: was?.y)
        grid.view.layoutIfNeeded()
        grid.view.alpha = 1
        let heads = grid.view.visibleSupplementaryViews(ofKind: UICollectionView.elementKindSectionHeader)
        for head in heads { head.alpha = 0 }
        UIView.animate(withDuration: 0.25) { for head in heads { head.alpha = 1 } }
        render()
    }

    /// 격자를 걷고, 보이던 사진을 그 자리에서 지도로 돌려준다. 손가락이 닿아 있을 수 있어 떼어 내지 않고 감추기만 한다.
    private func closeBoard() {
        guard let id = board, let grid else { return }
        grid.finish()
        board = nil
        resume = (id, grid.columns, Double(grid.view.contentOffset.y))
        if let node = scene?.root.find(id), let plan = grid.plan { cells[id] = window(of: node, grid.months, plan, Double(grid.view.contentOffset.y)) }
        grid.view.setContentOffset(grid.view.contentOffset, animated: false)
        grid.view.alpha = 0
        render()
    }

    private func syncBoard() {
        guard let board, let node = scene?.root.find(board) else { return }
        grid?.update(sheet(for: node))
    }

    /// 가장 작은 격자에서 더 오므리면 사진이 손가락을 따라 별로 돌아가고, 충분히 오므렸거나 빨랐으면 폴더에서 나간다.
    private func squeezed(_ k: Double, _ p: CGPoint, _ speed: Double?) {
        guard let node = focus else { return }
        if board != nil {
            closeBoard()
            flight = nil
            back = nil
            pinned = world(p)
        }
        guard let pin = pinned else { return }
        if let speed {
            pinned = nil
            return log(max(0.05, k)) + MapLayout.clamp(speed, -8, 8) * 0.16 < log(0.74) ? up() : fly(to: view(of: node), 0.4, gliding: true)
        }
        let s = max(1, W / node.box.w * k)
        look(at: (s, pin.0 - Double(p.x) / s, pin.1 - Double(p.y) / s))
    }

    /// 격자를 옆으로 밀면 지도가 따라 움직여 옆 폴더로 갈 수 있다.
    @objc private func slid(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            closeBoard()
            grabbed()
            slideFrom = scroll.contentOffset
        case .changed:
            let move = g.translation(in: self)
            scroll.contentOffset = CGPoint(x: slideFrom.x - move.x, y: slideFrom.y - move.y)
        default:
            let v = g.velocity(in: self)
            guard let scene, let here = deepest else { return }
            let x = cam.x + (W / 2 - Double(v.x) * 0.22) / cam.s, y = cam.y + (H / 2 - Double(v.y) * 0.22) / cam.s
            pulled = MapLayout.magnet(scene.root, from: here, x: x, y: y, scale: cam.s, width: W) ?? here
            scrollViewDidEndDragging(scroll, willDecelerate: false)
        }
    }

    /// 정렬된 격자에서 왼쪽 끝을 안으로 밀면 한 단계 밖으로 나간다.
    @objc private func left(_ g: UIScreenEdgePanGestureRecognizer) {
        guard g.state == .ended, board != nil, g.translation(in: self).x + g.velocity(in: self).x * 0.2 > 90 else { return }
        closeBoard()
        up()
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if g === diver { return divable }
        if g === leaving { return board != nil && picking == nil }
        guard g === slide else { return super.gestureRecognizerShouldBegin(g) }
        let v = slide.velocity(in: self)
        return board != nil && picking == nil && abs(v.x) > abs(v.y) * 1.6
    }

    /// 하위 폴더가 없는 폴더를 펼치면 대표 사진이 제자리로 가고, 뒤에서 다른 사진이 퍼져 나온다.
    private func photos(_ node: MapNode, _ t: Double, _ p: Double, _ depth: Int) {
        let z = depth * 10, cx = X(node.box.midX), cy = Y(node.box.midY), u = node.box.w * cam.s, zoom = u / W, still = p >= 1
        guard !node.photos.isEmpty else {
            if !still { card(node, cx, cy, u * MapLayout.mix(1, 0.36, smooth(p, 0, 0.8)), t * (1 - smooth(p, 0.72, 0.97)), z + 5) }
            guard p > 0.7 else { return }
            hub(node, node.parent == nil ? scene?.hub : nil, t, 1, z + 2)
            if node.parent != nil {
                let note = sprite("note", z + 2, CGSize(width: 300, height: 44)) { [weak self] in self?.art.note("사진을 길게 눌러 여기로 끌어오세요") }
                put(note, cx, cy + 130 * zoom, scale: zoom, alpha: t * smooth(p, 0.75, 1))
            }
            return
        }
        // 제목은 사진이 거의 자리를 잡은 뒤에 떠올라 사진 위에 겹치지 않는다.
        let titled = smooth(p, 0.86, 1)
        if titled > 0 {
            let title = sprite("title:" + node.id, z + 7, CGSize(width: 360, height: 34)) { [weak self] in
                self?.art.heading(node.name, node.bytes.map(Say.size) ?? Say.count(node.photos.count))
            }
            put(title, X(node.box.x + node.box.w * 0.04) + 180 * zoom, Y(node.box.y) + 34 * zoom + 10 * (1 - titled), scale: zoom, alpha: t * titled)
        }
        guard board != node.id else { return }
        let (ids, spots) = tiles(node), loose = node.kind == .loose, cw = u * MapLayout.mix(1, 0.72, p), spot = face(of: node, cx, cy, cw)
        let lead = node.cover.flatMap(ids.firstIndex) ?? -1
        let far = hypot(node.box.w * 0.46, node.box.h * 0.44)
        // 우주에서는 흩어진 별 하나하나가 제 사진으로 자란다.
        let sky = shape == .orb && !still ? stars(of: node) : nil
        if shape == .orb, !still { cloud(node, cx, cy, u, t * (1 - smooth(p, 0.15, 0.75)), spread: 1 + p * 0.7, without: Set(ids)) }
        // 자리에 앉을수록 모양이 반듯해져서, 다 앉으면 모든 스킨이 같은 네모 격자가 된다.
        let calm = smooth(p, 0.62, 0.98)
        for (i, box) in spots.enumerated() {
            let id = ids[i], star = sky.flatMap { $0.at[id] }.map { sky!.stars[$0] }
            if drag?.photos.contains(id) == true || landing != nil && picked.contains(id) { continue }
            var w = box.w * cam.s, h = box.h * cam.s, x = X(box.midX), y = Y(box.midY), a = t
            if !still {
                let first = i == lead, d = min(1, hypot(box.midX - node.box.midX, box.midY - node.box.midY) / far)
                let out = first ? smooth(p, 0.08, 0.8) : MapLayout.clamp((p - 0.1 - 0.34 * d) / 0.52, 0, 1)
                if out == 0, !first {
                    if let star { spark(star, cx, cy - u * 0.17, u, t, 1 + p * 0.7) }
                    continue
                }
                let k = first ? out : MapLayout.pop(out), start = first && !loose ? spot.z : min(w, spot.z * 0.3)
                h = MapLayout.mix(first ? start : start * h / w, h, k)
                w = MapLayout.mix(start, w, k)
                x = MapLayout.mix(cx, x, k)
                y = MapLayout.mix(spot.y + spot.z / 2, y, k)
                if !first, let s = star {
                    let wide = u / 100 * (1 + p * 0.7), e = MapLayout.ease(out)
                    x = MapLayout.mix(cx + s.x * wide, X(box.midX), e)
                    y = MapLayout.mix(cy - u * 0.17 + s.y * wide, Y(box.midY), e)
                    w = MapLayout.mix(5, box.w * cam.s, e)
                    h = MapLayout.mix(5, box.h * cam.s, e)
                    let shine = t * (1 - smooth(e, 0.12, 0.5))
                    if shine > 0.02 { sparks.append(.init(at: SIMD2(Float(x), Float(y)), size: Float(9 * s.size + min(w, 40) * 0.5), phase: s.phase, light: SIMD4(s.light, Float(shine)))) }
                    a *= smooth(e, 0.06, 0.4)
                }
                a *= first ? (loose ? smooth(p, 0.22, 0.5) : 1) : star == nil ? MapLayout.clamp(out * 6, 0, 1) : 1
            }
            guard x + w / 2 > 0, y + h / 2 > 0, x - w / 2 < W, y - h / 2 < H else { continue }
            let big = max(w, h) > 90
            let key = "tile:\(big ? "b" : "s"):\(node.id):\(id)", over = !still && i == lead ? z + 6 : z + 3
            let layer = sprite(key, over, .zero) { [weak self] in
                guard let self else { return nil }
                self.expect(id, for: key)
                return self.thumbs.image(id, big ? .card : .tile)?.cgImage
            }
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            layer.backgroundColor = skin.fill.resolvedColor(with: traitCollection).cgColor
            let gap = MapLayout.clamp(w * 0.03, 0.5, 3) * (1 - calm)
            layer.borderWidth = 0
            if shape == .orb {
                // 둥근 별빛 사진이 가까이 갈수록 모서리 둥근 네모가 된다.
                let e = min(w, h)
                layer.bounds = CGRect(x: 0, y: 0, width: e, height: e)
                layer.cornerRadius = e / 2 * (1 - calm)
                put(layer, x, y, scale: 1, alpha: a)
            } else if shape == .jade {
                layer.bounds = CGRect(x: 0, y: 0, width: w - gap * 2, height: h - gap * 2)
                layer.cornerRadius = min(w, h) * 0.17 * (1 - calm)
                layer.borderWidth = MapLayout.clamp(w * 0.03, 0.8, 4) * (1 - calm)
                layer.borderColor = UIColor(hex: 0xE6F1EA).cgColor
                put(layer, x, y, scale: 1, alpha: a)
            } else if shape == .frame {
                // 흰 여백과 검은 틀.
                let shrink = MapLayout.mix(0.9, 1, calm), side = CGSize(width: max(2, w * shrink), height: max(2, h * shrink)), line = MapLayout.clamp(w * 0.018, 0.6, 3) * (1 - calm)
                let back = sprite("wood:" + key, over - 1, .zero) { nil }
                back.backgroundColor = UIColor(hex: 0x141414).cgColor
                back.bounds = CGRect(x: 0, y: 0, width: side.width + line * 2, height: side.height + line * 2)
                put(back, x, y, scale: 1, alpha: a)
                layer.bounds = CGRect(origin: .zero, size: side)
                layer.cornerRadius = 0
                layer.borderWidth = MapLayout.clamp(w * 0.06, 1, 11) * (1 - calm)
                layer.borderColor = UIColor(hex: 0xFDFDFC).cgColor
                put(layer, x, y, scale: 1, alpha: a)
            } else if loose {
                // 정리 전 사진은 흩어 놓은 종이였다가 격자에 반듯이 앉는다.
                let e = min(w, h) * MapLayout.mix(0.96, 1, calm), mess = sin(Double(i) * 12.9) * 43_758
                layer.bounds = CGRect(x: 0, y: 0, width: e, height: e)
                layer.borderWidth = MapLayout.clamp(e * 0.03, 0.5, 4) * (1 - calm)
                layer.borderColor = UIColor.white.cgColor
                put(layer, x, y, scale: 1, alpha: a, turn: (mess - mess.rounded(.down) - 0.5) * 0.36 * (1 - calm))
            } else {
                layer.bounds = CGRect(x: 0, y: 0, width: w - gap * 2, height: h - gap * 2)
                layer.cornerRadius = MapLayout.clamp(w * 0.05, 0, 14) * (1 - calm)
                put(layer, x, y, scale: 1, alpha: a)
            }
        }
        if !still { card(node, cx, cy, cw, t * (1 - smooth(p, 0.12, 0.5)), z + 5, starry: false) }
    }

    /// 폴더 안에 붙어 있는 나누기 칸. 가운데 카드 아래나 이름 줄 오른쪽에 있다.
    private func splitChip() {
        guard let node = focus, let id = node.folder, scene?.editable == true, drag == nil, landing == nil, picking == nil, morph?.swirl != true, let info = splitter(id) else { return }
        let q = node.box.w * cam.s / W, alpha = MapLayout.clamp((q - 0.72) / 0.2, 0, 1) * (1 - MapLayout.clamp((q - 1.25) / 0.3, 0, 1))
        guard alpha > 0.01 else { return }
        let art = art, wide = art.chipWidth(info.words), hub = !node.kids.isEmpty || node.photos.isEmpty
        let layer = sprite("chip:\(id):\(info.words)", 800, CGSize(width: wide + 24, height: 68)) { art.chip(node, info.icon, info.words) }
        let x = hub ? X(node.box.midX) : X(node.box.x + node.box.w * 0.96) - wide / 2 * q
        let y = hub ? Y(node.box.midY) + node.box.w * 111 / 393 * cam.s : Y(node.box.y + node.box.h * 0.06)
        put(layer, x, y, scale: q, alpha: alpha)
        if alpha > 0.6 { chip = (id, CGRect(x: x - wide / 2 * q, y: y - 22 * q, width: wide * q, height: 44 * q)) }
    }

    private func ghost() {
        if let node = drag?.node {
            // 별은 폴더를 꼬리처럼 늦게 따라온다.
            let at = (x: Double(drag!.at.x), y: Double(drag!.at.y) - 20), was = tail.map { (x: Double($0.x), y: Double($0.y)) } ?? at
            trail = twinkles ? (was.x - at.x, was.y - at.y) : (0, 0)
            card(node, at.x, at.y, 122, 0.96, 900, tag: "ghost:")
            trail = (0, 0)
            return
        }
        guard let stack else { return }
        for (i, spot) in stack.spots.enumerated().reversed() where spot.alpha > 0.01 {
            let id = stack.ids[i], key = "ghost:" + id
            let layer = sprite(key, 990 - i, CGSize(width: CardStack.side, height: CardStack.side)) { [weak self] in
                self?.expect(id, for: key)
                return self?.thumbs.image(id, .card)?.cgImage
            }
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            layer.cornerRadius = 7
            layer.borderWidth = 3
            layer.borderColor = UIColor.white.cgColor
            put(layer, spot.x, spot.y, scale: spot.w / CardStack.side, alpha: spot.alpha, turn: spot.turn)
        }
        if stack.count > 1, let top = stack.spots.first, landing == nil {
            let badge = sprite("count:\(stack.count)", 995, CGSize(width: 64, height: 34)) { [weak self] in self?.art.count(stack.count) }
            put(badge, top.x + top.w * 0.46, top.y - top.w * 0.46, scale: 1, alpha: top.alpha)
        }
    }

    // MARK: 고르기

    /// 사진이 펼쳐진 폴더에서 고르기를 시작한다. 손가락으로 쓸면 지나간 사진이 모두 골라진다.
    func startPicking() {
        guard picking == nil, let focus, focus.kids.isEmpty, !focus.photos.isEmpty else { return }
        picking = focus.id
        choose([])
        syncBoard()
        if board == nil { fly(to: view(of: focus), 0.4) }
    }

    func stopPicking() {
        guard picking != nil else { return }
        picking = nil
        choose([])
        syncBoard()
    }

    /// 다른 폴더로 가 버리면 고르기를 끝낸다. 사진을 들고 다니는 동안은 아니다.
    private func leavePicking() {
        if picking != nil, picking != focus?.id, drag == nil, landing == nil { stopPicking() }
    }

    /// 펼쳐 놓은 사진을 모두 고르거나 모두 푼다.
    func pickAll() {
        guard let node = picking.flatMap({ scene?.root.find($0) }) else { return }
        let all = Set(node.photos)
        tap.impactOccurred()
        choose(picked == all ? [] : all)
        syncBoard()
    }

    private func choose(_ next: Set<PhotoID>) {
        picked = next
        picks = picking.flatMap { scene?.root.find($0) }?.photos.filter(next.contains) ?? []
        pickChanged(picking != nil, picks)
    }

    /// 카드 부풀기, 손에 든 사진 더미. 움직이는 것이 있으면 true.
    private func animatePicks(_ dt: Double, _ now: CFTimeInterval) -> Bool {
        let calm = UIAccessibility.isReduceMotionEnabled
        var moving = false
        if let at = drag?.at, drag?.node != nil {
            let was = tail ?? CGPoint(x: at.x, y: at.y - 20), k = 1 - exp(-dt * 7)
            tail = CGPoint(x: was.x + (at.x - was.x) * k, y: was.y + (at.y - 20 - was.y) * k)
            moving = true
        } else { tail = nil }
        let target = drag?.moved == true && drag?.photo != nil ? drag?.target?.id : landing?.to
        if let target, swell[target] == nil { swell[target] = 0 }
        for (id, k) in swell {
            let goal = id == target ? 1.0 : 0, next = k + (goal - k) * (1 - exp(-dt * 16))
            swell[id] = abs(next - goal) < 0.004 ? (goal == 0 ? nil : goal) : next
            if next != k { moving = true }
        }
        if let b = bounce { moving = true; if now - b.start > 0.8 { bounce = nil } }
        guard var pile = stack else { return moving }
        if let land = landing {
            let (x, y) = landingSpot(land)
            let time = calm ? 0.01 : 0.3, gap = calm ? 0 : 0.028
            for i in pile.spots.indices where i < CardStack.shown {
                let k = MapLayout.clamp((now - land.start - Double(i) * gap) / time, 0, 1), e = k * k, from = land.spots[i]
                pile.spots[i] = .init(x: MapLayout.mix(from.x, x, e), y: MapLayout.mix(from.y, y, e) - sin(.pi * k) * 30,
                                      w: MapLayout.mix(from.w, 22, e), turn: from.turn * (1 - k), alpha: k >= 1 ? 0 : 1)
            }
            for i in pile.spots.indices where i >= CardStack.shown { pile.spots[i].alpha = 0 }
            stack = pile
            if now - land.start > time + gap * Double(min(pile.spots.count, CardStack.shown) - 1) { arrive(land, pile.all, now) }
            return true
        }
        guard let drag, drag.photo != nil else { stack = nil; return true }
        pile.follow(Double(drag.at.x), Double(drag.at.y) - (drag.moved ? 40 : 18), dt, now, calm: calm)
        stack = pile
        return true
    }

    private func landingSpot(_ land: (to: String, name: MapNode, from: MapNode, spots: [CardStack.Spot], start: CFTimeInterval)) -> (Double, Double) {
        let node = scene?.root.find(land.to) ?? land.name
        return (X(node.box.midX), Y(node.box.midY) - (node.kids.isEmpty && MapLayout.openness(node, scale: cam.s, width: W) < 0.5 ? node.box.w * cam.s * 0.14 : 0))
    }

    /// 더미가 폴더에 닿은 순간. 툭 하고 떨리고, 남은 사진이 있으면 다시 고르던 곳으로 돌아간다.
    private func arrive(_ land: (to: String, name: MapNode, from: MapNode, spots: [CardStack.Spot], start: CFTimeInterval), _ ids: [PhotoID], _ now: CFTimeInterval) {
        thud.impactOccurred()
        bounce = (land.to, now)
        stack = nil
        let again = picking
        drop(.photos(ids, from: land.from, to: land.name))
        landing = nil
        if let again, let left = scene?.root.find(again), !left.photos.isEmpty { back = (again, now + 0.62) } else { stopPicking() }
    }

    // MARK: 손

    private func hit(_ p: CGPoint) -> MapLayout.Hit? {
        let (x, y) = world(p)
        return scene.map { MapLayout.hit($0.root, x: x, y: y, scale: cam.s, width: W, ignoring: drag?.node?.id) }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        guard flight == nil else { return }
        if let chip, chip.frame.insetBy(dx: -4, dy: -4).contains(p) { tap.impactOccurred(); return tapSplitter(chip.folder, chip.frame) }
        guard let h = hit(p) else { return }
        // 물러나 안 보이는 이웃을 눌렀으면 열지 않고 한 단계 나간다.
        let hidden = presence(of: h.card, in: h.open) < 0.4
        if let card = h.card { tap.impactOccurred(); return hidden ? up() : go(to: card.id) }
        if h.onHub, hidden { return up() }
        if h.onHub, h.open.tag != nil, let id = h.open.folder, world(p).1 < h.open.box.midY - h.open.box.w * 66 / 393 { tap.impactOccurred(); return tapTag(id) }
        if h.onHub { return tapHub(h.open) }
        if h.open.kids.isEmpty { fly(to: view(of: h.open), 0.4) } else { go(to: h.open.parent?.id) }
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            guard landing == nil else { return }
            flight = nil
            back = nil
            guard let h = hit(p) else { return }
            if let card = h.card {
                guard presence(of: card, in: h.open) > 0.4 else { return }
                guard scene?.editable == true, card.folder != nil else { return }
                thud.impactOccurred()
                drag = Drag(node: card, photo: nil, from: h.open, start: p, at: p)
                render()
            } else if board == h.open.id, let id = grid?.photo(at: p, in: self) {
                thud.impactOccurred()
                lift(h.open, id, p)
            } else if scene?.editable == true, board == nil, !h.onHub, h.open.parent == nil || h.open.folder != nil {
                thud.impactOccurred()
                newFolder(h.open.folder, freeSpot(in: h.open, p, moving: nil))
            }
        case .changed:
            guard var d = drag else { return }
            d.at = p
            if !d.moved, hypot(p.x - d.start.x, p.y - d.start.y) > 9 {
                d.moved = true
                drag = d
                // 사진은 폴더 밖으로 나와야 옮길 곳이 보인다.
                if d.photo != nil, scene?.editable == true { tap.impactOccurred(); go(to: (d.from.isSplit ? d.from.parent : d.from)?.parent?.id) }
            }
            drag = d
            render()
        case .ended:
            guard let d = drag else { return }
            let h = hit(p)
            finishDrag()
            if let h { land(d, h, p) }
        default:
            finishDrag()
        }
    }

    /// 누른 사진을 든다. 고른 사진 가운데 하나면 고른 것이 모두 손가락 밑으로 모인다.
    private func lift(_ node: MapNode, _ id: PhotoID, _ p: CGPoint) {
        if picking == node.id, !picked.contains(id) { choose(picked.union([id])); syncBoard() }
        let seen = grid?.frames(in: self) ?? [:], home = seen[id] ?? CGRect(x: p.x - 60, y: p.y - 60, width: 120, height: 120)
        // 보이는 사진이 먼저 날아오고, 화면 밖 사진은 장수로만 센다.
        let rest = picking == node.id ? picks.filter { $0 != id } : []
        let all = [id] + rest.filter { seen[$0] != nil } + rest.filter { seen[$0] == nil }
        let spots = all.prefix(CardStack.flying).map { each -> CardStack.Spot in
            let box = seen[each] ?? home
            return .init(x: Double(box.midX), y: Double(box.midY), w: Double(min(box.width, box.height)), turn: 0, alpha: seen[each] == nil ? 0 : 1)
        }
        stack = CardStack(all: all, spots: spots, now: CACurrentMediaTime())
        drag = Drag(node: nil, photos: Set(all), photo: id, from: node, start: p, at: p)
        grid?.hide(Set(all))
        if all.count > 1 { hint("\(all.count)장을 폴더로 끌어가세요") }
        render()
    }

    private func finishDrag() {
        drag = nil
        grid?.hide([])
        hint(nil)
        render()
    }

    private func land(_ d: Drag, _ h: MapLayout.Hit, _ p: CGPoint) {
        guard d.moved else {
            if let id = d.photo { if picking == nil { holdPhoto(id) } } else if let id = d.node?.folder { holdFolder(id) }
            return
        }
        guard scene?.editable == true else { return }
        if d.photo != nil {
            guard let to = h.card ?? (h.open.kids.isEmpty ? h.open : nil), to.id != d.from.id, to.parent != nil, !to.isSplit, let pile = stack else {
                // 놓을 곳이 아니면 고른 채로 돌아간다.
                if picking != nil { go(to: d.from.id) }
                return
            }
            landing = (to.id, to, d.from, pile.spots, CACurrentMediaTime())
            return
        }
        guard let node = d.node, let id = node.folder else { return }
        if let card = h.card, let into = card.folder { thud.impactOccurred(); return drop(.folder(id, into: into, spot: nil)) }
        guard h.open.parent == nil || h.open.folder != nil else { return }
        thud.impactOccurred()
        drop(.folder(id, into: h.open.folder, spot: freeSpot(in: h.open, p, moving: node.id)))
    }

    /// 폴더 위에 머물면 열리고, 가장자리에 머물면 한 단계 밖으로 나간다.
    private func dwell(_ now: CFTimeInterval) {
        guard var d = drag, scene?.editable == true, let h = hit(d.at) else { return }
        var key = "", words = "", target: MapNode?
        if d.node != nil {
            if let card = h.card, card.folder != nil {
                target = card
                words = "\(card.name) 안으로 옮기기"
                if !card.kids.isEmpty { key = card.id }
            } else if h.open === d.from { words = "여기에 놓기" }
            else { words = h.open.parent == nil ? "맨 바깥으로 꺼내기" : "\(h.open.name) 안으로 옮기기" }
        } else {
            target = h.card ?? (h.open.kids.isEmpty ? h.open : nil)
            if target?.id == d.from.id || target?.parent == nil || target?.isSplit == true { target = nil }
            if let target {
                if case .loose = target.kind { words = "폴더에서 빼기" }
                else if case .rest = target.kind { words = "\(target.parent?.name ?? "")에 넣기" }
                else { words = "\(target.name)에 넣기" }
                if !target.kids.isEmpty { key = target.id }
            } else { words = "옮길 폴더로 끌어가세요" }
        }
        if d.at.x < 18 || d.at.x > size.width - 18 || d.at.y < 14 || d.at.y > size.height - 14, focus != nil { key = "<" }
        if target !== d.target { if target != nil { tap.impactOccurred() }; d.target = target }
        if key != d.waitKey { d.waitKey = key; d.waitFrom = now }
        else if !key.isEmpty, flight == nil, now - d.waitFrom > (key == "<" ? 0.42 : 0.8) {
            d.waitKey = ""
            d.waitFrom = now + 0.6
            drag = d
            if key == "<" { up() } else { go(to: key) }
        }
        drag = d
        hint(words)
    }

    // MARK: 더하기 단추 끌기

    /// `p`는 지도 기준 좌표. 놓을 곳을 알려준다.
    func aimNewFolder(at p: CGPoint?) {
        defer { render() }
        guard let p, let h = hit(p) else { aiming = nil; hint(nil); return }
        let target = h.card?.folder == nil ? nil : h.card
        if target !== aiming { if target != nil { tap.impactOccurred() }; aiming = target }
        if p.y > size.height { hint("지도 위에 놓으세요") }
        else if let target { hint("\(target.name) 안에 만들기") }
        else { hint(h.open.parent == nil ? "여기에 만들기" : "\(h.open.name) 안에 만들기") }
    }

    func dropNewFolder(at p: CGPoint) {
        aiming = nil
        hint(nil)
        render()
        guard bounds.contains(p), let h = hit(p) else { return }
        if let id = h.card?.folder { return newFolder(id, nil) }
        if h.open.parent == nil || h.open.folder != nil { return newFolder(h.open.folder, freeSpot(in: h.open, p, moving: nil)) }
        newFolder(h.open.nearestFolder, nil)
    }
}

private extension MapNode {
    var isSplit: Bool { if case .split = kind { return true } else { return false } }
}

extension MapView: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { zoomer }

    private func follow() {
        guard !driving, flight == nil else { return }
        let s = Double(scroll.zoomScale)
        cam = (s, Double(scroll.contentOffset.x) / s, Double(scroll.contentOffset.y) / s)
        render()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { follow() }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !driving, let pinch = scroll.pinchGestureRecognizer, pinch.numberOfTouches > 1, pinch.scale > 0 { zoomSpeed = Double(pinch.velocity / pinch.scale) }
        follow()
        if !driving, flight == nil { refocus() }
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { grabbed() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { grabbed() }

    /// 손으로 지도를 잡으면 저절로 가던 것을 멈춘다.
    /// 제목 줄에서 시작한 손가락은 격자를 거치지 않고 지도를 움직인다. 격자를 걷어야 뒤에서 옆 폴더로 가 버리지 않는다.
    private func grabbed() {
        closeBoard()
        flight = nil
        back = nil
        leavePicking()
    }
    /// 끄는 동안은 어디로든 갈 수 있고, 손을 떼는 순간에만 가까운(미는 쪽) 폴더로 붙는다.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        pulled = nil
        guard let scene, let here = deepest, !scroll.isZooming, !scroll.isZoomBouncing else { return }
        let x = cam.x + (W / 2 + Double(velocity.x) * 220) / cam.s, y = cam.y + (H / 2 + Double(velocity.y) * 220) / cam.s
        pulled = MapLayout.magnet(scene.root, from: here, x: x, y: y, scale: cam.s, width: W)
        if pulled != nil { targetContentOffset.pointee = scrollView.contentOffset }
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard let to = pulled else { if !decelerate { settle() }; return }
        pulled = nil
        if to !== focus { tap.impactOccurred(intensity: 0.8) }
        focus = to
        focusChanged(to)
        fly(to: view(of: to), 0.46, gliding: true)
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { settle(snapping: true) }
}

struct MapHost: UIViewRepresentable {
    let view: MapView
    func makeUIView(context: Context) -> MapView { view }
    func updateUIView(_ uiView: MapView, context: Context) {}
}

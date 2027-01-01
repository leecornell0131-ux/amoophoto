import MapKit
import TidyKit
import UIKit

/// 우주 한가운데의 일식이 지구가 되고, 벌리는 만큼 동네까지 이어서 다가가는 지도. 사진은 찍은 자리에 앉는다.
/// 멀리서는 직접 그린 지구를, 가까이에서는 같은 자리에 겹쳐 둔 애플 지도를 보여 준다.
@MainActor
final class EarthView: UIView, UIGestureRecognizerDelegate, MKMapViewDelegate {
    enum Stage { case away, waiting, here, leaving }
    struct Head: Equatable { var name: String?; var count = 0; var deep = false }

    /// 위에 적을 이름과 보이는 사진 수가 바뀌었을 때.
    var headChanged: (Head) -> Void = { _ in }
    /// 끝까지 오므려 우주로 나갈 때.
    var exit: () -> Void = {}
    /// 왼쪽 끝에서 밀었을 때.
    var back: () -> Void = {}
    var openPhoto: ([PhotoID], PhotoID, @escaping (PhotoID) -> UIView?) -> Void = { _, _, _ in }
    var openPile: (String, [PhotoID], @escaping () -> UIView?) -> Void = { _, _, _ in }

    private(set) var stage = Stage.away
    private let sky: MapView, thumbs: Thumbs
    private var ground = EarthGlobe()
    /// 처음 들어올 때 만든다. 앱을 켤 때는 우주의 별만 준비한다.
    private var stars: StarField?
    private lazy var paper = makePaper()
    private let floor = UIView(), names = UIView(), credit = UILabel()

    private var globe = Globe(width: 1, height: 1, disc: 1)
    private var look: GlobeLook?
    private var deck: PinDeck?, old: PinDeck?
    /// 옛 핀이 새 핀으로 바뀐 정도.
    private var swap = 1.0
    /// 아직 받지 못한 나무를 기다리는지.
    private var expecting = false
    private var goal: Globe.Goal?
    private var flight: GlobeFlight?
    private var left: (() -> Void)?
    /// 그림이 준비되고 나서 화면을 넘겨받는 정도. 그 전에는 우주가 그대로 보인다.
    private var gate = 0.0
    private var embers: [MapView.Ember] = []
    /// 애플 지도가 한 번이라도 다 그려졌는지. 인터넷이 없으면 직접 그린 지구를 끝까지 쓴다.
    private var printed = false, fade = 0.0

    private var clock: CADisplayLink?, last = 0.0, drawn = 0.0, dirty = true, waited = 0.0
    private var glide: CGPoint?, pull = 0.0, pullAt = CGPoint.zero
    /// 두 번 두드려 다가가는 중에 남은 배율.
    private var push = 0.0
    private var diving = false
    private var head = Head(), headKey: (nodes: [Int], detail: PlaceTree.Detail)?
    private var ticket = 0
    private let tap = UIImpactFeedbackGenerator(style: .light)

    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
    private lazy var edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edged))

    init(over sky: MapView, thumbs: Thumbs) {
        self.sky = sky
        self.thumbs = thumbs
        super.init(frame: .zero)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        if let ground { layer.addSublayer(ground.layer) }
        for view in [floor, names] { view.isUserInteractionEnabled = false; addSubview(view) }
        credit.text = "NASA, ESA WorldCover 2021 (CC BY 4.0), Copernicus Sentinel"
        credit.font = .systemFont(ofSize: 9.5)
        credit.textColor = UIColor.white.withAlphaComponent(0.6)
        credit.numberOfLines = 2
        credit.alpha = 0
        addSubview(credit)

        pan.maximumNumberOfTouches = 2
        edge.edges = .left
        pan.require(toFail: edge)
        let once = UITapGestureRecognizer(target: self, action: #selector(tapped)), twice = UITapGestureRecognizer(target: self, action: #selector(doubled))
        twice.numberOfTapsRequired = 2
        for g in [pan, pinch, edge, once, twice] { g.delegate = self; addGestureRecognizer(g) }
        ticket = thumbs.watch { [weak self] id in
            self?.deck?.arrived(id)
            self?.old?.arrived(id)
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.stage == .away { self?.ground?.unload() } }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func makePaper() -> MKMapView {
        let map = MKMapView(frame: bounds)
        let plan = MKHybridMapConfiguration(elevationStyle: .flat)
        plan.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = plan
        // 움직임은 우리가 맡고 지도는 그 자리를 비추기만 한다.
        map.isZoomEnabled = false
        map.isScrollEnabled = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.insetsLayoutMarginsFromSafeArea = false
        map.layoutMargins = .zero
        map.accessibilityElementsHidden = true
        map.isHidden = true
        map.delegate = self
        insertSubview(map, at: 0)
        return map
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        floor.frame = bounds
        names.frame = bounds
        // 오른쪽에는 "사진 보기" 단추가 뜬다.
        credit.frame = CGRect(x: 12, y: bounds.height - 34, width: bounds.width - 160, height: 28)
        guard Double(bounds.width) != globe.width || Double(bounds.height) != globe.height else { return }
        let was = globe
        globe = Globe(width: Double(bounds.width), height: Double(bounds.height), disc: sky.disc)
        (globe.k, globe.lat, globe.lon, globe.paper) = (was.k, was.lat, was.lon, ground == nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground?.resize(bounds, scale: traitCollection.displayScale)
        stars?.resize(bounds, scale: traitCollection.displayScale)
        CATransaction.commit()
        paper.frame = bounds
        dirty = true
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        clock?.invalidate()
        clock = nil
        guard newWindow != nil else { return }
        let clock = CADisplayLink(target: self, selector: #selector(tick))
        clock.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        clock.add(to: .main, forMode: .common)
        self.clock = clock
        dirty = true
    }

    // MARK: 드나들기

    /// 지도로 들어간다. `new`면 지금 만들고 있는 나무가 올 때까지 우주에서 기다린다.
    func enter(waiting new: Bool) {
        ground?.load()
        if stars == nil, let made = StarField() {
            layer.insertSublayer(made.layer, below: floor.layer)
            if bounds.width > 0 { made.resize(bounds, scale: traitCollection.displayScale) }
            stars = made
        }
        left = nil
        // 옛 폴더의 핀이 잠깐 비치지 않게 치운다.
        if new { expecting = true; if stage == .away { deck?.clear(); deck = nil } }
        if stage == .away {
            globe.k = Globe.home
            gate = 0
            waited = 0
            aim()
        }
        flight = nil
        stage = .waiting
        dirty = true
    }

    /// 나무가 준비되면 부른다. `flying`이면 사진이 다 보이는 자리로 간다.
    func show(_ tree: PlaceTree?, flying: Bool) {
        expecting = false
        if let deck, deck.tree !== tree {
            old?.clear()
            old = deck
            swap = 0
        } else if old == nil { swap = 1 }
        if deck?.tree !== tree { deck = tree.map { PinDeck($0, floor: floor, sky: names, thumbs: thumbs) } }
        headKey = nil
        goal = tree.map { globe.fit($0.points($0.root)) } ?? globe.fit([])
        if stage == .away || stage == .waiting { aim() } else if stage == .here, flying, let goal { fly(goal) }
        dirty = true
    }

    /// 들어가기 전에 목적지를 앞으로 돌려 둔다.
    private func aim() {
        guard globe.k < 1.2 else { return }
        let to = deck.map { globe.fit($0.tree.points($0.tree.root)) } ?? globe.fit([])
        goal = to
        globe.lat = to.lat
        globe.lon = to.lon
    }

    func leave(then done: @escaping () -> Void) {
        left = done
        guard stage != .away else { return finish() }
        stage = .leaving
        still()
        if UIAccessibility.isReduceMotionEnabled || globe.k <= 1.01 || window == nil { return finish() }
        flight = GlobeFlight(globe, to: .init(lat: globe.lat, lon: globe.lon, k: Globe.home))
    }

    private func finish() {
        flight = nil
        stage = .away
        globe.k = Globe.home
        diving = false
        old?.clear()
        old = nil
        deck?.clear()
        embers = []
        paper.isHidden = true
        fade = 0
        gate = 0
        report(Head())
        sky.surface()
        let done = left
        left = nil
        done?()
    }

    /// 사진이 모두 보이는 자리로 물러난다.
    func wide() { if stage == .here { fly(globe.k > Globe.whole * 1.3 || goal == nil ? .init(lat: globe.lat, lon: globe.lon, k: Globe.whole) : goal!) } }

    private func fly(_ to: Globe.Goal, _ time: Double? = nil) {
        still()
        dirty = true
        if UIAccessibility.isReduceMotionEnabled { (globe.lat, globe.lon, globe.k) = (to.lat, to.lon, to.k) } else { flight = GlobeFlight(globe, to: to, time: time) }
    }

    private func still() { glide = nil; pull = 0; push = 0; flight = nil }

    // MARK: 손가락

    /// 우주에서 가운데 원을 벌리는 동안. 지도로 넘어온 뒤에도 같은 손가락이 이어서 움직인다.
    func dive(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { diving = true; if stage == .waiting { stage = .here }; embers = sky.embers() }
        zoom(g)
        if g.state != .began, g.state != .changed { diving = false; settle() }
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        zoom(g)
        if g.state != .began, g.state != .changed { settle() }
    }

    private func zoom(_ g: UIPinchGestureRecognizer) {
        guard stage == .here else { return }
        switch g.state {
        case .began: still(); fallthrough
        case .changed:
            let p = g.location(in: self), q = (Double(p.x), Double(p.y))
            globe.grip(q, q, zoom: Double(g.scale))
            pull = g.scale > 0 ? MapLayout.clamp(Double(g.velocity / g.scale), -9, 9) : 0
            pullAt = p
            g.scale = 1
            dirty = true
        default: break
        }
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        guard stage == .here else { return }
        switch g.state {
        case .began: if !zooming { still() }; fallthrough
        case .changed:
            let p = g.location(in: self), move = g.translation(in: self)
            globe.grip((Double(p.x - move.x), Double(p.y - move.y)), (Double(p.x), Double(p.y)))
            g.setTranslation(.zero, in: self)
            dirty = true
        case .ended:
            let v = g.velocity(in: self)
            if hypot(v.x, v.y) > 60, !zooming { glide = v }
            settle()
        default: settle()
        }
    }

    private var zooming: Bool { diving || pinch.state == .began || pinch.state == .changed }
    private var held: Bool { zooming || pan.state == .began || pan.state == .changed }

    /// 손을 다 뗀 뒤. 충분히 오므렸으면 우주로 나가고, 어중간하면 지구가 다 보이는 자리로 돌아온다.
    private func settle() {
        guard stage == .here, !held else { return }
        let to = globe.k * exp(pull * 0.16)
        dirty = true
        if to < Globe.exit { return exit() }
        if to < Globe.whole * 0.86 { return fly(.init(lat: globe.lat, lon: globe.lon, k: Globe.whole * 0.9), 0.48) }
    }

    @objc private func edged(_ g: UIScreenEdgePanGestureRecognizer) {
        guard stage == .here, g.state == .ended, g.translation(in: self).x + g.velocity(in: self).x * 0.2 > 90 else { return }
        back()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        // 움직이는 중에 건드리면 멈추기만 한다.
        guard stage == .here else { return }
        if flight != nil || glide != nil { return still() }
        if let node = deck?.hit(g.location(in: self)) { press(node) }
    }

    @objc private func doubled(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        guard stage == .here, deck?.hit(p) == nil else { return }
        still()
        pullAt = p
        push = log(2.4)
    }

    /// 더 갈라질 수 있는 묶음이면 다가가고, 한자리 사진이면 펼친다.
    private func press(_ node: Int) {
        guard stage == .here, let deck else { return }
        tap.impactOccurred()
        if deck.tree.parts(node, globe) { return fly(deck.tree.approach(node, globe)) }
        let ids = deck.tree.ids(node), from: () -> UIView? = { [weak deck] in deck?.view(node) }
        if ids.count == 1 { openPhoto(ids, ids[0]) { _ in from() } } else { openPile(deck.name(node, .spot) ?? "이 자리", ids, from) }
    }

    /// 지금 화면에 보이는 사진을 모두 펼친다.
    func openShown() {
        guard let deck, let look else { return }
        let ids = deck.inside(look).flatMap(deck.tree.ids)
        if !ids.isEmpty { openPile(head.name ?? "지구", ids) { nil } }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g !== edge && other !== edge && other.view === self }

    // MARK: 매 프레임

    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = MapLayout.clamp(now - last, 0.001, 0.05)
        last = now
        guard stage != .away, globe.width > 1 else { return }
        if let failed = ground, failed.broken {
            failed.layer.removeFromSuperlayer()
            ground = nil
            globe.paper = true
        }
        let ready = ground?.ready ?? true
        if ready, gate < 1 { gate = UIAccessibility.isReduceMotionEnabled ? 1 : min(1, gate + dt / 0.35); dirty = true }
        if stage == .waiting {
            waited += dt
            // 별의 자리는 우주가 다 멈춘 뒤에 적어야 어긋나지 않는다.
            guard ready, !expecting, sky.settled || globe.k > 1.02 || waited > 3 else { return }
            if embers.isEmpty { embers = sky.embers() }
            gate = 1
            stage = .here
            fly(goal ?? globe.fit([]))
        }
        if var way = flight {
            let done = way.step(dt, &globe)
            flight = done ? nil : way
            dirty = true
            if done, stage == .leaving { return finish() }
        } else if !held {
            if let v = glide {
                let mid = (globe.width / 2, globe.height / 2), slow = exp(-dt * 3.2)
                globe.grip(mid, (mid.0 + Double(v.x) * dt, mid.1 + Double(v.y) * dt))
                glide = hypot(v.x, v.y) * slow < 8 ? nil : CGPoint(x: v.x * slow, y: v.y * slow)
                dirty = true
            }
            // 손을 뗀 뒤에도 확대가 살짝 더 미끄러진다.
            var slip = abs(pull) > 0.02 ? pull * dt : 0
            pull = slip == 0 ? 0 : pull * exp(-dt * 6.5)
            if push > 0 {
                let part = push < 0.004 ? push : push * (1 - exp(-dt * 9))
                push -= part
                slip += part
            }
            if slip != 0 {
                let p = (Double(pullAt.x), Double(pullAt.y))
                // 미끄러지다가 우주로 빠져나가지는 않는다.
                globe.grip(p, p, zoom: max(exp(slip), min(1, Globe.whole * 0.86 / globe.k)))
                dirty = true
            }
        }
        if swap < 1 {
            swap = min(1, swap + dt / 0.62)
            if swap >= 1 { old?.clear(); old = nil }
            dirty = true
        }
        let shown = printed && globe.k > Globe.flattening.to * 0.9
        if shown != (fade >= 1), shown || fade > 0 { fade = MapLayout.clamp(fade + (shown ? dt : -dt) / 0.3, 0, 1); dirty = true }
        // 가만히 있을 때는 구름만 천천히 흐른다.
        let drifting = globe.k < 18 && ground != nil && !ProcessInfo.processInfo.isLowPowerModeEnabled && !UIAccessibility.isReduceMotionEnabled && now - drawn > 1.0 / 24
        guard dirty || deck?.live == true || drifting else { return }
        let only = !dirty && deck?.live != true
        dirty = false
        render(dt, only)
    }

    /// `only`면 자리는 그대로이고 지구만 새로 그린다.
    private func render(_ dt: Double, _ only: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        drawn = CACurrentMediaTime()
        let k = globe.k, d = min(globe.dive, gate)
        if only, let look { ground?.draw(look, k: k, dive: d); return }
        var look = globe.look
        // 지구를 넘어가면 애플 지도를 같은 자리에 겹친다. 다 덮기 전부터 불러 둬야 바뀌는 순간 비어 있지 않다.
        let papered = ground == nil || k > 6
        paper.isHidden = !papered
        if papered { lay(&look) }
        let over = ground == nil ? 0 : 1 - fade * MapLayout.smooth(k, Globe.flattening.to, Globe.flattening.to * 1.7)
        ground?.layer.isHidden = over <= 0
        ground?.layer.opacity = Float(over)
        if ground == nil { paper.alpha = MapLayout.smooth(d, 0.1, 0.4) }
        if over > 0 { ground?.draw(look, k: k, dive: d) }
        self.look = look
        credit.alpha = ground == nil ? 0 : MapLayout.smooth(d, 0.8, 1) * (1 - fade) * (printed ? 1 - MapLayout.smooth(k, 16, 20) : 1)
        sky.dive(look.radius / globe.disc, d)

        deck?.spread(look)
        soar(d, look)
        let pop = MapLayout.smooth(d, 0.55, 1), press: (Int) -> Void = { [weak self] in self?.press($0) }
        if let old {
            old.spread(look)
            old.lay(look, k: k, alpha: (1 - MapLayout.smooth(swap, 0, 0.5)) * pop, grow: MapLayout.mix(1, 0.6, MapLayout.smooth(swap, 0, 0.5)), dt: dt, head: nil, press: { _ in })
        }
        let fresh = old == nil ? 1 : MapLayout.smooth(swap, 0.3, 0.8)
        tell(d, look)
        deck?.lay(look, k: k, alpha: pop * fresh, grow: min(MapLayout.mix(0.3, 1, MapLayout.pop(pop)), old == nil ? 9 : MapLayout.mix(0.4, 1, MapLayout.pop(MapLayout.smooth(swap, 0.3, 1)))), dt: dt, head: head.name, press: press)
        #if targetEnvironment(simulator)
        accessibilityIdentifier = "earth|stage=\(stage)|k=\(String(format: "%.2f", k))|pins=\(deck?.items.count ?? 0)|printed=\(printed)"
        #endif
    }

    /// 애플 지도를 `look`과 같은 자리에 놓고, 실제로 놓인 자리를 돌려받아 핀이 땅에 붙어 있게 한다.
    private func lay(_ look: inout GlobeLook) {
        let world = MKMapSize.world.width, turn = 2 * Double.pi, k = world / turn / look.sheet.unit
        let x = (look.sheet.x / turn + 0.5) * world, y = (0.5 - look.sheet.y / turn) * world
        paper.setVisibleMapRect(MKMapRect(x: x - look.width * k / 2, y: y - look.height * k / 2, width: look.width * k, height: look.height * k), animated: false)
        let real = paper.visibleMapRect
        guard look.flat >= 1, real.width > 0, real.width.isFinite else { return }
        look.sheet = .init(x: (real.midX / world - 0.5) * turn, y: (0.5 - real.midY / world) * turn, unit: look.width / real.width * world / turn)
    }

    /// 우주의 별이 지구의 찍은 자리로 날아가 앉는다. 위치가 없는 사진은 그 자리에서 스러진다.
    private func soar(_ d: Double, _ look: GlobeLook) {
        stars?.layer.isHidden = d >= 1
        guard d < 1, let stars, !embers.isEmpty else { return }
        let s = look.radius / globe.disc, items = (deck?.items ?? []).sorted { span($0).lowerBound < span($1).lowerBound }
        var sparks: [StarField.Spark] = []
        sparks.reserveCapacity(embers.count)
        for e in embers {
            var x = look.width / 2 + (e.x - look.width / 2) * s, y = look.height / 2 + (e.y - look.height / 2) * s, a = 1.0, size = e.size
            if let at = home[e.id], let to = seat(at, items) {
                let u = MapLayout.ease(MapLayout.clamp((d * 1.5 - e.lag * 0.42 - 0.06) / 0.92, 0, 1)), arc = sin(.pi * u) * 0.28 * (e.lag > 0.5 ? 1 : -1), dx = to.x - x, dy = to.y - y
                x += dx * u - dy * arc
                y += dy * u + dx * arc
                a = MapLayout.mix(1, to.on, u) * (1 - MapLayout.smooth(u, 0.93, 1))
                size *= 1 + 0.6 * sin(.pi * u)
            } else { a = 1 - MapLayout.smooth(d, 0.05, 0.6) }
            guard a > 0.02, x > -20, y > -20, x < look.width + 20, y < look.height + 20 else { continue }
            sparks.append(.init(at: SIMD2(Float(x), Float(y)), size: Float(size), phase: e.phase, light: SIMD4(e.light, Float(a))))
        }
        stars.draw(sparks, twinkling: d < 0.1)
    }

    private func span(_ item: PlaceTree.Item) -> Range<Int> { deck?.tree.nodes[item.node].pins ?? 0..<0 }
    /// 사진이 나무의 몇 번째 핀인지.
    private var home: [PhotoID: Int] {
        if let kept, kept.tree === deck?.tree { return kept.at }
        guard let tree = deck?.tree else { return [:] }
        let at = Dictionary(tree.pins.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        kept = (tree, at)
        return at
    }
    private var kept: (tree: PlaceTree, at: [PhotoID: Int])?

    /// 그 사진을 품은 핀. `items`는 핀 순서대로 놓여 있다.
    private func seat(_ at: Int, _ items: [PlaceTree.Item]) -> PlaceTree.Item? {
        var low = 0, high = items.count
        while low < high { let mid = (low + high) / 2; if span(items[mid]).upperBound <= at { low = mid + 1 } else { high = mid } }
        return low < items.count && span(items[low]).contains(at) ? items[low] : nil
    }

    // MARK: 위에 적을 이름

    private func tell(_ d: Double, _ look: GlobeLook) {
        guard d >= 0.5, stage != .leaving else { return report(Head()) }
        let nodes = deck?.inside(look) ?? [], detail = PinDeck.detail(globe.k)
        var now = head
        if headKey == nil || headKey!.nodes != nodes || headKey!.detail != detail {
            headKey = (nodes, detail)
            now.name = nodes.isEmpty ? "사진 없는 곳" : deck?.tree.name(nodes, detail) ?? "이름 모르는 곳"
            now.count = nodes.reduce(0) { $0 + (deck?.tree.nodes[$1].pins.count ?? 0) }
            named = now.name
        }
        now.name = globe.k < 4 ? "지구" : named
        now.deep = globe.k > Globe.whole * 1.3
        report(now)
    }
    private var named: String?

    private func report(_ new: Head) {
        if new == Head() { headKey = nil }
        guard new != head else { return }
        head = new
        headChanged(new)
    }

    // MARK: 애플 지도

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        if fullyRendered { printed = true; dirty = true }
    }

    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) { printed = true; dirty = true }

    #if targetEnvironment(simulator)
    var resting: Bool { stage == .away || stage == .here && flight == nil && swap >= 1 && !dirty && deck?.live != true }

    /// 화면을 찍을 때 들어가는 중간 모습이나 가까이 간 모습에서 멈춘다.
    func rehearse(_ k: Double) {
        still()
        globe.k = k
        if k > 3, let tree = deck?.tree { let to = tree.approach(tree.nodes[tree.root].kids?.0 ?? tree.root, globe); (globe.lat, globe.lon) = (to.lat, to.lon) }
        if k > 30, let pin = deck?.tree.pins.first?.point { (globe.lat, globe.lon) = (pin.lat, pin.lon) }
        dirty = true
    }
    #endif
}

import TidyKit
import UIKit

/// 지도에 꽂힌 사진. 흰 테두리를 두른 네모에 장수가 붙는다.
final class PinView: UIView {
    let photo = CALayer(), side: CGFloat, title = UILabel()
    var id: PhotoID
    /// 아직 또렷한 사진이 오지 않았는지.
    var waits = true
    /// 이름이 옆으로 비켜난 거리와 진하기. 튀지 않게 조금씩 바꾼다.
    var shift = 0.0, clear = 0.0, seen = false
    private let badge = UILabel()

    init(_ id: PhotoID, count: Int) {
        self.id = id
        side = CGFloat(PlaceTree.width(count))
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        let bend = side * 0.225
        backgroundColor = .white
        layer.cornerRadius = bend
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bend).cgPath
        photo.frame = bounds.insetBy(dx: 2.5, dy: 2.5)
        photo.cornerRadius = bend - 2
        photo.cornerCurve = .continuous
        photo.masksToBounds = true
        photo.contentsGravity = .resizeAspectFill
        photo.backgroundColor = UIColor(white: 0.32, alpha: 1).cgColor
        photo.minificationFilter = .trilinear
        layer.addSublayer(photo)
        layer.zPosition = CGFloat(min(count, 100_000))
        if count > 1 {
            badge.text = Say.count(count)
            badge.font = .systemFont(ofSize: 13, weight: .semibold)
            badge.textColor = .white
            badge.textAlignment = .center
            badge.backgroundColor = UIColor(red: 0.05, green: 0.06, blue: 0.1, alpha: 0.88)
            badge.layer.cornerRadius = 10.5
            badge.layer.masksToBounds = true
            let w = max(21, badge.intrinsicContentSize.width + 13)
            badge.frame = CGRect(x: side - w + 7, y: -9, width: w, height: 21)
            addSubview(badge)
        }
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = .white
        title.alpha = 0
        // 밝은 위성 사진 위에서도 읽히게 어두운 테를 두른다.
        title.layer.shadowColor = UIColor(red: 0.01, green: 0.03, blue: 0.07, alpha: 1).cgColor
        title.layer.shadowOpacity = 1
        title.layer.shadowRadius = 2
        title.layer.shadowOffset = .zero
        title.layer.shouldRasterize = true
        title.isAccessibilityElement = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var press: () -> Void = {}
    override func accessibilityActivate() -> Bool { press(); return true }

    func name(_ words: String?, scale: CGFloat) {
        guard title.text != words else { return }
        title.text = words
        title.sizeToFit()
        title.layer.rasterizationScale = scale
    }
}

/// 나무 하나를 핀으로 펼친다. 폴더를 바꾸면 옛 나무와 새 나무가 잠깐 함께 있는다.
@MainActor
final class PinDeck {
    let tree: PlaceTree
    private(set) var items: [PlaceTree.Item] = []
    private var views: [Int: PinView] = [:]
    private var names: [Int: String?] = [:], detail: PlaceTree.Detail?
    private let floor: UIView, sky: UIView, thumbs: Thumbs
    /// 이름이 아직 자리를 잡는 중인지.
    private(set) var live = false

    init(_ tree: PlaceTree, floor: UIView, sky: UIView, thumbs: Thumbs) {
        self.tree = tree
        self.floor = floor
        self.sky = sky
        self.thumbs = thumbs
    }

    func clear() {
        for view in views.values { view.removeFromSuperview(); view.title.removeFromSuperview() }
        views = [:]
    }

    static func detail(_ k: Double) -> PlaceTree.Detail { k < 9 ? .land : k < 420 ? .city : .spot }

    func name(_ node: Int, _ detail: PlaceTree.Detail) -> String? {
        if self.detail != detail { names = [:]; self.detail = detail }
        if let known = names[node] { return known }
        let made = tree.name([node], detail)
        names[node] = made
        return made
    }

    func spread(_ look: GlobeLook) { items = tree.spread(look) }

    /// 펼친 것을 화면에 놓는다. `head`는 위에 이미 적힌 이름이라 핀에는 다시 적지 않는다.
    func lay(_ look: GlobeLook, k: Double, alpha: Double, grow: Double, dt: Double, head: String?, press: @escaping (Int) -> Void) {
        let detail = Self.detail(k), scale = floor.traitCollection.displayScale
        var used = Set<Int>(), shown: [(item: PlaceTree.Item, view: PinView, alpha: Double, w: Double)] = []
        live = false
        for item in items where item.x > -60 && item.y > -60 && item.x < look.width + 60 && item.y < look.height + 60 {
            let a = alpha * item.on, w = item.w * grow
            guard a > 0.02, w > 2 else { continue }
            let view = views[item.node] ?? add(item, press)
            used.insert(item.node)
            view.isHidden = false
            view.alpha = a
            view.center = CGPoint(x: item.x, y: item.y)
            let s = CGFloat(w) / view.side
            view.transform = CGAffineTransform(scaleX: s, y: s)
            if view.waits { dress(view) }
            shown.append((item, view, a, w))
        }
        for (node, view) in views where !used.contains(node) {
            view.isHidden = true
            view.title.alpha = 0
            view.seen = false
        }
        // 한참 돌아다닌 뒤에는 안 보이는 것을 버린다.
        if views.count > 260 { for (node, view) in views where !used.contains(node) { view.removeFromSuperview(); view.title.removeFromSuperview(); views[node] = nil } }

        // 이름은 큰 묶음부터, 사진이나 다른 이름과 겹치지 않는 것만 적는다.
        shown.sort { ($1.item.count, $0.item.node) < ($0.item.count, $1.item.node) }
        var taken = shown.map { (node: $0.item.node, box: CGRect(x: $0.item.x - $0.w / 2, y: $0.item.y - $0.w / 2, width: $0.w, height: $0.w)) }
        for pin in shown {
            let words = name(pin.item.node, detail), view = pin.view
            view.name(words, scale: scale)
            view.accessibilityLabel = "\(words ?? "이름 모르는 곳"), 사진 \(Say.count(pin.item.count))장"
            let size = view.title.bounds.size, w = Double(size.width), y = pin.item.y + pin.w / 2 + 3, side = max(0, (w - pin.w) / 2 + 4)
            func box(_ off: Double) -> CGRect { CGRect(x: pin.item.x + off - w / 2 - 2, y: y, width: w + 4, height: Double(size.height)) }
            let free = words == nil || words == head && detail == .spot ? nil : [0, side, -side].first { off in
                let here = box(off)
                return !taken.contains { $0.node != pin.item.node && $0.box.intersects(here) }
            }
            if let free { taken.append((pin.item.node, box(free))) }
            let step = view.seen ? min(1, dt * 11) : 1
            view.seen = true
            view.shift += ((free ?? view.shift) - view.shift) * step
            view.clear += ((free == nil ? 0 : 1) - view.clear) * step
            if abs(view.shift - (free ?? view.shift)) > 0.3 || abs(view.clear - (free == nil ? 0 : 1)) > 0.02 { live = true }
            view.title.center = CGPoint(x: pin.item.x + view.shift, y: y + Double(size.height) / 2)
            view.title.alpha = pin.alpha * view.clear
        }
    }

    private func add(_ item: PlaceTree.Item, _ press: @escaping (Int) -> Void) -> PinView {
        let view = PinView(tree.pins[tree.nodes[item.node].cover].id, count: item.count), node = item.node
        view.press = { press(node) }
        views[node] = view
        floor.addSubview(view)
        sky.addSubview(view.title)
        return view
    }

    private func dress(_ view: PinView) {
        guard let image = thumbs.image(view.id, .tile) else { return }
        view.photo.contents = image.cgImage
        view.waits = false
    }

    /// 사진이 도착하면 다시 입힌다. 흐린 것이 먼저, 또렷한 것이 나중에 온다.
    func arrived(_ id: PhotoID) { for view in views.values where view.id == id { view.waits = true; dress(view) } }

    /// 손가락 아래의 핀. 겹쳐 있으면 위에 있는 것.
    func hit(_ p: CGPoint) -> Int? {
        items.filter { $0.on > 0.5 && abs($0.x - Double(p.x)) < $0.w / 2 + 6 && abs($0.y - Double(p.y)) < $0.w / 2 + 6 }.max { $0.count < $1.count }?.node
    }

    func view(_ node: Int) -> UIView? { views[node].flatMap { $0.isHidden ? nil : $0 } }

    /// 화면 안에 보이는 묶음.
    func inside(_ look: GlobeLook) -> [Int] {
        items.filter { $0.on > 0.4 && $0.x > -10 && $0.y > -10 && $0.x < look.width + 10 && $0.y < look.height + 10 }.map(\.node)
    }
}

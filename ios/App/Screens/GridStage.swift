import TidyKit
import UIKit

/// 두 손가락으로 크기를 바꾸는 동안 격자를 대신하는 무대.
/// 칸 수마다 사진 판을 하나씩 만들어 두고, 손가락을 따라 판째로 키우고 겹쳐 바꾼다. 프레임마다 판 두 장의 크기만 바뀌므로 끊기지 않는다.
@MainActor
final class GridStage: UIView {
    private struct Level {
        let plan: GridPlan, board = CALayer(), heads = CALayer()
        var cells: [String: CALayer] = [:]
        var made: ClosedRange<Double>?
    }

    private let months: [PhotoGrid.Month], thumbs: Thumbs, sizes: [Thumbs.Size], dim: Set<PhotoID>
    private let head: (Int) -> UIImage?
    private var levels: [Level]
    private var waiting: [PhotoID: [(CALayer, Thumbs.Size)]] = [:]
    let zoom: GridZoom
    /// 손가락 아래 사진. 모든 판이 이 사진을 축으로 커진다.
    private let at: (section: Int, item: Int), inside: CGPoint
    private(set) var side: Double
    private(set) var y: Double

    init(frame: CGRect, plans: [GridPlan], sizes: [Thumbs.Size], months: [PhotoGrid.Month], thumbs: Thumbs, dim: Set<PhotoID>, level: Int,
         at: (section: Int, item: Int), inside: CGPoint, y: Double, head: @escaping (Int) -> UIImage?) {
        self.months = months
        self.thumbs = thumbs
        self.sizes = sizes
        self.dim = dim
        self.at = at
        self.inside = inside
        self.head = head
        self.y = y
        levels = plans.map { Level(plan: $0) }
        zoom = GridZoom(sides: plans.map(\.side))
        side = plans[level].side
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        // 칸이 많은 판을 밑에 깔아 옆이 비지 않게 한다.
        for level in levels.reversed() {
            for one in [level.board, level.heads] {
                one.anchorPoint = .zero
                one.actions = ["position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "sublayers": NSNull()]
            }
            level.board.addSublayer(level.heads)
            layer.addSublayer(level.board)
        }
        for i in max(0, level - 1)...min(levels.count - 1, level + 1) { fill(i) }
        move(side: side, y: y)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// 판 안에서 축이 되는 점.
    func anchor(_ level: Int) -> (x: Double, y: Double) {
        let box = levels[level].plan.box(at.section, at.item)
        return (box.x + Double(inside.x) * box.w, box.y + Double(inside.y) * box.h)
    }

    func move(side: Double, y: Double) {
        self.side = side
        self.y = y
        let (low, t) = zoom.between(side)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let x = levels.count > 1 ? MapLayout.mix(anchor(low).x, anchor(low + 1).x, t) : anchor(0).x
        for i in levels.indices {
            let board = levels[i].board, shown = i == low || i == low + 1
            board.isHidden = !shown
            guard shown else { continue }
            fill(i)
            let k = side / levels[i].plan.side
            board.position = CGPoint(x: x, y: y)
            board.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
            board.opacity = Float(i == low ? 1 - MapLayout.smooth(t, 0.2, 0.85) : MapLayout.smooth(t, 0, 0.3))
            levels[i].heads.opacity = Float(i == low ? 1 - MapLayout.smooth(t, 0, 0.3) : MapLayout.smooth(t, 0.7, 1))
        }
        CATransaction.commit()
    }

    /// 가장 작아졌을 때까지 화면에 들어올 사진을 미리 놓는다.
    private func fill(_ i: Int) {
        let plan = levels[i].plan, least = (i + 1 < levels.count ? levels[i + 1].plan.side / plan.side : 0.7), H = Double(bounds.height)
        if let made = levels[i].made, made.lowerBound <= -y / least, made.upperBound >= (H - y) / least { return }
        let base = anchor(i), range = (-y / least - 160)...((H - y) / least + 160)
        levels[i].made = range
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for cell in plan.cells(from: base.y + range.lowerBound, to: base.y + range.upperBound) {
            let key = "\(cell.section):\(cell.item)", id = months[cell.section].ids[cell.item]
            guard levels[i].cells[key] == nil else { continue }
            let layer = CALayer()
            layer.frame = CGRect(x: cell.box.x - base.x, y: cell.box.y - base.y, width: cell.box.w, height: cell.box.h)
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            layer.backgroundColor = Theme.soft.resolvedColor(with: traitCollection).cgColor
            layer.contents = thumbs.image(id, sizes[i])?.cgImage
            if dim.contains(id) { layer.opacity = 0.6 }
            waiting[id, default: []].append((layer, sizes[i]))
            levels[i].board.insertSublayer(layer, below: levels[i].heads)
            levels[i].cells[key] = layer
        }
        for section in plan.sections(from: base.y + range.lowerBound, to: base.y + range.upperBound) where levels[i].cells["h\(section)"] == nil {
            guard let image = head(section) else { continue }
            let layer = CALayer()
            layer.contents = image.cgImage
            layer.frame = CGRect(x: -base.x, y: plan.tops[section] - base.y, width: Double(image.size.width), height: Double(image.size.height))
            levels[i].heads.addSublayer(layer)
            levels[i].cells["h\(section)"] = layer
        }
        CATransaction.commit()
    }

    func arrived(_ id: PhotoID) {
        guard let layers = waiting[id] else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, size) in layers { layer.contents = thumbs.image(id, size)?.cgImage }
        CATransaction.commit()
    }
}

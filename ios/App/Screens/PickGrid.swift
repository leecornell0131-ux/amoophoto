import SwiftUI
import TidyKit

/// 묻는 창마다 쓰는 고르기 격자. 누르면 한 장, 옆으로 쓸면 여러 장을 한 번에 고르고 뺀다.
struct PickGrid: View {
    let ids: [PhotoID]
    var columns = 3
    var corner: CGFloat = 14
    let has: (PhotoID) -> Bool
    /// 고르거나(true) 뺄(false) 사진.
    let set: ([PhotoID], Bool) -> Void

    static let gap: CGFloat = 3
    @State private var width: CGFloat = 0

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) {
            ForEach(ids, id: \.self) { id in
                let on = has(id)
                ThumbCell(id: id).aspectRatio(1, contentMode: .fit).opacity(on ? 1 : 0.4)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: columns > 3 ? 21 : 23, weight: .semibold))
                            .foregroundStyle(on ? Theme.onAccent.ui : .white, on ? Theme.accent.ui : .clear).shadow(color: .black.opacity(on ? 0 : 0.45), radius: 2).padding(columns > 3 ? 5 : 6)
                    }
                    .onTapGesture { set([id], !on) }
                    .accessibilityElement()
                    .accessibilityLabel("사진")
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { set([id], !on) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(SweepPan(ids: ids, columns: columns, width: width, has: has, set: set))
    }
}

/// 제목과 "모두 고르기". 수십 장을 하나씩 누르지 않게 한다.
struct PickHead: View {
    let title: String
    let ids: [PhotoID]
    let has: (PhotoID) -> Bool
    let set: ([PhotoID], Bool) -> Void

    var body: some View {
        let all = ids.allSatisfy(has)
        HStack {
            Text("\(title)  \(Say.count(ids.count))").font(.system(size: 17, weight: .bold)).monospacedDigit()
            Spacer(minLength: 8)
            if ids.count > 1 {
                Button(all ? "모두 빼기" : "모두 고르기") { set(ids, !all) }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent.ui).buttonStyle(.plain)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
}

/// 옆으로 움직이기 시작했을 때만 쓸어 고르기. 위아래로 움직이면 목록이 그대로 넘어간다.
private struct SweepPan: UIGestureRecognizerRepresentable {
    let ids: [PhotoID]
    let columns: Int
    let width: CGFloat
    let has: (PhotoID) -> Bool
    let set: ([PhotoID], Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Sweeper { Sweeper(self) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { context.coordinator.now = self }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began: context.coordinator.begin(pan, at: context.converter.localLocation)
        case .changed: context.coordinator.reach()
        default: context.coordinator.end()
        }
    }

    @MainActor final class Sweeper: NSObject, UIGestureRecognizerDelegate {
        var now: SweepPan
        private var sweep: Sweep<PhotoID>?
        private weak var pan: UIPanGestureRecognizer?
        private weak var list: UIScrollView?
        /// 넘어가는 목록 안에서 격자가 시작하는 자리.
        private var origin = CGPoint.zero
        private var roll: CADisplayLink?
        private let tick = UISelectionFeedbackGenerator()

        init(_ now: SweepPan) { self.now = now }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.2
        }

        /// 목록 넘기기와 창 내리기는 쓸기가 아니라고 정해진 다음에 시작한다.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }

        func begin(_ pan: UIPanGestureRecognizer, at spot: CGPoint) {
            end()
            self.pan = pan
            list = Self.list(under: pan)
            let here = pan.location(in: list), gone = pan.translation(in: pan.view)
            origin = CGPoint(x: here.x - spot.x, y: here.y - spot.y)
            guard let first = index(CGPoint(x: spot.x - gone.x, y: spot.y - gone.y)) else { return }
            sweep = Sweep(now.ids, from: first, chosen: Set(now.ids.filter(now.has)))
            tick.prepare()
            reach()
            guard list != nil else { return }
            let roll = CADisplayLink(target: self, selector: #selector(rolled))
            roll.add(to: .main, forMode: .common)
            self.roll = roll
        }

        func reach() {
            guard let pan, sweep != nil else { return }
            let here = pan.location(in: list)
            guard let at = index(CGPoint(x: here.x - origin.x, y: here.y - origin.y)), let (on, off) = sweep?.reach(at) else { return }
            if !on.isEmpty { now.set(on, true) }
            if !off.isEmpty { now.set(off, false) }
            tick.selectionChanged()
        }

        func end() {
            roll?.invalidate()
            roll = nil
            sweep = nil
        }

        private func index(_ p: CGPoint) -> Int? {
            Sweep<PhotoID>.index(x: p.x, y: p.y, width: now.width, columns: now.columns, gap: PickGrid.gap, count: now.ids.count)
        }

        /// 위아래 끝에 손가락을 두면 그쪽으로 넘어가며 계속 고른다.
        @objc private func rolled(_ clock: CADisplayLink) {
            guard let pan, let list, sweep != nil else { return end() }
            let room = list.bounds.height, y = pan.location(in: list).y - list.contentOffset.y, zone: CGFloat = 70
            let pull = y < zone ? (y - zone) / zone : y > room - zone ? (y - room + zone) / zone : 0
            guard pull != 0 else { return }
            let low = -list.adjustedContentInset.top, high = max(low, list.contentSize.height + list.adjustedContentInset.bottom - room)
            list.contentOffset.y = min(high, max(low, list.contentOffset.y + min(1, max(-1, pull)) * 900 * CGFloat(clock.duration)))
            reach()
        }

        private static func list(under pan: UIPanGestureRecognizer) -> UIScrollView? {
            guard let window = pan.view?.window else { return nil }
            var view = window.hitTest(pan.location(in: window), with: nil)
            while let now = view {
                if let list = now as? UIScrollView { return list }
                view = now.superview
            }
            return nil
        }
    }
}

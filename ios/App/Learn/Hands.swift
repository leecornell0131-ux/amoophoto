import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 손가락이 화면에 있는지만 본다. 만지는 동안에는 뒤에서 하는 일이 속도를 늦춘다.
@MainActor
final class Hands {
    static let shared = Hands()
    fileprivate var down = false { didSet { last = CACurrentMediaTime() } }
    private var last: CFTimeInterval = 0
    private weak var window: UIWindow?

    /// 손을 뗀 뒤에도 화면이 미끄러지는 동안은 기다린다.
    var busy: Bool { down || CACurrentMediaTime() - last < 1 }

    fileprivate func watch(_ next: UIWindow?) {
        guard let next, next !== window else { return }
        window = next
        let watcher = Watcher(target: nil, action: nil)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        next.addGestureRecognizer(watcher)
    }

    /// 다른 손가락 동작을 막지도, 막히지도 않는다.
    private final class Watcher: UIGestureRecognizer {
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { Hands.shared.down = true }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(event) }
        override func reset() { super.reset(); Hands.shared.down = false }
        private func finish(_ event: UIEvent) {
            let left = event.touches(for: self)?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
            if !left { Hands.shared.down = false; state = .failed }
        }
    }
}

/// 화면에 붙는 순간 창을 찾아 `Hands`에 알려 준다.
struct HandsWatch: UIViewRepresentable {
    final class Finder: UIView {
        override func didMoveToWindow() { super.didMoveToWindow(); Hands.shared.watch(window) }
    }
    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Finder, context: Context) {}
}

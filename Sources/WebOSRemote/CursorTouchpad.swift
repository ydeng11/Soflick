import SwiftUI

struct CursorTouchpad: UIViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    var scrollsPage = false
    let send: (PointerCommand) -> Void

    func makeUIView(context: Context) -> Pad {
        Pad(scrollsPage: scrollsPage)
    }

    func updateUIView(_ pad: Pad, context: Context) {
        pad.send = send
        pad.isUserInteractionEnabled = isEnabled
        pad.accessibilityTraits = scrollsPage ? .adjustable : .button
        if !isEnabled { pad.accessibilityTraits.insert(.notEnabled) }
    }

    final class Pad: UIView, UIGestureRecognizerDelegate {
        var send: ((PointerCommand) -> Void)?
        private let scrollsPage: Bool
        private let pointsPerWheelStep: CGFloat = 20

        init(scrollsPage: Bool) {
            self.scrollsPage = scrollsPage
            super.init(frame: .zero)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            addGestureRecognizer(pan)
            isAccessibilityElement = true
            if scrollsPage {
                accessibilityLabel = "TV page scroll strip"
                accessibilityHint = "Adjust to scroll the TV page."
            } else {
                let tap = UITapGestureRecognizer(target: self, action: #selector(click))
                tap.require(toFail: pan)
                addGestureRecognizer(tap)
                accessibilityLabel = "Cursor touchpad"
                accessibilityHint = "Slide to move the TV cursor. Tap the center to click, or an edge for an arrow key."
                accessibilityCustomActions = [("Up", RemoteButton.up), ("Down", .down), ("Left", .left), ("Right", .right)].map { name, button in
                    UIAccessibilityCustomAction(name: name) { [weak self] _ in self?.send?(.button(button)); return true }
                }
            }
        }

        required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return other == scroll.panGestureRecognizer && isDescendant(of: scroll)
        }

        @objc private func drag(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .began || pan.state == .changed || pan.state == .ended else { return }
            let delta = pan.translation(in: window)
            if scrollsPage {
                // Keep sub-step travel until the finger crosses the next wheel notch.
                let steps = Int(-delta.y / pointsPerWheelStep)
                guard steps != 0 else { return }
                pan.setTranslation(CGPoint(x: 0, y: delta.y + CGFloat(steps) * pointsPerWheelStep), in: window)
                send?(.scroll(steps: steps))
                return
            }
            pan.setTranslation(.zero, in: window)
            guard delta != .zero else { return }
            send?(.move(dx: delta.x * 2, dy: delta.y * 2))
        }

        @objc private func click(_ tap: UITapGestureRecognizer) {
            let point = tap.location(in: self)
            send?(.tap(x: point.x / max(bounds.width, 1), y: point.y / max(bounds.height, 1)))
        }

        override func accessibilityActivate() -> Bool {
            guard isUserInteractionEnabled, !scrollsPage else { return false }
            send?(.click)
            return true
        }

        override func accessibilityIncrement() {
            if isUserInteractionEnabled && scrollsPage { send?(.scroll(steps: 1)) }
        }

        override func accessibilityDecrement() {
            if isUserInteractionEnabled && scrollsPage { send?(.scroll(steps: -1)) }
        }
    }
}

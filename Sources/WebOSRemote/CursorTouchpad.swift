import SwiftUI

struct CursorTouchpad: UIViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let send: (PointerCommand) -> Void

    func makeUIView(context: Context) -> Pad {
        Pad()
    }

    func updateUIView(_ pad: Pad, context: Context) {
        pad.send = send
        pad.isUserInteractionEnabled = isEnabled
        pad.accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
    }

    final class Pad: UIView, UIGestureRecognizerDelegate {
        var send: ((PointerCommand) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            addGestureRecognizer(pan)
            let tap = UITapGestureRecognizer(target: self, action: #selector(click))
            tap.require(toFail: pan)
            addGestureRecognizer(tap)

            isAccessibilityElement = true
            accessibilityLabel = "Cursor touchpad"
            accessibilityHint = "Slide to move the TV cursor. Tap to click."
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
            pan.setTranslation(.zero, in: window)
            guard delta != .zero else { return }
            send?(.move(dx: delta.x * 2, dy: delta.y * 2))
        }

        @objc private func click() { send?(.click) }

        override func accessibilityActivate() -> Bool {
            guard isUserInteractionEnabled else { return false }
            click()
            return true
        }
    }
}

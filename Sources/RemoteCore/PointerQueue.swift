enum PointerCommand {
    case move(dx: Double, dy: Double)
    case scroll(steps: Int)
    case click
    case button(RemoteButton)

    static let edgeBand = (vertical: 0.22, horizontal: 0.18)

    /// A tap at a point on the cursor pad, in 0...1 coordinates: edge bands are arrow keys, the center clicks.
    static func tap(x: Double, y: Double) -> PointerCommand {
        if y < edgeBand.vertical { return .button(.up) }
        if y > 1 - edgeBand.vertical { return .button(.down) }
        if x < edgeBand.horizontal { return .button(.left) }
        if x > 1 - edgeBand.horizontal { return .button(.right) }
        return .click
    }
}

struct PointerQueue {
    private var pending: [PointerCommand] = []

    mutating func append(_ command: PointerCommand) {
        if case let .move(dx, dy) = command {
            guard dx != 0 || dy != 0 else { return }
            // Combine unsent motion, but preserve the location of every click.
            if case let .move(x, y) = pending.last {
                pending.removeLast()
                if x + dx != 0 || y + dy != 0 {
                    pending.append(.move(dx: x + dx, dy: y + dy))
                }
                return
            }
        } else if case let .scroll(steps) = command {
            guard steps != 0 else { return }
            if case let .scroll(previous) = pending.last, previous.signum() == steps.signum() {
                pending[pending.count - 1] = .scroll(steps: previous + steps)
                return
            }
        }
        pending.append(command)
    }

    mutating func nextFrame() -> String? {
        guard !pending.isEmpty else { return nil }
        switch pending.removeFirst() {
        case let .move(dx, dy): return "type:move\ndx:\(dx)\ndy:\(dy)\ndown:0\n\n"
        case let .scroll(steps): return "type:scroll\ndx:0\ndy:\(steps)\n\n"
        case .click: return "type:click\n\n"
        case let .button(button): return button.frame
        }
    }
}

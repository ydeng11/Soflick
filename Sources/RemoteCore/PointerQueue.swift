enum PointerCommand {
    case move(dx: Double, dy: Double)
    case click
    case button(RemoteButton)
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
        }
        pending.append(command)
    }

    mutating func nextFrame() -> String? {
        guard !pending.isEmpty else { return nil }
        switch pending.removeFirst() {
        case let .move(dx, dy): return "type:move\ndx:\(dx)\ndy:\(dy)\ndown:0\n\n"
        case .click: return "type:click\n\n"
        case let .button(button): return button.frame
        }
    }
}

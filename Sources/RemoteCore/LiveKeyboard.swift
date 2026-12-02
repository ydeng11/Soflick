import Foundation

public enum KeyboardTarget: Equatable {
    case tv
    case companion(TVApp)
}
public struct KeyboardSession: Identifiable, Equatable {
    public let id = UUID()
    public let target: KeyboardTarget
    public init(target: KeyboardTarget) { self.target = target }
}

// Change only the phone's contribution at the TV cursor; preserve text before it.
public struct LiveTextEdit {
    public let deleteCount: Int
    public let insert: String
    public var isEmpty: Bool { deleteCount == 0 && insert.isEmpty }
    public init(from previous: String, to next: String) throws {
        guard next.unicodeScalars.count <= 2000 else { throw RemoteError.message("Type up to 2,000 Unicode code points at a time.") }
        let old = Array(previous.unicodeScalars), new = Array(next.unicodeScalars)
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        deleteCount = old.count - prefix
        insert = String(String.UnicodeScalarView(new.dropFirst(prefix)))
    }
}

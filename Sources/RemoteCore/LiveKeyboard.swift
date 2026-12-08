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

// The TV reports focus but never the field's text, so a session's first edit
// overwrites the whole field; later edits change only the phone's own text.
public enum LiveFieldOperation: Equatable {
    case replaceAll(String)
    case delete(Int)
    case insert(String)
}
public struct LiveFieldSync: Equatable {
    public private(set) var sent = ""
    public private(set) var replacedField = false
    public init() {}
    public func operations(to draft: String) throws -> [LiveFieldOperation] {
        guard replacedField else {
            guard draft.unicodeScalars.count <= 2000 else { throw RemoteError.message("Type up to 2,000 Unicode code points at a time.") }
            return draft.isEmpty ? [] : [.replaceAll(draft)]
        }
        let edit = try LiveTextEdit(from: sent, to: draft)
        var result: [LiveFieldOperation] = []
        if edit.deleteCount > 0 { result.append(.delete(edit.deleteCount)) }
        if !edit.insert.isEmpty { result.append(.insert(edit.insert)) }
        return result
    }
    public mutating func confirm(_ draft: String) {
        if !replacedField && draft.isEmpty { return }
        sent = draft; replacedField = true
    }
}

import Foundation

public enum RemoteError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

public struct TVEndpoint: Equatable {
    public let host: String
    public var url: URL { URL(string: "wss://\(host):3001/")! }
    public init(_ value: String) throws {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard parts.count == 4, numbers.count == 4,
              zip(parts, numbers).allSatisfy({ String($1) == $0 && (0...255).contains($1) }),
              numbers[0] == 10 || (numbers[0] == 192 && numbers[1] == 168) || (numbers[0] == 172 && (16...31).contains(numbers[1])) else {
            throw RemoteError.message("Enter the TV’s private IPv4 address, such as 10.0.0.9.")
        }
        host = value
    }
    public func pointerURL(_ value: String) throws -> URL {
        guard let url = URL(string: value), url.scheme == "wss", url.host == host,
              url.port == 3001, url.user == nil, url.password == nil, url.fragment == nil else {
            throw RemoteError.message("TV returned an unexpected pointer address.")
        }
        return url
    }
}

// Known input adapters and demo examples; the live app catalog comes from the TV.
public enum TVApp: String, CaseIterable, Identifiable, Codable {
    case youTube = "youtube.leanback.v4", biliTV = "com.biliwebos.app", wren = "org.sostk.wpebrowser"
    case nuvio = "space.nuvio.webos", jellyfin = "org.jellyfin.webos"
    public var id: String { rawValue }
    public var name: String {
        switch self { case .youTube: return "YouTube AdFree"; case .biliTV: return "BiliTV"; case .wren: return "Wren"; case .nuvio: return "Nuvio"; case .jellyfin: return "Jellyfin" }
    }
    public var hasCompanionAdapter: Bool { self == .youTube || self == .biliTV || self == .wren }
}
public enum RemoteButton: String, CaseIterable {
    case up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT", ok = "ENTER"
    case back = "BACK", home = "HOME", settings = "MENU"
    case rewind = "REWIND", fastForward = "FASTFORWARD"
    case volumeUp = "VOLUMEUP", volumeDown = "VOLUMEDOWN", mute = "MUTE"
    public var frame: String { "type:button\nname:\(rawValue)\n\n" }
    /// The TV drops volume keys sent on the pointer socket; volume goes through its audio service.
    public var audioRequest: String? {
        switch self { case .volumeUp: return "audio/volumeUp"; case .volumeDown: return "audio/volumeDown"; default: return nil }
    }
}
public enum PlaybackAction: String {
    case play, pause

    static func toggle(_ players: [[String: Any]], foreground: String?) -> Self? {
        let matches = foreground.map { id in players.filter { $0["appId"] as? String == id } } ?? players
        guard matches.count == 1 else { return nil }
        switch (matches[0]["playState"] as? String)?.lowercased() {
        case "playing": return .pause
        case "paused", "stopped": return .play
        default: return nil
        }
    }
}

public enum Wire {
    public static func registration(key: String?) throws -> String {
        var payload: [String: Any] = ["forcePairing": false, "pairingType": "PROMPT", "manifest": ["manifestVersion": 1, "appVersion": "1.0", "permissions": ["CONTROL_INPUT_JOYSTICK", "CONTROL_AUDIO", "CONTROL_INPUT_MEDIA_PLAYBACK", "LAUNCH", "CONTROL_MOUSE_AND_KEYBOARD", "READ_INSTALLED_APPS", "READ_INPUT_DEVICE_LIST", "CONTROL_INPUT_TV", "CONTROL_INPUT_TEXT", "READ_RUNNING_APPS", "READ_NETWORK_STATE", "CONTROL_POWER"]]]
        if let key { payload["client-key"] = key }
        return try encode(["type": "register", "id": "register_0", "payload": payload])
    }
    public static func request(id: String, uri: String, payload: [String: Any] = [:]) throws -> String {
        try encode(["type": "request", "id": id, "uri": "ssap://" + uri, "payload": payload])
    }
    public static func subscribe(id: String, uri: String) throws -> String {
        try encode(["type": "subscribe", "id": id, "uri": "ssap://" + uri, "payload": [:]])
    }
    private static func encode(_ value: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
}
public struct PairingState {
    public enum Phase: Equatable { case connecting, awaitingApproval, ready, failed(String) }
    public private(set) var phase: Phase = .connecting
    public private(set) var key: String?
    public init(key: String? = nil) { self.key = key }
    public mutating func receive(_ text: String) throws {
        let message = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] ?? [:]
        guard message["id"] as? String == "register_0" else { return }
        let payload = message["payload"] as? [String: Any] ?? [:]
        switch message["type"] as? String {
        case "registered":
            if let received = payload["client-key"] as? String, !received.isEmpty { key = received }
            phase = key == nil ? .failed("TV did not return a pairing key.") : .ready
        case "error": phase = .failed(message["error"] as? String ?? "Pairing rejected.")
        case "response" where payload["pairingType"] as? String == "PROMPT": phase = .awaitingApproval
        default: break
        }
    }
}
public enum CommittedText {
    public static func snapshot(_ text: String, marked: Bool) throws -> String {
        guard !marked else { throw RemoteError.message("Choose a Pinyin candidate before sending.") }
        guard !text.isEmpty else { throw RemoteError.message("Enter text first.") }
        guard text.unicodeScalars.count <= 2000 else { throw RemoteError.message("Send up to 2,000 Unicode code points at a time.") }
        return text
    }
}

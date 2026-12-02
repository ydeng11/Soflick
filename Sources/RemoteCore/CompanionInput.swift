import Foundation

public struct CompanionStatus: Decodable {
    public let appId: String?
    public let supported: Bool
    public let pairing: String
    public let focusedEditable: Bool?
    public let mode: String?
    public init(appId: String?, supported: Bool, pairing: String, focusedEditable: Bool? = nil, mode: String? = nil) {
        self.appId = appId; self.supported = supported; self.pairing = pairing
        self.focusedEditable = focusedEditable; self.mode = mode
    }
}
public struct CompanionConfig {
    private let components: URLComponents
    public init(link: String, tv: TVEndpoint) throws {
        guard let c = URLComponents(string: link), c.scheme == "http", c.host == tv.host, c.port == 7788,
              c.user == nil, c.password == nil, c.fragment == nil, c.path == "/" || c.path.isEmpty,
              c.queryItems?.count == 1, c.queryItems?.first?.name == "t", let token = c.queryItems?.first?.value,
              !token.isEmpty else {
            throw RemoteError.message("Paste the current TV Keyboard link for this TV (port 7788).")
        }
        components = c
    }
    public var eventsURL: URL { var c = components; c.path = "/events"; return c.url! }
    public func request(action: String, app: TVApp, text: String? = nil, count: Int? = nil) throws -> URLRequest {
        guard ["clear", "insert", "enter", "delete"].contains(action) else { throw RemoteError.message("Unknown input action.") }
        var c = components; c.path = "/api/" + action
        var request = URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["appId": app.rawValue]
        if let text { body["text"] = text }
        if let count { body["count"] = count }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }
}
public struct CompanionInput {
    private let sendRequest: (URLRequest) async throws -> Void
    public init(send: @escaping (URLRequest) async throws -> Void) { sendRequest = send }
    // Every operation carries expected appId; the TV adapter rechecks it at execution time.
    // Never retry a mutation: a lost acknowledgement may already have changed the TV field.
    public func send(text: String, marked: Bool, app: TVApp, config: CompanionConfig, status: CompanionStatus) async throws {
        let committed = try CommittedText.snapshot(text, marked: marked)
        guard app.hasCompanionAdapter, status.pairing == "ready", status.supported,
              status.appId == app.rawValue else {
            throw RemoteError.message("Open the selected app and its input field on the TV, then try again.")
        }
        if app == .youTube { try await sendRequest(config.request(action: "clear", app: app)) }
        try Task.checkCancellation()
        try await sendRequest(config.request(action: "insert", app: app, text: committed))
        if app == .youTube {
            try Task.checkCancellation()
            try await sendRequest(config.request(action: "enter", app: app))
        }
    }
}

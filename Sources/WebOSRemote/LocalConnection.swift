import Foundation
import Combine
import Security
import CryptoKit

// First-use trust lasts for one pairing attempt; only registration persists its pin.
final class TVTrust: NSObject, URLSessionDelegate, @unchecked Sendable {
    let host: String
    let pin: String?
    private let lock = NSLock()
    private var observed: String?
    var fingerprint: String? { lock.withLock { observed } }
    let discovered: @Sendable (String) async -> Void
    init(host: String, pin: String?, discovered: @escaping @Sendable (String) async -> Void) {
        self.host = host; self.pin = pin; self.discovered = discovered
    }
    func accepts(_ digest: String, host: String, port: Int) -> Bool {
        guard host == self.host, port == 3001 else { return false }
        return lock.withLock {
            if let expected = pin ?? observed, expected != digest { return false }
            observed = digest
            return true
        }
    }
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host == host,
              challenge.protectionSpace.port == 3001,
              let trust = challenge.protectionSpace.serverTrust,
              let certificate = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.cancelAuthenticationChallenge, nil); return
        }
        let digest = SHA256.hash(data: SecCertificateCopyData(certificate) as Data).map { String(format: "%02X", $0) }.joined(separator: ":")
        if accepts(digest, host: challenge.protectionSpace.host, port: challenge.protectionSpace.port) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        }
        else {
            Task {
                await discovered(digest)
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
    }
}
enum SecretStore {
    private static let service = "com.ihelio.webosremote"
    static func read(_ account: String) -> String? {
        var result: CFTypeRef?
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ value: String, as account: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            guard SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw RemoteError.message("Could not save TV credentials to Keychain.") }
        } else if result != errSecSuccess { throw RemoteError.message("Could not update TV credentials in Keychain.") }
    }
}

@MainActor final class RemoteModel: ObservableObject {
    @Published var host = "10.0.0.9"
    @Published var companionLink = ""
    @Published var status = "Not connected"
    @Published var notice = ""
    @Published var ready = false
    @Published var connecting = false
    @Published var certificate: String?
    @Published var textBusy = false
    @Published private(set) var appLibrary = AppLibrary()
    @Published private(set) var appsLoading = false
    @Published private(set) var appsError: String?
    @Published private(set) var inputs: [TVInput] = []
    @Published private(set) var inputsLoading = false
    @Published private(set) var inputsError: String?
    @Published private(set) var keyboardSession: KeyboardSession?
    @Published private(set) var liveDraft = ""
    @Published private(set) var liveComposing = false
    @Published private(set) var liveSending = false
    @Published private(set) var liveEnterPending = false
    @Published private(set) var liveError: String?
    @Published private(set) var keyboardStatus = "Open a text field on the TV for automatic typing."
    var installedApps: [InstalledApp] { appLibrary.apps }
    var favoriteApps: [InstalledApp] { appLibrary.favorites }
    let demo: Bool
    private let defaults: UserDefaults
    private var libraryHost = ""
    private var appsRequestID: String?
    private var appsTimeout: Task<Void, Never>?
    private var inputsRequestID: String?
    private var inputsTimeout: Task<Void, Never>?
    private var tvKeyboardFocused = false
    private var foregroundAppID: String?
    private var companionFocusedApp: TVApp?
    private var companionSession: URLSession?
    private var companionWorker: Task<Void, Never>?
    private var monitoredCompanionLink = ""
    private var sentLiveDraft = ""
    private var liveWorker: Task<Void, Never>?
    private var keyboardReply: (id: String, continuation: CheckedContinuation<Void, Error>)?
    private var keyboardReplyTimeout: Task<Void, Never>?
    private var favoritesKey: String { "favoriteApps." + libraryHost }
    private static let demoCatalog = (TVApp.allCases.map { InstalledApp(id: $0.rawValue, title: $0.name) }
        + [InstalledApp(id: "netflix", title: "Netflix")]).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    private var endpoint: TVEndpoint?
    private var session: URLSession?
    private var control: URLSessionWebSocketTask?
    private var pointer: URLSessionWebSocketTask?
    private var worker: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var sequence = 0
    private var attempt = UUID()
    private var muted = false
    private var mutedKnown = false
    private var muteBusy = false
    private var textSession: URLSession?
    private var pending: [String: String] = [:]
    init(demo: Bool = ProcessInfo.processInfo.arguments.contains("--demo"),
         uiPreview: Bool = Bundle.main.object(forInfoDictionaryKey: "UIOnlyPreview") as? Bool ?? false,
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.demo = demo || uiPreview
        host = defaults.string(forKey: "tvHost") ?? "10.0.0.9"
        libraryHost = self.demo ? "demo" : host
        let selected = defaults.stringArray(forKey: favoritesKey) ?? (self.demo ? TVApp.allCases.map(\.rawValue) : [])
        appLibrary = AppLibrary(apps: self.demo ? Self.demoCatalog : [], favoriteIDs: selected)
        if self.demo { ready = true; status = "Demo • no TV connection" }
        else { companionLink = SecretStore.read("companion:" + host) ?? "" }
        if self.demo { inputs = [TVInput(id: "HDMI_1", title: "HDMI 1", connected: true), TVInput(id: "HDMI_2", title: "HDMI 2", connected: false)] }
    }
    func disconnect() {
        attempt = UUID()
        closeLiveKeyboard()
        tvKeyboardFocused = false
        foregroundAppID = nil; companionFocusedApp = nil
        companionWorker?.cancel(); companionWorker = nil
        companionSession?.invalidateAndCancel(); companionSession = nil; monitoredCompanionLink = ""
        inputsTimeout?.cancel(); inputsRequestID = nil; inputsLoading = false; inputsError = nil
        if !demo { inputs = [] }
        appsTimeout?.cancel(); appsRequestID = nil; appsLoading = false; appsError = nil
        if !demo { appLibrary = AppLibrary(favoriteIDs: appLibrary.favoriteIDs) }
        certificate = nil
        textSession?.invalidateAndCancel(); textSession = nil
        worker?.cancel(); timeout?.cancel()
        control?.cancel(with: .goingAway, reason: nil); pointer?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        control = nil; pointer = nil; session = nil; endpoint = nil
        ready = demo; connecting = false; pending.removeAll(); mutedKnown = false
        status = demo ? "Demo • no TV connection" : "Not connected"
    }
    func connect() {
        connect(approvedCertificate: nil)
    }
    func pairAgain() {
        connect(approvedCertificate: nil, reusePairingKey: false)
    }
    private func connect(approvedCertificate: String?, reusePairingKey: Bool = true) {
        guard !demo else { return }
        disconnect(); certificate = nil; notice = ""
        do {
            let tv = try TVEndpoint(host)
            endpoint = tv
            defaults.set(host, forKey: "tvHost")
            libraryHost = tv.host
            appLibrary = AppLibrary(favoriteIDs: defaults.stringArray(forKey: favoritesKey) ?? [])
            let current = attempt
            let savedPin = SecretStore.read("certificate:" + tv.host)
            // Never disclose a saved key to an endpoint whose certificate is not already pinned.
            let key = savedPin != nil && approvedCertificate == nil && reusePairingKey ? SecretStore.read("pairing:" + tv.host) : nil
            let trust = TVTrust(host: tv.host, pin: approvedCertificate ?? savedPin) { [weak self] digest in
                guard let owner = self else { return }
                await MainActor.run {
                    guard owner.attempt == current else { return }
                    owner.certificate = digest
                    owner.fail("The TV certificate changed. Verify the TV address before approving it again.")
                }
            }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.waitsForConnectivity = true
            let session = URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
            self.session = session
            let socket = session.webSocketTask(with: tv.url)
            control = socket; connecting = true; status = "Connecting…"; socket.resume()
            worker = Task { [weak self] in
                guard let self else { return }
                do { try await self.run(socket, tv: tv, session: session, trust: trust, key: key, attempt: current) }
                catch let error as RemoteError { if self.attempt == current { self.fail(error.localizedDescription) } }
                catch { if self.attempt == current { self.fail(self.certificate == nil ? "Connection ended. Check Wi-Fi, TV approval, and retry." : "Review the TV certificate before pairing.") } }
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 40_000_000_000)
                guard !Task.isCancelled, let self, self.attempt == current, !self.ready else { return }
                self.fail("Pairing timed out. A protocol response does not confirm a visible TV prompt. Retry when the TV is ready.")
            }
        } catch { notice = error.localizedDescription }
    }
    func approveCertificate() {
        guard let certificate, let endpoint, endpoint.host == host else { return }
        connect(approvedCertificate: certificate)
    }
    private func run(_ socket: URLSessionWebSocketTask, tv: TVEndpoint, session: URLSession,
                     trust: TVTrust, key: String?, attempt current: UUID) async throws {
        var pairing = PairingState(key: key)
        try await socket.send(.string(Wire.registration(key: pairing.key)))
        while !Task.isCancelled {
            let text = try await receive(socket)
            guard attempt == current else { return }
            try pairing.receive(text)
            switch pairing.phase {
            case .awaitingApproval: status = "Awaiting TV approval • check TV screen"
            case .failed(let reason): throw RemoteError.message(reason)
            case .ready:
                guard let fingerprint = trust.fingerprint, let key = pairing.key else {
                    throw RemoteError.message("TV registration did not provide a certificate and pairing key.")
                }
                try SecretStore.save(key, as: "pairing:" + tv.host)
                try SecretStore.save(fingerprint, as: "certificate:" + tv.host)
                try await socket.send(.string(Wire.request(id: "pointer", uri: "com.webos.service.networkinput/getPointerInputSocket")))
                try await establishPointer(socket, tv: tv, session: session, attempt: current)
                return
            case .connecting: break
            }
        }
    }
    private func receive(_ socket: URLSessionWebSocketTask) async throws -> String {
        switch try await socket.receive() { case .string(let value): return value; case .data(let value): return String(decoding: value, as: UTF8.self); @unknown default: throw RemoteError.message("Unknown TV response.") }
    }
    private func establishPointer(_ socket: URLSessionWebSocketTask, tv: TVEndpoint, session: URLSession, attempt current: UUID) async throws {
        while !Task.isCancelled {
            let text = try await receive(socket)
            guard attempt == current else { return }
            let message = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] ?? [:]
            guard message["id"] as? String == "pointer" else { continue }
            let payload = message["payload"] as? [String: Any] ?? [:]
            guard message["type"] as? String != "error", let path = payload["socketPath"] as? String else { throw RemoteError.message("TV denied pointer controls.") }
            let pointer = session.webSocketTask(with: try tv.pointerURL(path))
            self.pointer = pointer; pointer.resume()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pointer.sendPing { error in if let error { continuation.resume(throwing: error) } else { continuation.resume() } }
            }
            guard attempt == current else { return }
            ready = true; connecting = false; status = "Connected to LG TV"; timeout?.cancel()
            try await request("audio/getMute", purpose: "audioStatus")
            refreshApps()
            refreshInputs()
            try await socket.send(.string(Wire.subscribe(id: "foreground", uri: "com.webos.applicationManager/getForegroundAppInfo")))
            try await socket.send(.string(Wire.subscribe(id: "keyboard-focus", uri: "com.webos.service.ime/registerRemoteKeyboard")))
            keyboardStatus = "Waiting for the TV keyboard status…"
            while !Task.isCancelled {
                let response = try await receive(socket)
                guard attempt == current else { return }
                let json = try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any] ?? [:]
                let id = json["id"] as? String ?? ""
                let payload = json["payload"] as? [String: Any] ?? [:]
                let rejected = json["type"] as? String == "error" || payload["returnValue"] as? Bool == false
                if id == "keyboard-focus" {
                    if rejected {
                        tvKeyboardFocused = false
                        if keyboardSession?.target == .tv { closeLiveKeyboard() }
                        keyboardStatus = "The TV did not enable keyboard detection. Open Connection and choose Pair again for input access."
                    } else { applyKeyboardStatus(payload) }
                    continue
                }
                if id == "foreground" {
                    // Native IME focus is sufficient; foreground access is optional.
                    if !rejected { applyForegroundApp(payload) }
                    continue
                }
                guard let purpose = pending.removeValue(forKey: id) else { continue }
                if purpose == "liveText" {
                    finishKeyboardReply(id, error: rejected ? RemoteError.message("The TV rejected text input. Check the TV field before typing again.") : nil)
                    continue
                }
                if purpose == "inputs" {
                    guard id == inputsRequestID else { continue }
                    if rejected { finishInputDiscovery(error: "The TV could not provide inputs. Reconnect and approve input-list access, or try Refresh.") }
                    else { applyDiscoveredInputs(payload) }
                    continue
                }
                if purpose == "installedApps" {
                    guard id == appsRequestID else { continue }
                    if json["type"] as? String == "error" || payload["returnValue"] as? Bool == false {
                        finishAppDiscovery(error: "The TV could not provide its apps. Reconnect and approve app-list access, or try Refresh. \(json["error"] as? String ?? "")")
                    } else { applyDiscoveredApps(payload) }
                    continue
                }
                if json["type"] as? String == "error" || payload["returnValue"] as? Bool == false { notice = "TV rejected \(purpose)." }
                if purpose == "audioStatus", let value = payload["mute"] as? Bool { muted = value; mutedKnown = true }
            }
            return
        }
    }
    private func fail(_ message: String) {
        let certificate = certificate
        let tv = endpoint
        disconnect(); self.certificate = certificate
        if certificate != nil { endpoint = tv }
        status = certificate == nil ? "Not connected" : "TV certificate changed"
        notice = message
    }
    private func request(_ uri: String, payload: [String: Any] = [:], purpose: String? = nil, id: String? = nil) async throws {
        guard let control, ready else { throw RemoteError.message("Connect to the TV first.") }
        sequence += 1; let id = id ?? "r\(sequence)"
        // Retain only recent response labels; no user text or credentials are logged.
        if pending.count > 64 { pending.removeAll() }
        pending[id] = purpose ?? uri
        try await control.send(.string(Wire.request(id: id, uri: uri, payload: payload)))
    }
    func press(_ button: RemoteButton) {
        guard ready else { return }
        // A dismissed phone editor needs no new TV focus event or form submission.
        if button == .ok, tvKeyboardFocused, keyboardSession == nil {
            openTVKeyboard()
            return
        }
        if demo { notice = "Demo: \(button.rawValue)"; return }
        guard ready, let pointer else { return }
        let current = attempt
        Task { do { try await pointer.send(.string(button.frame)) } catch { if attempt == current { fail("Pointer connection ended. Reconnect to the TV.") } } }
    }
    func volume(up: Bool) {
        if demo { notice = up ? "Demo: Volume up" : "Demo: Volume down"; return }
        Task { do { try await request(up ? "audio/volumeUp" : "audio/volumeDown") } catch { fail("Volume command could not be sent.") } }
    }
    func mute() {
        if demo { notice = "Demo: Mute"; return }
        // Query first: external remotes may have changed mute since the last command.
        guard !muteBusy else { return }
        muteBusy = true
        let current = attempt
        Task {
            defer { muteBusy = false }
            do {
                mutedKnown = false
                try await request("audio/getMute", purpose: "audioStatus")
                for _ in 0..<30 {
                    try await Task.sleep(nanoseconds: 100_000_000)
                    guard current == attempt, ready else { return }
                    if mutedKnown { try await request("audio/setMute", payload: ["mute": !muted]); return }
                }
                notice = "Could not read TV mute status. Try again."
            } catch { notice = "Mute command could not be sent." }
        }
    }
    func playback(play: Bool) {
        if demo { notice = play ? "Demo: Play" : "Demo: Pause"; return }
        Task { do { try await request(play ? "media.controls/play" : "media.controls/pause") } catch { notice = "Playback command could not be sent." } }
    }
    func launch(_ app: InstalledApp) {
        guard installedApps.contains(where: { $0.id == app.id }) else { notice = "Refresh apps before launching this app."; return }
        if demo { notice = "Demo: \(app.title)"; return }
        Task { do { try await request("system.launcher/launch", payload: ["id": app.id]) } catch { notice = "App launch could not be sent." } }
    }
    func refreshApps() {
        if demo {
            applyDiscoveredApps(["apps": Self.demoCatalog.map { ["id": $0.id, "title": $0.title] }])
            return
        }
        guard ready, !appsLoading else { return }
        appsLoading = true; appsError = nil
        let current = attempt
        let id = "apps-" + UUID().uuidString
        appsRequestID = id
        appsTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self, self.attempt == current, self.appsRequestID == id else { return }
            self.finishAppDiscovery(error: "The app list timed out. Try Refresh.")
        }
        Task { [weak self] in
            guard let self, self.attempt == current, self.appsRequestID == id else { return }
            do { try await self.request("com.webos.applicationManager/listApps", purpose: "installedApps", id: id) }
            catch {
                guard self.attempt == current, self.appsRequestID == id else { return }
                self.finishAppDiscovery(error: "The app list could not be requested. Try Refresh.")
            }
        }
    }
    func applyDiscoveredApps(_ payload: [String: Any]) {
        do {
            let inputApps = Set(inputs.compactMap(\.appID))
            let apps = try InstalledApp.decodeCatalog(payload).filter { !inputApps.contains($0.id) }
            appLibrary.replaceApps(apps)
            defaults.set(appLibrary.favoriteIDs, forKey: favoritesKey)
            finishAppDiscovery(error: nil)
        } catch { finishAppDiscovery(error: error.localizedDescription) }
    }
    private func finishAppDiscovery(error: String?) {
        appsTimeout?.cancel()
        if let id = appsRequestID { pending.removeValue(forKey: id) }
        appsRequestID = nil; appsLoading = false; appsError = error
    }
    func refreshInputs() {
        guard !demo, ready, !inputsLoading else { return }
        inputsLoading = true; inputsError = nil
        let current = attempt, id = "inputs-" + UUID().uuidString
        inputsRequestID = id
        inputsTimeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self, self.attempt == current, self.inputsRequestID == id else { return }
            self.finishInputDiscovery(error: "The input list timed out. Try Refresh.")
        }
        Task { [weak self] in
            guard let self, self.attempt == current else { return }
            do { try await self.request("tv/getExternalInputList", purpose: "inputs", id: id) }
            catch {
                guard self.attempt == current, self.inputsRequestID == id else { return }
                self.finishInputDiscovery(error: "The input list could not be requested. Try Refresh.")
            }
        }
    }
    func applyDiscoveredInputs(_ payload: [String: Any]) {
        do {
            inputs = try TVInput.decodeCatalog(payload)
            if !installedApps.isEmpty {
                let inputApps = Set(inputs.compactMap(\.appID))
                appLibrary.replaceApps(installedApps.filter { !inputApps.contains($0.id) })
                defaults.set(appLibrary.favoriteIDs, forKey: favoritesKey)
            }
            finishInputDiscovery(error: nil)
        } catch { finishInputDiscovery(error: error.localizedDescription) }
    }
    private func finishInputDiscovery(error: String?) {
        inputsTimeout?.cancel()
        if let id = inputsRequestID { pending.removeValue(forKey: id) }
        inputsRequestID = nil; inputsLoading = false; inputsError = error
    }
    func switchInput(_ input: TVInput) {
        guard inputs.contains(where: { $0.id == input.id }) else { notice = "Refresh inputs before switching."; return }
        closeLiveKeyboard()
        if demo { notice = "Demo: " + input.title; return }
        Task { do { try await request("tv/switchInput", payload: ["inputId": input.id]) } catch { notice = "Input switch could not be sent." } }
    }
    func setFavorite(_ id: String, selected: Bool) {
        guard !appsLoading else { return }
        appLibrary.setFavorite(id, selected: selected)
        defaults.set(appLibrary.favoriteIDs, forKey: favoritesKey)
    }
    func moveFavorites(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !appsLoading else { return }
        appLibrary.moveFavorites(fromOffsets: offsets, toOffset: destination)
        defaults.set(appLibrary.favoriteIDs, forKey: favoritesKey)
    }
    func sendText(_ text: String, marked: Bool, app: TVApp) async {
        guard !textBusy else { return }
        textBusy = true; defer { textBusy = false }
        do {
            let committed = try CommittedText.snapshot(text, marked: marked)
            if demo { notice = "Demo: committed text accepted"; return }
            let tv = try TVEndpoint(host)
            let config = try CompanionConfig(link: companionLink, tv: tv)
            try SecretStore.save(companionLink, as: "companion:" + tv.host)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.waitsForConnectivity = true
            configuration.timeoutIntervalForResource = 8
            let http = URLSession(configuration: configuration)
            textSession = http
            defer { http.invalidateAndCancel(); textSession = nil }
            let (bytes, response) = try await http.bytes(for: URLRequest(url: config.eventsURL, timeoutInterval: 8))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RemoteError.message("TV Keyboard link was rejected. Copy its current QR link.") }
            var status: CompanionStatus?
            for try await line in bytes.lines {
                if line.hasPrefix("data: ") {
                    let next = try JSONDecoder().decode(CompanionStatus.self, from: Data(line.dropFirst(6).utf8))
                    // The companion emits an empty cached snapshot before polling the TV.
                    guard next.appId != nil else { continue }
                    status = next; break
                }
            }
            guard let status else { throw RemoteError.message("TV Keyboard did not report the foreground app.") }
            let input = CompanionInput { request in
                let (data, response) = try await http.data(for: request)
                let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                guard (response as? HTTPURLResponse)?.statusCode == 200, result?["ok"] as? Bool == true else {
                    throw RemoteError.message("TV Keyboard rejected input (\(result?["error"] as? String ?? "request-failed")). Check the TV field before retrying.")
                }
            }
            try await input.send(text: committed, marked: false, app: app, config: config, status: status)
            notice = app == .youTube ? "Search accepted by TV Keyboard" : "Text accepted by TV Keyboard"
        } catch is URLError { notice = "TV Keyboard is unreachable. Check Wi-Fi and its current link. Check the TV field before retrying." }
        catch { notice = error.localizedDescription }
    }
}

extension RemoteModel {
    func applyKeyboardStatus(_ payload: [String: Any]) {
        guard ready else { return }
        guard let widget = payload["currentWidget"] as? [String: Any], let focused = widget["focus"] as? Bool else { return }
        let newField = focused && (!tvKeyboardFocused || payload["focusChanged"] as? Bool == true)
        tvKeyboardFocused = focused
        if newField {
            companionFocusedApp = nil
            beginLiveKeyboard(.tv)
        } else if !focused {
            if keyboardSession?.target == .tv { closeLiveKeyboard() }
            keyboardStatus = "Waiting for a text field on the TV. Custom on-screen keyboards may not report a text field."
        }
    }
    func openTVKeyboard() {
        guard ready else { return }
        if demo { tvKeyboardFocused = true }
        if tvKeyboardFocused, keyboardSession?.target != .tv { beginLiveKeyboard(.tv) }
    }
    func applyForegroundApp(_ payload: [String: Any]) {
        guard let id = payload["appId"] as? String, !id.isEmpty else { return }
        if let previous = foregroundAppID, previous != id {
            closeLiveKeyboard(); tvKeyboardFocused = false; companionFocusedApp = nil
        }
        foregroundAppID = id
    }
    func applyCompanionStatus(_ status: CompanionStatus) {
        guard ready, let id = status.appId else { return }
        applyForegroundApp(["appId": id])
        let app = TVApp(rawValue: id)
        let focused = status.pairing == "ready" && status.supported && status.focusedEditable == true
            && status.mode != "search" && app?.hasCompanionAdapter == true && app != .youTube
        let next = focused ? app : nil
        let previous = companionFocusedApp
        companionFocusedApp = next
        if !tvKeyboardFocused, let next, next != previous { beginLiveKeyboard(.companion(next)) }
        if case .companion(let active) = keyboardSession?.target, next != active { closeLiveKeyboard() }
        if !tvKeyboardFocused, status.mode == "search" {
            keyboardStatus = "This app uses a separate search draft. Use Keyboard to compose and submit; live TV-field typing is unavailable."
        }
    }
    private func beginLiveKeyboard(_ target: KeyboardTarget) {
        closeLiveKeyboard()
        keyboardSession = KeyboardSession(target: target)
        keyboardStatus = "Typing into the focused TV field."
    }
    func closeLiveKeyboard() {
        keyboardSession = nil
        liveWorker?.cancel(); liveWorker = nil
        if let reply = keyboardReply { finishKeyboardReply(reply.id, error: CancellationError()) }
        liveDraft = ""; sentLiveDraft = ""; liveComposing = false
        liveSending = false; liveEnterPending = false; liveError = nil
        keyboardStatus = "Refocus a text field on the TV for automatic typing."
    }
    func updateLiveText(_ text: String, marked: Bool) {
        guard keyboardSession != nil, liveError == nil, !liveEnterPending else { return }
        liveComposing = marked
        guard !marked else { return }
        liveDraft = text
        flushLiveText()
    }
    func submitLiveText() {
        guard keyboardSession != nil, !liveComposing, !liveEnterPending, liveError == nil else { return }
        liveEnterPending = true
        flushLiveText()
    }
    private func activeKeyboard(_ session: KeyboardSession) -> Bool {
        guard ready, keyboardSession?.id == session.id else { return false }
        switch session.target {
        case .tv: return tvKeyboardFocused
        case .companion(let app): return companionFocusedApp == app
        }
    }
    private func flushLiveText() {
        guard liveWorker == nil, !liveComposing, liveError == nil, let target = keyboardSession else { return }
        if demo {
            sentLiveDraft = liveDraft
            if liveEnterPending { notice = "Demo: text confirmed"; closeLiveKeyboard() }
            return
        }
        liveSending = true
        liveWorker = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.keyboardSession?.id == target.id { self.liveWorker = nil; self.liveSending = false }
            }
            do {
                while self.activeKeyboard(target), !self.liveComposing {
                    try Task.checkCancellation()
                    let draft = self.liveDraft
                    let edit = try LiveTextEdit(from: self.sentLiveDraft, to: draft)
                    if !edit.isEmpty {
                        if edit.deleteCount > 0 { try await self.sendLiveOperation("delete", count: edit.deleteCount, session: target) }
                        if !edit.insert.isEmpty { try await self.sendLiveOperation("insert", text: edit.insert, session: target) }
                        guard self.activeKeyboard(target) else { return }
                        self.sentLiveDraft = draft
                        continue
                    }
                    if self.liveEnterPending {
                        try await self.sendLiveOperation("enter", session: target)
                        if self.keyboardSession?.id == target.id { self.closeLiveKeyboard() }
                    }
                    return
                }
            } catch is CancellationError { }
            catch {
                guard self.keyboardSession?.id == target.id else { return }
                self.liveError = "Text sync stopped. Check the TV field, then close this window and refocus the field before typing again. \(error.localizedDescription)"
                self.liveEnterPending = false
            }
        }
    }
    private func sendLiveOperation(_ action: String, text: String? = nil, count: Int? = nil, session target: KeyboardSession) async throws {
        try Task.checkCancellation()
        guard activeKeyboard(target) else { throw CancellationError() }
        switch target.target {
        case .tv:
            let uri: String
            var payload: [String: Any] = [:]
            switch action {
            case "delete": uri = "deleteCharacters"; payload["count"] = count
            case "insert": uri = "insertText"; payload = ["text": text ?? "", "replace": false]
            case "enter": uri = "sendEnterKey"
            default: throw RemoteError.message("Unknown live input action.")
            }
            try await requestKeyboardReply("com.webos.service.ime/" + uri, payload: payload, target: target)
        case .companion(let app):
            guard let http = companionSession else { throw RemoteError.message("TV Keyboard is not connected.") }
            let config = try CompanionConfig(link: monitoredCompanionLink, tv: TVEndpoint(host))
            let request = try config.request(action: action, app: app, text: text, count: count)
            let (data, response) = try await http.data(for: request)
            let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard (response as? HTTPURLResponse)?.statusCode == 200, result?["ok"] as? Bool == true else {
                throw RemoteError.message("TV Keyboard rejected the edit or its acknowledgement was lost.")
            }
        }
    }
    private func requestKeyboardReply(_ uri: String, payload: [String: Any], target: KeyboardSession) async throws {
        let id = "typing-" + UUID().uuidString
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            keyboardReply = (id, continuation)
            keyboardReplyTimeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finishKeyboardReply(id, error: RemoteError.message("The TV did not acknowledge the edit. It will not be retried."))
            }
            Task { [weak self] in
                guard let self, self.keyboardReply?.id == id else { return }
                do {
                    guard self.activeKeyboard(target) else { throw CancellationError() }
                    try await self.request(uri, payload: payload, purpose: "liveText", id: id)
                } catch { self.finishKeyboardReply(id, error: error) }
            }
        }
    }
    private func finishKeyboardReply(_ id: String, error: Error?) {
        guard let reply = keyboardReply, reply.id == id else { return }
        keyboardReply = nil; keyboardReplyTimeout?.cancel(); keyboardReplyTimeout = nil
        pending.removeValue(forKey: id)
        if let error { reply.continuation.resume(throwing: error) }
        else { reply.continuation.resume() }
    }
    func monitorCompanionKeyboard() {
        guard !demo, ready else { return }
        guard monitoredCompanionLink != companionLink || companionSession == nil else { return }
        companionWorker?.cancel(); companionSession?.invalidateAndCancel(); companionSession = nil
        companionFocusedApp = nil
        if case .companion = keyboardSession?.target { closeLiveKeyboard() }
        guard let tv = try? TVEndpoint(host), let config = try? CompanionConfig(link: companionLink, tv: tv) else { return }
        monitoredCompanionLink = companionLink
        let current = attempt, link = companionLink
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        let http = URLSession(configuration: configuration)
        companionSession = http
        companionWorker = Task { [weak self] in
            do {
                let (bytes, response) = try await http.bytes(for: URLRequest(url: config.eventsURL, timeoutInterval: 60))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RemoteError.message("The TV Keyboard link was rejected.") }
                try SecretStore.save(link, as: "companion:" + tv.host)
                for try await line in bytes.lines where line.hasPrefix("data: ") {
                    guard let self, self.attempt == current, self.monitoredCompanionLink == link, !Task.isCancelled else { return }
                    let status = try JSONDecoder().decode(CompanionStatus.self, from: Data(line.dropFirst(6).utf8))
                    self.applyCompanionStatus(status)
                }
                throw RemoteError.message("TV Keyboard monitoring ended.")
            } catch {
                guard let self, self.attempt == current, self.monitoredCompanionLink == link, !Task.isCancelled else { return }
                self.companionFocusedApp = nil
                if case .companion = self.keyboardSession?.target { self.closeLiveKeyboard() }
                http.invalidateAndCancel(); self.companionSession = nil; self.companionWorker = nil
                self.keyboardStatus = "TV Keyboard monitoring stopped. Check its current link and reconnect."
            }
        }
    }
}

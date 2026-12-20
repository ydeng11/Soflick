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
    static let shared = RemoteModel()

    @Published var host = "10.0.0.9" {
        didSet {
            if host != oldValue {
                manualWakeMAC = defaults.string(forKey: "wakeMAC." + host)
                discoveredWakeMACs = defaults.stringArray(forKey: "discoveredWakeMACs." + host) ?? []
                wakeNotice = ""
            }
        }
    }
    @Published private var manualWakeMAC: String?
    @Published private(set) var discoveredWakeMACs: [String] = []
    var hasWakeOverride: Bool { manualWakeMAC != nil }
    var wakeMAC: String {
        get { manualWakeMAC ?? discoveredWakeMACs.first ?? "" }
        set {
            guard !demo, (try? TVEndpoint(host)) != nil else { return }
            manualWakeMAC = newValue
            defaults.set(newValue, forKey: "wakeMAC." + host)
            wakeNotice = ""
        }
    }

    func useDiscoveredWakeAddresses() {
        manualWakeMAC = nil
        defaults.removeObject(forKey: "wakeMAC." + host)
        wakeNotice = ""
    }

    func saveDiscoveredWakeAddresses(_ payload: [String: Any], for tv: TVEndpoint) {
        guard !demo, tv.host == host, payload["returnValue"] as? Bool != false else { return }
        var connected: [String] = [], unspecified: [String] = []
        for key in ["wiredInfo", "wifiInfo"] {
            guard let info = payload[key] as? [String: Any], let raw = info["macAddress"] as? String,
                  let packet = WakePacket(raw) else { continue }
            switch (info["state"] as? String)?.lowercased() {
            case "connected": connected.append(packet.address)
            case nil: unspecified.append(packet.address)
            default: continue
            }
        }
        // Some TVs report both MACs without identifying which adapter is in use.
        let candidates = connected.isEmpty ? unspecified : connected
        guard let first = candidates.first else { return }
        discoveredWakeMACs = [first] + candidates.dropFirst().filter { $0 != first }
        defaults.set(discoveredWakeMACs, forKey: "discoveredWakeMACs." + host)
    }
    @Published private(set) var wakeNotice = ""
    @Published var companionLink = ""
    @Published var status = "Not connected"
    @Published var notice = ""
    @Published var ready = false
    @Published var connecting = false
    @Published var certificate: String?
    @Published private(set) var connectionProblem: String?
    /// The TV refused a permission this pairing lacks; only then does Connection offer to pair again.
    @Published private(set) var permissionRejected = false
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
    /// nil until the TV reports it; external speakers may never report a level.
    @Published private(set) var volume: Int?
    @Published private(set) var muted: Bool?
    // Slider drags are coalesced so the TV never gets a backlog of levels.
    private var volumeTarget: Int?
    // Change events may omit these, so the last reported values stand until the TV sends new ones.
    private var soundOutput: String?
    private var volumeAdjustable = true
    private var volumeWorker: Task<Void, Never>?
    // Demo stand-in for a receiver, which never reports a level the slider could trust.
    private var demoReceiverLevel = 38
    /// While the slider is held, TV echoes must not pull the thumb back.
    var installedApps: [InstalledApp] { appLibrary.apps }
    var favoriteApps: [InstalledApp] { appLibrary.favorites }
    var remoteShortcuts: [InstalledApp] {
        guard !ready, remoteControlsEnabled else { return favoriteApps }
        return appLibrary.favoriteIDs.map { InstalledApp(id: $0, title: TVApp(rawValue: $0)?.name ?? $0) }
    }
    let demo: Bool
    private let defaults: UserDefaults
    private let sendWake: (TVEndpoint, WakePacket) throws -> Void
    private let wakeTimeout: TimeInterval
    // Set when a wake got no connection in time, which usually means the TV's address changed.
    private var wakeUnanswered = false
    private var wakeWatch: Task<Void, Never>?
    private let makeSocket: (URLSession, URL) -> URLSessionWebSocketTask
    private var inForeground = false
    private var awaitingApproval = false
    private var retryDelay = 1
    private var reconnectTask: Task<Void, Never>?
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
    private var liveSync = LiveFieldSync()
    private var liveWorker: Task<Void, Never>?
    private var keyboardReply: (id: String, continuation: CheckedContinuation<Void, Error>)?
    private var keyboardReplyTimeout: Task<Void, Never>?
    private var voiceReplies: [String: (continuation: CheckedContinuation<Void, Error>, timeout: Task<Void, Never>)] = [:]
    private var voiceCommandsRunning = 0
    private var favoritesKey: String { "favoriteApps." + libraryHost }
    private static let demoCatalog = (TVApp.allCases.map { InstalledApp(id: $0.rawValue, title: $0.name) }
        + [InstalledApp(id: "netflix", title: "Netflix")]).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    private var endpoint: TVEndpoint?
    private var session: URLSession?
    private var control: URLSessionWebSocketTask?
    private var pointer: URLSessionWebSocketTask?
    private var pointerMonitor: Task<Void, Never>?
    private var pointerQueue = PointerQueue()
    private var sendingPointer = false
    private var worker: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var sequence = 0
    private var attempt = UUID()
    @Published private(set) var choosePlayback = false
    /// A spoken "turn off" waits for the same confirmation as the power button.
    @Published var confirmTurnOff = false
    @Published private var playbackRequestID: String?
    var playbackBusy: Bool { playbackRequestID != nil }
    private var playbackTimeout: Task<Void, Never>?
    private var demoPlaying = true
    private var textSession: URLSession?
    private var pending: [String: String] = [:]
    init(demo: Bool = ProcessInfo.processInfo.arguments.contains("--demo"),
         uiPreview: Bool = Bundle.main.object(forInfoDictionaryKey: "UIOnlyPreview") as? Bool ?? false,
         defaults: UserDefaults = .standard,
         sendWake: @escaping (TVEndpoint, WakePacket) throws -> Void = WakeOnLAN.send,
         makeSocket: @escaping (URLSession, URL) -> URLSessionWebSocketTask = { $0.webSocketTask(with: $1) },
         wakeTimeout: TimeInterval = 40) {
        self.sendWake = sendWake
        self.wakeTimeout = wakeTimeout
        self.makeSocket = makeSocket
        self.defaults = defaults
        self.demo = demo || uiPreview
        host = defaults.string(forKey: "tvHost") ?? "10.0.0.9"
        manualWakeMAC = defaults.string(forKey: "wakeMAC." + host)
        discoveredWakeMACs = defaults.stringArray(forKey: "discoveredWakeMACs." + host) ?? []
        libraryHost = self.demo ? "demo" : host
        let selected = defaults.stringArray(forKey: favoritesKey) ?? (self.demo ? TVApp.allCases.map(\.rawValue) : [])
        appLibrary = AppLibrary(apps: self.demo ? Self.demoCatalog : [], favoriteIDs: selected)
        if self.demo {
            ready = true; status = "Demo • no TV connection"; muted = false
            volume = defaults.string(forKey: "demoSoundOutput") == "external_arc" ? nil : 12
        }
        else { companionLink = SecretStore.read("companion:" + host) ?? "" }
        if self.demo { inputs = [TVInput(id: "HDMI_1", title: "HDMI 1", connected: true), TVInput(id: "HDMI_2", title: "HDMI 2", connected: false)] }
    }
    private var canReconnect: Bool {
        !demo && inForeground && !defaults.bool(forKey: "tvReconnectPaused")
            && defaults.string(forKey: "tvHost") == host && certificate == nil
    }

    /// Only connect() saves the address, so a TV that is merely off stays set up.
    var hasSavedTV: Bool { demo || defaults.string(forKey: "tvHost") != nil }

    // Controls stay pressable while offline so a press can explain what is wrong.
    var remoteControlsEnabled: Bool { ready || !awaitingApproval }

    func dismissConnectionProblem() { connectionProblem = nil }

    private var wakePackets: [WakePacket] { (manualWakeMAC.map { [$0] } ?? discoveredWakeMACs).compactMap(WakePacket.init) }

    // Called only from a TV control's activation. Never queue that action across a wake.
    func performRemoteAction(_ action: () -> Void) {
        if ready { action(); return }
        guard !awaitingApproval else { return }
        if certificate != nil {
            connectionProblem = "The TV certificate changed. Review it in Connection Settings before reconnecting."
            return
        }
        guard canReconnect, let tv = try? TVEndpoint(host) else {
            connectionProblem = "Soflick isn't connected to the TV. Open Connection Settings to connect."
            return
        }
        if wakeUnanswered {
            connectionProblem = "Soflick woke the TV but couldn't connect. If the TV's IP address changed, update it in Connection Settings."
            return
        }
        let packets = wakePackets
        if packets.isEmpty {
            connectionProblem = "Soflick can't reach the TV. Turn the TV on, or add its MAC address in Connection Settings so Soflick can wake it."
            return
        }
        var sent = false
        for packet in packets {
            do { try sendWake(tv, packet); sent = true }
            catch { wakeNotice = error.localizedDescription }
        }
        if sent {
            if reconnectTask != nil || !connecting { connect() }
            wakeNotice = "Wake requested. Use the remote once the TV connects."
            wakeWatch?.cancel()
            wakeWatch = Task { [weak self, wakeTimeout] in
                do { try await Task.sleep(nanoseconds: UInt64(wakeTimeout * 1_000_000_000)) } catch { return }
                guard let self, !self.ready else { return }
                self.wakeUnanswered = true
            }
        }
    }

    func didBecomeActive() {
        inForeground = true
        guard canReconnect, !ready, !connecting else { return }
        connect(approvedCertificate: nil)
    }

    func didEnterBackground() {
        inForeground = false
        wakeNotice = ""
        wakeWatch?.cancel(); wakeWatch = nil; wakeUnanswered = false
        retryDelay = 1
        // A certificate awaiting a decision has already closed its sockets.
        if certificate == nil { closeConnection() }
    }

    func disconnect() {
        wakeNotice = ""
        if !demo { defaults.set(true, forKey: "tvReconnectPaused") }
        closeConnection()
        notice = ""
    }

    private func closeConnection() {
        reconnectTask?.cancel(); reconnectTask = nil
        awaitingApproval = false
        attempt = UUID()
        pointerQueue = PointerQueue()
        sendingPointer = false
        closeLiveKeyboard()
        tvKeyboardFocused = false
        foregroundAppID = nil; companionFocusedApp = nil
        volumeWorker?.cancel(); volumeWorker = nil; volumeTarget = nil; soundOutput = nil; volumeAdjustable = true
        if !demo { volume = nil; muted = nil }
        companionWorker?.cancel(); companionWorker = nil
        companionSession?.invalidateAndCancel(); companionSession = nil; monitoredCompanionLink = ""
        inputsTimeout?.cancel(); inputsRequestID = nil; inputsLoading = false; inputsError = nil
        if !demo { inputs = [] }
        appsTimeout?.cancel(); appsRequestID = nil; appsLoading = false; appsError = nil
        if !demo { appLibrary = AppLibrary(favoriteIDs: appLibrary.favoriteIDs) }
        certificate = nil
        textSession?.invalidateAndCancel(); textSession = nil
        worker?.cancel(); timeout?.cancel(); pointerMonitor?.cancel(); pointerMonitor = nil
        control?.cancel(with: .goingAway, reason: nil); pointer?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        control = nil; pointer = nil; session = nil; endpoint = nil
        resetPlaybackRequest()
        for id in Array(voiceReplies.keys) { resumeVoiceCaller(id, error: RemoteError.message("The TV connection ended.")) }
        ready = demo; connecting = false; pending.removeAll()
        status = demo ? "Demo • no TV connection" : "Not connected"
    }
    func connect() {
        guard !demo else { return }
        retryDelay = 1
        connect(approvedCertificate: nil)
    }
    func pairAgain() {
        connect(approvedCertificate: nil, reusePairingKey: false)
    }
    private func connect(approvedCertificate: String?, reusePairingKey: Bool = true) {
        guard !demo else { return }
        closeConnection(); notice = ""; permissionRejected = false
        do {
            let tv = try TVEndpoint(host)
            // An interrupted explicit re-pair must not silently fall back to the old credentials.
            defaults.set(approvedCertificate != nil || !reusePairingKey, forKey: "tvReconnectPaused")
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
            let session = URLSession(configuration: configuration, delegate: trust, delegateQueue: nil)
            self.session = session
            let socket = makeSocket(session, tv.url)
            control = socket; connecting = true; status = "Connecting…"; socket.resume()
            worker = Task { [weak self] in
                guard let self else { return }
                do { try await self.run(socket, tv: tv, session: session, trust: trust, key: key, attempt: current) }
                catch let error as RemoteError { if self.attempt == current { self.fail(error.localizedDescription) } }
                catch {
                    guard self.attempt == current else { return }
                    let domain = (error as NSError).domain
                    self.fail("TV connection ended. Check the TV and Wi-Fi.",
                              retry: domain == NSURLErrorDomain || domain == NSPOSIXErrorDomain)
                }
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 40_000_000_000)
                guard !Task.isCancelled, let self, self.attempt == current, !self.ready else { return }
                self.fail(self.awaitingApproval ? "TV approval timed out. Connect again when the TV is ready." : "The TV connection timed out.",
                          retry: !self.awaitingApproval)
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
            case .awaitingApproval:
                awaitingApproval = true
                status = "Awaiting TV approval • check TV screen"
            case .failed(let reason): throw RemoteError.message(reason)
            case .ready:
                guard let fingerprint = trust.fingerprint, let key = pairing.key else {
                    throw RemoteError.message("TV registration did not provide a certificate and pairing key.")
                }
                try SecretStore.save(key, as: "pairing:" + tv.host)
                try SecretStore.save(fingerprint, as: "certificate:" + tv.host)
                awaitingApproval = false
                defaults.removeObject(forKey: "tvReconnectPaused")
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
            let pointer = makeSocket(session, try tv.pointerURL(path))
            self.pointer = pointer; pointer.resume()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pointer.sendPing { error in if let error { continuation.resume(throwing: error) } else { continuation.resume() } }
            }
            guard attempt == current else { return }
            // The TV can close the pointer socket independently while the remote is idle.
            pointerMonitor = Task { [weak self] in
                do {
                    while !Task.isCancelled { _ = try await pointer.receive() }
                } catch {
                    if let self, self.attempt == current { self.fail("Pointer connection ended.", retry: true) }
                }
            }
            retryDelay = 1
            wakeNotice = ""
            wakeWatch?.cancel(); wakeWatch = nil; wakeUnanswered = false
            ready = true; connecting = false; status = "Connected to LG TV"; timeout?.cancel()
            refreshApps()
            refreshInputs()
            try await socket.send(.string(Wire.request(id: "wake-adapters", uri: "com.webos.service.connectionmanager/getinfo")))
            try await socket.send(.string(Wire.subscribe(id: "foreground", uri: "com.webos.applicationManager/getForegroundAppInfo")))
            try await socket.send(.string(Wire.subscribe(id: "keyboard-focus", uri: "com.webos.service.ime/registerRemoteKeyboard")))
            try await socket.send(.string(Wire.subscribe(id: "volume", uri: "audio/getVolume")))
            keyboardStatus = "Waiting for the TV keyboard status…"
            while !Task.isCancelled {
                let response = try await receive(socket)
                guard attempt == current else { return }
                let json = try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any] ?? [:]
                let id = json["id"] as? String ?? ""
                let payload = json["payload"] as? [String: Any] ?? [:]
                let rejected = json["type"] as? String == "error" || payload["returnValue"] as? Bool == false
                if id == "wake-adapters" {
                    if !rejected, json["type"] as? String == "response" { saveDiscoveredWakeAddresses(payload, for: tv) }
                    continue
                }
                if id == "keyboard-focus" {
                    if rejected {
                        permissionRejected = true
                        tvKeyboardFocused = false
                        if keyboardSession?.target == .tv { closeLiveKeyboard() }
                        keyboardStatus = "The TV did not enable keyboard detection. Open Connection and choose Pair again for input access."
                    } else { applyKeyboardStatus(payload) }
                    continue
                }
                if id == "volume" {
                    if !rejected { applyVolumeStatus(payload) }
                    continue
                }
                if id == "foreground" {
                    // Native IME focus is sufficient; foreground access is optional.
                    if !rejected { applyForegroundApp(payload) }
                    continue
                }
                resumeVoiceCaller(id, error: rejected ? RemoteError.message("The TV rejected the command.") : nil)
                guard let purpose = pending.removeValue(forKey: id) else { continue }
                if id == playbackRequestID {
                    resetPlaybackRequest()
                    if purpose == "playbackState" {
                        let players = payload["foregroundAppInfo"] as? [[String: Any]] ?? []
                        if !rejected, let action = PlaybackAction.toggle(players, foreground: foregroundAppID) {
                            setPlayback(action)
                        } else { choosePlayback = true }
                    } else if rejected { notice = "The TV app rejected the playback command." }
                    continue
                }
                if purpose == "power" {
                    if rejected { permissionRejected = true }
                    notice = rejected ? "The TV did not allow power off. Open Connection, choose Pair again, and approve on the TV." : "TV turning off"
                    continue
                }
                if purpose == "setMute" || purpose == "volumeStep" || purpose == "setVolume" {
                    if rejected { notice = purpose == "setMute" ? "The TV rejected mute." : "The TV rejected the volume change." }
                    continue
                }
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
            }
            return
        }
    }
    private func fail(_ message: String, retry: Bool = false) {
        let certificate = certificate
        let tv = endpoint
        let retryTransport = retry && !awaitingApproval && certificate == nil
        if !retryTransport { wakeNotice = ""; defaults.set(true, forKey: "tvReconnectPaused") }
        closeConnection(); self.certificate = certificate
        if certificate != nil { endpoint = tv }
        status = certificate == nil ? "Not connected" : "TV certificate changed"
        notice = message
        guard retryTransport, canReconnect else { return }
        let delay = retryDelay
        retryDelay = min(delay * 2, 30)
        connecting = true
        status = "Reconnecting in \(delay)s…"
        reconnectTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000) }
            catch { return }
            guard !Task.isCancelled, let self, self.canReconnect else { return }
            self.connect(approvedCertificate: nil)
        }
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
        if let uri = button.audioRequest {
            if demo {
                let delta = button == .volumeUp ? 1 : -1
                if let level = volume { volume = max(0, min(100, level + delta)); notice = "Demo: \(button.rawValue)" }
                else { demoReceiverLevel += delta; notice = "Demo: \(button.rawValue) • receiver \(demoReceiverLevel)" }
                return
            }
            Task {
                do { try await request(uri, purpose: "volumeStep") }
                catch { notice = "Volume could not be sent." }
            }
            return
        }
        sendPointer(.button(button))
    }

    func sendPointer(_ command: PointerCommand) {
        guard ready else { return }
        if demo {
            switch command {
            case .move: if notice != "Demo: Cursor moved" { notice = "Demo: Cursor moved" }
            case let .scroll(steps):
                let message = steps > 0 ? "Demo: Scroll down" : "Demo: Scroll up"
                if notice != message { notice = message }
            case .click: notice = "Demo: Cursor click"
            case let .button(button): notice = "Demo: \(button.rawValue)"
            }
            return
        }
        guard let pointer else { return }
        pointerQueue.append(command)
        guard !sendingPointer else { return }
        sendingPointer = true
        let current = attempt
        Task {
            do {
                while current == attempt, let frame = pointerQueue.nextFrame() {
                    try await pointer.send(.string(frame))
                }
                if current == attempt { sendingPointer = false }
            } catch {
                if current == attempt { fail("Pointer connection ended.", retry: true) }
            }
        }
    }
    func applyVolumeStatus(_ payload: [String: Any]) {
        // Older firmware reports flat fields; webOS 5+ nests them in volumeStatus.
        let status = payload["volumeStatus"] as? [String: Any] ?? payload
        if let mute = (status["muteStatus"] ?? status["muted"] ?? status["mute"]) as? Bool { muted = mute }
        // With a receiver or soundbar the TV's own level is not what the user hears.
        if let output = status["soundOutput"] as? String { soundOutput = output }
        if let adjustable = status["adjustVolume"] as? Bool { volumeAdjustable = adjustable }
        if !volumeAdjustable || (soundOutput.map { !["tv_speaker", "tv_speaker_headphone", "headphone"].contains($0) } ?? false) {
            volume = nil
            return
        }
        guard volumeWorker == nil else { return }
        if let level = status["volume"] as? Int { volume = level >= 0 ? level : nil }
    }

    /// Sets an exact level; only TV speakers honor it, so callers offer it only when the TV reports a level.
    func setVolume(_ level: Int) {
        guard ready else { return }
        let level = max(0, min(100, level))
        volume = level
        if demo { notice = "Demo: Volume \(level)"; return }
        volumeTarget = level
        guard volumeWorker == nil else { return }
        let current = attempt
        // At most one request every 120 ms, always ending on the latest level.
        volumeWorker = Task { [weak self] in
            var lastSent: Int?
            while let self, current == self.attempt, let target = self.volumeTarget, target != lastSent {
                do { try await self.request("audio/setVolume", payload: ["volume": target], purpose: "setVolume") }
                catch { self.notice = "Volume could not be sent."; break }
                lastSent = target
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
            guard let self, current == self.attempt else { return }
            self.volumeWorker = nil
        }
    }

    func toggleMute() {
        guard ready else { return }
        guard let muted else { press(.mute); return }
        self.muted = !muted
        if demo { notice = muted ? "Demo: Unmuted" : "Demo: Muted"; return }
        Task {
            do { try await request("audio/setMute", payload: ["mute": !muted], purpose: "setMute") }
            catch { self.muted = muted; notice = "Mute could not be sent." }
        }
    }

    func turnOff() {
        guard ready else { return }
        if demo { notice = "Demo: TV off"; return }
        Task {
            do { try await request("system/turnOff", purpose: "power") }
            catch { notice = "Power off could not be sent." }
        }
    }

    func togglePlayback() {
        guard ready, !playbackBusy else { return }
        if demo { setPlayback(demoPlaying ? .pause : .play); return }
        sendPlaybackRequest(nil)
    }

    func setPlayback(_ action: PlaybackAction) {
        guard ready, !playbackBusy else { return }
        if demo {
            demoPlaying = action == .play
            notice = demoPlaying ? "Demo: Play" : "Demo: Pause"
            return
        }
        sendPlaybackRequest(action)
    }

    private func sendPlaybackRequest(_ action: PlaybackAction?) {
        let id = UUID().uuidString
        playbackRequestID = id
        playbackTimeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 4_000_000_000) } catch { return }
            guard let self, self.playbackRequestID == id else { return }
            self.resetPlaybackRequest()
            if action == nil { self.choosePlayback = true }
            else { self.notice = "Playback was not confirmed. Check the TV before trying again." }
        }
        Task {
            guard playbackRequestID == id else { return }
            let uri = action.map { "media.controls/" + $0.rawValue } ?? "com.webos.media/getForegroundAppInfo"
            do { try await request(uri, purpose: action == nil ? "playbackState" : "playbackCommand", id: id) }
            catch {
                guard playbackRequestID == id else { return }
                resetPlaybackRequest()
                notice = "Playback request could not be sent."
            }
        }
    }

    private func resetPlaybackRequest() {
        if let id = playbackRequestID { pending.removeValue(forKey: id) }
        playbackTimeout?.cancel(); playbackTimeout = nil
        playbackRequestID = nil
        choosePlayback = false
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
            saveAppCatalog()
            finishAppDiscovery(error: nil)
        } catch { finishAppDiscovery(error: error.localizedDescription) }
    }
    private func saveAppCatalog() {
        guard !demo else { return }
        let key = "appCatalog." + libraryHost, apps = installedApps.map { [$0.id, $0.title] }
        guard defaults.array(forKey: key) as? [[String]] != apps else { return }
        defaults.set(apps, forKey: key)
        SoflickShortcuts.updateAppShortcutParameters()
    }
    private func cachedCatalog(_ key: String) -> [[String]] {
        (defaults.array(forKey: key + "." + libraryHost) as? [[String]] ?? []).filter { $0.count == 2 }
    }
    var lastKnownApps: [InstalledApp] {
        installedApps.isEmpty ? cachedCatalog("appCatalog").map { InstalledApp(id: $0[0], title: $0[1]) } : installedApps
    }
    var lastKnownInputs: [TVInput] {
        inputs.isEmpty ? cachedCatalog("inputCatalog").map { TVInput(id: $0[0], title: $0[1], connected: false) } : inputs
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
            if !demo { defaults.set(inputs.map { [$0.id, $0.title] }, forKey: "inputCatalog." + libraryHost) }
            if !installedApps.isEmpty {
                let inputApps = Set(inputs.compactMap(\.appID))
                appLibrary.replaceApps(installedApps.filter { !inputApps.contains($0.id) })
                defaults.set(appLibrary.favoriteIDs, forKey: favoritesKey)
                saveAppCatalog()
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
            resetPlaybackRequest()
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
        liveDraft = ""; liveSync = LiveFieldSync(); liveComposing = false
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
            liveSync.confirm(liveDraft)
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
                    let operations = try self.liveSync.operations(to: draft)
                    if !operations.isEmpty {
                        for operation in operations {
                            switch operation {
                            case .replaceAll(let text): try await self.sendLiveOperation("replace", text: text, session: target)
                            case .delete(let count): try await self.sendLiveOperation("delete", count: count, session: target)
                            case .insert(let text): try await self.sendLiveOperation("insert", text: text, session: target)
                            }
                        }
                        guard self.activeKeyboard(target) else { return }
                        self.liveSync.confirm(draft)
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
            // LG never reports the field's text, so the first edit overwrites it.
            case "replace": uri = "insertText"; payload = ["text": text ?? "", "replace": true]
            case "enter": uri = "sendEnterKey"
            default: throw RemoteError.message("Unknown live input action.")
            }
            try await requestKeyboardReply("com.webos.service.ime/" + uri, payload: payload, target: target)
        case .companion(let app):
            guard let http = companionSession else { throw RemoteError.message("TV Keyboard is not connected.") }
            let config = try CompanionConfig(link: monitoredCompanionLink, tv: TVEndpoint(host))
            let steps: [(String, String?)] = action == "replace" ? [("clear", nil), ("insert", text)] : [(action, text)]
            for (step, stepText) in steps {
                try Task.checkCancellation()
                let request = try config.request(action: step, app: app, text: stepText, count: count)
                let (data, response) = try await http.data(for: request)
                let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                guard (response as? HTTPURLResponse)?.statusCode == 200, result?["ok"] as? Bool == true else {
                    throw RemoteError.message("TV Keyboard rejected the edit or its acknowledgement was lost.")
                }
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
    private func requestVoiceReply(_ uri: String, payload: [String: Any], purpose: String?) async throws {
        let id = "voice-" + UUID().uuidString
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                self?.resumeVoiceCaller(id, error: RemoteError.message("The TV did not answer."))
            }
            voiceReplies[id] = (continuation, timeout)
            Task { [weak self] in
                do { try await self?.request(uri, payload: payload, purpose: purpose, id: id) }
                catch { self?.pending.removeValue(forKey: id); self?.resumeVoiceCaller(id, error: error) }
            }
        }
    }
    private func resumeVoiceCaller(_ id: String, error: Error?) {
        guard let reply = voiceReplies.removeValue(forKey: id) else { return }
        reply.timeout.cancel()
        if let error { reply.continuation.resume(throwing: error) }
        else { reply.continuation.resume() }
    }

    private static let speechHintLimit = 100

    var spokenNames: [String] {
        let apps = lastKnownApps.filter { $0.title != $0.id }
        let favorites = appLibrary.favoriteIDs.compactMap { id in apps.first { $0.id == id }?.title }
        var seen = Set<String>()
        return Array((lastKnownInputs.map(\.title) + favorites + apps.map(\.title)).filter { seen.insert($0).inserted }.prefix(Self.speechHintLimit))
    }

    func runSpoken(_ transcript: String) async {
        notice = "“\(transcript)”"
        guard let command = SpokenCommand.parse(transcript, apps: lastKnownApps, inputs: lastKnownInputs) else {
            notice = "Didn’t understand “\(transcript)”"; return
        }
        switch command {
        case .wake: performRemoteAction {}
        case .turnOff:
            if ready { confirmTurnOff = true } else { notice = "“\(transcript)”: Soflick isn’t connected to the TV." }
        default:
            do { try await perform(command) }
            catch { notice = "“\(transcript)”: \(error.localizedDescription)" }
        }
    }

    func perform(_ command: TVCommand) async throws {
        if demo { notice = "Demo: \(command)"; return }
        if command == .wake { try wakeSavedTV(); return }
        voiceCommandsRunning += 1
        defer {
            voiceCommandsRunning -= 1
            if !inForeground, voiceCommandsRunning == 0 { closeConnection() }
        }
        try await connectForVoice()
        if let request = command.request {
            let purpose: String?
            switch command {
            case .turnOff: purpose = "power"
            case .setMute: purpose = "setMute"
            case .setVolume: purpose = "setVolume"
            case .volumeStep, .press: purpose = "volumeStep"
            default: purpose = nil
            }
            for step in 0..<command.repeats {
                if step > 0 { try await Task.sleep(nanoseconds: 200_000_000) }
                try await requestVoiceReply(request.uri, payload: request.payload, purpose: purpose)
            }
        } else if case .press(let button) = command {
            guard let pointer else { throw RemoteError.message("The TV connection ended.") }
            try await pointer.send(.string(button.frame))
        }
    }

    private func wakeSavedTV() throws {
        if ready { return }
        guard let tv = try? TVEndpoint(host), defaults.string(forKey: "tvHost") == host else {
            throw RemoteError.message("Set up your TV in the Soflick app first.")
        }
        let packets = wakePackets
        guard !packets.isEmpty else {
            throw RemoteError.message("Soflick doesn't know the TV's MAC address yet. Connect once in the app, or add it in Connection Settings.")
        }
        var sent = false
        for packet in packets { if (try? sendWake(tv, packet)) != nil { sent = true } }
        guard sent else { throw RemoteError.message("Soflick couldn't send the wake signal. Check your Wi-Fi.") }
    }

    private var hasSavedPairing: Bool {
        SecretStore.read("certificate:" + host) != nil && SecretStore.read("pairing:" + host) != nil
    }

    private func connectForVoice() async throws {
        if ready { return }
        guard defaults.string(forKey: "tvHost") == host, (try? TVEndpoint(host)) != nil else {
            throw RemoteError.message("Set up your TV in the Soflick app first.")
        }
        guard !defaults.bool(forKey: "tvReconnectPaused") else {
            throw RemoteError.message("Soflick is disconnected from the TV. Open the app and tap Connect.")
        }
        guard certificate == nil, hasSavedPairing else {
            throw RemoteError.message("Pair Soflick with the TV in the app first.")
        }
        if !connecting { connect() }
        for _ in 0..<100 {
            if ready { return }
            if !connecting || awaitingApproval { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard ready else {
            throw RemoteError.message(awaitingApproval ? "The TV is asking for approval. Open Soflick to pair again." : "Soflick can't reach the TV. Check that it is on and on the same Wi-Fi.")
        }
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

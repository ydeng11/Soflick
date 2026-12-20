import SwiftUI

@main struct WebOSRemoteApp: App {
    @StateObject private var model = RemoteModel.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RemoteView(model: model)
                .preferredColorScheme(.dark)
                .onAppear { if phase == .active { model.didBecomeActive() } }
                .onChange(of: phase) { value in
                    if value == .active { model.didBecomeActive() }
                    if value == .background { model.didEnterBackground() }
                }
        }
    }
}
struct RemoteView: View {
    @ObservedObject var model: RemoteModel
    @StateObject private var speech = SpeechListener()
    @Environment(\.scenePhase) private var scenePhase
    private enum Sheet: String, Identifiable {
        case connection, favorites, apps, inputs
        var id: String { rawValue }
    }
    @State private var sheet: Sheet?
    @State private var keyboardPresented = false
    @State private var playbackChoicesPresented = false
    @State private var powerOffPresented = false
    @State private var volumePanelPresented = false
    // Where the panel opened; a notice appearing mid-drag must not slide it out from under the finger.
    @State private var volumePanelSpot: CGPoint?
    private var remoteNotice: String { model.wakeNotice.isEmpty ? model.notice : model.wakeNotice }
    private let accent = Color(red: 0.65, green: 0.88, blue: 0.77)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Soflick").font(.largeTitle.bold())
                            Label(model.status, systemImage: model.ready ? "circle.fill" : "circle")
                                .font(.caption).foregroundStyle(model.ready ? accent : .secondary)
                        }
                        Spacer()
                        Button { startListening() } label: { Image(systemName: "mic.fill").font(.title3).padding(12).background(.white.opacity(0.08), in: Circle()) }
                            .accessibilityLabel("Voice command")
                            .disabled(!model.remoteControlsEnabled)
                        Button {
                            if model.ready { powerOffPresented = true } else { model.performRemoteAction {} }
                        } label: { Image(systemName: "power").font(.title3).padding(12).background(.white.opacity(0.08), in: Circle()) }
                            .accessibilityLabel(model.ready ? "Turn off TV" : "Turn on TV")
                            .disabled(!model.remoteControlsEnabled)
                            .confirmationDialog("Turn off the TV?", isPresented: $powerOffPresented, titleVisibility: .visible) {
                                Button("Turn Off", role: .destructive) { model.turnOff() }
                                Button("Cancel", role: .cancel) {}
                            }
                        Button { sheet = .connection } label: { Image(systemName: "slider.horizontal.3").font(.title3).padding(12).background(.white.opacity(0.08), in: Circle()) }
                            .accessibilityLabel("Connection settings")
                    }
                    if !remoteNotice.isEmpty { Text(remoteNotice).font(.footnote).foregroundStyle(accent).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("notice") }
                    touchpad
                    HStack(spacing: 16) {
                        control("Back", icon: "chevron.backward") { model.press(.back) }
                        Button { model.performRemoteAction { model.press(.ok) } } label: {
                            Text("OK").font(.headline).foregroundStyle(accent)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .contentShape(Rectangle())
                        }
                        control("Home", icon: "house.fill") { model.press(.home) }
                        control("TV settings", icon: "gearshape") { model.press(.settings) }
                        control("Keyboard", icon: "keyboard") { model.openTVKeyboard(); keyboardPresented = true }
                    }
                    .disabled(!model.remoteControlsEnabled)
                    HStack(spacing: 16) {
                        Button { model.performRemoteAction { sheet = .apps } } label: { Label("Apps", systemImage: "square.grid.2x2") }
                        Spacer()
                        Button { model.performRemoteAction { sheet = .inputs } } label: { Label("Inputs", systemImage: "cable.connector") }
                    }.disabled(!model.remoteControlsEnabled)
                    HStack(spacing: 8) {
                        control("Rewind", icon: "backward.fill") { model.press(.rewind) }
                        control("Play/Pause", icon: "playpause.fill") { model.togglePlayback() }
                            .disabled(model.playbackBusy)
                            .confirmationDialog("The TV app did not report its playback state.",
                                                isPresented: $playbackChoicesPresented, titleVisibility: .visible) {
                                Button("Play") { model.setPlayback(.play) }
                                Button("Pause") { model.setPlayback(.pause) }
                                Button("Cancel", role: .cancel) {}
                            }
                        control("Fast forward", icon: "forward.fill") { model.press(.fastForward) }
                        volumeButton
                    }.disabled(!model.remoteControlsEnabled)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("FAVORITES").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(.secondary)
                            Spacer()
                            Button("Edit") { sheet = .favorites }.font(.subheadline).foregroundStyle(accent)
                                .accessibilityLabel("Edit favorites")
                        }
                        if model.appsLoading { ProgressView("Loading apps…").font(.footnote) }
                        if model.remoteShortcuts.isEmpty && !model.appsLoading {
                            Button(model.appsError == nil ? "Choose favorites" : "Apps unavailable • Retry") { sheet = .favorites }
                                .font(.subheadline).foregroundStyle(accent)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(model.remoteShortcuts) { app in
                                    Button { model.performRemoteAction { model.launch(app) } } label: {
                                        VStack(spacing: 10) {
                                            Image(systemName: TVApp(rawValue: app.id).map { icon($0) } ?? "app.fill").font(.title2).foregroundStyle(accent).frame(width: 54, height: 50).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                                            Text(app.title).font(.caption).lineLimit(1)
                                        }.frame(minWidth: 72)
                                    }.accessibilityLabel(app.title).accessibilityIdentifier("shortcut-" + app.id)
                                }
                            }.padding(.vertical, 2)
                        }.disabled(!model.remoteControlsEnabled)
                    }
                    if !model.hasSavedTV {
                        Button("Set up TV connection") { sheet = .connection }.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
                    }
                    Text("LG webOS • Direct on your Wi-Fi").font(.caption2).foregroundStyle(.tertiary)
                }.padding(24)
            }
            .accessibilityHidden(keyboardPresented).allowsHitTesting(!keyboardPresented)
            .background(Color(red: 0.045, green: 0.055, blue: 0.065))
            .overlay(alignment: .top) {
                if keyboardPresented, sheet == nil {
                    ZStack(alignment: .top) {
                        Color.black.opacity(0.45).ignoresSafeArea().accessibilityHidden(true)
                        LiveKeyboardView(model: model, sessionID: model.keyboardSession?.id, onCancel: {
                            model.closeLiveKeyboard(); keyboardPresented = false
                        }).id(model.keyboardSession?.id).padding(.horizontal, 24).padding(.top, 160)
                    }
                }
            }
            .overlay(alignment: .top) {
                if case .listening(let heard) = speech.state { listeningCard(heard: heard) }
            }
            .overlayPreferenceValue(VolumeAnchorKey.self) { anchor in
                GeometryReader { geo in
                    if volumePanelPresented, model.ready, let anchor {
                        let button = geo[anchor]
                        let spot = volumePanelSpot ?? CGPoint(x: min(button.midX, geo.size.width - 50), y: button.minY - 12 - VolumePanel.height(slider: model.volume != nil) / 2)
                        ZStack(alignment: .topLeading) {
                            Color.black.opacity(0.45).ignoresSafeArea().contentShape(Rectangle())
                                .onTapGesture { volumePanelPresented = false }
                                .accessibilityElement().accessibilityLabel("Close volume")
                                .accessibilityAddTraits(.isButton).accessibilityAction { volumePanelPresented = false }
                            volumePanel.position(spot)
                        }
                        .onAppear { volumePanelSpot = spot }
                        .onDisappear { volumePanelSpot = nil }
                    }
                }
            }
            .buttonStyle(.plain)
            .sheet(item: $sheet, onDismiss: presentAutomaticKeyboard) { destination in
                switch destination {
                case .connection: ConnectionView(model: model)
                case .favorites: FavoritesView(model: model)
                case .apps: FavoritesView(model: model, editingFavorites: false)
                case .inputs: InputsView(model: model)
                }
            }
            .onReceive(model.$choosePlayback) { playbackChoicesPresented = $0 }
            .onReceive(model.$confirmTurnOff) { if $0 { powerOffPresented = true; model.confirmTurnOff = false } }
            .onChange(of: scenePhase) { if $0 != .active { speech.cancel() } }
            .onChange(of: speech.language) { _ in if speech.state != .idle { startListening() } }
            .onAppear { if !model.hasSavedTV { sheet = .connection } }
            .alert("TV not connected", isPresented: Binding(get: { model.connectionProblem != nil },
                                                            set: { if !$0 { model.dismissConnectionProblem() } }),
                   presenting: model.connectionProblem) { _ in
                Button("Connection Settings") { sheet = .connection }
                Button("Cancel", role: .cancel) {}
            } message: { Text($0) }
            .onChange(of: model.keyboardSession?.id) { _ in
                if model.keyboardSession == nil { keyboardPresented = false }
                else { presentAutomaticKeyboard() }
            }
        }
    }
    private func startListening() {
        let names = model.lastKnownApps.map(\.title) + model.lastKnownInputs.map(\.title)
        speech.start(names: names, onFinish: { text in Task { await model.runSpoken(text) } }, onError: { model.notice = $0 })
    }
    private func listeningCard(heard: String) -> some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.45).ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { speech.cancel() }
                .accessibilityElement().accessibilityLabel("Cancel voice command")
                .accessibilityAddTraits(.isButton).accessibilityAction { speech.cancel() }
            VStack(spacing: 14) {
                Label("Listening…", systemImage: "mic.fill").font(.headline).foregroundStyle(accent)
                Text(heard.isEmpty ? (speech.language == .mandarin ? "音量调到20" : "Open YouTube") : heard)
                    .font(.title3).multilineTextAlignment(.center)
                    .foregroundStyle(heard.isEmpty ? .secondary : .primary).accessibilityIdentifier("heard")
                Picker("Language", selection: $speech.language) {
                    Text("English").tag(VoiceLanguage.english)
                    Text("中文").tag(VoiceLanguage.mandarin)
                }.pickerStyle(.segmented)
                Button("Done") { speech.finish() }.buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.black)
            }
            .padding(20)
            .background(Color(red: 0.12, green: 0.145, blue: 0.16), in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 24).padding(.top, 100)
        }
    }
    private var volumeButton: some View {
        let isMuted = model.muted == true
        return Button { model.performRemoteAction { volumePanelPresented = true } } label: {
            HStack(spacing: 4) {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                if let level = model.volume, !isMuted { Text("\(level)").font(.caption.monospacedDigit().weight(.semibold)) }
            }
            .font(.title3.weight(.medium)).foregroundStyle(isMuted ? Color.orange : accent)
            .frame(maxWidth: .infinity).frame(minWidth: 44, minHeight: 54).contentShape(Rectangle())
        }
        .accessibilityLabel("Volume")
        .accessibilityValue(isMuted ? "Muted" : model.volume.map(String.init) ?? "Receiver")
        .anchorPreference(key: VolumeAnchorKey.self, value: .bounds) { $0 }
    }
    // TV speakers take an exact level; a receiver only takes steps, so it gets holdable + and −.
    private var volumePanel: some View {
        let isMuted = model.muted == true
        return VStack(spacing: 10) {
            if let level = model.volume {
                VolumeSlider(level: level, accent: accent, set: model.setVolume)
                Text(isMuted ? "Muted" : "\(level)").font(.footnote.monospacedDigit().weight(.semibold))
                    .foregroundStyle(isMuted ? Color.orange : .primary)
            } else {
                volumeStep("Volume up", icon: "plus", key: .volumeUp)
                Text("Receiver").font(.caption2).foregroundStyle(.secondary)
                volumeStep("Volume down", icon: "minus", key: .volumeDown)
            }
            Button { model.toggleMute() } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.body.weight(.semibold)).foregroundStyle(isMuted ? Color.orange : accent)
                    .frame(width: 44, height: 44).background(.white.opacity(0.1), in: Circle())
            }
            .accessibilityLabel(isMuted ? "Unmute" : "Mute")
        }
        .frame(width: 84, height: VolumePanel.height(slider: model.volume != nil))
        .background(Color(red: 0.12, green: 0.145, blue: 0.16), in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false))
    }
    private func presentAutomaticKeyboard() {
        if sheet == nil, model.keyboardSession != nil { keyboardPresented = true }
    }
    private var touchpad: some View {
        HStack(spacing: 0) {
            ZStack {
                VStack(spacing: 10) {
                    Image(systemName: "cursorarrow").font(.title2).foregroundStyle(accent)
                    Text("Slide to move · Tap to click").font(.subheadline).foregroundStyle(.secondary)
                }.accessibilityHidden(true)
                edgeArrows
                CursorTouchpad { command in
                    // Moves never wake the TV; clicks and edge arrows do.
                    if case .move = command { model.sendPointer(command) }
                    else { model.performRemoteAction { model.sendPointer(command) } }
                }
            }
            ZStack {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.up")
                    Text("Scroll").font(.caption)
                    Image(systemName: "arrow.down")
                }.foregroundStyle(accent).accessibilityHidden(true)
                CursorTouchpad(scrollsPage: true, send: model.sendPointer)
            }
            .frame(width: 60)
            .background(accent.opacity(0.12))
            .overlay(alignment: .leading) { Divider() }
            .disabled(!model.ready)
        }
        .frame(height: 270)
        .background(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 36))
        .overlay(RoundedRectangle(cornerRadius: 36).strokeBorder(.white.opacity(0.08)).allowsHitTesting(false))
        .disabled(!model.remoteControlsEnabled)
    }
    // Marks the tap bands from PointerCommand.edgeBand where the pad sends arrow keys.
    private var edgeArrows: some View {
        GeometryReader { geo in
            let band = PointerCommand.edgeBand
            ZStack {
                Image(systemName: "chevron.up").position(x: geo.size.width / 2, y: geo.size.height * band.vertical / 2)
                Image(systemName: "chevron.down").position(x: geo.size.width / 2, y: geo.size.height * (1 - band.vertical / 2))
                Image(systemName: "chevron.left").position(x: geo.size.width * band.horizontal / 2, y: geo.size.height / 2)
                Image(systemName: "chevron.right").position(x: geo.size.width * (1 - band.horizontal / 2), y: geo.size.height / 2)
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(accent.opacity(0.6))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func volumeStep(_ label: String, icon: String, key: RemoteButton) -> some View {
        VolumeStepKey(icon: icon, accent: accent) { model.performRemoteAction { model.press(key) } }
            .accessibilityLabel(label)
    }
    private func control(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button { model.performRemoteAction(action) } label: { Image(systemName: icon).font(.title3.weight(.medium)).frame(maxWidth: .infinity).frame(minWidth: 44, minHeight: 54).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
    private func icon(_ app: TVApp) -> String {
        switch app { case .youTube: return "play.rectangle.fill"; case .biliTV: return "tv"; case .wren: return "globe"; case .nuvio: return "film.stack"; case .jellyfin: return "play.display" }
    }
}
struct ConnectionView: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingMACHelp = false

    private var macHelp: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("The MAC address identifies the TV’s network adapter so Soflick can wake it. Enable TV On With Mobile on the TV, then connect once to save the address. If the field stays empty, pair again or enter the address from the TV’s network settings. Clear it to turn off wake.")
                .font(.callout)
            Button("Close help") { showingMACHelp = false }
        }
        .padding()
        .frame(idealWidth: 270, maxWidth: 320)
        .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("TV on your Wi-Fi") {
                    TextField("TV IP address", text: $model.host).keyboardType(.decimalPad).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(model.connecting || model.ready || model.certificate != nil)
                    Text(model.status).font(.footnote)
                    if model.connecting || model.ready || model.certificate != nil { Button("Disconnect") { model.disconnect() } }
                    else { Button("Connect to TV") { model.connect() } }
                    if model.ready && model.permissionRejected { Button("Pair again for input access") { model.pairAgain() } }
                }
                if let certificate = model.certificate {
                    Section("TV certificate changed") {
                        Text("This certificate differs from the one used for this TV connection. Verify the TV address on your trusted home Wi-Fi before approving it. Then approve pairing on the TV. The new certificate is saved only after pairing succeeds.")
                        Text(model.host).font(.headline)
                        Text(certificate).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                        Button("Approve certificate and pair again") { model.approveCertificate() }
                    }
                }
                if !model.demo {
                    Section("Wake-on-LAN") {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("TV MAC address").font(.subheadline)
                                Spacer()
                                Button { showingMACHelp = true } label: {
                                    Image(systemName: "info.circle").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("About TV MAC address")
                                .popover(isPresented: $showingMACHelp) {
                                    if #available(iOS 16.4, *) {
                                        macHelp.presentationCompactAdaptation(.popover)
                                    } else {
                                        macHelp.presentationDetents([.medium])
                                    }
                                }
                            }
                            TextField("Enter MAC address", text: $model.wakeMAC)
                                .accessibilityLabel("TV MAC address")
                                .font(.body.monospaced())
                                .keyboardType(.asciiCapable).textInputAutocapitalization(.characters).autocorrectionDisabled()
                                .disabled((try? TVEndpoint(model.host)) == nil)
                        }
                        if model.hasWakeOverride {
                            Button("Use automatic detection") { model.useDiscoveredWakeAddresses() }
                        } else if model.discoveredWakeMACs.count > 1 {
                            Text("Also detected: " + model.discoveredWakeMACs.dropFirst().joined(separator: ", ")).font(.footnote)
                        }
                        if !model.wakeMAC.isEmpty && WakePacket(model.wakeMAC) == nil {
                            Text("Enter the six pairs from the TV’s MAC address, such as 02:11:22:33:44:55.").font(.footnote)
                        }
                    }
                }
                if !model.notice.isEmpty { Section { Text(model.notice).font(.footnote) } }
                Section {
                    Text("Pair only when other TV testing is finished. An awaiting-approval status does not prove the TV displayed a dialog. This app never renews Developer Mode or modifies installed apps.").font(.footnote)
                }
            }.navigationTitle("Connection").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// One step per tap; holding keeps stepping at a steady pace until release, like a remote's volume key.
private struct VolumeStepKey: View {
    let icon: String
    let accent: Color
    let step: () -> Void
    @State private var repeater: Task<Void, Never>?
    @GestureState private var pressed = false

    var body: some View {
        Image(systemName: icon).font(.title3.weight(.semibold)).foregroundStyle(accent)
            .frame(width: 60, height: 50).contentShape(Rectangle())
            .opacity(pressed ? 0.5 : 1)
            .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
            .onChange(of: pressed) { isPressed in
                repeater?.cancel(); repeater = nil
                guard isPressed else { return }
                step()
                // A receiver speeds up on rapid presses, so the repeat pace stays fixed and modest.
                repeater = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    while !Task.isCancelled {
                        step()
                        try? await Task.sleep(nanoseconds: 200_000_000)
                    }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { step() }
    }
}

private enum VolumePanel {
    // The slider needs room for a long bar; the receiver's two keys and mute need less.
    static func height(slider: Bool) -> CGFloat { slider ? 290 : 220 }
}

private struct VolumeAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// A tall fill bar: drag anywhere on it to set the level, like Control Center's volume.
private struct VolumeSlider: View {
    let level: Int
    let accent: Color
    let set: (Int) -> Void
    @State private var dragLevel: Int?

    var body: some View {
        let shown = dragLevel ?? level
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.white.opacity(0.1))
                Rectangle().fill(accent).frame(height: geo.size.height * CGFloat(shown) / 100)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let next = max(0, min(100, Int(((1 - drag.location.y / geo.size.height) * 100).rounded())))
                    if next != dragLevel { dragLevel = next; set(next) }
                }
                .onEnded { _ in dragLevel = nil })
        }
        .frame(width: 52, height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement()
        .accessibilityLabel("Volume level")
        .accessibilityValue("\(shown)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(min(100, level + 1))
            case .decrement: set(max(0, level - 1))
            @unknown default: break
            }
        }
        .accessibilityIdentifier("volumeSlider")
    }
}

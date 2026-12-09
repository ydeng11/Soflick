import SwiftUI

@main struct WebOSRemoteApp: App {
    @StateObject private var model = RemoteModel()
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
    private enum Sheet: String, Identifiable {
        case connection, favorites, apps, inputs
        var id: String { rawValue }
    }
    @State private var sheet: Sheet?
    @State private var keyboardPresented = false
    @State private var playbackChoicesPresented = false
    @State private var powerOffPresented = false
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
                    HStack(alignment: .center, spacing: 16) {
                        VStack(spacing: 12) {
                            HStack(spacing: 16) {
                                Button { model.performRemoteAction { sheet = .apps } } label: { Label("Apps", systemImage: "square.grid.2x2").frame(minHeight: 44) }
                                Spacer()
                                Button { model.performRemoteAction { sheet = .inputs } } label: { Label("Inputs", systemImage: "cable.connector").frame(minHeight: 44) }
                            }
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
                                muteButton
                            }
                        }
                        volumeRocker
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
                    if !model.ready {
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
            .onChange(of: model.keyboardSession?.id) { _ in
                if model.keyboardSession == nil { keyboardPresented = false }
                else { presentAutomaticKeyboard() }
            }
        }
    }
    private var muteButton: some View {
        let isMuted = model.muted == true
        return Button { model.performRemoteAction { model.toggleMute() } } label: {
            Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.title3.weight(.medium)).foregroundStyle(isMuted ? Color.orange : accent)
                .frame(maxWidth: .infinity).frame(minWidth: 44, minHeight: 54).contentShape(Rectangle())
        }
        .accessibilityLabel(isMuted ? "Unmute" : "Mute")
        .accessibilityValue(model.muted.map { $0 ? "Muted" : "Sound on" } ?? "")
        .accessibilityIdentifier("muteButton")
    }
    // A vertical VOL rocker, as on LG's Magic Remote: + on top, − below, the level between.
    private var volumeRocker: some View {
        VStack(spacing: 0) {
            volumeStep("Volume up", icon: "plus", key: .volumeUp)
            if let level = model.volume {
                Text(model.muted == true ? "Muted" : "\(level)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(model.muted == true ? Color.orange : .secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("volumeStatus")
            } else {
                Text("VOL").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            volumeStep("Volume down", icon: "minus", key: .volumeDown)
        }
        .frame(width: 60)
        .background(.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.06)).allowsHitTesting(false))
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
        Button { model.performRemoteAction { model.press(key) } } label: {
            Image(systemName: icon).font(.title3.weight(.semibold)).foregroundStyle(accent).frame(width: 60, height: 50).contentShape(Rectangle())
        }.accessibilityLabel(label)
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
                    if model.ready { Button("Pair again for input access") { model.pairAgain() } }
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

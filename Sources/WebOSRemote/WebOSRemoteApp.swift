import SwiftUI

@main struct WebOSRemoteApp: App {
    @StateObject private var model = RemoteModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RemoteView(model: model)
                .preferredColorScheme(.dark)
                .onChange(of: phase) { value in if value == .background { model.disconnect() } }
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
    @State private var dragOrigin = CGSize.zero
    private let accent = Color(red: 0.65, green: 0.88, blue: 0.77)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Living room").font(.largeTitle.bold())
                            Label(model.status, systemImage: model.ready ? "circle.fill" : "circle")
                                .font(.caption).foregroundStyle(model.ready ? accent : .secondary)
                        }
                        Spacer()
                        Button { sheet = .connection } label: { Image(systemName: "slider.horizontal.3").font(.title3).padding(12).background(.white.opacity(0.08), in: Circle()) }
                            .accessibilityLabel("Connection settings")
                    }
                    if !model.notice.isEmpty { Text(model.notice).font(.footnote).foregroundStyle(accent).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("notice") }
                    touchpad
                    HStack(spacing: 16) {
                        control("Back", icon: "chevron.backward") { model.press(.back) }
                        control("Home", icon: "house.fill") { model.press(.home) }
                        control("Keyboard", icon: "keyboard") { model.openTVKeyboard(); keyboardPresented = true }
                    }
                    .disabled(!model.ready)
                    HStack(spacing: 16) {
                        Button { sheet = .apps } label: { Label("Apps", systemImage: "square.grid.2x2") }
                        Spacer()
                        Button { sheet = .inputs } label: { Label("Inputs", systemImage: "cable.connector") }
                    }.disabled(!model.ready)
                    HStack(spacing: 16) {
                        HStack(spacing: 0) {
                            control("Volume down", icon: "minus") { model.volume(up: false) }
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                            control("Volume up", icon: "plus") { model.volume(up: true) }
                        }.background(.white.opacity(0.06), in: Capsule())
                        control("Mute", icon: "speaker.slash.fill") { model.mute() }
                        control("Play", icon: "play.fill") { model.playback(play: true) }
                        control("Pause", icon: "pause.fill") { model.playback(play: false) }
                    }.disabled(!model.ready)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("FAVORITES").font(.caption.weight(.semibold)).tracking(2).foregroundStyle(.secondary)
                            Spacer()
                            Button("Edit") { sheet = .favorites }.font(.subheadline).foregroundStyle(accent)
                                .accessibilityLabel("Edit favorites")
                        }
                        if model.appsLoading { ProgressView("Loading apps…").font(.footnote) }
                        if model.favoriteApps.isEmpty && !model.appsLoading {
                            Button(model.appsError == nil ? "Choose favorites" : "Apps unavailable • Retry") { sheet = .favorites }
                                .font(.subheadline).foregroundStyle(accent)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(model.favoriteApps) { app in
                                    Button { model.launch(app) } label: {
                                        VStack(spacing: 10) {
                                            Image(systemName: TVApp(rawValue: app.id).map { icon($0) } ?? "app.fill").font(.title2).foregroundStyle(accent).frame(width: 54, height: 50).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                                            Text(app.title).font(.caption).lineLimit(1)
                                        }.frame(minWidth: 72)
                                    }.accessibilityLabel(app.title).accessibilityIdentifier("shortcut-" + app.id)
                                }
                            }.padding(.vertical, 2)
                        }.disabled(!model.ready)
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
            .onChange(of: model.keyboardSession?.id) { _ in
                if model.keyboardSession == nil { keyboardPresented = false }
                else { presentAutomaticKeyboard() }
            }
        }
    }
    private func presentAutomaticKeyboard() {
        if sheet == nil, model.keyboardSession != nil { keyboardPresented = true }
    }
    private var touchpad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 36).fill(LinearGradient(colors: [.white.opacity(0.12), .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 36).stroke(.white.opacity(0.08)))
            VStack {
                control("Up", icon: "chevron.up") { model.press(.up) }
                Spacer()
                HStack {
                    control("Left", icon: "chevron.left") { model.press(.left) }
                    Spacer()
                    Button { model.press(.ok) } label: {
                        Text("OK").font(.title3.weight(.semibold)).foregroundStyle(accent).frame(width: 76, height: 76).background(.white.opacity(0.04), in: Circle())
                    }.accessibilityLabel("OK")
                    Spacer()
                    control("Right", icon: "chevron.right") { model.press(.right) }
                }
                Spacer()
                control("Down", icon: "chevron.down") { model.press(.down) }
            }.padding(8)
        }
        .frame(height: 270)
        .contentShape(RoundedRectangle(cornerRadius: 36))
        // Claim drags before the surrounding scroll view; navigation still waits for 32 points.
        .highPriorityGesture(DragGesture(minimumDistance: 10).onChanged { value in
            guard model.ready else { return }
            let dx = value.translation.width - dragOrigin.width
            let dy = value.translation.height - dragOrigin.height
            guard max(abs(dx), abs(dy)) >= 32 else { return }
            model.press(abs(dx) > abs(dy) ? (dx > 0 ? .right : .left) : (dy > 0 ? .down : .up))
            dragOrigin = value.translation
        }.onEnded { _ in dragOrigin = .zero })
        .disabled(!model.ready)
    }
    private func control(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title3.weight(.medium)).frame(maxWidth: .infinity).frame(minWidth: 44, minHeight: 54).contentShape(Rectangle()) }.accessibilityLabel(label)
    }
    private func icon(_ app: TVApp) -> String {
        switch app { case .youTube: return "play.rectangle.fill"; case .biliTV: return "tv"; case .wren: return "globe"; case .nuvio: return "film.stack"; case .jellyfin: return "play.display" }
    }
}
struct ConnectionView: View {
    @ObservedObject var model: RemoteModel
    @Environment(\.dismiss) private var dismiss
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
                Section("TV keyboard") {
                    Text("Uses the TV’s keyboard directly. No app selection, keyboard link or TV helper app is required.").font(.footnote)
                    Text(model.keyboardStatus).font(.footnote).accessibilityIdentifier("keyboardStatus")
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

import AppIntents

extension RemoteError: CustomLocalizedStringResourceConvertible {
    public var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: errorDescription ?? "The TV command failed.") }
}

enum VolumeDirection: String, AppEnum {
    case up, down
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Volume Direction"
    static var caseDisplayRepresentations: [VolumeDirection: DisplayRepresentation] = [.up: "Volume Up", .down: "Volume Down"]
}

enum MuteChoice: String, AppEnum {
    case mute, unmute
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Mute Choice"
    static var caseDisplayRepresentations: [MuteChoice: DisplayRepresentation] = [.mute: "Mute", .unmute: "Unmute"]
}

enum PlaybackChoice: String, AppEnum {
    case play, pause
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Playback Choice"
    static var caseDisplayRepresentations: [PlaybackChoice: DisplayRepresentation] = [.play: "Play", .pause: "Pause"]
}

enum RemoteKey: String, AppEnum {
    case up, down, left, right, ok, back, home, settings, rewind, fastForward
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Remote Key"
    static var caseDisplayRepresentations: [RemoteKey: DisplayRepresentation] = [
        .up: "Up", .down: "Down", .left: "Left", .right: "Right", .ok: "OK", .back: "Back", .home: "Home",
        .settings: "Settings", .rewind: "Rewind", .fastForward: "Fast Forward",
    ]
    var button: RemoteButton {
        switch self {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .ok: return .ok
        case .back: return .back
        case .home: return .home
        case .settings: return .settings
        case .rewind: return .rewind
        case .fastForward: return .fastForward
        }
    }
}

struct TVAppEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "TV App"
    static var defaultQuery = TVAppQuery()
    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct TVAppQuery: EntityStringQuery {
    private func apps() async -> [TVAppEntity] {
        await MainActor.run { RemoteModel.shared.lastKnownApps.map { TVAppEntity(id: $0.id, title: $0.title) } }
    }
    func entities(for identifiers: [String]) async throws -> [TVAppEntity] { await apps().filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [TVAppEntity] { await apps().filter { $0.title.localizedStandardContains(string) } }
    func suggestedEntities() async throws -> [TVAppEntity] { await apps() }
}

struct TVInputEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "TV Input"
    static var defaultQuery = TVInputQuery()
    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct TVInputQuery: EntityStringQuery {
    private func inputs() async -> [TVInputEntity] {
        await MainActor.run { RemoteModel.shared.lastKnownInputs.map { TVInputEntity(id: $0.id, title: $0.title) } }
    }
    func entities(for identifiers: [String]) async throws -> [TVInputEntity] { await inputs().filter { identifiers.contains($0.id) } }
    func entities(matching string: String) async throws -> [TVInputEntity] { await inputs().filter { $0.title.localizedStandardContains(string) } }
    func suggestedEntities() async throws -> [TVInputEntity] { await inputs() }
}

struct TurnOnTVIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn On TV"
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.wake)
        return .result(dialog: "Turning on the TV.")
    }
}

struct TurnOffTVIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Off TV"
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await requestConfirmation(result: .result(dialog: "Turn off the TV?"), confirmationActionName: .turnOff)
        try await RemoteModel.shared.perform(.turnOff)
        return .result(dialog: "Turning off the TV.")
    }
}

struct ChangeVolumeIntent: AppIntent {
    static var title: LocalizedStringResource = "Change TV Volume"
    static var openAppWhenRun = false
    @Parameter(title: "Direction") var direction: VolumeDirection
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.volumeStep(up: direction == .up))
        return .result(dialog: direction == .up ? "Volume up." : "Volume down.")
    }
}

struct SetVolumeIntent: AppIntent {
    static var title: LocalizedStringResource = "Set TV Volume"
    static var openAppWhenRun = false
    @Parameter(title: "Level", description: "0 to 100", inclusiveRange: (0, 100), requestValueDialog: "What volume level?") var level: Int
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.setVolume(level))
        return .result(dialog: "Volume set to \(level).")
    }
}

struct MuteTVIntent: AppIntent {
    static var title: LocalizedStringResource = "Mute TV"
    static var openAppWhenRun = false
    @Parameter(title: "Choice") var choice: MuteChoice
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.setMute(choice == .mute))
        return .result(dialog: choice == .mute ? "TV muted." : "TV unmuted.")
    }
}

struct PlayPauseIntent: AppIntent {
    static var title: LocalizedStringResource = "Play or Pause TV"
    static var openAppWhenRun = false
    @Parameter(title: "Choice") var choice: PlaybackChoice
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.playback(choice == .play ? .play : .pause))
        return .result(dialog: choice == .play ? "Playing." : "Paused.")
    }
}

struct OpenTVAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Open TV App"
    static var openAppWhenRun = false
    @Parameter(title: "App") var app: TVAppEntity
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.launch(appID: app.id))
        return .result(dialog: "Opening \(app.title).")
    }
}

struct SwitchTVInputIntent: AppIntent {
    static var title: LocalizedStringResource = "Switch TV Input"
    static var openAppWhenRun = false
    @Parameter(title: "Input") var input: TVInputEntity
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.switchInput(id: input.id))
        return .result(dialog: "Switching to \(input.title).")
    }
}

struct PressRemoteKeyIntent: AppIntent {
    static var title: LocalizedStringResource = "Press Remote Key"
    static var openAppWhenRun = false
    @Parameter(title: "Key") var key: RemoteKey
    private static func keyName(_ key: RemoteKey) -> String {
        RemoteKey.caseDisplayRepresentations[key].map { String(localized: $0.title) } ?? key.rawValue
    }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await RemoteModel.shared.perform(.press(key.button))
        let name = Self.keyName(key)
        return .result(dialog: "Pressed \(name).")
    }
}

struct SoflickShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TurnOnTVIntent(), phrases: ["Turn on the TV with \(.applicationName)", "Turn on the TV via \(.applicationName)",
                                                        "Wake the TV with \(.applicationName)", "Wake the TV via \(.applicationName)"],
                    shortTitle: "Turn On TV", systemImageName: "power")
        AppShortcut(intent: TurnOffTVIntent(), phrases: ["Turn off the TV with \(.applicationName)", "Turn off the TV via \(.applicationName)"],
                    shortTitle: "Turn Off TV", systemImageName: "power.circle")
        AppShortcut(intent: ChangeVolumeIntent(), phrases: ["Turn the TV \(\.$direction) with \(.applicationName)", "Turn the TV \(\.$direction) via \(.applicationName)"],
                    shortTitle: "Change Volume", systemImageName: "speaker.wave.2")
        AppShortcut(intent: SetVolumeIntent(), phrases: ["Set the TV volume with \(.applicationName)", "Set the TV volume via \(.applicationName)"],
                    shortTitle: "Set Volume", systemImageName: "speaker.wave.3")
        AppShortcut(intent: MuteTVIntent(), phrases: ["\(\.$choice) the TV sound with \(.applicationName)", "\(\.$choice) the TV sound via \(.applicationName)"],
                    shortTitle: "Mute", systemImageName: "speaker.slash")
        AppShortcut(intent: PlayPauseIntent(), phrases: ["\(\.$choice) the TV with \(.applicationName)", "\(\.$choice) the TV via \(.applicationName)"],
                    shortTitle: "Play or Pause", systemImageName: "playpause")
        AppShortcut(intent: OpenTVAppIntent(), phrases: ["Open \(\.$app) with \(.applicationName)", "Open \(\.$app) via \(.applicationName)"],
                    shortTitle: "Open TV App", systemImageName: "square.grid.2x2")
        AppShortcut(intent: SwitchTVInputIntent(), phrases: ["Switch to \(\.$input) with \(.applicationName)", "Switch to \(\.$input) via \(.applicationName)"],
                    shortTitle: "Switch Input", systemImageName: "rectangle.connected.to.line.below")
        AppShortcut(intent: PressRemoteKeyIntent(), phrases: ["Press \(\.$key) with \(.applicationName)", "Press \(\.$key) via \(.applicationName)"],
                    shortTitle: "Press Key", systemImageName: "circle.grid.cross")
    }
}

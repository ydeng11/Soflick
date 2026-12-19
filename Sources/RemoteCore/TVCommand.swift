import Foundation

/// One remote action a voice request can ask for, independent of how it reaches the TV.
public enum TVCommand: Equatable {
    case wake
    case turnOff
    case press(RemoteButton)
    case volumeStep(up: Bool)
    case setVolume(Int)
    case setMute(Bool)
    case playback(PlaybackAction)
    case launch(appID: String)
    case switchInput(id: String)

    /// The SSAP request this command sends, or nil when it travels another way (wake, pointer keys).
    public var request: (uri: String, payload: [String: Any])? {
        switch self {
        case .wake: return nil
        case .turnOff: return ("system/turnOff", [:])
        case .press(let button): return button.audioRequest.map { ($0, [:]) }
        case .volumeStep(let up): return (up ? "audio/volumeUp" : "audio/volumeDown", [:])
        case .setVolume(let level): return ("audio/setVolume", ["volume": max(0, min(100, level))])
        case .setMute(let mute): return ("audio/setMute", ["mute": mute])
        case .playback(let action): return ("media.controls/" + action.rawValue, [:])
        case .launch(let id): return ("system.launcher/launch", ["id": id])
        case .switchInput(let id): return ("tv/switchInput", ["inputId": id])
        }
    }

    /// One remote volume step is barely audible, so a spoken step sends several.
    public var repeats: Int {
        if case .volumeStep = self { return 5 }
        return 1
    }
}

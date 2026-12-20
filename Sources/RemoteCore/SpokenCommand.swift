import Foundation

public enum VoiceLanguage: String, CaseIterable { case english = "en-US", mandarin = "zh-CN" }

/// Turns what the user said into a `TVCommand`. Rules run in order and the first match wins, so overlapping
/// phrases ("unmute" vs "mute", "打开电视" vs "打开" + app) depend on their position in `rules`.
public enum SpokenCommand {
    public static func parse(_ transcript: String, apps: [InstalledApp], inputs: [TVInput]) -> TVCommand? {
        let text = normalize(transcript)
        guard !text.isEmpty else { return nil }
        for rule in rules {
            switch rule {
            case .fixed(let command, let kind, let phrases):
                if phrases.contains(where: { kind == .exactly ? text == $0 : contains(text, $0) }) { return command }
            case .volume:
                if let level = spokenLevel(text) { return .setVolume(level) }
            case .input:
                if let name = rest(of: text, after: inputVerbs) {
                    if let input = bestMatch(name, inputs, title: \.title, keys: { [key($0.title), key($0.id)] }) { return .switchInput(id: input.id) }
                    if let app = bestMatch(name, apps, title: \.title, keys: { [key($0.title)] }) { return .launch(appID: app.id) }
                }
            case .launch:
                if let name = rest(of: text, after: launchVerbs), let app = bestMatch(name, apps, title: \.title, keys: { [key($0.title)] }) {
                    return .launch(appID: app.id)
                }
            case .bareName:
                if let input = bestMatch(text, inputs, title: \.title, keys: { [key($0.title), key($0.id)] }, bare: true) { return .switchInput(id: input.id) }
                if let app = bestMatch(text, apps, title: \.title, keys: { [key($0.title)] }, bare: true) { return .launch(appID: app.id) }
            }
        }
        return nil
    }

    private enum Kind { case exactly, containing }
    private enum Rule {
        case fixed(TVCommand, Kind, [String])
        case volume, input, launch, bareName
    }

    private static let rules: [Rule] = [
        .fixed(.setMute(false), .containing, ["unmute", "turn on the sound", "sound on", "取消静音", "打开声音", "恢复声音"]),
        .fixed(.setMute(true), .containing, ["mute", "静音", "关闭声音", "关掉声音"]),
        .fixed(.turnOff, .containing, ["turn off the tv", "turn the tv off", "tv off", "power off", "关电视", "关闭电视", "关掉电视", "关机"]),
        .fixed(.wake, .containing, ["turn on the tv", "turn the tv on", "tv on", "power on", "开电视", "打开电视", "开机"]),
        .volume,
        .fixed(.volumeStep(up: true), .containing, ["volume up", "turn it up", "turn up the volume", "turn the volume up", "louder", "increase the volume",
                                                    "音量加", "音量大", "音量调大", "调大音量", "大声", "声音大", "加大音量", "增大音量"]),
        .fixed(.volumeStep(up: false), .containing, ["volume down", "turn it down", "turn down the volume", "turn the volume down", "quieter", "softer",
                                                     "lower the volume", "decrease the volume", "音量减", "音量小", "音量调小", "调小音量", "小声", "声音小", "减小音量", "降低音量"]),
        .input,
        .launch,
        .fixed(.playback(.pause), .exactly, ["pause", "暂停", "暂停播放"]),
        .fixed(.playback(.play), .exactly, ["play", "resume", "continue", "播放", "继续", "继续播放", "开始播放"]),
        .fixed(.press(.home), .exactly, ["home", "go home", "主页", "首页", "回到主页"]),
        .fixed(.press(.back), .exactly, ["back", "go back", "返回"]),
        .fixed(.press(.ok), .exactly, ["ok", "okay", "select", "确定", "确认"]),
        .fixed(.press(.up), .exactly, ["up", "上"]),
        .fixed(.press(.down), .exactly, ["down", "下"]),
        .fixed(.press(.left), .exactly, ["left", "左"]),
        .fixed(.press(.right), .exactly, ["right", "右"]),
        .fixed(.press(.settings), .exactly, ["settings", "设置"]),
        .fixed(.press(.rewind), .exactly, ["rewind", "快退"]),
        .fixed(.press(.fastForward), .exactly, ["fast forward", "快进"]),
        .bareName,
    ]

    private static let inputVerbs = ["switch input to ", "change input to ", "switch to ", "change to ", "切换输入到", "切换到", "切到", "换到"]
    private static let launchVerbs = ["open ", "launch ", "start ", "go to ", "打开", "启动", "进入", "开"]
    private static let leadingFillers = ["please ", "hey ", "请", "帮我", "给我"]
    private static let trailingFillers = [" please", "一下", "吧", "啊", "呀"]

    private static func normalize(_ transcript: String) -> String {
        let spaced = String(transcript.lowercased().map { $0.isPunctuation || $0.isSymbol ? " " : $0 })
        var text = spaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var changed = true
        while changed {
            changed = false
            if let filler = leadingFillers.first(where: text.hasPrefix) {
                text = String(text.dropFirst(filler.count)).trimmingCharacters(in: .whitespaces); changed = true
            } else if let filler = trailingFillers.first(where: text.hasSuffix) {
                text = String(text.dropLast(filler.count)).trimmingCharacters(in: .whitespaces); changed = true
            }
        }
        return text
    }

    private static func contains(_ text: String, _ phrase: String) -> Bool {
        phrase.contains { $0.isASCII && $0.isLetter } ? (" " + text + " ").contains(" " + phrase + " ") : text.contains(phrase)
    }

    private static func rest(of text: String, after verbs: [String]) -> String? {
        guard let verb = verbs.sorted(by: { $0.count > $1.count }).first(where: text.hasPrefix) else { return nil }
        let name = text.dropFirst(verb.count).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    // MARK: Volume level

    private static let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
    private static let levelFillers = ["设置为", "设置成", "调到", "调至", "调成", "设为", "设置", "设", "调", "到", "为", "成", "是", "在", "set", "to", "at", "is", "level"]

    /// "volume"/"音量"/"声音", optional filler words, then nothing but a number: "volume up by 5" is a step, not level 5.
    private static func spokenLevel(_ text: String) -> Int? {
        for keyword in ["volume", "音量", "声音"] {
            guard let range = text.range(of: keyword) else { continue }
            let tail = text[range.upperBound...]
            guard let start = tail.firstIndex(where: { $0.isASCII && $0.isNumber || digits[$0] != nil || "十百".contains($0) }) else { continue }
            var gap = String(tail[..<start])
            for filler in levelFillers.sorted(by: { $0.count > $1.count }) { gap = gap.replacingOccurrences(of: filler, with: " ") }
            guard gap.allSatisfy(\.isWhitespace) else { continue }
            let number = tail[start...].trimmingCharacters(in: .whitespaces)
            let level = number.allSatisfy({ $0.isASCII && $0.isNumber }) ? Int(number) ?? 100 : chineseNumber(number)
            if let level { return max(0, min(100, level)) }
        }
        return nil
    }

    private static func chineseNumber(_ text: String) -> Int? {
        var total = 0, current = 0
        for character in text {
            if let digit = digits[character] { current = digit }
            else if character == "十" || character == "百" {
                total += max(current, 1) * (character == "十" ? 10 : 100); current = 0
            } else { return nil }
        }
        return total + current
    }

    // MARK: Names

    private static func key(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// 1 equal, 2 title starts with the spoken name, 3 title contains it, 4 the spoken text contains a title of 3+ characters.
    private static func tier(_ spoken: String, _ title: String) -> Int? {
        if title == spoken { return 1 }
        if title.hasPrefix(spoken) { return 2 }
        if title.contains(spoken) { return 3 }
        if title.count >= 3, spoken.contains(title) { return 4 }
        return nil
    }

    private static func bestMatch<T>(_ spoken: String, _ items: [T], title: (T) -> String, keys: (T) -> [String], bare: Bool = false) -> T? {
        let spokenKey = key(spoken)
        guard spokenKey.count >= 2 else { return nil }
        let ranked = items.compactMap { item -> (item: T, tier: Int)? in
            guard let tier = keys(item).compactMap({ tier(spokenKey, $0) }).min(), !bare || tier <= 2 else { return nil }
            return (item, tier)
        }
        return ranked.min { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            let (x, y) = (title(a.item), title(b.item))
            return x.count != y.count ? x.count < y.count : x < y
        }?.item
    }
}

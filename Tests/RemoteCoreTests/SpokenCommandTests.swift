import XCTest
@testable import RemoteCore

final class SpokenCommandTests: XCTestCase {
    private let apps = [
        InstalledApp(id: "org.jellyfin.webos", title: "Jellyfin"),
        InstalledApp(id: "youtube.leanback.v4", title: "YouTube AdFree"),
        InstalledApp(id: "netflix", title: "Netflix"),
        InstalledApp(id: "cdp-30", title: "哔哩哔哩"),
        InstalledApp(id: "com.palm.app.settings", title: "Settings"),
        InstalledApp(id: "com.google.play", title: "Google Play"),
    ]
    private let inputs = [
        TVInput(id: "HDMI_1", title: "HDMI 1", connected: true),
        TVInput(id: "HDMI_2", title: "AV Receiver", connected: false),
    ]

    private func parse(_ text: String) -> TVCommand? { SpokenCommand.parse(text, apps: apps, inputs: inputs) }
    private func assertParses(_ phrases: [String], to command: TVCommand, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        for phrase in phrases { XCTAssertEqual(parse(phrase), command, "\"\(phrase)\": \(why)", file: file, line: line) }
    }

    func testUnmuteIsNotMuteBecauseTheWordsOverlap() {
        assertParses(["unmute", "turn on the sound", "取消静音", "打开声音", "恢复声音"], to: .setMute(false), "Muting when asked to unmute would silence a TV the user wants to hear")
    }

    func testMuteInBothLanguages() {
        assertParses(["mute", "Mute the TV", "静音", "关闭声音", "关掉声音"], to: .setMute(true), "Mute must work in either language")
    }

    func testTurnOffIsDetectedSoTheAppCanAskBeforePoweringDown() {
        assertParses(["turn off the TV", "turn the tv off", "power off", "关电视", "关闭电视", "关机"], to: .turnOff, "A misheard sentence must not skip the confirmation path")
    }

    func testTurnOnTheTVWakesAndDoesNotTryToLaunchAnApp() {
        assertParses(["turn on the TV", "tv on", "开电视", "打开电视", "开机"], to: .wake, "\"打开\" is also the launch verb, but the TV is not an app")
    }

    func testPowerAndSoundPhrasesBeatAnAppWhoseTitleContainsTheSameWords() {
        let apps = self.apps + [InstalledApp(id: "livetv", title: "直播电视"), InstalledApp(id: "voice.show", title: "中国好声音")]
        let parse = { SpokenCommand.parse($0, apps: apps, inputs: self.inputs) }
        XCTAssertEqual(parse("打开电视"), .wake, "Wake must stay above .launch in rules: 打开 is also the launch verb, and 直播电视 contains 电视")
        XCTAssertEqual(parse("开电视"), .wake, "开 is a launch verb too")
        XCTAssertEqual(parse("打开声音"), .setMute(false), "Unmute must stay above .launch: 中国好声音 contains 声音")
        XCTAssertEqual(parse("打开直播电视"), .launch(appID: "livetv"), "Saying the app's whole title still opens it")
    }

    func testSetVolumeReadsDigitsAndChineseNumerals() {
        XCTAssertEqual(parse("set the volume to 20"), .setVolume(20))
        XCTAssertEqual(parse("音量调到20"), .setVolume(20))
        XCTAssertEqual(parse("音量调到二十"), .setVolume(20), "Mandarin speech recognition often writes numerals as characters")
        XCTAssertEqual(parse("声音调到十五"), .setVolume(15))
        XCTAssertEqual(parse("音量调到二十五"), .setVolume(25))
        XCTAssertEqual(parse("音量调到一百"), .setVolume(100))
        XCTAssertEqual(parse("音量调到零"), .setVolume(0))
        XCTAssertEqual(parse("音量调到20%"), .setVolume(20), "Dictation adds a percent sign")
    }

    func testVolumeAboveTheRangeClampsBecauseTheTVRejectsItOtherwise() {
        XCTAssertEqual(parse("volume 150"), .setVolume(100))
    }

    func testVolumeWordsWithoutANumberStepInsteadOfSettingALevel() {
        assertParses(["volume up", "louder", "turn the volume up", "音量调大", "大声一点", "调大音量"], to: .volumeStep(up: true), "No level was spoken, so it is a step")
        assertParses(["volume down", "quieter", "lower the volume", "音量调小", "小声", "降低音量"], to: .volumeStep(up: false), "No level was spoken, so it is a step")
    }

    func testVolumeUpByANumberIsStillAStepBecauseTheNumberIsNotALevel() {
        XCTAssertEqual(parse("turn the volume up by 5"), .volumeStep(up: true), "\"up by 5\" must not become volume 5")
    }

    func testSwitchInputMatchesTheTitleOrTheIDWithSpaces() {
        XCTAssertEqual(parse("switch to AV receiver"), .switchInput(id: "HDMI_2"))
        XCTAssertEqual(parse("切换到HDMI 2"), .switchInput(id: "HDMI_2"), "The input id HDMI_2 is what people say even when the TV labels it AV Receiver")
        XCTAssertEqual(parse("change input to hdmi 1"), .switchInput(id: "HDMI_1"))
        XCTAssertEqual(parse("切到hdmi1"), .switchInput(id: "HDMI_1"))
    }

    func testBareInputNameSwitchesWithoutAVerb() {
        XCTAssertEqual(parse("hdmi 1"), .switchInput(id: "HDMI_1"))
        XCTAssertEqual(parse("AV receiver"), .switchInput(id: "HDMI_2"))
    }

    func testLaunchFindsAppsByLooseSpokenName() {
        XCTAssertEqual(parse("open Jellyfin"), .launch(appID: "org.jellyfin.webos"))
        XCTAssertEqual(parse("open jellyfin on the tv"), .launch(appID: "org.jellyfin.webos"), "People add filler after the name")
        XCTAssertEqual(parse("open you tube"), .launch(appID: "youtube.leanback.v4"), "Speech recognition splits YouTube into two words and the title has a suffix")
        XCTAssertEqual(parse("打开哔哩哔哩"), .launch(appID: "cdp-30"))
        XCTAssertEqual(parse("开netflix"), .launch(appID: "netflix"))
        XCTAssertEqual(parse("launch Netflix"), .launch(appID: "netflix"))
    }

    func testOpenGooglePlayLaunchesTheAppAndIsNotPlayback() {
        XCTAssertEqual(parse("open google play"), .launch(appID: "com.google.play"), "The word play must not win over the app name")
    }

    func testOpenSettingsLaunchesTheAppButBareSettingsPressesTheTVKey() {
        XCTAssertEqual(parse("open settings"), .launch(appID: "com.palm.app.settings"))
        XCTAssertEqual(parse("settings"), .press(.settings))
    }

    func testBareAppNameLaunches() {
        XCTAssertEqual(parse("Netflix"), .launch(appID: "netflix"))
        XCTAssertEqual(parse("youtube"), .launch(appID: "youtube.leanback.v4"))
    }

    func testPlaybackAndNavigationWordsMatchOnlyWhenTheyAreTheWholeSentence() {
        assertParses(["pause", "暂停"], to: .playback(.pause), "Pause is a media key")
        assertParses(["play", "resume", "播放", "继续"], to: .playback(.play), "Play is a media key")
        assertParses(["home", "go home", "主页", "回到主页"], to: .press(.home), "Home key")
        assertParses(["back", "go back", "返回"], to: .press(.back), "Back key")
        assertParses(["ok", "okay", "确定"], to: .press(.ok), "OK key")
        assertParses(["up", "上"], to: .press(.up), "Arrow up")
        assertParses(["down", "下"], to: .press(.down), "A single character is a whole command here")
        assertParses(["left", "左"], to: .press(.left), "Arrow left")
        assertParses(["right", "右"], to: .press(.right), "Arrow right")
        assertParses(["rewind", "快退"], to: .press(.rewind), "Rewind key")
        assertParses(["fast forward", "快进"], to: .press(.fastForward), "Fast-forward key")
    }

    func testSwitchToAnAppNameOpensItBecausePeopleSayItThatWay() {
        XCTAssertEqual(parse("切换到Netflix"), .launch(appID: "netflix"))
        XCTAssertEqual(parse("switch to YouTube"), .launch(appID: "youtube.leanback.v4"))
        XCTAssertEqual(parse("切换到HDMI 1"), .switchInput(id: "HDMI_1"), "An input still wins when the name is an input")
    }

    func testTrailingMandarinParticlesAndPlaybackWordsStillMatch() {
        XCTAssertEqual(parse("暂停一下"), .playback(.pause), "\"一下\" softens a request and changes nothing")
        XCTAssertEqual(parse("音量调到20吧"), .setVolume(20))
        XCTAssertEqual(parse("暂停播放"), .playback(.pause))
        XCTAssertEqual(parse("继续播放"), .playback(.play))
        XCTAssertEqual(parse("开始播放"), .playback(.play), "\"开\" is also the launch verb, and no app is called 始播放")
    }

    func testFillerWordsAndPunctuationAreIgnored() {
        XCTAssertEqual(parse("Please open Netflix."), .launch(appID: "netflix"))
        XCTAssertEqual(parse("hey open netflix please"), .launch(appID: "netflix"))
        XCTAssertEqual(parse("请打开Netflix！"), .launch(appID: "netflix"))
        XCTAssertEqual(parse("帮我静音"), .setMute(true))
        XCTAssertEqual(parse("  Volume   up  "), .volumeStep(up: true))
    }

    func testUnknownOrTooShortSpeechIsNotGuessed() {
        XCTAssertNil(parse("what is the weather"), "A wrong guess would launch or change something the user did not ask for")
        XCTAssertNil(parse("open banana smoothie"))
        XCTAssertNil(parse("open a"), "One letter is too little to name an app")
        XCTAssertNil(parse("今天天气怎么样"))
        XCTAssertNil(parse(""))
        XCTAssertNil(parse("请"))
    }

    func testEmptyCatalogsStillAnswerFixedCommands() {
        XCTAssertEqual(SpokenCommand.parse("mute", apps: [], inputs: []), .setMute(true))
        XCTAssertNil(SpokenCommand.parse("open netflix", apps: [], inputs: []), "Unknown apps are not launched")
    }

    func testVoiceLanguageUsesTheRecognizerLocaleCodes() {
        XCTAssertEqual(VoiceLanguage.english.rawValue, "en-US")
        XCTAssertEqual(VoiceLanguage.mandarin.rawValue, "zh-CN")
    }
}

import XCTest
@testable import RemoteCore

final class TVCommandTests: XCTestCase {
    private func sent(_ command: TVCommand) throws -> (uri: String, payload: NSDictionary) {
        let request = try XCTUnwrap(command.request)
        return (request.uri, request.payload as NSDictionary)
    }

    func testSetVolumeSendsTheLevelAndClampsWhatSiriMayHear() throws {
        XCTAssertEqual(try sent(.setVolume(20)).payload, ["volume": 20])
        XCTAssertEqual(try sent(.setVolume(140)).payload, ["volume": 100], "A spoken 140 must not be sent to the TV as is")
        XCTAssertEqual(try sent(.setVolume(-5)).payload, ["volume": 0])
        XCTAssertEqual(try sent(.setVolume(0)).uri, "audio/setVolume")
    }

    func testVolumeStepRepeatsBecauseOneRemoteStepIsBarelyAudible() throws {
        XCTAssertEqual(try sent(.volumeStep(up: true)).uri, "audio/volumeUp")
        XCTAssertEqual(try sent(.volumeStep(up: false)).uri, "audio/volumeDown")
        XCTAssertEqual(TVCommand.volumeStep(up: true).repeats, 5)
        XCTAssertEqual(TVCommand.setVolume(10).repeats, 1)
        XCTAssertEqual(TVCommand.turnOff.repeats, 1)
    }

    func testMuteLaunchAndInputCarryTheKeysTheTVExpects() throws {
        XCTAssertEqual(try sent(.setMute(true)).payload, ["mute": true])
        XCTAssertEqual(try sent(.setMute(false)).payload, ["mute": false])
        XCTAssertEqual(try sent(.launch(appID: "netflix")).uri, "system.launcher/launch")
        XCTAssertEqual(try sent(.launch(appID: "netflix")).payload, ["id": "netflix"])
        XCTAssertEqual(try sent(.switchInput(id: "HDMI_2")).uri, "tv/switchInput")
        XCTAssertEqual(try sent(.switchInput(id: "HDMI_2")).payload, ["inputId": "HDMI_2"])
    }

    func testPowerAndPlaybackUseTheirServices() throws {
        XCTAssertEqual(try sent(.turnOff).uri, "system/turnOff")
        XCTAssertEqual(try sent(.playback(.play)).uri, "media.controls/play")
        XCTAssertEqual(try sent(.playback(.pause)).uri, "media.controls/pause")
    }

    func testNavigationKeysTravelOnThePointerSocketAndVolumeKeysDoNot() throws {
        XCTAssertNil(TVCommand.press(.home).request, "Home is a pointer frame, not an SSAP request")
        XCTAssertNil(TVCommand.press(.ok).request)
        XCTAssertEqual(try sent(.press(.volumeUp)).uri, "audio/volumeUp", "The TV drops volume keys on the pointer socket")
        XCTAssertNil(TVCommand.wake.request, "Wake-on-LAN needs no connection")
    }
}

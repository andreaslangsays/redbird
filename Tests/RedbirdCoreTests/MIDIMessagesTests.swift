import XCTest
@testable import RedbirdCore

final class MIDIMessagesTests: XCTestCase {
    func testMIDIChannelVoiceDecodeAndZeroVelocityNoteOff() {
        XCTAssertEqual(MIDIMessage.decode(status: 0x92, data1: 60, data2: 100), .noteOn(channel: 3, note: 60, velocity: 100))
        XCTAssertEqual(MIDIMessage.decode(status: 0x92, data1: 60, data2: 0), .noteOff(channel: 3, note: 60))
        XCTAssertEqual(MIDIMessage.decode(status: 0xB0, data1: 74, data2: 63), .controlChange(channel: 1, controller: 74, value: 63))
        XCTAssertNil(MIDIMessage.decode(status: 0xF8, data1: 0, data2: 0))
        XCTAssertNil(MIDIMessage.decode(status: 0x90, data1: 128, data2: 100))
    }
    func testArturiaRelativeModesAndNeutralZero() {
        for (mode, minus, plus) in [(MIDIEncoderMode.relative1, UInt8(63), UInt8(65)), (.relative2, 127, 1), (.relative3, 15, 17)] {
            XCTAssertEqual(mode.normalizedValue(raw: minus, current: 0.5), 0.5 - 1.0/127, accuracy: 0.00001)
            XCTAssertEqual(mode.normalizedValue(raw: plus, current: 0.5), 0.5 + 1.0/127, accuracy: 0.00001)
            XCTAssertEqual(mode.normalizedValue(raw: 0, current: 0.5), 0.5)
        }
        XCTAssertEqual(MIDIEncoderMode.absolute.normalizedValue(raw: 127, current: 0.2), 1)
    }
    func testPreviousSettingsLoadWithoutLosingBalance() throws {
        let data = Data(#"{"version":1,"unitTrims":[0,0,4.5,0],"bassRanges":[{"minimum":0,"maximum":1},{"minimum":0,"maximum":1},{"minimum":0,"maximum":1},{"minimum":0,"maximum":1},{"minimum":0,"maximum":1},{"minimum":0,"maximum":1}],"midiChannel":9}"#.utf8)
        let profile = try JSONDecoder().decode(SettingsProfile.self, from: data)
        XCTAssertEqual(profile.unitTrims[2], 4.5); XCTAssertEqual(profile.midiChannel, 9)
        XCTAssertTrue(profile.isValid); XCTAssertEqual(profile.midi.noteTarget, 0)
    }
}

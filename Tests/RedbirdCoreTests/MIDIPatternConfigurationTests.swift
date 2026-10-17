import XCTest
import RedbirdCore

final class MIDIPatternConfigurationTests: XCTestCase {
    private func object(_ configuration: MIDIConfiguration) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any])
    }
    func testExistingMIDIProfilesDefaultToDisabledPatternTrigger() throws {
        let config = try JSONDecoder().decode(MIDIConfiguration.self, from: Data(#"{"noteTarget":2,"padBaseNote":40}"#.utf8))
        XCTAssertTrue(config.isValid)
        XCTAssertEqual(config.noteTarget, 2); XCTAssertEqual(config.padBaseNote, 40)
        let saved = try object(config)
        XCTAssertEqual(saved["patternTriggerTarget"] as? String, "off")
        XCTAssertEqual(saved["patternTriggerChannel"] as? Int, 10)
        XCTAssertEqual(saved["patternTriggerBaseNote"] as? Int, 36)
    }
    func testTriggerSettingsRoundTripAndValidateCompleteTwelveNoteRange() throws {
        for target in ["off", "activeUnit", "allUnits"] {
            let raw: [String: Any] = ["patternTriggerTarget": target, "patternTriggerChannel": 16, "patternTriggerBaseNote": 116]
            let config = try JSONDecoder().decode(MIDIConfiguration.self, from: JSONSerialization.data(withJSONObject: raw))
            XCTAssertTrue(config.isValid)
            let saved = try object(config)
            XCTAssertEqual(saved["patternTriggerTarget"] as? String, target)
            XCTAssertEqual(saved["patternTriggerChannel"] as? Int, 16)
            XCTAssertEqual(saved["patternTriggerBaseNote"] as? Int, 116)
        }
        for raw in [["patternTriggerChannel": -1], ["patternTriggerChannel": 17], ["patternTriggerBaseNote": 117]] {
            let config = try JSONDecoder().decode(MIDIConfiguration.self, from: JSONSerialization.data(withJSONObject: raw))
            XCTAssertFalse(config.isValid)
        }
    }
}

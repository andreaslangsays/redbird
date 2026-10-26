import XCTest
@testable import RedbirdCore

final class ComputerKeyboardLayoutTests: XCTestCase {
    func testEveryWhiteAndBlackKeyUsesTheRequestedGermanPianoLayout() {
        for (key, offset) in zip(Array("asdfghjklöä"), [0,2,4,5,7,9,11,12,14,16,17]) {
            XCTAssertEqual(ComputerKeyboardLayout.semitone(for: String(key)), offset)
            XCTAssertEqual(ComputerKeyboardLayout.note(for: String(key), octave: 2), 36+offset)
        }
        for (key, offset) in zip(Array("wetz uop".replacingOccurrences(of: " ", with: "")), [1,3,6,8,10,13,15]) {
            XCTAssertEqual(ComputerKeyboardLayout.semitone(for: String(key)), offset)
        }
        XCTAssertEqual(ComputerKeyboardLayout.semitone(for: "Ö"), 16)
        XCTAssertEqual(ComputerKeyboardLayout.semitone(for: "Ä"), 17)
        for key in ["q","r","v","1"," ","ab",""] { XCTAssertNil(ComputerKeyboardLayout.semitone(for:key)) }
    }
    func testDrumsHaveElevenFixedWhiteKeysAndNoBlackKeys() {
        for (index,key) in Array("asdfghjklöä").enumerated() {
            XCTAssertEqual(ComputerKeyboardLayout.drumInstrument(for: String(key)), index+1)
        }
        for key in ["w","e","t","z","u","o","p","y","x"] { XCTAssertNil(ComputerKeyboardLayout.drumInstrument(for:key)) }
        XCTAssertEqual(ComputerKeyboardLayout.octaveShift(for:"y"), -1)
        XCTAssertEqual(ComputerKeyboardLayout.octaveShift(for:"x"), 1)
    }
    func testPitchesStayWithinMIDIRangeAndRejectInvalidOctaves() {
        XCTAssertEqual(ComputerKeyboardLayout.note(for:"a",octave:1),24)
        XCTAssertEqual(ComputerKeyboardLayout.note(for:"ä",octave:8),125)
        XCTAssertNil(ComputerKeyboardLayout.note(for:"a",octave:0))
        XCTAssertNil(ComputerKeyboardLayout.note(for:"a",octave:9))
    }
    func testOldSettingsGetIndependentDefaultOctavesAndInvalidValuesAreRejected() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SettingsProfile())) as! [String:Any]
        json.removeValue(forKey:"computerKeyboardOctaves")
        let migrated = try JSONDecoder().decode(SettingsProfile.self,from:JSONSerialization.data(withJSONObject:json))
        let encoded = try JSONSerialization.jsonObject(with:JSONEncoder().encode(migrated)) as! [String:Any]
        XCTAssertEqual(encoded["computerKeyboardOctaves"] as? [Int],[2,3])
        for invalid in [[0,3],[2,9],[2],[2,3,4]] {
            json["computerKeyboardOctaves"] = invalid
            let value = try JSONDecoder().decode(SettingsProfile.self,from:JSONSerialization.data(withJSONObject:json))
            XCTAssertFalse(value.isValid)
        }
    }
}

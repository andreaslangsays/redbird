import XCTest
@testable import Redbird

final class AudioOutputDeviceTests: XCTestCase {
    func testSelectionUsesPersistentUIDAndFallsBackToSystemDefault() {
        let speakers = AudioOutputDevice(id: 1, uid: "speakers", name: "Speakers", sampleRate: 48000)
        let interface = AudioOutputDevice(id: 7, uid: "usb", name: "Interface", sampleRate: 44100)
        XCTAssertEqual(AudioOutputDevices.resolve(uid: "usb", devices: [speakers, interface], defaultID: 1), interface)
        XCTAssertEqual(AudioOutputDevices.resolve(uid: nil, devices: [speakers, interface], defaultID: 1), speakers)
        XCTAssertEqual(AudioOutputDevices.resolve(uid: "disconnected", devices: [speakers], defaultID: 1), speakers)
        XCTAssertNil(AudioOutputDevices.resolve(uid: nil, devices: [], defaultID: 1))
    }
}

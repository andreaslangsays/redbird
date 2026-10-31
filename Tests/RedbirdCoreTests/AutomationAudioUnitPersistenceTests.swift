import XCTest
import AudioToolbox
@testable import RedbirdCore

final class AutomationAudioUnitPersistenceTests: XCTestCase {
    func testClosedEditorSaveDrainsActiveTakeAndRestoresIt() throws {
        let helper = AudioUnitRenderTests(), au = try helper.unit(), restored = try helper.unit()
        defer { au.deallocateRenderResources(); restored.deallocateRenderResources() }
        XCTAssertTrue(au.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 4)], [], [], []], mode: .song)))
        _ = helper.render(au, frames: 1)
        try au.automationSession.setArmed(owner: .fxMaster, armed: true)
        _ = au.kernel.mailbox.trySubmit(.play(generation: au.kernel.mailbox.transportGeneration))
        _ = helper.render(au, sampleTime: 1)
        au.setParameter(.fxMasterVolume, value: 0.37)
        _ = helper.render(au, sampleTime: 257)
        let state = try XCTUnwrap(au.fullState)
        let data = try XCTUnwrap(state["rackSong"] as? Data)
        let saved = try RackDocumentCodec.decodeSong(data)
        XCTAssertEqual(saved.version, 7)
        XCTAssertEqual(saved.automation?.tracks[4].lanes.first?.points.last?.value, 0.37)
        XCTAssertNotEqual(au.automationSession.synchronize().armedMask & 16, 0)
        restored.fullState = state
        XCTAssertNil(restored.stateError)
        XCTAssertEqual(restored.currentSong().automation, saved.automation)
        XCTAssertEqual(restored.automationSession.synchronize().armedMask, 0)
        au.setParameter(.fxMasterVolume, value: 0.19)
        _ = helper.render(au, sampleTime: 513)
        au.kernel.mailbox.requestStop()
        _ = helper.render(au, sampleTime: 769)
        XCTAssertEqual(au.currentSong().automation?.tracks[4].lanes.first?.points.last?.value, 0.19)
    }
}

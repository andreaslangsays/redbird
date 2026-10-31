import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class AutomationControllerTests: XCTestCase {
    func testPlaybackFeedbackNeverReentersAudioOrHost() {
        let mailbox = EngineMailbox(), controller = EngineController(mailbox: EngineMailbox())
        let local = EngineController(mailbox: mailbox)
        local.withParameterSource(.playback) {
            local.setParameter(.s1Cutoff, value: 0.2)
            local.setMixerConfiguration(MixerConfiguration())
        }
        local.flushPending()
        XCTAssertNil(mailbox.pop())
        var hostWrites = 0
        controller.parameterSink = { _, _ in hostWrites += 1 }
        controller.mixerSink = { _ in hostWrites += 1; return true }
        controller.withParameterSource(.playback) {
            controller.setParameter(.s2Engine, value: 2)
            controller.setMixerConfiguration(MixerConfiguration())
        }
        XCTAssertEqual(hostWrites, 0)
    }

    func testRestoreSourceSurvivesMailboxBackpressure() {
        let mailbox = EngineMailbox()
        let local = EngineController(mailbox: mailbox)
        for _ in 0..<1024 { XCTAssertTrue(mailbox.trySubmit(.testValue(0))) }
        local.withParameterSource(.restore) { local.setParameter(.s1Cutoff, value: 0.7) }
        for _ in 0..<1024 { _ = mailbox.pop() }
        local.flushPending()
        XCTAssertEqual(mailbox.pop()?.storage.reserved, ParameterChangeSource.restore.rawValue)
        local.setParameter(.s1Cutoff, value: 0.4)
        XCTAssertEqual(mailbox.pop()?.storage.reserved, ParameterChangeSource.manual.rawValue)
    }
}

import XCTest
@testable import RedbirdCore

final class AutomationHostSessionTests: XCTestCase {
    private func segment(_ runtime: AutomationRuntime, beat: Double, playing: Bool = true) {
        runtime.begin(beat: beat, playing: playing)
        runtime.complete(beat: beat, playing: playing)
    }
    func testArmingEnablesTrackAndKeepsCachedArmUntilConfigurationApplied() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        segment(runtime, beat: 0)
        try session.setArmed(owner: .synthOne, armed: true)
        XCTAssertEqual(session.synchronize().armedMask, 1)
        XCTAssertTrue(session.synchronize().document.tracks[0].enabled)
        segment(runtime, beat: 1)
        runtime.finish(.songEnd)
        runtime.complete(beat: 2, playing: false)
        XCTAssertEqual(session.synchronize().armedMask, 0)
        XCTAssertTrue(session.synchronize().canUndo)
    }
    func testOneConsumerSaveIsProvisionalAndTerminalCommitsOneUndo() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        try session.setArmed(owner: .synthOne, armed: true)
        runtime.begin(beat: 1, playing: true)
        runtime.change(.s1Cutoff, 0.6, source: .manual)
        // An incomplete render segment must never appear in a saved document.
        XCTAssertTrue(try session.snapshotForSaving()?.tracks[0].lanes.isEmpty ?? true)
        runtime.complete(beat: 2, playing: true)
        let saved = try XCTUnwrap(session.snapshotForSaving())
        XCTAssertEqual(saved.tracks[0].lanes[0].points, [.init(beat: 1, value: 0.6)])
        XCTAssertTrue(session.synchronize().document.tracks[0].lanes.isEmpty)
        XCTAssertFalse(session.synchronize().canUndo)
        runtime.begin(beat: 3, playing: true)
        runtime.change(.s1Cutoff, 0.8, source: .manual)
        runtime.finish(.stop)
        runtime.complete(beat: 3, playing: false)
        let committed = session.synchronize()
        XCTAssertEqual(committed.document.tracks[0].lanes[0].points.count, 2)
        XCTAssertFalse(committed.canUndo) // pending until audio adopts the acknowledgement bank
        segment(runtime, beat: 3, playing: false)
        XCTAssertTrue(session.synchronize().canUndo)
        try session.undo()
        XCTAssertTrue(session.synchronize().document.tracks[0].lanes.isEmpty)
        try session.redo()
        XCTAssertEqual(session.synchronize().document.tracks[0].lanes[0].points.count, 2)
    }
    func testLoadRejectsInvalidAtomicallyAndClearsArmsHistoryAndStaleCapture() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        try session.setArmed(owner: .synthOne, armed: true)
        segment(runtime, beat: 0)
        runtime.begin(beat: 1, playing: true)
        runtime.change(.s1Cutoff, 0.7, source: .manual)
        runtime.complete(beat: 1, playing: true)
        XCTAssertThrowsError(try session.load(.init(tracks: [])))
        XCTAssertEqual(session.synchronize().armedMask, 1)
        try session.load(nil)
        segment(runtime, beat: 0, playing: false)
        let loaded = session.synchronize()
        XCTAssertEqual(loaded.document, SongAutomationDocument())
        XCTAssertEqual(loaded.armedMask, 0)
        XCTAssertFalse(loaded.canUndo)
        XCTAssertNil(try session.snapshotForSaving())
    }
    func testRuntimeReplacementPreservesProvisionalTakeAndIndependentOwners() throws {
        let old = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(old)
        try session.setArmed(owner: .synthOne, armed: true)
        try session.setArmed(owner: .tr909, armed: true)
        old.begin(beat: 1, playing: true)
        old.change(.s1Engine, 3, source: .manual)
        old.change(.d9CompMix, 0.25, source: .manual)
        old.complete(beat: 2, playing: true)
        let next = AutomationRuntime()
        try session.replaceRuntime(next)
        let snapshot = session.synchronize()
        XCTAssertEqual(snapshot.armedMask, 0)
        XCTAssertEqual(snapshot.document.tracks[0].lanes[0].address, ParameterID.s1Engine.automationAddress)
        XCTAssertEqual(snapshot.document.tracks[3].lanes[0].address, ParameterID.d9CompMix.automationAddress)
        XCTAssertEqual(snapshot.document.totalPointCount, 2)
    }
    func testEnableDeleteUndoAndEmptySaveOmission() throws {
        let session = AutomationHostSession(runtime: AutomationRuntime())
        XCTAssertNil(try session.snapshotForSaving())
        try session.setEnabled(owner: .fxMaster, enabled: true)
        XCTAssertNotNil(try session.snapshotForSaving())
        XCTAssertTrue(session.synchronize().canUndo)
        try session.undo()
        XCTAssertNil(try session.snapshotForSaving())
        try session.redo()
        try session.clear(owner: .fxMaster)
        XCTAssertTrue(session.synchronize().document.tracks[4].enabled)
    }
    func testSaveAtExactManualEndPreservesExistingBaselineAndLaterRegion() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        var old = SongAutomationDocument()
        old.tracks[0] = .init(enabled: true, lanes: [.init(address: ParameterID.s1Cutoff.automationAddress!, baseValue: 0.05, points: [.init(beat: 0, value: 0.1), .init(beat: 4, value: 0.2), .init(beat: 8, value: 0.8)])])
        try session.load(old)
        try session.setArmed(owner: .synthOne, armed: true)
        runtime.begin(beat: 2, playing: true)
        runtime.change(.s1Cutoff, 0.5, source: .manual)
        runtime.complete(beat: 3, playing: true)
        runtime.begin(beat: 4, playing: true)
        runtime.change(.s1Cutoff, 0.6, source: .manual)
        runtime.complete(beat: 4, playing: true)
        let provisional = try XCTUnwrap(session.snapshotForSaving())
        XCTAssertEqual(provisional.tracks[0].lanes[0].baseValue, 0.05)
        XCTAssertEqual(provisional.tracks[0].lanes[0].points, [.init(beat: 0, value: 0.1), .init(beat: 2, value: 0.5), .init(beat: 4, value: 0.6), .init(beat: 8, value: 0.8)])
        XCTAssertEqual(session.synchronize().document, old)
        runtime.finish(.stop)
        runtime.complete(beat: 4, playing: false)
        XCTAssertEqual(session.synchronize().document, provisional)
    }
    func testFirstPointUsesPreChangeBaseAndDisarmPreventsUndoUntilTerminalAdoption() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        try session.setArmed(owner: .synthTwo, armed: true)
        runtime.change(.s2Motion, 0.25, source: .restore)
        runtime.begin(beat: 1, playing: true)
        runtime.change(.s2Motion, 0.6, source: .manual)
        runtime.complete(beat: 2, playing: true)
        XCTAssertEqual(try session.snapshotForSaving()?.tracks[1].lanes[0].baseValue, 0.25)
        try session.disarmAll()
        XCTAssertFalse(session.synchronize().canUndo)
        runtime.begin(beat: 3, playing: true)
        runtime.complete(beat: 3, playing: true)
        _ = session.synchronize()
        XCTAssertThrowsError(try session.setArmed(owner: .synthTwo, armed: true))
        segment(runtime, beat: 4)
        XCTAssertTrue(session.synchronize().canUndo)
        try session.setArmed(owner: .synthTwo, armed: true)
        XCTAssertEqual(session.synchronize().armedMask, 2)
    }
    func testConcurrentHostReadersAndMutatorsAndBoundedHistory() throws {
        let session = AutomationHostSession(runtime: AutomationRuntime())
        let failures = NSLock()
        var errors: [String] = []
        DispatchQueue.concurrentPerform(iterations: 64) { index in
            do {
                try session.setEnabled(owner: .tr808, enabled: index.isMultiple(of: 2))
                _ = session.synchronize()
                _ = try session.snapshotForSaving()
            } catch {
                failures.lock(); errors.append(error.localizedDescription); failures.unlock()
            }
        }
        XCTAssertTrue(errors.isEmpty)
        try session.load(nil)
        for index in 0..<129 { try session.setEnabled(owner: .fxMaster, enabled: index.isMultiple(of: 2)) }
        for _ in 0..<128 { try session.undo() }
        XCTAssertFalse(session.synchronize().canUndo)
        XCTAssertTrue(session.synchronize().document.tracks[4].enabled)
    }
    func testCapacityStopsCaptureAndCommitsValidPartialInsteadOfLeavingPendingTake() throws {
        let runtime = AutomationRuntime(), session = AutomationHostSession(runtime: AutomationRuntime())
        try session.replaceRuntime(runtime)
        var old = SongAutomationDocument()
        let points = (0..<(SongAutomationDocument.maximumPoints - 1)).map { SongAutomationPoint(beat: Double($0) / 4, value: 0.2) }
        old.tracks[0].lanes = [.init(address: ParameterID.s1Cutoff.automationAddress!, baseValue: 0.1, points: points)]
        try session.load(old)
        try session.setArmed(owner: .synthTwo, armed: true)
        runtime.begin(beat: 1, playing: true)
        runtime.change(.s2Cutoff, 0.5, source: .manual)
        runtime.complete(beat: 1, playing: true)
        _ = session.synchronize()
        runtime.begin(beat: 2, playing: true)
        runtime.change(.s2Cutoff, 0.6, source: .manual)
        runtime.complete(beat: 2, playing: true)
        XCTAssertNotNil(session.synchronize().problem)
        XCTAssertEqual(session.synchronize().armedMask, 0)
        segment(runtime, beat: 3)
        let committed = session.synchronize()
        XCTAssertEqual(committed.document.totalPointCount, SongAutomationDocument.maximumPoints)
        XCTAssertEqual(committed.document.tracks[1].lanes[0].points, [.init(beat: 1, value: 0.5)])
        segment(runtime, beat: 4)
        XCTAssertEqual(session.synchronize().pendingMask, 0)
        XCTAssertTrue(session.synchronize().canUndo)
        XCTAssertNotNil(try session.snapshotForSaving())
    }
}

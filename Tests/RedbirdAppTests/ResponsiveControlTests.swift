import XCTest
import RedbirdCore
import RealtimeSupport
@testable import Redbird
@MainActor final class ResponsiveControlTests: XCTestCase {
    func testProductionHostPermanentlyDefaultsToNative() {
        let host = AudioEngine(startDevice: false, startPolling: false)
        XCTAssertTrue(host.soundEngineBackend == .cxxDirect || host.soundEngineBackend == .nativeReference)
    }
    func testPitchModeAuditionUsesClickedNoteBeforeEditCursorAdvances() {
        let state=TB303State();state.isPitchMode=true
        let audition=state.setPitchForCurrentStep(7)
        XCTAssertEqual(audition.note,7);XCTAssertEqual(audition.stepIndex,0)
        XCTAssertEqual(state.editStepIndex,1)
    }
    func testEachPatternEditPublishesExactlyOnce() {
        let bass = TB303State(), d8 = TR808State(), d9 = TR909State()
        var bassCount = 0, d8Count = 0, d9Count = 0
        bass.onPatternChanged = { _ in bassCount += 1 }
        d8.onPatternChanged = { _ in d8Count += 1 }
        d9.onPatternChanged = { _ in d9Count += 1 }
        bass.toggleAccentForCurrentStep(); d8.toggleStepForSelectedInstrument(step: 3); d9.handleStepClick(step: 3)
        XCTAssertEqual(bassCount, 1); XCTAssertEqual(d8Count, 1); XCTAssertEqual(d9Count, 1)
    }
    func testSingleEditKeepsOtherUnitsAndBulkBankChangesReachSnapshot() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        let first = try XCTUnwrap(host.controller.mailbox.claimSnapshot())
        let initialRevision = first.pointer.pointee.revision
        let otherPattern = rt_pattern(first.pointer, 1, 0)!.pointee.revision
        host.controller.mailbox.releaseSnapshot(first.token)
        host.synth1State.toggleAccentForCurrentStep()
        let edit = try XCTUnwrap(host.controller.mailbox.claimSnapshot())
        XCTAssertEqual(edit.pointer.pointee.revision, initialRevision+1)
        XCTAssertEqual(rt_pattern(edit.pointer, 1, 0)!.pointee.revision, otherPattern)
        host.controller.mailbox.releaseSnapshot(edit.token)
        var bank = host.synth1State.patterns
        bank[2].steps[0].note = 7; bank[8].steps[0].note = 9
        host.synth1State.patterns = bank
        let bulk = try XCTUnwrap(host.controller.mailbox.claimSnapshot())
        XCTAssertEqual(rt_step(rt_pattern(bulk.pointer, 0, 2)!, 0).note, 43)
        XCTAssertEqual(rt_step(rt_pattern(bulk.pointer, 0, 8)!, 0).note, 45)
        host.controller.mailbox.releaseSnapshot(bulk.token)
    }
    func testControlPublicationIsAcceptedByVeryNextOfflineBlock() throws {
        let host = AudioEngine(startDevice: false, startPolling: false)
        defer { host.shutdown() }
        var left = [Float](repeating: 0, count: 64), right = left
        host.renderOffline(frameCount: 64, left: &left, right: &right)
        var previous = RTTelemetry()
        XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle, &previous))
        var editTimes: [Double] = [], renderTimes: [Double] = []
        for iteration in 0..<1024 {
            let start = DispatchTime.now().uptimeNanoseconds
            switch iteration % 4 {
            case 0: host.synth1State.toggleAccentForCurrentStep()
            case 1: host.synth2State.toggleRestForCurrentStep()
            case 2: host.tr808State.toggleStepForSelectedInstrument(step: iteration % 16)
            default: host.tr909State.handleStepClick(step: iteration % 16)
            }
            let published = DispatchTime.now().uptimeNanoseconds
            host.renderOffline(frameCount: 64, left: &left, right: &right)
            let rendered = DispatchTime.now().uptimeNanoseconds
            var observed = RTTelemetry()
            XCTAssertTrue(rt_read_telemetry(host.controller.mailbox.handle, &observed))
            XCTAssertGreaterThan(observed.rackRevision, previous.rackRevision)
            previous = observed
            editTimes.append(Double(published-start)/1_000_000)
            renderTimes.append(Double(rendered-published)/1_000_000)
        }
        func stats(_ values: [Double]) -> [String: Double] {
            let sorted = values.sorted()
            return ["medianMS": sorted[sorted.count/2], "p999MS": sorted[sorted.count-2], "maxMS": sorted.last!]
        }
        let report: [String: Any] = ["events": editTimes.count, "hostEditToPublication": stats(editTimes),
            "nextOfflineBlock": stats(renderTimes), "uiTimerEnabled": false, "physicalInputLatencyMeasured": false]
        let json = try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])
        print("UI_CONTROL_PROBE=" + String(decoding: json, as: UTF8.self))
    }
    func testAllTrackVolumesReachAudioWithoutUITimer() throws {
        for unit in 0..<4 {
            let host = AudioEngine(startDevice: false, startPolling: false, backend: .nativeReference)
            host.synth1State.isMixOn = unit == 0; host.synth2State.isMixOn = unit == 1
            host.tr808State.isMixOn = unit == 2; host.tr909State.isMixOn = unit == 3
            host.fxState.delayOn = false
            host.startPlayback()
            var l = [Float](repeating: 0, count: 1024), r = l
            host.renderOffline(frameCount: 1024, left: &l, right: &r)
            XCTAssertGreaterThan(l.map(abs).max() ?? 0, 0)
            switch unit {
            case 0: host.synth1State.volume = 0
            case 1: host.synth2State.volume = 0
            case 2: host.tr808State.volume = 0
            default: host.tr909State.volume = 0
            }
            host.renderOffline(frameCount: 1024, left: &l, right: &r)
            XCTAssertTrue(l.suffix(512).allSatisfy { $0 == 0 }, "unit \(unit)")
            host.shutdown()
        }
    }
}

import XCTest
@testable import RedbirdCore

final class MIDILiveDSPTests: XCTestCase {
    func testPreviewCannotOverwriteAHeldLiveNote() throws {
        let samples = try RenderKernelTests.samples()
        let a = RenderKernel(backend: .cxxDirect), b = RenderKernel(backend: .cxxDirect)
        for kernel in [a, b] {
            try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: samples)
            XCTAssertTrue(kernel.mailbox.trySubmit(.init(kind: 6, unit: 0, value: 1, integer: 60, generation: kernel.mailbox.transportGeneration)))
        }
        var l = [Float](repeating: 0, count: 1024), r = l, expected = l
        a.render(frameCount: 1024, left: &l, right: &r); b.render(frameCount: 1024, left: &expected, right: &r)
        XCTAssertTrue(a.mailbox.trySubmit(.init(kind: 4, unit: 0, integer: 84, generation: a.mailbox.transportGeneration)))
        a.render(frameCount: 1024, left: &l, right: &r); b.render(frameCount: 1024, left: &expected, right: &r)
        XCTAssertEqual(l, expected, "Step audition must not change the held MIDI voice")
    }
    func testHeldLiveNoteUsesRealNoteOffAndPanicWithoutPreviewTimeout() throws {
        let kernel = RenderKernel(backend: .cxxDirect)
        try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 1024), samples: RenderKernelTests.samples())
        let mailbox = kernel.mailbox
        XCTAssertTrue(mailbox.trySubmit(.init(kind: 6, unit: 0, value: 1, integer: 60, generation: mailbox.transportGeneration)))
        var l = [Float](repeating: 0, count: 1024), r = l
        var latePeak: Float = 0
        for i in 0..<20 {
            kernel.render(frameCount: 1024, left: &l, right: &r)
            if i > 15 { latePeak = max(latePeak, l.map(abs).max()!) }
        }
        XCTAssertGreaterThan(latePeak, 0.0001, "Held MIDI note must outlive the 220ms preview timer")
        XCTAssertTrue(mailbox.trySubmit(.init(kind: 7, unit: 0, integer: 60, generation: mailbox.transportGeneration)))
        for _ in 0..<100 { kernel.render(frameCount: 1024, left: &l, right: &r) }
        XCTAssertLessThan(l.map(abs).max()!, 0.00001)
        XCTAssertTrue(mailbox.trySubmit(.init(kind: 6, unit: 0, value: 1, integer: 64, generation: mailbox.transportGeneration)))
        kernel.render(frameCount: 1024, left: &l, right: &r)
        XCTAssertGreaterThan(l.map(abs).max()!, 0.0001)
        XCTAssertTrue(mailbox.trySubmit(.init(kind: 8, generation: mailbox.transportGeneration)))
        kernel.render(frameCount: 1024, left: &l, right: &r)
        XCTAssertLessThan(l.map(abs).max()!, 0.00001)
    }

    func testPolyphonicLiveMIDIRetriggerAndSequencerCoexistence() throws {
        let samples = try RenderKernelTests.samples()
        let kernel = RenderKernel(backend: .cxxDirect)
        try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 256), samples: samples)
        let mailbox = kernel.mailbox
        _ = mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.s1Engine.rawValue, value: 1))
        var rack = RackPatternSnapshot()
        var fixed = FixedPattern(length: 4); fixed.engineOverride = .mini3
        let free = TB303Pattern(stepCount: 4, engineOverride: .mini3, freeNotes: [
            SynthNoteEvent(id: 1, midiNote: 48, startBeat: 0, durationBeats: 1.0, velocity: 0.8)
        ])
        rack.setPattern(fixed, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.setSynthPattern(try FixedSynthPattern(pattern: free), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        _ = mailbox.publishPatternSnapshot(rack)
        _ = mailbox.trySubmit(.play(generation: mailbox.transportGeneration))
        var l = [Float](repeating: 0, count: 256), r = l
        kernel.render(frameCount: 256, left: &l, right: &r)
        for pitch in [60, 64, 67, 71] {
            XCTAssertTrue(mailbox.trySubmit(.init(kind: 6, unit: 0, value: 0.75, integer: UInt64(pitch), generation: mailbox.transportGeneration)))
        }
        kernel.render(frameCount: 256, left: &l, right: &r)
        // Retriggering pitch 64 and releasing it must leave 60, 67, 71 and the sequencer note active.
        XCTAssertTrue(mailbox.trySubmit(.init(kind: 6, unit: 0, value: 0.75, integer: 64, generation: mailbox.transportGeneration)))
        kernel.render(frameCount: 256, left: &l, right: &r)
        for pitch in [64, 60, 67, 71] {
            XCTAssertTrue(mailbox.trySubmit(.init(kind: 7, unit: 0, integer: UInt64(pitch), generation: mailbox.transportGeneration)))
        }
        for _ in 0..<40 { kernel.render(frameCount: 256, left: &l, right: &r) }
        XCTAssertGreaterThan(l.map(abs).max()!, 0.001, "Sequencer free note must remain gated after live chord release")
    }
}


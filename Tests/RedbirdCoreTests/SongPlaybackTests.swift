import XCTest
import RealtimeSupport
@testable import RedbirdCore

final class SongPlaybackTests: XCTestCase {
    private func rig(_ arrangement: SongArrangement) throws -> (RenderKernel, RackPatternSnapshot) {
        let kernel = RenderKernel(backend: .cxxDirect)
        try kernel.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64), samples: RenderKernelTests.samples())
        var rack = RackPatternSnapshot()
        for slot in 0..<3 {
            var p = FixedPattern(length: 64)
            for step in 0..<64 { p.setStep(step, midiNote: 36 + slot * 7, accent: true, slide: false, rest: false) }
            rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: slot)!)
        }
        rack.setSongArrangement(arrangement)
        _ = kernel.mailbox.publishPatternSnapshot(rack)
        _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120))
        _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
        return (kernel, rack)
    }
    @discardableResult private func render(_ kernel: RenderKernel, frames: Int) -> Float {
        var l = [Float](repeating: 0, count: 64), r = l, peak: Float = 0
        for start in stride(from: 0, to: frames, by: 64) {
            let n = min(64, frames - start)
            kernel.render(frameCount: n, left: &l, right: &r)
            for i in 0..<n { peak = max(peak, abs(l[i]), abs(r[i])) }
        }
        return peak
    }
    func testLeadingGapIsSilentThenReferencedPatternStartsAtItsOwnBoundary() throws {
        let song = SongArrangement(tracks: [[.init(id: 1, pattern: 1, startBeat: 0.5, durationBeats: 1)], [], [], []], mode: .song)
        let (kernel, _) = try rig(song)
        XCTAssertEqual(render(kernel, frames: 12000), 0, accuracy: 0.000001)
        XCTAssertGreaterThan(render(kernel, frames: 512), 0.0001)
        XCTAssertEqual(kernel.telemetry?.unitPositions[0].pattern, 1)
        XCTAssertEqual(kernel.telemetry?.unitPositions[0].step, 0)
    }
    func testClipChangeDoesNotWaitForLongSourcePatternToFinish() throws {
        let song = SongArrangement(tracks: [[.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 0.5), .init(id: 2, pattern: 2, startBeat: 0.5, durationBeats: 0.5)], [], [], []], mode: .song)
        let (kernel, _) = try rig(song)
        render(kernel, frames: 12001)
        XCTAssertEqual(kernel.telemetry?.unitPositions[0].pattern, 2)
        XCTAssertEqual(kernel.telemetry?.unitPositions[0].step, 0)
    }
    func testEmptySongDoesNotFallBackToManualSelectedPatterns() throws {
        let (kernel, _) = try rig(SongArrangement(mode: .song))
        XCTAssertEqual(render(kernel, frames: 512), 0, accuracy: 0.000001)
    }
    private func renderAdapter(_ adapter: CxxDirectAdapter, rack: RackPatternSnapshot, frames: Int, bpm: Double = 120, playing: Bool = true) -> [Float] {
        var output = [Float](), left = [Float](repeating: 0, count: 64), right = left
        for start in stride(from: 0, to: frames, by: 64) {
            let count = min(64, frames - start)
            _ = adapter.render(frameCount: count, left: &left, right: &right, rack: rack.storagePointer, playing: playing, bpm: bpm, shuffle: 0)
            output.append(contentsOf: left.prefix(count))
        }
        return output
    }
    func testIndependentTripletAndUnequalSourceLoopsIgnoreManualSelection() throws {
        let adapter = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: RenderKernelTests.samples())
        var rack = RackPatternSnapshot()
        rack.setPattern(FixedPattern(length: 3, triplet: true), unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        rack.setPattern(FixedPattern(length: 5), unit: .tb303Two, id: PatternID(bank: 0, slot: 2)!)
        rack.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 1, startBeat: 0, durationBeats: 2)], [.init(id: 2, pattern: 2, startBeat: 0, durationBeats: 2)], [], []], mode: .song))
        adapter.setSongRack(rack: rack.storagePointer); adapter.start()
        _ = renderAdapter(adapter, rack: rack, frames: 16001)
        XCTAssertEqual(adapter.patternPlayback.position(unit: 0).pattern, 1)
        XCTAssertEqual(adapter.patternPlayback.position(unit: 0).step, 1)
        XCTAssertEqual(adapter.patternPlayback.position(unit: 1).pattern, 2)
        XCTAssertEqual(adapter.patternPlayback.position(unit: 1).step, 2)
    }
    func testStopResumesPositionSeekAndTempoRemainInBeats() throws {
        let adapter = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: RenderKernelTests.samples())
        var rack = RackPatternSnapshot()
        rack.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 8)], [], [], []], mode: .song))
        adapter.setSongRack(rack: rack.storagePointer); adapter.start()
        _ = renderAdapter(adapter, rack: rack, frames: 12000)
        XCTAssertEqual(adapter.songPositionBeat, 0.5, accuracy: 1e-9)
        adapter.stop(); adapter.start()
        _ = renderAdapter(adapter, rack: rack, frames: 12000, bpm: 60)
        XCTAssertEqual(adapter.songPositionBeat, 0.75, accuracy: 1e-9)
        adapter.seekSong(to: 2.5)
        _ = renderAdapter(adapter, rack: rack, frames: 1)
        XCTAssertEqual(adapter.patternPlayback.position(unit: 0).step, 10)
        adapter.rewind(); XCTAssertEqual(adapter.songPositionBeat, 0)
    }
    func testModernHeldLiveVoiceSurvivesClipGapEndAndDeferredEngineOverride() throws {
        let samples = try RenderKernelTests.samples()
        let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
        let reference = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
        var rack = RackPatternSnapshot()
        var one = FixedPattern(length: 16); one.engineOverride = .mini3
        var two = FixedPattern(length: 16); two.engineOverride = .fm2
        rack.setPattern(one, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        rack.setPattern(two, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
        rack.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 0.25), .init(id: 2, pattern: 1, startBeat: 0.5, durationBeats: 0.25)], [], [], []], mode: .song))
        actual.setSongRack(rack: rack.storagePointer); actual.start()
        _ = renderAdapter(actual, rack: rack, frames: 1)
        reference.setParameter(.s1Engine, value: Float(SynthEngineKind.mini3.rawValue))
        _ = renderAdapter(reference, rack: rack, frames: 1, playing: false)
        actual.liveNoteOn(unit: 0, note: 60, velocity: 0.7)
        reference.liveNoteOn(unit: 0, note: 60, velocity: 0.7)
        let audio = renderAdapter(actual, rack: rack, frames: 19000)
        let expected = renderAdapter(reference, rack: rack, frames: 19000, playing: false)
        XCTAssertEqual(audio, expected)
        XCTAssertEqual(actual.activeEngine(unit: 0), .mini3)
        XCTAssertTrue(actual.songReachedEnd)
        actual.seekSong(to: 0.6)
        actual.liveNoteOff(unit: 0, note: 60)
        _ = renderAdapter(actual, rack: rack, frames: 1)
        XCTAssertEqual(actual.activeEngine(unit: 0), .fm2)
    }

    func testReferencedFreeSourceEditRefreshesNotesAtCurrentPhaseAndPreservesLiveVoice() throws {
        let samples = try RenderKernelTests.samples()
        let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
        let reference = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
        let slot = PatternID(bank: 0, slot: 1)!
        var rack = RackPatternSnapshot()
        var fixed = FixedPattern(length: 4, revision: 1); fixed.engineOverride = .mini3
        rack.setPattern(fixed, unit: .tb303One, id: slot)
        let source = TB303Pattern(stepCount: 4, engineOverride: .mini3, freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.75)])
        rack.setSynthPattern(try FixedSynthPattern(pattern: source), unit: .tb303One, id: slot)
        rack.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 1, startBeat: 0, durationBeats: 4)], [], [], []], mode: .song))
        actual.setSongRack(rack: rack.storagePointer)
        var manual = rack; manual.setSongArrangement(nil); manual.select(unit: .tb303One, id: slot)
        actual.start(); reference.start()
        XCTAssertEqual(renderAdapter(actual, rack: rack, frames: 6000), renderAdapter(reference, rack: manual, frames: 6000))
        actual.liveNoteOn(unit: 0, note: 72, velocity: 0.5); reference.liveNoteOn(unit: 0, note: 72, velocity: 0.5)
        let edit = TB303Pattern(stepCount: 4, engineOverride: .mini3, freeNotes: [.init(id: 2, midiNote: 67, startBeat: 0.5, durationBeats: 0.25)])
        fixed.storage.revision = 2
        rack.setPattern(fixed, unit: .tb303One, id: slot); manual.setPattern(fixed, unit: .tb303One, id: slot)
        let payload = try FixedSynthPattern(pattern: edit)
        rack.setSynthPattern(payload, unit: .tb303One, id: slot); manual.setSynthPattern(payload, unit: .tb303One, id: slot)
        actual.setSongRack(rack: rack.storagePointer)
        let audio = renderAdapter(actual, rack: rack, frames: 12000)
        let expected = renderAdapter(reference, rack: manual, frames: 12000)
        XCTAssertEqual(audio, expected)
        XCTAssertGreaterThan(audio.map { abs($0) }.max() ?? 0, 0.001)
        XCTAssertEqual(actual.songPositionBeat, 0.75, accuracy: 1e-9)
    }

    func testFractionalSampleClipEntryPlaysZeroTimeOnsetsAtCeilingSample() throws {
        let samples = try RenderKernelTests.samples()
        // 0.5 beats * 60 * 48000 / 123 = 11707.317... samples.
        let onsetFrame = 11708
        for sourceKind in 0..<3 {
            let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
            let reference = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
            let unit: UnitID = sourceKind == 2 ? .tr808 : .tb303One
            let slot = PatternID(bank: 0, slot: 1)!
            var rack = RackPatternSnapshot(), pattern = FixedPattern(length: 4, revision: 1)
            if sourceKind == 2 { pattern.setHit(instrument: 1, step: 0, value: 1) }
            else if sourceKind == 1 {
                pattern.engineOverride = .mini3
                let free = TB303Pattern(stepCount: 4, engineOverride: .mini3, freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.2, velocity: 0.8)])
                rack.setSynthPattern(try FixedSynthPattern(pattern: free), unit: unit, id: slot)
            } else { pattern.setStep(0, midiNote: 48, accent: true, slide: false, rest: false) }
            rack.setPattern(pattern, unit: unit, id: slot)
            var tracks = Array(repeating: [SongBlock](), count: 4)
            tracks[Int(unit.rawValue)] = [.init(id: 1, pattern: 1, startBeat: 0.5, durationBeats: 2)]
            rack.setSongArrangement(.init(tracks: tracks, mode: .song))
            actual.setSongRack(rack: rack.storagePointer); actual.start()
            let gap = renderAdapter(actual, rack: rack, frames: onsetFrame, bpm: 123)
            XCTAssertTrue(gap.allSatisfy { $0 == 0 }, "source \(sourceKind) starts before its ceiling sample")
            let audio = renderAdapter(actual, rack: rack, frames: 512, bpm: 123)
            var manual = rack; manual.setSongArrangement(nil); manual.select(unit: unit, id: slot)
            reference.start()
            let expected = renderAdapter(reference, rack: manual, frames: 512, bpm: 123)
            XCTAssertGreaterThan(expected.map { abs($0) }.max() ?? 0, 0.0001)
            XCTAssertTrue(audio.elementsEqual(expected), "source \(sourceKind) dropped or delayed clip step/note zero")
        }
    }

    func testSeekJustPastClipStartDoesNotReplayEarlierZeroTimeOnset() throws {
        let samples = try RenderKernelTests.samples()
        for freeMode in [false, true] {
            let adapter = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 64, samples: samples)
            var rack = RackPatternSnapshot(), pattern = FixedPattern(length: 4, revision: 1)
            if freeMode {
                pattern.engineOverride = .mini3
                let free = TB303Pattern(stepCount: 4, engineOverride: .mini3, freeNotes: [.init(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.2)])
                rack.setSynthPattern(try FixedSynthPattern(pattern: free), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            } else { pattern.setStep(0, midiNote: 60, accent: true, slide: false, rest: false) }
            rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            rack.setSongArrangement(.init(tracks: [[.init(id: 1, pattern: 0, startBeat: 0.5, durationBeats: 2)], [], [], []], mode: .song))
            adapter.setSongRack(rack: rack.storagePointer); adapter.start(); adapter.seekSong(to: 0.500029)
            XCTAssertTrue(renderAdapter(adapter, rack: rack, frames: 512, bpm: 123).allSatisfy { $0 == 0 })
            pattern.storage.revision = 2
            rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
            adapter.setSongRack(rack: rack.storagePointer)
            XCTAssertTrue(renderAdapter(adapter, rack: rack, frames: 512, bpm: 123).allSatisfy { $0 == 0 })
        }
    }

}

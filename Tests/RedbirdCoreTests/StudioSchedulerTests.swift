import XCTest
import RedbirdNativeEngine
@testable import RedbirdCore

final class StudioSchedulerTests: XCTestCase {
    private func makeTestKick(frames: Int = 2048) -> [Float] {
        (0..<frames).map { i in
            let t = Double(i) / 44100.0
            return Float(sin(2.0 * Double.pi * (120.0 - 70.0 * min(1.0, t * 20.0)) * t) * exp(-t * 12.0)) * 0.85
        }
    }

    func testTimelinePlaybackRendersDrumsAndFreeSynthMIDIAndWrapsCycle() throws {
        var project = StudioProjectDocument.defaultProject()
        project.tempo = 120.0
        project.cycleEnabled = true
        project.cycleStartBeat = 0.0
        project.cycleEndBeat = 4.0

        let kernel = StudioRenderKernel()
        kernel.prepare(sampleRate: 44100, maxFrames: 512)
        kernel.enqueue(.configureTrack(slot: 0, kind: .drums))
        kernel.enqueue(.configureTrack(slot: 1, kind: .synth))
        kernel.enqueue(.setTrackParam(slot: 1, param: RB_STUDIO_PARAM_ENGINE, value: Float(SynthEngineKind.mini3.rawValue)))
        kernel.enqueue(.setTrackParam(slot: 1, param: RB_STUDIO_PARAM_ACCENT, value: 0.85))
        kernel.enqueue(.setTrackParam(slot: 1, param: RB_STUDIO_PARAM_CUTOFF, value: 0.7))

        // Render one block to configure slots before staging samples
        var l = [Float](repeating: 0, count: 256)
        var r = [Float](repeating: 0, count: 256)
        kernel.renderOffline(frameCount: 256, left: &l, right: &r)

        let kick = makeTestKick()
        for pad in [0, 1, 3, 7, 8] {
            kernel.loadPadSample(slot: 0, pad: pad, pcm: kick, sourceSampleRate: 44100)
        }

        let snapshot = StudioTimelineSnapshot.compile(from: project, revision: 1)
        kernel.publishSnapshot(snapshot)
        kernel.enqueue(.play)

        // Render 2.5 seconds at 120 BPM = 5.0 beats -> wraps past cycleEndBeat (4.0) to ~1.0 beat!
        let totalFrames = 44100 * 5 / 2
        var maxSample: Float = 0
        var rendered = 0
        while rendered < totalFrames {
            let chunk = min(512, totalFrames - rendered)
            var bl = [Float](repeating: 0, count: chunk)
            var br = [Float](repeating: 0, count: chunk)
            kernel.renderOffline(frameCount: chunk, left: &bl, right: &br)
            for s in bl {
                XCTAssertTrue(s.isFinite)
                maxSample = max(maxSample, abs(s))
            }
            rendered += chunk
        }

        let telemetry = kernel.readTelemetry()
        XCTAssertTrue(telemetry.isPlaying)
        XCTAssertGreaterThan(maxSample, 0.05)
        XCTAssertLessThan(telemetry.playheadBeat, 2.0, "Cycle wrap should return playhead into [0, 4)")
        XCTAssertGreaterThan(telemetry.playheadBeat, 0.5)
    }

    func testClassicToStudioConverterProducesValidFourTrackProject() throws {
        let classic = try XCTUnwrap(FactorySongCompositions.make(.neonAcid))
        let converted = ClassicToStudioConverter.convert(classic)
        try converted.validate()
        XCTAssertEqual(converted.tracks.count, 4)
        XCTAssertEqual(converted.tracks[0].kind, .synth)
        XCTAssertEqual(converted.tracks[1].kind, .synth)
        XCTAssertEqual(converted.tracks[2].kind, .drums)
        XCTAssertEqual(converted.tracks[3].kind, .drums)
        XCTAssertFalse(converted.drumPatterns.isEmpty)
    }
}

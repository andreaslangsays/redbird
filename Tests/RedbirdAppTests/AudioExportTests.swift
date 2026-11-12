import AVFoundation
import XCTest
@testable import Redbird

@MainActor final class AudioExportTests: XCTestCase {
    func testPatternExportsStereoPCMWithoutMovingLiveTransport() async throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.clock.bpm = 120
        engine.startPlayback()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        try await engine.exportAudio(to: url, patternBars: 1, tailSeconds: 0)

        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertEqual(file.length, 88_200)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096))
        try file.read(into: buffer)
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        XCTAssertTrue(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)).contains { abs($0) > 0.001 })
        XCTAssertTrue(engine.clock.isPlaying)
    }
    func testSongExportsSingleArrangementWithTailEvenWhenLoopIsEnabled() async throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        engine.clock.bpm = 120
        engine.songState.setMode(.song)
        engine.songState.setLoop(true)
        XCTAssertNotNil(engine.songState.insert(unit: 0, pattern: 0, startBeat: 1, durationBeats: 1))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        try await engine.exportAudio(to: url, patternBars: 4, tailSeconds: 0.5)

        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 24)
        XCTAssertEqual(file.length, 66_150)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096))
        try file.read(into: buffer)
        let left = try XCTUnwrap(buffer.floatChannelData?[0])
        XCTAssertTrue(UnsafeBufferPointer(start: left, count: Int(buffer.frameLength)).allSatisfy { $0 == 0 })
        file.framePosition = 22_050
        try file.read(into: buffer)
        XCTAssertTrue(UnsafeBufferPointer(start: left, count: Int(buffer.frameLength)).contains { abs($0) > 0.001 })
        XCTAssertTrue(engine.songState.arrangement.loop)
    }
}

import RedbirdCore
import XCTest
@testable import Redbird

final class SamplePreparationTests: XCTestCase {
    private var urls: [Int: URL] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) })
    }
    func testAllMandatorySamplesArePrepared() throws {
        let samples = try prepareSamples(urls: urls)
        for id in 1000...1045 {
            let sample = try XCTUnwrap(samples.getSample(id: id))
            XCTAssertGreaterThan(sample.count, 0)
            XCTAssertEqual(sample.sourceSampleRate, 44100)
            XCTAssertTrue(UnsafeBufferPointer(start: sample.ptr, count: sample.count).allSatisfy(\.isFinite))
        }
    }
    func testMissingMandatorySampleThrows() {
        var broken = urls; broken.removeValue(forKey: 1045)
        XCTAssertThrowsError(try prepareSamples(urls: broken))
    }
    func testEmptyAndCorruptSamplesThrow() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var broken = urls; broken[1000] = url
        try Data().write(to: url)
        XCTAssertThrowsError(try prepareSamples(urls: broken))
        try Data("not audio".utf8).write(to: url)
        XCTAssertThrowsError(try prepareSamples(urls: broken))
    }
    func testPreparedPlaybackSurvivesMissingSourceFilesAndOneHundredCycles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var copies: [Int: URL] = [:]
        for (id, source) in urls {
            let url = dir.appendingPathComponent(String(id))
            try FileManager.default.copyItem(at: source, to: url); copies[id] = url
        }
        let samples = try prepareSamples(urls: copies)
        try FileManager.default.removeItem(at: dir)
        for _ in 0..<100 {
            let drum = TR909Synthesizer(sampleRate: 44100, samples: samples)
            var p = TR909Pattern(); p.setStep(instrument: 6, step: 0, value: 2)
            drum.triggerPatternStep(pattern: p, step: 0)
            var peak: Float = 0
            for _ in 0..<1024 { peak = max(peak, abs(drum.processSample().left)) }
            XCTAssertGreaterThan(peak, 0)
        }
    }
}

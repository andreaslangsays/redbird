import XCTest
import RedbirdCore
@testable import Redbird

@MainActor final class BuiltinModTests: XCTestCase {
    func testTrancerKickIsDecodedPastTheRBMCodingBoundary() throws {
        let mod = try XCTUnwrap(BuiltinModCatalog.presets.first { $0.name == "Trancer" })
        let library = try prepareSamples(urls: mod.sampleURLs(fallback: DrumSampleManager.bundledURLs()))
        let sample = try XCTUnwrap(library.getSample(id: 1000))
        // Original RBM reader reference: the coding boundary occurs inside frame 478.
        // Check beyond it, where the old importer returned random full-scale PCM.
        let expected: [Int16] = [12675, 12537, 12400, 12264, 12128, 11996, 11862, 11732]
        for (offset, value) in expected.enumerated() {
            XCTAssertEqual(sample.ptr[480 + offset], Float(value) / 32768, accuracy: 0.000001)
        }
        let values = UnsafeBufferPointer(start: sample.ptr, count: sample.count)
        let energy = values.reduce(0.0) { $0 + Double($1 * $1) }
        let differenceEnergy = (1..<sample.count).reduce(0.0) { sum, index in
            let delta = Double(sample.ptr[index] - sample.ptr[index - 1])
            return sum + delta * delta
        }
        XCTAssertLessThan(sqrt(differenceEnergy / energy), 0.02, "Kick must retain its tonal decay throughout the sample")
    }
    func testCatalogAndEveryBundledSampleDecode() throws {
        XCTAssertEqual(BuiltinModCatalog.presets.count, 101)
        for preset in BuiltinModCatalog.presets {
            let library = try prepareSamples(urls: preset.sampleURLs(fallback: DrumSampleManager.bundledURLs()))
            XCTAssertGreaterThan(library.getSample(id: 1000)!.count, 0, preset.name)
        }
    }
    func testModSwitchPreservesMusicAndRoundTripsSongAndSoundPreset() async throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let mod = try XCTUnwrap(BuiltinModCatalog.presets.first { $0.name == "Poison" })
        engine.clock.bpm = 171; engine.tr808State.patterns[31].steps[1][2] = true
        let patterns = engine.tr808State.patterns
        try await engine.loadBuiltinMod(mod, unit: nil)
        XCTAssertEqual(engine.clock.bpm, 171); XCTAssertEqual(engine.tr808State.patterns, patterns)
        XCTAssertFalse(engine.clock.isPlaying)
        let original = DrumSampleManager.bundledURLs()[1000]!
        XCTAssertNotEqual(try Data(contentsOf: engine.presetSampleURLs[1000]!), try Data(contentsOf: original))
        engine.startPlayback()
        var left = [Float](repeating: 0, count: 1024), right = left
        engine.renderOffline(frameCount: 1024, left: &left, right: &right)
        XCTAssertGreaterThan(left.map(abs).max()!, 0)
        XCTAssertTrue(left.allSatisfy { $0.isFinite && abs($0) <= 0.892 })
        let song = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(engine.songDocument(title: "Mod")))
        let preset = try engine.rackPreset(name: "Mod")
        try await engine.loadBuiltinMod(nil, unit: nil)
        try engine.restorePreset(.rack(preset), unit: nil)
        XCTAssertEqual(engine.builtinModID(unit: 2), mod.id)
        try await engine.loadBuiltinMod(nil, unit: nil)
        try engine.restoreSong(song)
        XCTAssertEqual(engine.builtinModID(unit: 3), mod.id)
        XCTAssertEqual(engine.tr808State.patterns, patterns)
    }
    func testSingleUnitAndUnknownModLeaveOtherStateIntact() async throws {
        let engine = AudioEngine(startDevice: false, startPolling: false)
        defer { engine.shutdown() }
        let mod = try XCTUnwrap(BuiltinModCatalog.presets.first)
        try await engine.loadBuiltinMod(mod, unit: 2)
        XCTAssertEqual(engine.builtinModID(unit: 2), mod.id)
        XCTAssertNil(engine.builtinModID(unit: 3))
        var song = engine.songDocument(title: "Invalid")
        song.drumKitIDs = ["unknown.mod", nil]
        engine.startPlayback()
        XCTAssertThrowsError(try engine.restoreSong(song))
        XCTAssertTrue(engine.clock.isPlaying)
        XCTAssertEqual(engine.builtinModID(unit: 2), mod.id)
    }
    func testOriginalTemplateResetsUntrackedCustomSamples() throws {
        var urls = DrumSampleManager.bundledURLs()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).aiff")
        try FileManager.default.copyItem(at: urls[1000]!, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        urls[1000] = copy
        let engine = AudioEngine(startDevice: false, startPolling: false, sampleURLs: urls)
        defer { engine.shutdown() }
        try engine.restorePreset(.instrument(.defaults(.tb303, name: "303")), unit: 0)
        XCTAssertEqual(engine.presetSampleURLs[1000], copy, "303 preset must preserve drum samples")
        try engine.restorePreset(.instrument(.defaults(.tr909, name: "909")), unit: 3)
        XCTAssertEqual(engine.presetSampleURLs[1000], copy, "909 preset must preserve 808 samples")
        try engine.loadFactorySong(.silentDefault)
        XCTAssertEqual(engine.presetSampleURLs[1000], DrumSampleManager.bundledURLs()[1000])
    }

}

import AVFoundation
import RedbirdCore
import XCTest
@testable import Redbird

@MainActor final class DrumKitEditorTests: XCTestCase {
    func testBakingPreservesRateAndAppliesLevel() throws {
        let url = try XCTUnwrap(DrumSampleManager.bundledURLs()[1000])
        let original = try AVAudioFile(forReading: url)
        let baked = try DrumSampleEdit(source: url, levelDB: -6).bakedAudio()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
        defer { try? FileManager.default.removeItem(at: output) }
        try baked.write(to: output)
        let processed = try AVAudioFile(forReading: output)
        XCTAssertEqual(original.length, processed.length)
        XCTAssertEqual(original.fileFormat.sampleRate, processed.fileFormat.sampleRate)
        let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: original.processingFormat, frameCapacity: 512))
        let result = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: processed.processingFormat, frameCapacity: 512))
        try original.read(into: source)
        try processed.read(into: result)
        let gain = Float(pow(10.0, -6.0 / 20))
        for index in 0..<Int(source.frameLength) {
            XCTAssertEqual(result.floatChannelData![0][index], source.floatChannelData![0][index] * gain, accuracy: 0.00001)
        }
    }
    func testLegacy808KitKeepsTheEditedInstrumentWhenSlotNumbersChange() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let package = root.appendingPathComponent("Old.redbirdkit")
        var kit = DrumKitManifest.original(.tr808)
        kit.resourceSampleIDs = nil
        let audio = try Data(contentsOf: XCTUnwrap(DrumSampleManager.bundledURLs()[1022]))
        let asset = SampleAssetManifest.make(id: "open-hat", path: "Samples/open.aiff", data: audio)
        kit.assets = [asset]
        kit.slots[1014 - 1000] = .init(sampleID: 1014, assetID: asset.id)
        try PresetPackage.write(.kit(kit), assets: [asset.id: audio], to: package)

        let (migrated, edits) = try UserDrumKits.read(from: package)
        XCTAssertNil(edits[1014])
        XCTAssertEqual(edits[1022]?.lastPathComponent, "open.aiff")
        XCTAssertEqual(migrated.slots.first { $0.sampleID == 1022 }?.assetID, asset.id)
        XCTAssertEqual(migrated.resourceSampleIDs, true)
        try migrated.validate()
    }

    func testSongRestoresImported808And909KitsByPortableID() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let factory = DrumSampleManager.bundledURLs()
        let engine = AudioEngine(startDevice: false, startPolling: false)
        var installed: [URL] = []
        defer { for url in installed { try? FileManager.default.removeItem(at: url) } }

        for (family, id) in [(InstrumentFamily.tr808, 1000), (.tr909, 1025)] {
            var kit = DrumKitManifest.original(family)
            let source = try XCTUnwrap(factory[id])
            let bytes = try DrumSampleEdit(source: source, highPassHz: 400).bakedAudio()
            let asset = SampleAssetManifest.make(id: "kick", path: "Samples/kick.caf", data: bytes)
            kit.assets = [asset]
            kit.slots[0] = .init(sampleID: id, assetID: asset.id)
            let package = folder.appendingPathComponent("\(family.rawValue).redbirdkit")
            try PresetPackage.write(.kit(kit), assets: [asset.id: bytes], to: package)
            installed.append(try UserDrumKits.packageURL(for: kit.metadata.id))
            do { try await engine.loadUserDrumKit(from: package) }
            catch {
                XCTFail("Import \(family.rawValue) from \(package.path): \(error)")
                return
            }
            try FileManager.default.removeItem(at: package)
        }

        let document = engine.songDocument(title: "Own kits")
        let restored = AudioEngine(startDevice: false, startPolling: false)
        try restored.restoreSong(document)
        XCTAssertEqual(restored.loadedModIDs, engine.loadedModIDs)
        XCTAssertEqual(restored.presetSampleURLs[1000], installed[0].appendingPathComponent("Samples/kick.caf"))
        XCTAssertEqual(restored.presetSampleURLs[1025], installed[1].appendingPathComponent("Samples/kick.caf"))
        XCTAssertEqual(restored.presetSampleURLs[1001], factory[1001])
        XCTAssertEqual(restored.presetSampleURLs[1026], factory[1026])
    }
}

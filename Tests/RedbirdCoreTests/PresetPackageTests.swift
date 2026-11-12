import XCTest
@testable import RedbirdCore

final class PresetPackageTests: XCTestCase {
    func testPortableKitRoundtripAndChecksumFailure() throws {
        var kit = DrumKitManifest.original(.tr808)
        let bytes = Data("sample-test-content".utf8)
        let asset = SampleAssetManifest.make(id: "kick", path: "Samples/kick.aiff", data: bytes)
        kit.assets = [asset]
        kit.slots[0].assetID = "kick"; kit.slots[0].builtinSampleID = nil
        let document = PresetDocument.kit(kit)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("rb338preset")
        defer { try? FileManager.default.removeItem(at: url) }
        try PresetPackage.write(document, assets: ["kick": bytes], to: url)
        XCTAssertEqual(try PresetPackage.read(from: url), document)
        try Data("changed".utf8).write(to: url.appendingPathComponent(asset.path))
        XCTAssertThrowsError(try PresetPackage.read(from: url))
    }
    func testInvalidSlotDuplicateAndUnsafeAssetPathAreRejected() throws {
        var kit = DrumKitManifest.original(.tr909)
        kit.slots[1] = kit.slots[0]
        XCTAssertThrowsError(try PresetDocument.kit(kit).validate())
        kit = .original(.tr909)
        kit.assets = [.make(id: "bad", path: "../sample.aiff", data: Data([1]))]
        XCTAssertThrowsError(try PresetDocument.kit(kit).validate())
    }
    func testBrokenAssetReferenceAndConflictingRoutingAreRejected() throws {
        var kit = DrumKitManifest.original(.tr808)
        kit.slots[0].builtinSampleID = nil; kit.slots[0].assetID = "missing"
        XCTAssertThrowsError(try kit.validate())
        let instruments = [InstrumentSoundPreset.defaults(.tb303, name: "One"), .defaults(.tb303, name: "Two"), .defaults(.tr808, name: "Eight"), .defaults(.tr909, name: "Nine")]
        var mixer = PresetParameterSchema.mixerEffectsIDs.map { StoredParameter(address: UInt32($0.nativeParameter!.rawValue), value: $0.nativeParameter!.defaultValue) }
        for address: UInt32 in [0x100d, 0x200d] { mixer[mixer.firstIndex { $0.address == address }!].value = 1 }
        let rack = RackSoundPreset(metadata: .init(name: "Bad routing"), instruments: instruments, mixerEffects: mixer)
        XCTAssertThrowsError(try rack.validate())
    }
    func testPackageFailureDoesNotPublishOrOverwriteAndRejectsSymlinks() throws {
        var kit = DrumKitManifest.original(.tr808)
        let data = Data([1, 2, 3])
        let asset = SampleAssetManifest.make(id: "kick", path: "Samples/kick.aiff", data: data)
        kit.assets = [asset]; kit.slots[0].builtinSampleID = nil; kit.slots[0].assetID = "kick"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Kit.rb338kit")
        XCTAssertThrowsError(try PresetPackage.write(.kit(kit), assets: ["kick": Data([9])], to: file))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        try PresetPackage.write(.kit(kit), assets: ["kick": data], to: file)
        XCTAssertThrowsError(try PresetPackage.write(.kit(kit), assets: ["kick": data], to: file))
        let sample = file.appendingPathComponent(asset.path)
        try FileManager.default.removeItem(at: sample)
        let outside = dir.appendingPathComponent("outside.aiff"); try data.write(to: outside)
        try FileManager.default.createSymbolicLink(at: sample, withDestinationURL: outside)
        XCTAssertThrowsError(try PresetPackage.read(from: file))
    }
    func testReplacingKitPublishesNewRevisionOnlyAfterValidation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).redbirdkit")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = PresetDocument.kit(.original(.tr909))
        try PresetPackage.write(original, assets: [:], to: url)

        let revision = PresetDocument.kit(.original(.tr909))
        XCTAssertThrowsError(try PresetPackage.write(revision, assets: ["extra": Data([0])],
                                                      to: url, replacingExisting: true))
        XCTAssertEqual(try PresetPackage.read(from: url), original)
        try PresetPackage.write(revision, assets: [:], to: url, replacingExisting: true)
        XCTAssertEqual(try PresetPackage.read(from: url), revision)
    }

    func testBoundedPresetFileReaderRoundtripsAndRejectsOversizedFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let document = PresetDocument.instrument(.defaults(.tb303, name: "303"))
        try PresetCodec.write(document, to: file)
        XCTAssertEqual(try PresetCodec.read(from: file), document)
        try Data(repeating: 0, count: 2_097_153).write(to: file)
        XCTAssertThrowsError(try PresetCodec.read(from: file))
    }
    func testUnknownDocumentVersionAndIncompleteParametersRejected() throws {
        var document = PresetDocument.kit(.original(.tr808))
        document.version = 999
        XCTAssertThrowsError(try PresetCodec.decode(PresetCodec.encode(document)))
        var preset = InstrumentSoundPreset.defaults(.tb303, name: "Default")
        preset.parameters.removeLast()
        XCTAssertThrowsError(try PresetDocument.instrument(preset).validate())
    }
}

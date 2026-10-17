import XCTest
@testable import RedbirdCore

final class RedbirdCompatibilityTests: XCTestCase {
    func testSongsAndPatternsWriteNewMagicAndReadBothGenerations() throws {
        let au = try RackAudioUnit(componentDescription: RackAudioUnit.componentDescription, options: [])
        let song = au.currentSong()
        XCTAssertEqual(song.format, "Redbird.song")
        for magic in ["Redbird.song", "Redbird338.song"] {
            var document = song; document.format = magic
            let decoded = try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(document))
            XCTAssertEqual(decoded, document)
        }
        let pattern = RackPatternDocument(bass: .empty())
        XCTAssertEqual(pattern.format, "Redbird.pattern")
        for magic in ["Redbird.pattern", "Redbird338.pattern"] {
            var document = pattern; document.format = magic
            XCTAssertEqual(try RackDocumentCodec.decodePattern(RackDocumentCodec.encode(document)), document)
        }
    }
    func testPresetAndKitFilesKeepLegacyMagicAndExtensionsReadable() throws {
        let preset = PresetDocument.instrument(.defaults(.tb303, name: "Compatibility"))
        let kit = PresetDocument.kit(.original(.tr808))
        XCTAssertEqual(preset.format, "Redbird.preset"); XCTAssertEqual(kit.format, "Redbird.kit")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        for (base, magic, suffix) in [(preset, "Redbird.preset", "redbirdpreset"), (preset, "Redbird338.preset", "rb338preset"), (kit, "Redbird.kit", "redbirdkit"), (kit, "Redbird338.preset", "rb338kit")] {
            var document = base; document.format = magic
            let file = root.appendingPathComponent("Preset.\(suffix)")
            try PresetCodec.write(document, to: file)
            XCTAssertEqual(try PresetCodec.read(from: file), document)
            if document.kind == .kit {
                let package = root.appendingPathComponent("Portable.\(suffix)")
                try PresetPackage.write(document, assets: [:], to: package)
                XCTAssertEqual(try PresetPackage.read(from: package), document)
            }
        }
    }
}

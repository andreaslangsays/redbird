import XCTest
@testable import RedbirdCore

final class BuiltinSampleArchiveTests: XCTestCase {
    func testCompressionRoundTripsExactOriginalBytes() throws {
        let original = Data((0..<65536).map { UInt8($0 % 16) })
        let packed = try BuiltinSampleArchive.pack(original)
        XCTAssertLessThan(packed.count, original.count)
        XCTAssertEqual(try BuiltinSampleArchive.unpack(packed), original)
    }

    func testCompressedSampleIsVerifiedAndDamagedCacheIsRebuilt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let data = Data(repeating: 42, count: 8192)
        let hash = SampleAssetManifest.digest(data)
        try BuiltinSampleArchive.pack(data).write(to: root.appendingPathComponent(hash + ".lzfse"))
        let cache = root.appendingPathComponent("cache")
        let url = try BuiltinSampleArchive.resolve(hash: hash, directory: root, cacheDirectory: cache)
        XCTAssertEqual(try Data(contentsOf: url), data)
        try Data([1, 2]).write(to: url)
        XCTAssertEqual(try Data(contentsOf: BuiltinSampleArchive.resolve(hash: hash, directory: root, cacheDirectory: cache)), data)
        XCTAssertThrowsError(try BuiltinSampleArchive.resolve(hash: "../bad", directory: root, cacheDirectory: cache))
        try BuiltinSampleArchive.pack(Data([5, 6])).write(to: root.appendingPathComponent(hash + ".lzfse"))
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(try BuiltinSampleArchive.resolve(hash: hash, directory: root, cacheDirectory: cache))
    }

    func testSelectionCountsSharedSamplesOnlyOnceAndRoundTrips() throws {
        let presets = try JSONDecoder().decode([BuiltinModPreset].self, from: Data("""
        [{"id":"a","name":"A","samples":{"1000":"shared","1001":"onlyA"}},
         {"id":"b","name":"B","samples":{"1000":"shared","1001":"onlyB"}}]
        """.utf8))
        let selection = BuiltinModSelection(presets: presets, keptIDs: ["b"])
        try selection.validate(availableIDs: Set(presets.map(\.id)))
        XCTAssertEqual(selection.excludedPresetIDs, ["a"])
        XCTAssertEqual(try JSONDecoder().decode(BuiltinModSelection.self, from: JSONEncoder().encode(selection)), selection)
        let budget = BuiltinSampleBudget(presets: presets, keptIDs: ["b"], storedBytes: ["shared": 100, "onlyA": 20, "onlyB": 30])
        XCTAssertEqual(budget.totalBytes, 150)
        XCTAssertEqual(budget.keptBytes, 130)
        XCTAssertEqual(budget.savedBytes, 20)
        XCTAssertThrowsError(try selection.validate(availableIDs: ["b"]))
    }

    func testPackagerFiltersCatalogAndNeverCopiesOrphanedSamples() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source")
        let samples = source.appendingPathComponent("Samples")
        try FileManager.default.createDirectory(at: samples, withIntermediateDirectories: true)
        let first = Data(repeating: 1, count: 8192), second = Data(repeating: 2, count: 16384)
        let firstHash = SampleAssetManifest.digest(first), secondHash = SampleAssetManifest.digest(second)
        try first.write(to: samples.appendingPathComponent(firstHash + ".aiff"))
        try second.write(to: samples.appendingPathComponent(secondHash + ".aiff"))
        try Data([99]).write(to: samples.appendingPathComponent("stale.aiff"))
        let catalog: [[String: Any]] = [
            ["id": "a", "name": "A", "samples": ["1000": firstHash]],
            ["id": "b", "name": "B", "samples": ["1000": firstHash, "1001": secondHash]]
        ]
        let catalogData = try JSONSerialization.data(withJSONObject: catalog)
        try catalogData.write(to: source.appendingPathComponent("catalog.json"))
        let presets = try JSONDecoder().decode([BuiltinModPreset].self, from: catalogData)
        let destination = root.appendingPathComponent("packed")
        let report = try BuiltinLibraryPackager.pack(source: source, destination: destination, selection: BuiltinModSelection(presets: presets, keptIDs: ["a"]))
        XCTAssertEqual(report.presetCount, 1)
        XCTAssertEqual(report.sampleCount, 1)
        XCTAssertEqual(report.originalBytes, first.count)
        XCTAssertLessThan(report.storedBytes, first.count)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.appendingPathComponent("Samples").path).count, 1)
        let packedCatalog = try JSONDecoder().decode([BuiltinModPreset].self, from: Data(contentsOf: destination.appendingPathComponent("catalog.json")))
        XCTAssertEqual(packedCatalog.map(\.id), ["a"])
        let unpacked = try BuiltinSampleArchive.resolve(hash: firstHash, directory: destination.appendingPathComponent("Samples"), cacheDirectory: root.appendingPathComponent("cache"))
        XCTAssertEqual(try Data(contentsOf: unpacked), first)
        XCTAssertThrowsError(try BuiltinLibraryPackager.pack(source: source, destination: destination, selection: nil))
        XCTAssertEqual(try Data(contentsOf: samples.appendingPathComponent(firstHash + ".aiff")), first)
    }
}

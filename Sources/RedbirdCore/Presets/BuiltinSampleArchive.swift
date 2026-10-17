import Foundation

public enum BuiltinSampleArchive {
    public static let sessionCacheDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("Redbird-Samples-\(UUID().uuidString)", isDirectory: true)

    public static func pack(_ data: Data) throws -> Data {
        try (data as NSData).compressed(using: .lzfse) as Data
    }

    public static func unpack(_ data: Data) throws -> Data {
        try (data as NSData).decompressed(using: .lzfse) as Data
    }

    public static func resolve(hash: String, directory: URL, cacheDirectory: URL = sessionCacheDirectory) throws -> URL {
        guard hash.count == 64, hash.allSatisfy({ "0123456789abcdef".contains($0) }) else {
            throw RackDocumentError.invalid("Ungültiger Sample-Hash.")
        }
        let raw = directory.appendingPathComponent(hash + ".aiff")
        if FileManager.default.fileExists(atPath: raw.path) {
            guard SampleAssetManifest.digest(try Data(contentsOf: raw)) == hash else {
                throw RackDocumentError.invalid("Mod-Sample ist beschädigt: \(hash)")
            }
            return raw
        }
        let cached = cacheDirectory.appendingPathComponent(hash + ".aiff")
        if let data = try? Data(contentsOf: cached), SampleAssetManifest.digest(data) == hash { return cached }
        let packed = directory.appendingPathComponent(hash + ".lzfse")
        let data = try unpack(Data(contentsOf: packed))
        guard SampleAssetManifest.digest(data) == hash else {
            throw RackDocumentError.invalid("Entpacktes Mod-Sample ist beschädigt: \(hash)")
        }
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try data.write(to: cached, options: .atomic)
        return cached
    }

    public static func removeSessionCache() {
        try? FileManager.default.removeItem(at: sessionCacheDirectory)
    }
}

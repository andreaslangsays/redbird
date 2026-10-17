import Foundation

public struct BuiltinModPreset: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let samples: [Int: String]
    public var library: EngineDescriptor { .init(id: id, version: 1) }
    public func sampleURLs(fallback: [Int: URL]) throws -> [Int: URL] {
        var urls = fallback
        for (id, hash) in samples {
            guard (1000...1045).contains(id), hash.count == 64,
                  hash.allSatisfy({ "0123456789abcdef".contains($0) }),
                  let directory = Bundle.module.resourceURL?.appendingPathComponent("BuiltinMods/Samples") else {
                throw RackDocumentError.invalid("Mod-Sample fehlt: \(name), Slot \(id)")
            }
            urls[id] = try BuiltinSampleArchive.resolve(hash: hash, directory: directory)
        }
        return urls
    }
    public func kit(_ family: InstrumentFamily) -> DrumKitManifest {
        var kit = DrumKitManifest.original(family)
        kit.metadata.name = name; kit.builtinLibrary = library
        return kit
    }
}
public enum BuiltinModCatalog {
    public static func storedSampleBytes() -> [String: Int] {
        if let url = Bundle.module.url(forResource: "sample-sizes", withExtension: "json", subdirectory: "BuiltinMods"),
           let data = try? Data(contentsOf: url), let sizes = try? JSONDecoder().decode([String: BuiltinSampleSize].self, from: data) {
            return sizes.mapValues(\.storedBytes)
        }
        let hashes = Set(presets.flatMap { $0.samples.values })
        var sizes: [String: Int] = [:]
        for hash in hashes {
            if let url = Bundle.module.url(forResource: hash, withExtension: "aiff", subdirectory: "BuiltinMods/Samples"),
               let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize { sizes[hash] = size }
        }
        return sizes
    }

    public static let presets: [BuiltinModPreset] = {
        guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json", subdirectory: "BuiltinMods"),
              let data = try? Data(contentsOf: url), let values = try? JSONDecoder().decode([BuiltinModPreset].self, from: data),
              Set(values.map(\.id)).count == values.count else { return [] }
        return values
    }()
    public static func preset(id: String) -> BuiltinModPreset? { presets.first { $0.id == id } }
}

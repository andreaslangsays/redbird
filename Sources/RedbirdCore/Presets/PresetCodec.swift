import Foundation

public enum PresetCodec {
    public static func encode(_ document: PresetDocument) throws -> Data { try RackDocumentCodec.encode(document) }
    public static func decode(_ data: Data) throws -> PresetDocument {
        guard data.count <= 2_097_152 else { throw RackDocumentError.invalid("Preset-Manifest ist zu groß.") }
        let document = try JSONDecoder().decode(PresetDocument.self, from: data); try document.validate(); return document
    }
    public static func read(from url: URL) throws -> PresetDocument {
        let target = url.resolvingSymlinksInPath()
        let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.intValue <= 2_097_152 else { throw RackDocumentError.invalid("Preset-Datei ist zu groß oder keine reguläre Datei.") }
        let handle = try FileHandle(forReadingFrom: target)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 2_097_153) ?? Data()
        return try decode(data)
    }
    public static func write(_ document: PresetDocument, to url: URL) throws { try document.validate(); try encode(document).write(to: url, options: .atomic) }
}
/// Portable directory packages are staged beside the destination and published after validation.
public enum PresetPackage {
    private static func assets(_ document: PresetDocument) throws -> [SampleAssetManifest] {
        var result: [String: SampleAssetManifest] = [:]
        for asset in document.kits.flatMap(\.assets) {
            if let old = result[asset.id], old != asset { throw RackDocumentError.invalid("Widersprüchliche Sample-Asset-ID.") }
            result[asset.id] = asset
        }
        let values = Array(result.values)
        guard values.reduce(Int64(0), { $0 + Int64($1.byteCount) }) <= 536_870_912, Set(values.map(\.path)).count == values.count else { throw RackDocumentError.invalid("Doppelte Sample-Pfade im Paket.") }
        return values
    }
    public static func write(_ document: PresetDocument, assets data: [String: Data], to url: URL, replacingExisting: Bool = false) throws {
        try document.validate(); let manifest = try assets(document)
        guard Set(data.keys) == Set(manifest.map(\.id)) else { throw RackDocumentError.invalid("Unvollständige Paket-Assets.") }
        let fm = FileManager.default
        guard replacingExisting || !fm.fileExists(atPath: url.path) else { throw RackDocumentError.invalid("Das Paket existiert bereits. Bitte einen neuen Namen wählen.") }
        let staging = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).preset-tmp")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        for asset in manifest {
            let bytes = data[asset.id]!
            guard bytes.count == asset.byteCount, SampleAssetManifest.digest(bytes) == asset.sha256 else { throw RackDocumentError.invalid("Sample-Prüfsumme stimmt nicht.") }
            let destination = staging.appendingPathComponent(asset.path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: destination)
        }
        try PresetCodec.write(document, to: staging.appendingPathComponent("manifest.json"))
        _ = try read(from: staging)
        if replacingExisting, fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: url)
        }
    }
    public static func read(from url: URL) throws -> PresetDocument {
        let root = url.resolvingSymlinksInPath().standardizedFileURL
        let fm = FileManager.default
        let manifestURL = root.appendingPathComponent("manifest.json")
        guard manifestURL.resolvingSymlinksInPath().path == manifestURL.path else { throw RackDocumentError.invalid("Manifest darf kein symbolischer Link sein.") }
        guard let manifestSize = try fm.attributesOfItem(atPath: manifestURL.path)[.size] as? NSNumber, manifestSize.intValue <= 2_097_152 else { throw RackDocumentError.invalid("Preset-Manifest ist zu groß.") }
        let document = try PresetCodec.read(from: manifestURL)
        for asset in try assets(document) {
            let file = root.appendingPathComponent(asset.path).standardizedFileURL
            guard file.resolvingSymlinksInPath().path == file.path,
                  let size = try fm.attributesOfItem(atPath: file.path)[.size] as? NSNumber, size.intValue == asset.byteCount else { throw RackDocumentError.invalid("Sample-Datei fehlt, ist verlinkt oder hat eine falsche Größe.") }
            let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
            guard bytes.count == asset.byteCount, SampleAssetManifest.digest(bytes) == asset.sha256 else { throw RackDocumentError.invalid("Beschädigte Sample-Datei.") }
        }
        return document
    }
}

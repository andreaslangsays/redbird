import Foundation

public enum UserDrumKits {
    private static let prefix = "user-kit:"

    public static func identifier(for uuid: UUID) -> String { prefix + uuid.uuidString }

    public static func uuid(for identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }

    public static func packageURL(for uuid: UUID) throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: false)
        return root.appendingPathComponent("Redbird/Drumkits/\(uuid.uuidString).redbirdkit", isDirectory: true)
    }

    public static func read(from url: URL) throws -> (DrumKitManifest, [Int: URL]) {
        guard let kit = try PresetPackage.read(from: url).kit, kit.builtinLibrary == .factorySamples else {
            throw RackDocumentError.invalid("Bitte ein Redbird-Drumkit mit Werkssample-Basis auswählen.")
        }
        let root = url.resolvingSymlinksInPath()
        let paths = Dictionary(uniqueKeysWithValues: kit.assets.map { ($0.id, $0.path) })
        var samples: [Int: URL] = [:]
        for slot in kit.slots {
            if let asset = slot.assetID, let path = paths[asset] {
                samples[slot.sampleID] = root.appendingPathComponent(path)
            }
        }
        return (kit, samples)
    }

    public static func sampleURLs(for uuid: UUID, family: InstrumentFamily, fallback: [Int: URL]) throws -> [Int: URL] {
        let url = try packageURL(for: uuid)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RackDocumentError.invalid("Ein eigenes Drumkit fehlt in der lokalen Bibliothek. Lade das zugehörige .redbirdkit-Paket.")
        }
        let (kit, samples) = try read(from: url)
        guard kit.metadata.id == uuid else {
            throw RackDocumentError.invalid("Die ID des installierten Drumkits stimmt nicht mit dem Song überein.")
        }
        guard kit.family == family else { throw RackDocumentError.invalid("Das Drumkit gehört zur anderen Drummaschine.") }
        return fallback.merging(samples) { _, edited in edited }
    }
}

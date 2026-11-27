import Foundation

public enum UserDrumKits {
    private static let prefix = "user-kit:"
    // Old labels followed the approximating player. Migrate only custom edits;
    // factory and bundled mod files already carry their original resource IDs.
    private static let legacy808IDs = [
        1013: 1014, 1014: 1022, 1015: 1020, 1016: 1018, 1017: 1021,
        1018: 1016, 1020: 1017, 1021: 1013, 1022: 1015
    ]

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
        guard var kit = try PresetPackage.read(from: url).kit, kit.builtinLibrary == .factorySamples else {
            throw RackDocumentError.invalid("Bitte ein Redbird-Drumkit mit Werkssample-Basis auswählen.")
        }
        if kit.family == .tr808 && kit.resourceSampleIDs != true {
            let edits = Dictionary(uniqueKeysWithValues: kit.slots.compactMap { slot in
                slot.assetID.map { (legacy808IDs[slot.sampleID] ?? slot.sampleID, $0) }
            })
            kit.slots = kit.slots.map { slot in
                if let asset = edits[slot.sampleID] { return .init(sampleID: slot.sampleID, assetID: asset) }
                return .init(sampleID: slot.sampleID, builtinSampleID: slot.sampleID)
            }
        }
        kit.resourceSampleIDs = true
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

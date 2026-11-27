import Foundation
import CryptoKit

public struct SampleAssetManifest: Codable, Equatable {
    public var id: String
    public var path: String
    public var sha256: String
    public var byteCount: Int
    public static func make(id: String, path: String, data: Data) -> Self {
        .init(id: id, path: path, sha256: digest(data), byteCount: data.count)
    }
    public static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    public func validate() throws {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !id.isEmpty, id.count <= 128, path.count <= 512, components.first == "Samples", components.count >= 2,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), !path.contains("\\"), !path.contains("\0"),
              sha256.count == 64, sha256.allSatisfy({ "0123456789abcdef".contains($0) }), (1...268_435_456).contains(byteCount) else {
            throw RackDocumentError.invalid("Ungültige Sample-Referenz oder Paketpfad.")
        }
    }
}
public struct DrumSampleSlot: Codable, Equatable {
    public var sampleID: Int
    public var builtinSampleID: Int?
    public var assetID: String?
    public init(sampleID: Int, builtinSampleID: Int? = nil, assetID: String? = nil) { self.sampleID = sampleID; self.builtinSampleID = builtinSampleID; self.assetID = assetID }
}
/// Sample slots retain the original layer/variant identities, including snare noise layers.
public struct DrumKitManifest: Codable, Equatable {
    public var builtinLibrary: EngineDescriptor = .factorySamples
    public var metadata: PresetMetadata
    public var family: InstrumentFamily
    public var slots: [DrumSampleSlot]
    public var assets: [SampleAssetManifest]
    /// Absent in kits written with the legacy 808 editor slot labels.
    public var resourceSampleIDs: Bool? = true
    public static func original(_ family: InstrumentFamily) -> Self {
        .init(metadata: .init(name: family == .tr808 ? "Original 808" : "Original 909"), family: family,
              slots: family.sampleIDs.map { .init(sampleID: $0, builtinSampleID: $0) }, assets: [])
    }
    public func validate() throws {
        try metadata.validate()
        guard builtinLibrary.isValid, family != .tb303, slots.count == family.sampleIDs.count, Set(slots.map(\.sampleID)) == Set(family.sampleIDs),
              Set(assets.map(\.id)).count == assets.count, Set(assets.map(\.path)).count == assets.count else { throw RackDocumentError.invalid("Ungültige Drum-Slots oder doppelte Assets.") }
        for asset in assets { try asset.validate() }
        let assetIDs = Set(assets.map(\.id))
        var used: Set<String> = []
        for slot in slots {
            guard (slot.builtinSampleID != nil) != (slot.assetID != nil) else { throw RackDocumentError.invalid("Ein Sample-Slot braucht genau eine Quelle.") }
            if let builtin = slot.builtinSampleID, builtin != slot.sampleID { throw RackDocumentError.invalid("Ungültige Originalsample-Referenz.") }
            if let id = slot.assetID {
                guard assetIDs.contains(id) else { throw RackDocumentError.invalid("Sample-Asset fehlt.") }; used.insert(id)
            }
        }
        guard used == assetIDs else { throw RackDocumentError.invalid("Nicht zugeordnete Sample-Assets.") }
    }
}

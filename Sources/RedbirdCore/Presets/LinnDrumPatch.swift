import Foundation
import RedbirdNativeEngine

public enum Drum909EngineKind: Int, Codable, CaseIterable, Identifiable, Sendable {
    case tr909 = 0
    case linn1980 = 1
    case linn1982 = 2
    case linn1984 = 3

    public var id: Int { rawValue }
    public var isLinn: Bool { self != .tr909 }
    public var eraIndex: Int { max(0, rawValue - 1) }

    public var title: String {
        switch self {
        case .tr909: return "TR-909"
        case .linn1980: return "Linn 1980 (LM-1)"
        case .linn1982: return "Linn 1982 (LinnDrum)"
        case .linn1984: return "Linn 1984 (Linn 9000)"
        }
    }

    public var shortTitle: String {
        switch self {
        case .tr909: return "TR-909"
        case .linn1980: return "LM-1 '80"
        case .linn1982: return "Linn '82"
        case .linn1984: return "L9000 '84"
        }
    }

    public var hardwareSummary: String {
        switch self {
        case .tr909: return "OpenRB · ReBirth 2.0 · Hybrid-Drummaschine"
        case .linn1980: return "28 kHz · 8-Bit μ-Law EPROMs · dunkle Voice-Cards · Claves auf RS"
        case .linn1982: return "35 kHz · 8-Bit μ-Law EPROMs · 28 kHz Becken · 3 Dynamikstufen"
        case .linn1984: return "18–37 kHz · Studio-Raumanteil · Ride 2 & Crash 2 bei Accent"
        }
    }

    public var descriptor: EngineDescriptor {
        switch self {
        case .tr909: return .cxxDrums
        case .linn1980: return .init(id: "redbird.linn1980", version: 1)
        case .linn1982: return .init(id: "redbird.linn1982", version: 1)
        case .linn1984: return .init(id: "redbird.linn1984", version: 1)
        }
    }
}

public enum LinnDrumSocket: Int, CaseIterable, Identifiable, Sendable {
    case bd = 0, sd, lt, mt, ht, rs, cp, hh, cr, rd

    public var id: Int { rawValue }

    public var instrumentIndex: Int {
        [1, 2, 3, 4, 5, 6, 7, 8, 10, 11][rawValue]
    }

    public var shortLabel: String {
        ["BD", "SD", "LT", "MT", "HT", "RS", "CP", "HH", "CR", "RD"][rawValue]
    }

    public var fullName: String {
        [
            "Bass Drum",
            "Snare Drum",
            "Low Tom / Conga Lo",
            "Mid Tom / Conga Hi",
            "Hi Tom / Cowbell",
            "Sidestick / Cabasa",
            "Hand Claps / Tamb",
            "Hi-Hat (CH/OH)",
            "Crash Cymbal",
            "Ride Cymbal"
        ][rawValue]
    }

    public var panParameter: ParameterID {
        ParameterID.linnPanIDs[rawValue]
    }

    public var chipParameter: ParameterID {
        ParameterID.linnChipIDs[rawValue]
    }

    public var extraTuneParameter: ParameterID? {
        switch self {
        case .rs: return .d9LinnTuneRS
        case .cp: return .d9LinnTuneCP
        case .hh: return .d9LinnTuneHH
        default: return nil
        }
    }

    public var extraTuneIndex: Int? {
        switch self {
        case .rs: return 0
        case .cp: return 1
        case .hh: return 2
        default: return nil
        }
    }

    public static func forInstrument(_ instrument: Int) -> LinnDrumSocket? {
        switch instrument {
        case 1: return .bd
        case 2: return .sd
        case 3: return .lt
        case 4: return .mt
        case 5: return .ht
        case 6: return .rs
        case 7: return .cp
        case 8, 9: return .hh
        case 10: return .cr
        case 11: return .rd
        default: return nil
        }
    }
}

public enum LinnChipGroup: Int, CaseIterable, Identifiable, Sendable {
    case machines = 0
    case alternates = 1
    case classicKits = 2
    case genreKits = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .machines: return "Werk-EPROMs (1980 / 1982 / 1984)"
        case .alternates: return "Alternativ-EPROMs"
        case .classicKits: return "Klassiker-Kits"
        case .genreKits: return "Genre-Kits"
        }
    }
}

public struct LinnChipInfo: Identifiable, Equatable, Sendable {
    public let index: Int
    public let id: String
    public let name: String
    public let line2: String
    public let group: LinnChipGroup
    public let kitIndex: Int?
    public let fitsMask: UInt32
}

public struct LinnKitInfo: Identifiable, Equatable, Sendable {
    public let index: Int
    public let id: String
    public let name: String
    public let tag: String
    public let isGenre: Bool
}

public enum LinnDrumCatalog {
    public static let chips: [LinnChipInfo] = {
        let count = Int(redbird_linn_chip_count())
        var result: [LinnChipInfo] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            var idPtr: UnsafePointer<CChar>?
            var namePtr: UnsafePointer<CChar>?
            var line2Ptr: UnsafePointer<CChar>?
            var group: Int32 = 0
            var kitIndex: Int32 = -1
            var fits: UInt32 = 0
            if redbird_linn_chip_info(Int32(i), &idPtr, &namePtr, &line2Ptr, &group, &kitIndex, &fits),
               let idPtr, let namePtr, let line2Ptr {
                result.append(LinnChipInfo(
                    index: i,
                    id: String(cString: idPtr),
                    name: String(cString: namePtr),
                    line2: String(cString: line2Ptr),
                    group: LinnChipGroup(rawValue: Int(group)) ?? .alternates,
                    kitIndex: kitIndex >= 0 ? Int(kitIndex) : nil,
                    fitsMask: fits
                ))
            }
        }
        return result
    }()

    private static let chipsByID: [String: LinnChipInfo] = Dictionary(uniqueKeysWithValues: chips.map { ($0.id, $0) })

    public static let kits: [LinnKitInfo] = {
        let count = Int(redbird_linn_kit_count())
        var result: [LinnKitInfo] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            var idPtr: UnsafePointer<CChar>?
            var namePtr: UnsafePointer<CChar>?
            var tagPtr: UnsafePointer<CChar>?
            var isGenre = false
            if redbird_linn_kit_info(Int32(i), &idPtr, &namePtr, &tagPtr, &isGenre),
               let idPtr, let namePtr, let tagPtr {
                result.append(LinnKitInfo(
                    index: i,
                    id: String(cString: idPtr),
                    name: String(cString: namePtr),
                    tag: String(cString: tagPtr),
                    isGenre: isGenre
                ))
            }
        }
        return result
    }()

    public static var classicKits: [LinnKitInfo] { kits.filter { !$0.isGenre } }
    public static var genreKits: [LinnKitInfo] { kits.filter(\.isGenre) }

    public static func chip(at index: Int) -> LinnChipInfo? {
        chips.indices.contains(index) ? chips[index] : nil
    }

    public static func chip(id: String) -> LinnChipInfo? {
        chipsByID[id]
    }

    public static func parameterValue(forChipID id: String?) -> Float {
        guard let id, let info = chipsByID[id] else { return 0 }
        return Float(info.index + 1)
    }

    public static func chipID(forParameterValue value: Float) -> String? {
        let index = Int(value.rounded()) - 1
        guard chips.indices.contains(index) else { return nil }
        return chips[index].id
    }

    public static func factoryChip(era: Int, socket: LinnDrumSocket) -> LinnChipInfo? {
        let idx = Int(redbird_linn_factory_chip_for_socket(Int32(max(0, min(2, era))), Int32(socket.rawValue)))
        return chip(at: idx)
    }

    public static func chips(for socket: LinnDrumSocket, era: Int, group: LinnChipGroup? = nil) -> [LinnChipInfo] {
        let accept = redbird_linn_socket_accept_mask(Int32(socket.rawValue))
        let factory = factoryChip(era: era, socket: socket)?.index ?? -1
        var list: [LinnChipInfo] = []
        if let f = chip(at: factory), (group == nil || group == .machines) {
            list.append(f)
        }
        for c in chips where c.index != factory && (c.fitsMask & accept) != 0 {
            if let group, c.group != group { continue }
            list.append(c)
        }
        return list
    }

    public static func kitChipIDs(kitIndex: Int) -> [String?] {
        LinnDrumSocket.allCases.map { socket in
            let idx = Int(redbird_linn_kit_chip_for_socket(Int32(kitIndex), Int32(socket.rawValue)))
            return chip(at: idx)?.id
        }
    }

    public static func kitIndex(matching chipIDs: [String?]) -> Int? {
        guard chipIDs.count == LinnDrumSocket.allCases.count else { return nil }
        for kit in kits {
            if kitChipIDs(kitIndex: kit.index) == chipIDs { return kit.index }
        }
        return nil
    }

    /// Swaps Toms/RS/CP to classic LinnDrum percussion voices (Congas, Cowbell, Cabasa, Tambourine).
    public static func percussionSetChipIDs(era: Int) -> [String?] {
        let prefix = ["LM1", "LD", "L9K"][max(0, min(2, era))]
        return [
            nil,                       // BD
            nil,                       // SD
            "\(prefix)_CONGALO",       // LT -> Conga Lo
            "\(prefix)_CONGAHI",       // MT -> Conga Hi
            "\(prefix)_COWBELL",       // HT -> Cowbell
            "\(prefix)_CABASA",        // RS -> Cabasa
            "\(prefix)_TAMB",          // CP -> Tambourine
            nil,                       // HH
            nil,                       // CR
            nil                        // RD
        ]
    }

    public static func isPercussionSet(_ chipIDs: [String?], era: Int) -> Bool {
        chipIDs == percussionSetChipIDs(era: era)
    }

    public static func shortChannelLabel(for instrument: Int, era: Int, chipIDs: [String?]) -> String {
        if instrument == 0 { return "AC" }
        if instrument == 8 { return "CH" }
        if instrument == 9 { return "OH" }
        guard let socket = LinnDrumSocket.forInstrument(instrument) else { return "" }
        let installed = socket.rawValue < chipIDs.count ? chipIDs[socket.rawValue] : nil
        if let id = installed {
            if id.contains("CONGALO") { return "CGL" }
            if id.contains("CONGAHI") { return "CGH" }
            if id.contains("COWBELL") { return "CB" }
            if id.contains("CABASA") { return "CAB" }
            if id.contains("TAMB") { return "TMB" }
            if id == "LM1_SIDESTICK" { return "CLV" }
            if id == "R_RIMSHOT" { return "RIM" }
            if id == "R_WOODBLOCK" { return "WDB" }
            if id == "R_SHAKER" { return "SHK" }
            if id == "R_SNAP" { return "SNP" }
            if id == "R_BONGO" { return "BNG" }
            if id == "R_TIMBALE" { return "TBL" }
            if id == "R_TIMPANI" { return "TMP" }
            if id == "R_FUNKBASS" { return "FBS" }
            if id == "R_AGOGO" { return "AGO" }
            if id == "R_TRIANGLE" { return "TRI" }
            if id == "R_BELL" { return "BEL" }
            if id == "R_CHINA" { return "CHN" }
            if id == "R_SPLASH" { return "SPL" }
            if id == "R_RIDEBELL" { return "RBL" }
        } else if socket == .rs && era == 0 {
            return "CLV"
        }
        return socket.shortLabel
    }

    public static func preburnChip(era: Int, socket: LinnDrumSocket, chipID: String?) {
        guard let chipID, let info = chipsByID[chipID] else { return }
        redbird_linn_preburn_chip(Int32(max(0, min(2, era))), Int32(socket.rawValue), Int32(info.index))
    }

    public static func preburnKit(era: Int, kitIndex: Int) {
        redbird_linn_preburn_kit(Int32(max(0, min(2, era))), Int32(kitIndex))
    }

    public static func preburnPatch(_ patch: LinnDrumPatch) {
        guard patch.engine.isLinn else { return }
        let era = patch.engine.eraIndex
        for socket in LinnDrumSocket.allCases {
            if socket.rawValue < patch.chipIDs.count, let id = patch.chipIDs[socket.rawValue] {
                preburnChip(era: era, socket: socket, chipID: id)
            }
        }
    }
}

public struct LinnDrumPatch: Codable, Equatable, Sendable {
    public var engine: Drum909EngineKind = .tr909
    public var pans: [Float] = Array(repeating: 0.5, count: LinnDrumSocket.allCases.count)
    public var extraTunes: [Float] = Array(repeating: 0.5, count: 3)
    public var chipIDs: [String?] = Array(repeating: nil, count: LinnDrumSocket.allCases.count)

    public init(
        engine: Drum909EngineKind = .tr909,
        pans: [Float] = Array(repeating: 0.5, count: LinnDrumSocket.allCases.count),
        extraTunes: [Float] = Array(repeating: 0.5, count: 3),
        chipIDs: [String?] = Array(repeating: nil, count: LinnDrumSocket.allCases.count)
    ) {
        self.engine = engine
        self.pans = pans
        self.extraTunes = extraTunes
        self.chipIDs = chipIDs
    }

    public func validate() throws {
        guard pans.count == LinnDrumSocket.allCases.count,
              pans.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              extraTunes.count == 3,
              extraTunes.allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              chipIDs.count == LinnDrumSocket.allCases.count else {
            throw RackDocumentError.invalid("Ungültiger Linn-Drum-Patch.")
        }
        for id in chipIDs {
            if let id, LinnDrumCatalog.chip(id: id) == nil {
                throw RackDocumentError.invalid("Unbekannter Linn-PROM-Chip: \(id)")
            }
        }
    }

    public func parameterValue(_ id: ParameterID) -> Float? {
        if id == .d9Engine { return Float(engine.rawValue) }
        if let idx = ParameterID.linnPanIDs.firstIndex(of: id) { return pans[idx] }
        if let idx = ParameterID.linnExtraTuneIDs.firstIndex(of: id) { return extraTunes[idx] }
        if let idx = ParameterID.linnChipIDs.firstIndex(of: id) { return LinnDrumCatalog.parameterValue(forChipID: chipIDs[idx]) }
        return nil
    }

    public mutating func setParameter(_ id: ParameterID, value: Float) {
        if id == .d9Engine {
            engine = Drum909EngineKind(rawValue: Int(max(0, min(3, value.rounded())))) ?? .tr909
        } else if let idx = ParameterID.linnPanIDs.firstIndex(of: id) {
            pans[idx] = max(0, min(1, value))
        } else if let idx = ParameterID.linnExtraTuneIDs.firstIndex(of: id) {
            extraTunes[idx] = max(0, min(1, value))
        } else if let idx = ParameterID.linnChipIDs.firstIndex(of: id) {
            chipIDs[idx] = LinnDrumCatalog.chipID(forParameterValue: value)
        }
    }
}

public enum UnitID: UInt32, CaseIterable { case tb303One, tb303Two, tr808, tr909 }
public struct PatternID: Equatable, Hashable {
    public let bank: Int
    public let slot: Int
    public var index: Int { bank * 8 + slot }
    public init?(bank: Int, slot: Int) {
        guard (0..<4).contains(bank), (0..<8).contains(slot) else { return nil }
        self.bank = bank; self.slot = slot
    }
}
public struct SnapshotToken: Equatable { public let rawValue: UInt64 }

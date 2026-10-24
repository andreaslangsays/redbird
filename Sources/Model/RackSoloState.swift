import Combine

/// Temporary monitor selection. Stored MIX switches and song parameters stay intact.
@MainActor public final class RackSoloState: ObservableObject {
    @Published public private(set) var mask: UInt32 = 0

    public init() {}

    public func isSolo(unit: Int) -> Bool {
        guard (0..<4).contains(unit) else { return false }
        return mask & (1 << unit) != 0
    }

    public func isAudible(unit: Int, mixOn: Bool) -> Bool {
        guard (0..<4).contains(unit) else { return false }
        return mask == 0 ? mixOn : isSolo(unit: unit)
    }

    public func toggle(unit: Int) {
        guard (0..<4).contains(unit) else { return }
        mask ^= 1 << unit
    }

    public func reset() {
        if mask != 0 { mask = 0 }
    }
}

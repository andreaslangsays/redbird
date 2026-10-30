import RealtimeSupport
/// Producer-side value; the audio thread copies the C payload into private storage.
/// Host-only: the fixed rack payload requires sufficient producer stack for Swift
/// Debug value temporaries (use MainActor or an explicitly sized host thread).
/// Small-stack producers should prepare caller-owned heap storage and publish through
/// rt_publish_snapshot, which accepts a pointer. Never construct/copy this value in render.
public struct RackPatternSnapshot {
    private final class StorageBox {
        let pointer: UnsafeMutablePointer<RTRackSnapshot>
        init() {
            guard let p = rt_rack_create() else { preconditionFailure("Could not allocate rack snapshot") }
            pointer = p
        }
        init(copying other: UnsafePointer<RTRackSnapshot>) {
            guard let p = rt_rack_create() else { preconditionFailure("Could not allocate rack snapshot") }
            UnsafeMutableRawPointer(p).copyMemory(
                from: UnsafeRawPointer(other),
                byteCount: MemoryLayout<RTRackSnapshot>.size
            )
            pointer = p
        }
        deinit {
            rt_rack_destroy(pointer)
        }
    }
    private var box = StorageBox()
    private var noteOwners: [Int: SynthNotesOwner] = [:]
    internal var storagePointer: UnsafePointer<RTRackSnapshot> {
        UnsafePointer(box.pointer)
    }
    @inline(__always)
    private mutating func ensureUnique() -> UnsafeMutablePointer<RTRackSnapshot> {
        if !isKnownUniquelyReferenced(&box) {
            box = StorageBox(copying: box.pointer)
        }
        return box.pointer
    }
    public var storage: RTRackSnapshot {
        _read { yield box.pointer.pointee }
        _modify {
            let p = ensureUnique()
            yield &p.pointee
        }
    }
    public var revision: UInt64 {
        get { box.pointer.pointee.revision }
        set { ensureUnique().pointee.revision = newValue }
    }
    public init() {}
    public mutating func setPattern(_ pattern: FixedPattern, unit: UnitID, id: PatternID) {
        var p = pattern.storage; rt_set_pattern(ensureUnique(), unit.rawValue, UInt32(id.index), &p)
    }
    public mutating func setSynthPattern(_ pattern: FixedSynthPattern, unit: UnitID, id: PatternID) {
        guard unit == .tb303One || unit == .tb303Two else { return }
        noteOwners[Int(unit.rawValue) * 32 + id.index] = pattern.owner
        var p = pattern.storage; rt_set_synth_pattern(ensureUnique(), unit.rawValue, UInt32(id.index), &p)
    }
    public mutating func setRevision(_ revision: UInt64, unit: UnitID, id: PatternID) {
        let ptr = ensureUnique()
        var p = rt_pattern(ptr, unit.rawValue, UInt32(id.index))!.pointee
        p.revision = revision; rt_set_pattern(ptr, unit.rawValue, UInt32(id.index), &p)
    }
    public mutating func select(unit: UnitID, id: PatternID) {
        rt_set_selected(ensureUnique(), unit.rawValue, UInt32(id.index))
    }
    /// Host-only validation and COW publication. Invalid edits retain the last
    /// valid payload. Every accepted call advances the song revision.
    public mutating func setSongArrangement(_ arrangement: SongArrangement?) {
        guard arrangement?.isValid ?? true else { return }
        let pointer = ensureUnique()
        let revision = pointer.pointee.song.revision &+ 1
        rt_song_clear(pointer)
        if let arrangement {
            for (unit, track) in arrangement.tracks.enumerated() {
                for (index, block) in track.enumerated() {
                    rt_song_set_block(pointer, UInt32(unit), UInt32(index), block.id,
                                      UInt32(block.pattern), block.startBeat, block.durationBeats)
                }
            }
            rt_song_configure(pointer, arrangement.mode == .song ? 1 : 0,
                              arrangement.loop ? 1 : 0, arrangement.durationBeats)
        }
        pointer.pointee.song.revision = revision
    }

}

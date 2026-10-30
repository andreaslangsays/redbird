/// Chooses whether the sequencer repeats selected patterns or follows the song.
public enum SongPlaybackMode: String, Codable, Sendable {
    case pattern, song
}

/// A reference to a pattern on its instrument's song track.
public struct SongBlock: Codable, Equatable, Identifiable, Sendable {
    public var id: UInt32
    public var pattern: Int
    public var startBeat: Double
    public var durationBeats: Double

    public init(id: UInt32, pattern: Int, startBeat: Double, durationBeats: Double) {
        self.id = id
        self.pattern = pattern
        self.startBeat = startBeat
        self.durationBeats = durationBeats
    }

    public var endBeat: Double { startBeat + durationBeats }
}

/// Four independently arranged instrument tracks. Invalid edits are rejected by
/// the producer before any fixed payload is published to the audio thread.
public struct SongArrangement: Codable, Equatable, Sendable {
    public var tracks: [[SongBlock]]
    public var mode: SongPlaybackMode
    public var loop: Bool

    public init(tracks: [[SongBlock]] = Array(repeating: [], count: 4), mode: SongPlaybackMode = .pattern, loop: Bool = false) {
        self.tracks = tracks
        self.mode = mode
        self.loop = loop
    }

    public var durationBeats: Double {
        tracks.flatMap { $0 }.map(\.endBeat).max() ?? 0
    }

    public var isValid: Bool {
        guard tracks.count == 4 else { return false }
        var ids = Set<UInt32>()
        for track in tracks {
            guard track.count <= 256 else { return false }
            var previousEnd = 0.0
            for block in track {
                guard block.id != 0, ids.insert(block.id).inserted,
                      (0..<32).contains(block.pattern),
                      block.startBeat.isFinite, block.durationBeats.isFinite, block.endBeat.isFinite,
                      block.startBeat >= previousEnd, block.startBeat >= 0,
                      block.durationBeats > 0, block.endBeat > block.startBeat, block.endBeat <= 65536 else { return false }
                previousEnd = block.endBeat
            }
        }
        return true
    }
}

/// Stable pattern identity is separate from a renderer's per-voice allocation token.
/// Inputs are stored exactly; FreeSynthPatternEditing.validate rejects invalid data.
public struct SynthNoteEvent: Codable, Equatable, Identifiable {
    public var id: UInt32
    public var midiNote: UInt8
    public var startBeat: Double
    public var durationBeats: Double
    public var velocity: Float
    public var isAccent: Bool
    public var legatoFromID: UInt32?
    /// The predecessor belongs to the preceding iteration, including a one-note loop.
    public var legatoFromPreviousLoop: Bool

    public var isSlide: Bool {
        get { legatoFromID != nil || legatoFromPreviousLoop }
        set {
            if !newValue {
                legatoFromID = nil
                legatoFromPreviousLoop = false
            }
        }
    }

    public init(id: UInt32, midiNote: UInt8, startBeat: Double, durationBeats: Double,
                velocity: Float = 1, isAccent: Bool = false, legatoFromID: UInt32? = nil, legatoFromPreviousLoop: Bool = false) {
        self.id = id; self.midiNote = midiNote
        self.startBeat = startBeat; self.durationBeats = durationBeats
        self.velocity = velocity; self.isAccent = isAccent; self.legatoFromID = legatoFromID
        self.legatoFromPreviousLoop = legatoFromPreviousLoop
    }

    private enum CodingKeys: String, CodingKey {
        case id, midiNote, startBeat, durationBeats, velocity, isAccent, legatoFromID, legatoFromPreviousLoop
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UInt32.self, forKey: .id)
        midiNote = try values.decode(UInt8.self, forKey: .midiNote)
        startBeat = try values.decode(Double.self, forKey: .startBeat)
        durationBeats = try values.decode(Double.self, forKey: .durationBeats)
        velocity = try values.decode(Float.self, forKey: .velocity)
        isAccent = try values.decode(Bool.self, forKey: .isAccent)
        legatoFromID = try values.decodeIfPresent(UInt32.self, forKey: .legatoFromID)
        legatoFromPreviousLoop = try values.decodeIfPresent(Bool.self, forKey: .legatoFromPreviousLoop) ?? false
    }
}

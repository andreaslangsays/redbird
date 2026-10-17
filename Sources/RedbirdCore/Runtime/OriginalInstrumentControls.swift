import RedbirdNativeEngine

/// Host/UI presentation of statically verified original control domains.
/// Stable automation addresses remain normalized; the instrument applies its own curve.
public enum OriginalInstrumentControls {
    public static func encoded(_ normalized:Float)->UInt8? {
        guard normalized.isFinite else { return nil }
        return UInt8((max(0,min(1,normalized))*127).rounded())
    }
    public static func bassTuningText(_ normalized:Float)->String {
        guard let code=encoded(normalized) else { return "—" }
        let semitones=redbird_control_bass_transpose(Int32(code))
        return "\(semitones>0 ? "+" : "")\(semitones) st"
    }
}

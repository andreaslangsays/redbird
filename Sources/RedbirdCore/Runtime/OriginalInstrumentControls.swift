import RedbirdNativeEngine
import Foundation

/// Host/UI presentation of statically verified original control domains.
/// Stable automation addresses remain normalized; the instrument applies its own curve.
public enum OriginalInstrumentControls {
    public static func encoded(_ normalized:Float)->UInt8? {
        guard normalized.isFinite else { return nil }
        return UInt8((max(0,min(1,normalized))*127).rounded())
    }
    /// Fader attenuation relative to fully open; presentation only, off the audio thread.
    public static func mixerAttenuationText(_ normalized:Float)->String {
        guard encoded(normalized) != nil else { return "—" }
        let gain=redbird_control_mixer_gain(normalized)
        guard gain>0 else { return "−∞ dB" }
        return String(format:"%.1f dB",20*log10(Double(gain)))
    }
    public static func bassTuningText(_ normalized:Float)->String {
        guard let code=encoded(normalized) else { return "—" }
        let semitones=redbird_control_bass_transpose(Int32(code))
        return "\(semitones>0 ? "+" : "")\(semitones) st"
    }
}

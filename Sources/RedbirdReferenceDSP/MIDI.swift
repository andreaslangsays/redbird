/// Decodes complete MIDI-1 channel messages. Running status, packet assembly and device IO belong to the host.
public struct MIDIEventDecoder {
    public init() {}
    public func decode(status: UInt8, data1: UInt8, data2: UInt8, sampleOffset: UInt32 = 0) -> DSPEvent? {
        guard status >= 0x80, status < 0xf0, data1 < 128, data2 < 128 else { return nil }
        let channel = status & 15
        let unit: UInt8
        switch channel { case 0: unit = 0; case 1: unit = 1; case 9: unit = 2; case 10: unit = 3; default: return nil }
        switch status & 0xf0 {
        case 0x80: return DSPEvent(sampleOffset: sampleOffset, kind: .noteOff, unit: unit, note: data1)
        case 0x90:
            return DSPEvent(sampleOffset: sampleOffset, kind: data2 == 0 ? .noteOff : (unit < 2 ? .noteOn : .drum), unit: unit,
                            value: Float(data2)/127, note: data1)
        case 0xb0:
            if data1 == 120 || data1 == 123 { return DSPEvent(sampleOffset: sampleOffset, kind: .allNotesOff, unit: unit) }
            let id: DSPParameter?
            switch data1 {
            case 7: id = unit == 0 ? .s1Volume : unit == 1 ? .s2Volume : unit == 2 ? .d8Volume : .d9Volume
            case 10: id = unit == 0 ? .s1Pan : unit == 1 ? .s2Pan : unit == 2 ? .d8Pan : .d9Pan
            case 74 where unit < 2: id = unit == 0 ? .s1Cutoff : .s2Cutoff
            case 71 where unit < 2: id = unit == 0 ? .s1Resonance : .s2Resonance
            default: id = nil
            }
            guard let id else { return nil }
            return DSPEvent(sampleOffset: sampleOffset, kind: .parameter, unit: unit, parameter: id.rawValue, value: Float(data2)/127, duration: 128)
        case 0xe0 where unit < 2:
            let value = Int(data1) | Int(data2) << 7
            return DSPEvent(sampleOffset: sampleOffset, kind: .pitchBend, unit: unit, value: Float(value-8192)/8192)
        default: return nil
        }
    }
}

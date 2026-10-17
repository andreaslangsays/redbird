import Foundation

private struct SampleVoice {
    var sample: SampleView?
    var position: Double = 0, rate: Double = 1
    var gain: Float = 0, env: Float = 1, decay: Float = 1, tone: Float = 1, lp: Float = 0
    var chokeRemaining = 0, instrument = 0
    @inline(__always) mutating func render() -> Float {
        guard let sample else { return 0 }
        let index = Int(position)
        guard index < sample.count else { self.sample = nil; return 0 }
        let next = min(index+1,sample.count-1)
        let frac = Float(position-Double(index))
        let raw = sample.pointer[index]+frac*(sample.pointer[next]-sample.pointer[index])
        lp += tone*(raw-lp)
        let fade = chokeRemaining > 0 ? Float(chokeRemaining)/128 : 1
        let result = lp*gain*env*fade
        env *= decay; position += rate
        if chokeRemaining > 0 { chokeRemaining -= 1; if chokeRemaining == 0 { self.sample = nil } }
        if position >= Double(sample.count) || env < 0.000001 { self.sample = nil }
        return result.isFinite ? result : 0
    }
}
/// Original PCM data; instrument mapping and control curves are provisional until original playback comparison.
public final class DrumMachine {
    private let unit: UInt8, sampleRate: Double, samples: SampleBank
    private let voices: UnsafeMutablePointer<SampleVoice>
    private var cursor = 0
    public init(unit: UInt8, sampleRate: Double, samples: SampleBank) {
        self.unit = unit; self.sampleRate = sampleRate; self.samples = samples
        voices = .allocate(capacity: 24); voices.initialize(repeating: SampleVoice(),count: 24)
    }
    deinit { voices.deinitialize(count: 24); voices.deallocate() }
    public var activeVoiceCount: Int { var n=0; for i in 0..<24 { if voices[i].sample != nil { n += 1 } }; return n }
    public func reset() { for i in 0..<24 { voices[i] = SampleVoice() }; cursor = 0 }
    public func chokeHiHats() { for i in 0..<24 { if voices[i].instrument == (unit == 2 ? 10 : 9), voices[i].sample != nil { voices[i].chokeRemaining = 128 } } }
    private func start(sampleID: Int, instrument: Int, velocity: Float, pitch: Double, decay: Float, tone: Float) {
        guard let sample = samples.sample(id: sampleID) else { return }
        var slot = cursor
        for i in 0..<24 { let candidate=(cursor+i)%24; if voices[candidate].sample == nil { slot=candidate; break } }
        let coefficient = Float(exp(-1/(sampleRate*(0.25+Double(decay)*4))))
        voices[slot] = SampleVoice(sample: sample, position: 0, rate: sample.sampleRate/sampleRate*pitch,
                                  gain: max(0,min(1.8,velocity)), env: 1, decay: coefficient,
                                  tone: max(0.02,min(1,tone)), lp: 0, chokeRemaining: 0, instrument: instrument)
        cursor=(slot+1)%24
    }
    public func trigger(instrument: Int, velocity: Float, tune: Float, decay: Float, tone: Float, variant: Bool = false, snappy: Float = 0.5) {
        guard (1...11).contains(instrument), velocity.isFinite, tune.isFinite, decay.isFinite, tone.isFinite, snappy.isFinite else { return }
        let t=max(0,min(1,tune)), d=max(0,min(1,decay))
        var id: Int
        if unit == 2 {
            switch instrument {
            case 1: id=1000
            case 2: id=1001+min(4,Int(t*4.999))
            case 3: id=variant ? 1020 : 1016
            case 4: id=variant ? 1015 : 1017
            case 5: id=variant ? 1022 : 1018
            case 6: id=variant ? 1012 : 1023
            case 7: id=variant ? 1019 : 1021
            case 8: id=1010
            case 9: id=1013
            case 10: id=1014
            default: id=1011; chokeHiHats()
            }
        } else {
            switch instrument {
            case 1: id=1025+min(3,Int(t*3.999))
            case 2: id=1029+min(4,Int(t*4.999))
            case 3: id=1037
            case 4: id=1038
            case 5: id=1039
            case 6: id=1040
            case 7: id=1041
            case 8: id=1042; chokeHiHats()
            case 9: id=1043
            case 10: id=1044
            default: id=1045
            }
        }
        let pitched = instrument >= 3 && instrument <= 5 || (unit == 3 && instrument >= 10)
        let pitch = pitched ? pow(2,Double(t-0.5)) : 1
        start(sampleID: id,instrument: instrument,velocity: instrument == 2 ? velocity*0.65 : velocity,pitch: pitch,decay: d,tone: tone)
        if instrument == 2 {
            let noiseID = unit == 2 ? 1006+min(3,Int(max(0,min(1,snappy))*3.999)) : 1034+min(2,Int(max(0,min(1,snappy))*2.999))
            start(sampleID: noiseID,instrument: instrument,velocity: velocity*snappy*0.5,pitch: 1,decay: d,tone: tone)
        }
    }
    @inline(__always) public func render() -> Float {
        var output: Float = 0
        for i in 0..<24 { if voices[i].sample != nil { output += voices[i].render() } }
        return output
    }
}

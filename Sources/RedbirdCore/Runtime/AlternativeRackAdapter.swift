import Foundation
import RealtimeSupport
import RedbirdReferenceDSP

public enum SoundEngineBackend: String, CaseIterable, Identifiable {
    case legacy, nativeReference, cxxDirect
    public var id: String { rawValue }
    public var supportsFreeSynthNotes: Bool { self == .cxxDirect }
    public var displayName: String {
        switch self {
        case .cxxDirect: return "C++ Redbird Native Engine (Ultra-Fast)"
        case .nativeReference: return "Native Reference Engine"
        case .legacy: return "Bisherige Engine"
        }
    }
}
private struct PendingFlam { var remaining=0, instrument: UInt8=0, velocity: Float=0 }
/// Existing mailbox/host/sequencer integration. Pure ReferenceEngine remains usable by a future AU host.
final class AlternativeRackAdapter {
    let engine: ReferenceEngine
    private let sampleRate: Double
    let patternPlayback = PatternPlayback()
    private var counter: Double=0, step=0, firstTick=false
    private var gate1=0,gate2=0,preview1=0,preview2=0
    private var flam: UnsafeMutablePointer<PendingFlam>
    private(set) var lastStep=0, hasTriggered=false, previousWasPlaying=false
    private(set) var lastTickOffset: Int?
    init(sampleRate: Double,maxFrames: Int,samples: PreparedSampleLibrary) throws {
        self.sampleRate=sampleRate
        let views=(1000...1045).map { id -> SampleView in
            let s=samples.getSample(id:id)!;return SampleView(pointer:s.ptr,count:s.count,sampleRate:s.sourceSampleRate)
        }
        let bank=try SampleBank(samples:views,owner:samples)
        engine=try ReferenceEngine(sampleRate:sampleRate,maxFrames:maxFrames,samples:bank)
        flam = .allocate(capacity:12);flam.initialize(repeating:PendingFlam(),count:12)
    }
    deinit { flam.deinitialize(count:12);flam.deallocate() }
    func activeSynthBeat(unit: Int) -> Double {
        hasTriggered ? Double(patternPlayback.position(unit: UInt32(unit)).step) * 0.25 : 0
    }
    func setParameter(_ id: ParameterID,value: Float) {
        guard let parameter = id.nativeParameter else { return }
        engine.setParameter(parameter,value:value,rampFrames:parameter.isDiscrete || parameter == .tempo ? 0 : UInt32(sampleRate*0.005))
    }
    var pcfMask: UInt64 {
        (engine.currentValue(.s1PcfOn)>0.5 ? 1 : 0) | (engine.currentValue(.s2PcfOn)>0.5 ? 2 : 0) |
        (engine.currentValue(.d8PcfOn)>0.5 ? 4 : 0) | (engine.currentValue(.d9PcfOn)>0.5 ? 8 : 0)
    }
    var compMask: UInt64 {
        (engine.currentValue(.s1CompOn)>0.5 ? 1 : 0) | (engine.currentValue(.s2CompOn)>0.5 ? 2 : 0) |
        (engine.currentValue(.d8CompOn)>0.5 ? 4 : 0) | (engine.currentValue(.d9CompOn)>0.5 ? 8 : 0) |
        (engine.currentValue(.fxMasterCompOn)>0.5 ? 16 : 0)
    }
    func stop() {
        engine.reset();patternPlayback.reset();counter=0;firstTick=false;hasTriggered=false;previousWasPlaying=false;lastTickOffset=nil;step=0;lastStep=0;gate1=0;gate2=0;preview1=0;preview2=0
        for i in 0..<12 { flam[i]=PendingFlam() }
    }
    func start() { stop();firstTick=true }
    func rewind() { stop() }
    func preview(unit: UInt8,note: UInt8,accent: Bool) {
        engine.apply(DSPEvent(kind:.noteOn,unit:unit,value:1,note:note,flags:accent ? 1 : 0))
        if unit==0 { preview1=Int(sampleRate*0.22) } else { preview2=Int(sampleRate*0.22) }
    }
    private func triggerBass(unit: UInt8,pattern: UnsafePointer<RTPattern>,patternStep: Int,samplesPerStep: Double) {
        let s=rt_step(pattern,UInt32(patternStep))
        if s.flags&4 == 0 {
            engine.apply(DSPEvent(kind:.noteOn,unit:unit,value:1,note:UInt8(s.note),flags:s.flags&3))
            let length=s.flags&2 != 0 ? Int(ceil(samplesPerStep))+1 : Int(samplesPerStep*(s.reserved == 0 ? 0.6 : Double(s.reserved)/127))
            if unit==0 { gate1=length } else { gate2=length }
        } else {
            if s.flags&2 != 0 { engine.pauseWithSlide(unit:unit,note:UInt8(s.note)) }
            else { engine.noteOff(unit:unit) }
            if unit==0 { gate1=0 } else { gate2=0 }
        }
    }
    private func triggerDrums(unit: UInt8,pattern: UnsafePointer<RTPattern>,patternStep: Int) {
        let index=UInt32(patternStep)
        let total=rt_hit(pattern,0,index)>0
        let accent=total ? 1+engine.currentValue(unit==2 ? .d8AccentLevel : .d9AccentLevel)*0.8 : 1
        let ch=rt_hit(pattern,unit==2 ? 11 : 8,index),oh=rt_hit(pattern,unit==2 ? 10 : 9,index)
        for inst in 1...11 {
            let value=rt_hit(pattern,UInt32(inst),index)
            guard value>0 else { continue }
            if oh>0 && ch>0 && inst==(unit==2 ? 11 : 8) { continue }
            let velocity:Float = (value==2 || value==4 ? 1 : value==3 ? 0.7 : 0.65)*accent
            engine.apply(DSPEvent(kind:.drum,unit:unit,value:velocity,note:UInt8(inst),flags:1))
            if unit==3 && value>=3 {
                for i in 0..<12 where flam[i].remaining==0 {
                    flam[i]=PendingFlam(remaining:Int(sampleRate*(0.01+Double(engine.currentValue(.d9FlamTime))*0.05)),instrument:UInt8(inst),velocity:accent)
                    break
                }
            }
            // Simultaneous 808 hats are a short open hat, not a missing closed hat.
            if unit==2 && inst==10 && ch>0 { engine.chokeHiHats(unit:2) }
        }
    }
    func render(frameCount: Int,left: UnsafeMutablePointer<Float>,right: UnsafeMutablePointer<Float>,rack: UnsafePointer<RTRackSnapshot>,playing: Bool,bpm: Double,shuffle: Float) -> (Float,Float) {
        lastTickOffset=nil
        let base=sampleRate*60/(bpm*4)
        var peakL:Float=0,peakR:Float=0
        for frame in 0..<frameCount {
            if preview1>0 { preview1-=1;if preview1==0 && (!playing || gate1==0) { engine.noteOff(unit:0) } }
            if preview2>0 { preview2-=1;if preview2==0 && (!playing || gate2==0) { engine.noteOff(unit:1) } }
            for i in 0..<12 where flam[i].remaining>0 {
                flam[i].remaining-=1
                if flam[i].remaining==0 { engine.apply(DSPEvent(kind:.drum,unit:3,value:flam[i].velocity,note:flam[i].instrument,flags:1)) }
            }
            if playing {
                counter+=1
                let duration=base*(step%2 == 0 ? 1-Double(shuffle)*0.33 : 1+Double(shuffle)*0.33)
                if firstTick || counter>=duration {
                    if firstTick { firstTick=false;counter=0 } else { counter-=duration }
                    lastTickOffset=frame;previousWasPlaying=hasTriggered;hasTriggered=true
                    let upcoming=base*((step+1)%2 == 0 ? 1-Double(shuffle)*0.33 : 1+Double(shuffle)*0.33)
                    let p1=patternPlayback.beginStep(rack:rack,unit:0), p2=patternPlayback.beginStep(rack:rack,unit:1)
                    let d8=patternPlayback.beginStep(rack:rack,unit:2), d9=patternPlayback.beginStep(rack:rack,unit:3)
                    if rt_synth_pattern(rack,0,p1.id)!.pointee.hasFreeNotes == 0 {
                        triggerBass(unit:0,pattern:p1.pattern,patternStep:p1.step,samplesPerStep:upcoming)
                    } else { engine.apply(DSPEvent(kind: .noteOff, unit: 0)); gate1=0 }
                    if rt_synth_pattern(rack,1,p2.id)!.pointee.hasFreeNotes == 0 {
                        triggerBass(unit:1,pattern:p2.pattern,patternStep:p2.step,samplesPerStep:upcoming)
                    } else { engine.apply(DSPEvent(kind: .noteOff, unit: 1)); gate2=0 }
                    triggerDrums(unit:2,pattern:d8.pattern,patternStep:d8.step);triggerDrums(unit:3,pattern:d9.pattern,patternStep:d9.step)
                    lastStep=step;step=(step+1)%16
                } else {
                    if gate1>0 { gate1-=1;if gate1==0 { engine.noteOff(unit:0) } }
                    if gate2>0 { gate2-=1;if gate2==0 { engine.noteOff(unit:1) } }
                }
            }
            let y=engine.processSample();left[frame]=y.0;right[frame]=y.1
            peakL=max(peakL,abs(y.0));peakR=max(peakR,abs(y.1))
        }
        return (peakL,peakR)
    }
}

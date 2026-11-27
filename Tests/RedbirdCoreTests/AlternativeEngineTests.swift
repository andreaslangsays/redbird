import XCTest
import RedbirdNativeEngine
import RedbirdReferenceDSP
@testable import RedbirdCore
final class AlternativeEngineTests: XCTestCase {
    func testCxxBassGateAndSlideMatchIndependentSampleSchedule() throws {
        let samples=try RenderKernelTests.samples()
        let adapter=try CxxDirectAdapter(sampleRate:48000,maxFrames:1024,samples:samples)
        let expected=try XCTUnwrap(redbird_engine_create(48000,1024))
        defer { redbird_engine_destroy(expected) }
        for p in DSPParameter.allCases { redbird_engine_set_parameter(expected,UInt32(p.rawValue),p.defaultValue) }
        var rack=RackPatternSnapshot(),p=FixedPattern(length:3)
        for i in 0..<3 { p.setStep(i,midiNote:36+i*7,accent:true,slide:i==1,rest:false) }
        rack.setPattern(p,unit:.tb303One,id:PatternID(bank:0,slot:0)!)
        adapter.start()
        var l=[Float](repeating:0,count:12000),r=l
        _=adapter.render(frameCount:12000,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:240,shuffle:0.7)
        var oracle=[Float](repeating:0,count:12000),right:Float=0
        // 48k / 240 BPM: 3000-sample base; swung intervals alternate 3693 / 2307.
        // Normal gates last floor(next interval * 0.6); the slide stays open across the tick.
        for frame in 0..<12000 {
            switch frame {
            case 0,9693:redbird_engine_trigger_bass(expected,0,36,1,true,false)
            case 3693:redbird_engine_trigger_bass(expected,0,43,1,true,false)
            case 6000:redbird_engine_trigger_bass(expected,0,50,1,true,true)
            case 2215,8215,11077:redbird_engine_note_off_bass(expected,0,0)
            default:break
            }
            redbird_engine_process_sample(expected,&oracle[frame],&right)
        }
        XCTAssertEqual(l,oracle)
    }
    func testFullGateDoesNotGlideIntoTheFollowingNoteWithoutSlide() throws {
        let samples = try RenderKernelTests.samples()
        let adapter = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 1024, samples: samples)
        let reference = try XCTUnwrap(redbird_engine_create(48000, 1024))
        defer { redbird_engine_destroy(reference) }
        for parameter in DSPParameter.allCases {
            redbird_engine_set_parameter(reference, UInt32(parameter.rawValue), parameter.defaultValue)
        }
        var rack = RackPatternSnapshot(), pattern = FixedPattern(length: 2)
        pattern.setStep(0, midiNote: 36, accent: false, slide: false, rest: false, gate: 1)
        pattern.setStep(1, midiNote: 48, accent: false, slide: false, rest: false, gate: 1)
        rack.setPattern(pattern, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        adapter.start()

        let count = 6200
        var actual = [Float](repeating: 0, count: count), right = actual, expected = actual
        _ = adapter.render(frameCount: count, left: &actual, right: &right, rack: &rack.storage,
                           playing: true, bpm: 120, shuffle: 0)
        for frame in 0..<count {
            if frame == 0 || frame == 6000 {
                redbird_engine_trigger_bass(reference, 0, frame == 0 ? 36 : 48, 1, false, false)
            }
            redbird_engine_process_sample(reference, &expected[frame], &right[frame])
        }
        XCTAssertTrue(actual.elementsEqual(expected))
    }

    func testCxxPreviewReleaseMatchesIndependentSampleSchedule() throws {
        let adapter=try CxxDirectAdapter(sampleRate:48000,maxFrames:1024,samples:RenderKernelTests.samples())
        let expected=try XCTUnwrap(redbird_engine_create(48000,1024))
        defer { redbird_engine_destroy(expected) }
        for p in DSPParameter.allCases { redbird_engine_set_parameter(expected,UInt32(p.rawValue),p.defaultValue) }
        adapter.preview(unit:0,note:36,accent:true)
        redbird_engine_trigger_bass(expected,0,36,1,true,false)
        var rack=RackPatternSnapshot(),l=[Float](repeating:0,count:12000),r=l
        _=adapter.render(frameCount:12000,left:&l,right:&r,rack:&rack.storage,playing:false,bpm:140,shuffle:0)
        var oracle=l,right:Float=0
        for frame in 0..<12000 {
            if frame==10559 { redbird_engine_note_off_bass(expected,0,0) }
            redbird_engine_process_sample(expected,&oracle[frame],&right)
        }
        XCTAssertEqual(l,oracle)
    }
    func testCxxAdapterBatchesUninterruptedAudioIntoOneNativeCall() throws {
        let adapter=try CxxDirectAdapter(sampleRate:48000,maxFrames:512,samples:RenderKernelTests.samples())
        var rack=RackPatternSnapshot()
        var l=[Float](repeating:0,count:512),r=l
        _=adapter.render(frameCount:512,left:&l,right:&r,rack:&rack.storage,playing:false,bpm:120,shuffle:0)
        XCTAssertEqual(adapter.renderCallCount,1)
    }
    func testCxxEventSchedulingIsIndependentOfHostBlockSize() throws {
        let samples=try RenderKernelTests.samples()
        func run(_ chunks:[Int]) throws -> [Float] {
            let adapter=try CxxDirectAdapter(sampleRate:48000,maxFrames:1024,samples:samples)
            var rack=RackPatternSnapshot(),bass=FixedPattern(length:3),drums=FixedPattern(length:5)
            for step in 0..<3 { bass.setStep(step,midiNote:36+step*7,accent:true,slide:step==1,rest:false) }
            for step in 0..<5 { drums.setHit(instrument:2,step:step,value:3) }
            for unit in UnitID.allCases { rack.setPattern(unit.rawValue<2 ? bass : drums,unit:unit,id:PatternID(bank:0,slot:0)!) }
            adapter.start()
            var out=[Float](),i=0
            while out.count<24000 {
                let n=min(chunks[i % chunks.count],24000-out.count)
                var l=[Float](repeating:0,count:n),r=l
                _=adapter.render(frameCount:n,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:240,shuffle:0.7)
                out+=l;i+=1
            }
            return out
        }
        XCTAssertEqual(try run([1]),try run([7,63,129,511,1024]))
    }
    func testNativeProductionPathAllFourUnitsTempoMuteAndStop() throws {
        let samples=try RenderKernelTests.samples()
        for unit in UnitID.allCases {
            let k=RenderKernel(backend:.nativeReference)
            try k.prepare(configuration:.init(sampleRate:48000,maxFrames:256),samples:samples)
            var rack=RackPatternSnapshot();var p=FixedPattern()
            if unit.rawValue<2 { p.setStep(0,midiNote:36,accent:true,slide:false,rest:false) }
            else { p.setHit(instrument:1,step:0,value:2) }
            rack.setPattern(p,unit:unit,id:PatternID(bank:0,slot:0)!)
            _=k.mailbox.publishPatternSnapshot(rack)
            _=k.mailbox.trySubmit(RenderCommand(kind:1,parameter:ParameterID.tempo.rawValue,value:120))
            _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration))
            var l=[Float](repeating:0,count:256),r=l
            k.render(frameCount:256,left:&l,right:&r)
            XCTAssertGreaterThan(l.map(abs).max() ?? 0,0);XCTAssertEqual(k.telemetry?.samplesPerStep,6000)
            let mute:ParameterID = unit == .tb303One ? .s1IsMixOn : unit == .tb303Two ? .s2IsMixOn : unit == .tr808 ? .d8IsMixOn : .d9IsMixOn
            _=k.mailbox.trySubmit(RenderCommand(kind:1,parameter:mute.rawValue,value:0))
            k.render(frameCount:256,left:&l,right:&r);XCTAssertTrue(l.allSatisfy { $0 == 0 })
            k.mailbox.requestStop();k.render(frameCount:256,left:&l,right:&r)
            XCTAssertFalse(k.telemetry?.isPlaying ?? true);XCTAssertTrue(l.allSatisfy { $0 == 0 })
        }
    }
    func testNativeBlockPartitionsAreIdenticalAndOutputRemainsSafe() throws {
        let samples=try RenderKernelTests.samples()
        func run(_ block:Int) throws -> [Float] {
            let k=RenderKernel(backend:.nativeReference)
            try k.prepare(configuration:.init(sampleRate:44100,maxFrames:1024),samples:samples)
            var rack=RackPatternSnapshot();var p=FixedPattern()
            for step in 0..<16 { p.setStep(step,midiNote:36+step,accent:true,slide:step%2==0,rest:false) }
            rack.setPattern(p,unit:.tb303One,id:PatternID(bank:0,slot:0)!)
            _=k.mailbox.publishPatternSnapshot(rack);_=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration))
            var out:[Float]=[];var l=[Float](repeating:0,count:block),r=l
            for _ in 0..<16384/block { k.render(frameCount:block,left:&l,right:&r);out+=l }
            return out
        }
        let a=try run(64);XCTAssertEqual(a,try run(1024));XCTAssertTrue(a.allSatisfy { $0.isFinite && abs($0)<1 })
    }
    func testCxxDirectAllFourUnitsTempoMuteAndControls() throws {
        let samples = try RenderKernelTests.samples()
        for unit in UnitID.allCases {
            let k = RenderKernel(backend: .cxxDirect)
            try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 256), samples: samples)
            var rack = RackPatternSnapshot(); var p = FixedPattern()
            if unit.rawValue < 2 { p.setStep(0, midiNote: 36, accent: true, slide: false, rest: false) }
            else { p.setHit(instrument: 1, step: 0, value: 2) }
            rack.setPattern(p, unit: unit, id: PatternID(bank: 0, slot: 0)!)
            _ = k.mailbox.publishPatternSnapshot(rack)
            _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.tempo.rawValue, value: 120))
            _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
            var l = [Float](repeating: 0, count: 256), r = l
            k.render(frameCount: 256, left: &l, right: &r)
            XCTAssertGreaterThan(l.map(abs).max() ?? 0, 0)
            
            // Test parameter control: Mute track
            let mute: ParameterID = unit == .tb303One ? .s1IsMixOn : unit == .tb303Two ? .s2IsMixOn : unit == .tr808 ? .d8IsMixOn : .d9IsMixOn
            _ = k.mailbox.trySubmit(RenderCommand(kind: 1, parameter: mute.rawValue, value: 0))
            k.render(frameCount: 256, left: &l, right: &r)
            XCTAssertTrue(l.dropFirst(Int((k.outputLatency * 48000).rounded())).allSatisfy { $0 == 0 }, "Unit \(unit) must mute after the exact declared output delay")
            
            // Stop
            k.mailbox.requestStop(); k.render(frameCount: 256, left: &l, right: &r)
            XCTAssertFalse(k.telemetry?.isPlaying ?? true)
        }
    }
}

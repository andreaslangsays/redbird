import XCTest
import RealtimeSupport
import RedbirdNativeEngine
import RedbirdReferenceDSP
@testable import RedbirdCore

final class FreeSynthSchedulingTests: XCTestCase {
    func testFreeEventsMatchIndependentNativeScheduleAcrossPartitions() throws {
        let samples = try RenderKernelTests.samples()
        for block in [1, 64, 128, 1024] {
            let actual = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 1024, samples: samples)
            let reference = try XCTUnwrap(redbird_engine_create(48000, 1024))
            defer { redbird_engine_destroy(reference) }
            for p in DSPParameter.allCases { redbird_engine_set_parameter(reference, UInt32(p.rawValue), p.defaultValue) }
            var rack = RackPatternSnapshot()
            // Five-note chord, overlapping same pitch, steal then stale off, off/on coincidence.
            let starts: [Double] = [0.137,0.137,0.137,0.137,0.137,0.731,1.173]
            let ends: [Double] = [0.9,1,1,1,1,1.173,1.24]
            let pitches: [UInt8] = [60,64,67,71,74,60,62]
            for u in 0..<2 {
                let unit: UnitID = u == 0 ? .tb303One : .tb303Two
                let p = TB303Pattern(stepCount: 5, engineOverride: .mini3, freeNotes: starts.indices.map {
                    SynthNoteEvent(id: UInt32($0+1), midiNote: pitches[$0], startBeat: starts[$0], durationBeats: ends[$0]-starts[$0], velocity: 0.7)
                })
                var fixed = FixedPattern(length: 5); fixed.engineOverride = .mini3
                rack.setPattern(fixed, unit: unit, id: PatternID(bank: 0, slot: 0)!)
                rack.setSynthPattern(try FixedSynthPattern(pattern: p), unit: unit, id: PatternID(bank: 0, slot: 0)!)
                actual.setParameter(u == 0 ? .s1Engine : .s2Engine, value: 1)
                redbird_engine_set_parameter(reference, u == 0 ? 0x7100 : 0x7200, 1)
            }
            actual.start(); redbird_engine_reset(reference)
            var tokens = Array(repeating: Array(repeating: UInt64(0), count: starts.count), count: 2)
            // Independently enumerate the Float payload's timestamp contract.
            let onSamples = starts.map { Int(ceil(Double(Float($0))*24000-1e-7)) }
            let offSamples = starts.indices.map { Int(ceil(Double(Float(starts[$0])+Float(ends[$0]-starts[$0]))*24000-1e-7)) }
            var l = [Float](repeating: 0, count: 1024), r=l, expected=l, expectedR=l
            for offset in stride(from: 0, to: 30000, by: block) {
                let count = min(block,30000-offset)
                _ = actual.render(frameCount: count, left: &l, right: &r, rack: &rack.storage, playing: true, bpm: 120, shuffle: 0)
                for f in 0..<count {
                    for u in 0..<2 {
                        for n in starts.indices where offSamples[n] == offset+f { redbird_engine_note_off_synth(reference, Int32(u), tokens[u][n]) }
                        for n in starts.indices where onSamples[n] == offset+f { tokens[u][n] = redbird_engine_note_on_synth(reference, Int32(u), pitches[n], 0.7, false, 0) }
                    }
                    redbird_engine_render(reference, 1, &expected[f], &expectedR[f])
                }
                guard l.prefix(count).elementsEqual(expected.prefix(count)), r.prefix(count).elementsEqual(expectedR.prefix(count)) else {
                    XCTFail("Independent free audio differs: partition \(block), sample \(offset)"); return
                }
            }
        }
    }
    func testStaleOffDoesNotReleaseReusedVoice() throws {
        let samples = try RenderKernelTests.samples()
        let a = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 1024, samples: samples)
        let b = try XCTUnwrap(redbird_engine_create(48000, 1024)); defer { redbird_engine_destroy(b) }
        for p in DSPParameter.allCases { redbird_engine_set_parameter(b, UInt32(p.rawValue), p.defaultValue) }
        a.setParameter(.s1Engine,value:1); redbird_engine_set_parameter(b,0x7100,1)
        var tokens:[UInt64]=[]
        for n in 60...65 { a.liveNoteOn(unit:0,note:n,velocity:0.7);tokens.append(redbird_engine_note_on_synth(b,0,UInt8(n),0.7,false,0)) }
        a.liveNoteOff(unit:0,note:60);redbird_engine_note_off_synth(b,0,tokens[0])
        var rack=RackPatternSnapshot(), l=[Float](repeating:0,count:1024),r=l,e=l,er=l
        _ = a.render(frameCount:1024,left:&l,right:&r,rack:&rack.storage,playing:false,bpm:120,shuffle:0)
        redbird_engine_render(b,1024,&e,&er)
        XCTAssertEqual(l,e);XCTAssertEqual(r,er)
    }
}

extension FreeSynthSchedulingTests {
    func testTempoShuffleTripletsAndLiveChord() throws {
        let samples = try RenderKernelTests.samples()
        for swing: Float in [0,0.8] {
            for block in [1,64,128,1024] {
                let a = try CxxDirectAdapter(sampleRate:48000,maxFrames:1024,samples:samples)
                let b = try XCTUnwrap(redbird_engine_create(48000,1024));defer { redbird_engine_destroy(b) }
                for p in DSPParameter.allCases { redbird_engine_set_parameter(b,UInt32(p.rawValue),p.defaultValue) }
                var rack=RackPatternSnapshot()
                for u in 0..<2 {
                    let length=u == 0 ? 3 : 5, unit:UnitID=u == 0 ? .tb303One : .tb303Two
                    var fixed=FixedPattern(length:length,triplet:true);fixed.engineOverride = .mini3
                    rack.setPattern(fixed,unit:unit,id:PatternID(bank:0,slot:0)!)
                    let pattern=TB303Pattern(stepCount:length,isTriplet:true,freeNotes:[.init(id:1,midiNote:48,startBeat:0.137,durationBeats:0.2,velocity:0.7)])
                    rack.setSynthPattern(try FixedSynthPattern(pattern:pattern),unit:unit,id:PatternID(bank:0,slot:0)!)
                    a.setParameter(u == 0 ? .s1Engine : .s2Engine,value:1);redbird_engine_set_parameter(b,u == 0 ? 0x7100 : 0x7200,1)
                }
                a.start();redbird_engine_reset(b)
                // Independent musical-to-sample conversion: tempo halves at sample 6000.
                func sample(_ beat:Double)->Int {
                    let pair=floor(beat/0.5),phase=beat-pair*0.5,s=Double(swing)*0.33
                    let time=pair*0.5 + min(phase,0.25)*(1+s) + max(0,phase-0.25)*(1-s)
                    return Int(ceil((time <= 0.25 ? time*24000 : 6000+(time-0.25)*48000)-0.000001))
                }
                var ons=[[Int]](),offs=[[Int]]()
                for length in [3,5] {
                    let duration=Double(length)/6
                    ons.append((0..<4).map { sample(Double($0)*duration+Double(Float(0.137))) })
                    offs.append((0..<4).map { sample(Double($0)*duration+Double(Float(0.137)+Float(0.2))) })
                }
                var tokens=[UInt64](repeating:0,count:2),live=Array(repeating:[UInt64](repeating:0,count:5),count:2)
                var l=[Float](repeating:0,count:1024),r=l,e=l,er=l,offset=0
                while offset<42000 {
                    if offset == 8000 || offset == 10000 || offset == 12000 {
                        for u in 0..<2 {
                            if offset == 8000 {
                                for n in 0..<5 { a.liveNoteOn(unit:u,note:60+n,velocity:0.7);live[u][n]=redbird_engine_note_on_synth(b,Int32(u),UInt8(60+n),0.7,false,0) }
                            } else if offset == 10000 {
                                a.liveNoteOn(unit:u,note:64,velocity:0.7);redbird_engine_note_off_synth(b,Int32(u),live[u][4]);live[u][4]=redbird_engine_note_on_synth(b,Int32(u),64,0.7,false,0)
                            } else {
                                for n in 0..<5 { a.liveNoteOff(unit:u,note:60+n);redbird_engine_note_off_synth(b,Int32(u),live[u][n]) }
                            }
                        }
                    }
                    let boundary=[6000,8000,10000,12000,42000].first { $0>offset }!
                    let count=min(block,boundary-offset)
                    _ = a.render(frameCount:count,left:&l,right:&r,rack:&rack.storage,playing:true,bpm:offset<6000 ? 120:60,shuffle:swing)
                    for f in 0..<count {
                        for u in 0..<2 {
                            if offs[u].contains(offset+f) { redbird_engine_note_off_synth(b,Int32(u),tokens[u]) }
                            if ons[u].contains(offset+f) { tokens[u]=redbird_engine_note_on_synth(b,Int32(u),48,0.7,false,0) }
                        }
                        redbird_engine_render(b,1,&e[f],&er[f])
                    }
                    guard l.prefix(count).elementsEqual(e.prefix(count)),r.prefix(count).elementsEqual(er.prefix(count)) else {
                        XCTFail("Tempo/shuffle/triplet/live audio: swing \(swing), block \(block), sample \(offset)");return
                    }
                    offset += count
                }
            }
        }
    }
    func testFree303FreeSwitchAndLatestLoopEdits() throws {
        let k=RenderKernel(backend:.cxxDirect)
        try k.prepare(configuration:.init(sampleRate:48000,maxFrames:1024),samples:RenderKernelTests.samples())
        var rack=RackPatternSnapshot()
        for u in 0..<2 {
            let unit:UnitID=u == 0 ? .tb303One:.tb303Two,length=u == 0 ? 3:5
            var fixed=FixedPattern(length:length);fixed.engineOverride = .mini3
            rack.setPattern(fixed,unit:unit,id:PatternID(bank:0,slot:0)!)
            let pattern=TB303Pattern(stepCount:length,freeNotes:[.init(id:1,midiNote:60,startBeat:0.137,durationBeats:0.2)])
            rack.setSynthPattern(try FixedSynthPattern(pattern:pattern),unit:unit,id:PatternID(bank:0,slot:0)!)
            fixed.engineOverride = .tb303
            fixed.setStep(1,midiNote:48,accent:false,slide:false,rest:false)
            rack.setPattern(fixed,unit:unit,id:PatternID(bank:0,slot:1)!)
        }
        _=k.mailbox.publishPatternSnapshot(rack)
        _=k.mailbox.trySubmit(.init(kind:1,parameter:ParameterID.tempo.rawValue,value:120))
        _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration))
        var l=[Float](repeating:0,count:1024),r=l
        func render(_ count:Int) { var left=count;while left>0 { let n=min(left,1024);k.render(frameCount:n,left:&l,right:&r);left-=n } }
        render(6001)
        for u in [UnitID.tb303One,.tb303Two] { rack.select(unit:u,id:PatternID(bank:0,slot:1)!) }
        _=k.mailbox.publishPatternSnapshot(rack)
        render(11999);XCTAssertEqual(k.telemetry?.synthEngineOne,.mini3)
        render(1);XCTAssertEqual(k.telemetry?.synthEngineOne,.tb303);XCTAssertEqual(k.telemetry?.synthEngineTwo,.mini3)
        render(11999);XCTAssertEqual(k.telemetry?.synthEngineTwo,.mini3)
        render(1);XCTAssertEqual(k.telemetry?.synthEngineTwo,.tb303)
        // Two queued edits: the final binding and notes must win at each own boundary.
        for mode in [SynthEngineKind.junoDCO,.fm2] {
            for u in [UnitID.tb303One,.tb303Two] {
                var p=FixedPattern(length:u == .tb303One ? 3:5);p.engineOverride=mode
                rack.setPattern(p,unit:u,id:PatternID(bank:0,slot:0)!)
                rack.select(unit:u,id:PatternID(bank:0,slot:0)!)
            }
            _=k.mailbox.publishPatternSnapshot(rack)
        }
        render(5999);XCTAssertEqual(k.telemetry?.synthEngineOne,.tb303)
        render(1);XCTAssertEqual(k.telemetry?.synthEngineOne,.fm2)
        render(23999);XCTAssertEqual(k.telemetry?.synthEngineTwo,.tb303)
        render(1);XCTAssertEqual(k.telemetry?.synthEngineTwo,.fm2)
        k.mailbox.requestStop();render(1)
        _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration));render(1)
        XCTAssertEqual(k.telemetry?.unitPositions[0].step,0)
        _=k.mailbox.trySubmit(.init(kind:8,generation:k.mailbox.transportGeneration));render(1)
        XCTAssertEqual(l[0],0);XCTAssertEqual(r[0],0)
    }
}

extension FreeSynthSchedulingTests {
    func testShiftedSeamSustainsWithoutReattackAgainstUnsplitNativeNote() throws {
        let samples = try RenderKernelTests.samples()
        for songMode in [false, true] {
            for changesPattern in [false, true] {
                for engineKind in SynthEngineKind.allCases where engineKind != .tb303 {
                    let adapter = try CxxDirectAdapter(sampleRate: 48000, maxFrames: 512, samples: samples)
                    let native = try XCTUnwrap(redbird_engine_create(48000, 512))
                    defer { redbird_engine_destroy(native) }
                    for parameter in DSPParameter.allCases { redbird_engine_set_parameter(native, UInt32(parameter.rawValue), parameter.defaultValue) }
                    adapter.setParameter(.s1Engine, value: Float(engineKind.rawValue))
                    redbird_engine_set_parameter(native, 0x7100, Float(engineKind.rawValue))
                    var pattern = TB303Pattern(engineOverride: engineKind, freeNotes: [.init(id: 7, midiNote: 60, startBeat: 3.5, durationBeats: 0.5, velocity: 0.7)])
                    PatternOperations.shiftTB303(pattern: &pattern, steps: 1)
                    var rack = RackPatternSnapshot()
                    var fixed = FixedPattern(length: 16); fixed.engineOverride = engineKind
                    rack.setPattern(fixed, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
                    rack.setSynthPattern(try FixedSynthPattern(pattern: pattern), unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
                    rack.setPattern(fixed, unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
                    rack.setSynthPattern(try FixedSynthPattern(pattern: TB303Pattern(freeNotes: [])), unit: .tb303One, id: PatternID(bank: 0, slot: 1)!)
                    // Match the native reference's reset state before enabling
                    // Song mode (start there intentionally preserves FX/voice tails).
                    adapter.stop()
                    if songMode {
                        let blocks: [SongBlock] = changesPattern
                            ? [.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 4), .init(id: 2, pattern: 1, startBeat: 4, durationBeats: 4)]
                            : [.init(id: 1, pattern: 0, startBeat: 0, durationBeats: 8)]
                        rack.setSongArrangement(.init(tracks: [blocks, [], [], []], mode: .song))
                        adapter.setSongRack(rack: rack.storagePointer)
                    }
                    adapter.start(); redbird_engine_reset(native)
                    var token: UInt64 = 0
                    var left = [Float](repeating: 0, count: 512), right = left, expected = left, expectedRight = left
                    for offset in stride(from: 0, to: 108000, by: 512) {
                        if changesPattern && offset >= 91000 { rack.select(unit: .tb303One, id: PatternID(bank: 0, slot: 1)!) }
                        let count = min(512, 108000 - offset)
                        _ = adapter.render(frameCount: count, left: &left, right: &right, rack: &rack.storage, playing: true, bpm: 120, shuffle: 0)
                        for frame in 0..<count {
                            let sample = offset + frame
                            if sample == 6000 || sample == (changesPattern ? 96000 : 102000) { redbird_engine_note_off_synth(native, 0, token) }
                            if sample == 0 || sample == 90000 { token = redbird_engine_note_on_synth(native, 0, 60, 0.7, false, 0) }
                            redbird_engine_render(native, 1, &expected[frame], &expectedRight[frame])
                        }
                        if !left.prefix(count).elementsEqual(expected.prefix(count)) || !right.prefix(count).elementsEqual(expectedRight.prefix(count)) {
                            XCTFail("Seam reattack in \(engineKind), buffer at \(offset), switching \(changesPattern), song \(songMode)"); break
                        }
                    }
                }
            }
        }
    }
}

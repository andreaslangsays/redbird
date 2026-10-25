import XCTest
import RealtimeSupport
import RedbirdNativeEngine
@testable import RedbirdCore

final class CustomPCFTests: XCTestCase {
    private func emptySong() -> RackSongDocument {
        .init(title: "PCF", patterns303One: Array(repeating: .empty(), count: 32), patterns303Two: Array(repeating: .empty(), count: 32), patterns808: Array(repeating: TR808Pattern(), count: 32), patterns909: Array(repeating: TR909Pattern(), count: 32), selections: [0,0,0,0], parameters: ParameterID.allCases.compactMap { id in id.nativeParameter.map { StoredParameter(address: UInt32($0.rawValue), value: $0.defaultValue) } })
    }
    func testRepreparingNativeKernelRetainsAcceptedCustomSteps() throws {
        let samples = try RenderKernelTests.samples()
        func render(reprepare: Bool) throws -> [Float] {
            let kernel = RenderKernel(backend: .cxxDirect)
            let config = RenderConfiguration(sampleRate: 48000, maxFrames: 512)
            try kernel.prepare(configuration: config, samples: samples)
            var rack = RackPatternSnapshot(), pcf = PCFConfiguration()
            pcf.steps = Array(repeating: 0, count: 16); rack.setPCF(pcf)
            _ = kernel.mailbox.publishPatternSnapshot(rack)
            var l = Array(repeating: Float(0), count: 512), r = l
            kernel.render(frameCount: 512, left: &l, right: &r)
            if reprepare { try kernel.prepare(configuration: config, samples: samples) }
            for (id, value): (ParameterID, Float) in [(.pcfMode, 1), (.customPcfFrequency, 0.1), (.customPcfAmount, 1), (.s1PcfOn, 1)] {
                _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: value))
            }
            _ = kernel.mailbox.trySubmit(.init(kind: 6, unit: 0, value: 1, integer: 60, generation: kernel.mailbox.transportGeneration))
            var output: [Float] = []
            for _ in 0..<20 { kernel.render(frameCount: 512, left: &l, right: &r); output += l }
            return output
        }
        XCTAssertEqual(try render(reprepare: true), try render(reprepare: false))
    }
    func testStepLengthsDrawingCapsAndSongRoundtrip() throws {
        var c = PCFConfiguration(); c.mode = .custom
        for count in [16,32,64] {
            c.resize(to:count); XCTAssertTrue(c.isValid); XCTAssertEqual(c.steps.count,count)
            c.paint(from:0,value:0,to:4,value:1)
            XCTAssertEqual(Array(c.steps.prefix(5)),[0,0.25,0.5,0.75,1])
        }
        let heights=c.steps; c.maximumOpening=0.2; c.maximumResonance=0.1
        XCTAssertLessThanOrEqual(c.opening(at:4),0.2);XCTAssertEqual(c.steps,heights)
        var song=emptySong();song.version=4;song.pcfConfiguration=c
        XCTAssertEqual(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(song)),song)
        song.pcfConfiguration!.steps[0] = .nan;XCTAssertThrowsError(try song.validate())
        c.steps=Array(repeating:0.5,count:17);XCTAssertFalse(c.isValid)
        XCTAssertNil(try RackDocumentCodec.decodeSong(RackDocumentCodec.encode(emptySong())).pcfConfiguration)
    }
    func testMalformedRenderPatternIsRejectedAndValidPatternCopiesExactly() {
        let mailbox=EngineMailbox();var snapshot=RackPatternSnapshot();var c=PCFConfiguration()
        c.resize(to:64);c.steps[63]=0.987;snapshot.setPCF(c)
        XCTAssertEqual(rt_pcf_length(snapshot.storagePointer),64)
        XCTAssertEqual(rt_pcf_values(snapshot.storagePointer)![63],0.987)
        XCTAssertNotNil(mailbox.publishPatternSnapshot(&snapshot))
        snapshot.storage.pcf.length=17
        XCTAssertNil(mailbox.publishPatternSnapshot(&snapshot))
    }
    func testNativeCustomCapsMatchEquivalentClassicConstantFilter() throws {
        func render(custom:Bool) throws -> [Float] {
            let e=try XCTUnwrap(redbird_engine_create(48000,512));defer{redbird_engine_destroy(e)}
            let sample=(0..<8192).map { Float(sin(2*Double.pi*1000*Double($0)/48000))*0.1 }
            redbird_engine_load_sample(e,1000,sample,Int32(sample.count),48000)
            for (id,value):(UInt32,Float) in [(0x5002,1),(0x3020,1),(0x5005,0.3),(0x5006,0.5),(0x5007,0),(0x7300,custom ? 1:0),(0x7301,1),(0x7302,1),(0x7303,1),(0x7304,0),(0x7305,Float(redbird_pcf_envelope_shape(0,0.3,0,0).baseOpening)),(0x7306,0.5)] { redbird_engine_set_parameter(e,id,value) }
            redbird_engine_set_pcf_steps(e,Array(repeating:Float(1),count:32),32)
            redbird_engine_trigger_drum(e,2,1,1,0.5,1,1,false,0.5)
            var l=sample,r=sample;redbird_engine_render(e,Int32(l.count),&l,&r)
            return l
        }
        XCTAssertEqual(try render(custom:true),try render(custom:false),"Both cutoff and resonance caps must be applied to the actual filter")
    }
    func testCustomClockEditsKeepPhaseAndRepeatFourBeatsAcrossLengthsAndRates() throws {
        for rate in [44100.0,48000,96000] {
            for count in [16,32,64] {
                let e=try XCTUnwrap(redbird_engine_create(rate,512));defer{redbird_engine_destroy(e)}
                redbird_engine_set_parameter(e,0x6000,120)
                redbird_engine_set_parameter(e,0x7300,1)
                redbird_engine_set_pcf_steps(e,Array(repeating:Float(0),count:count),Int32(count))
                let n=Int(rate/4);var l=Array(repeating:Float(0),count:n),r=l
                redbird_engine_render(e,Int32(n),&l,&r)
                XCTAssertEqual(redbird_engine_pcf_phase(e),0.125,accuracy:1e-9)
                redbird_engine_set_pcf_steps(e,Array(repeating:Float(1),count:count),Int32(count))
                XCTAssertEqual(redbird_engine_pcf_phase(e),0.125,accuracy:1e-9)
                for _ in 0..<7 { redbird_engine_render(e,Int32(n),&l,&r) }
                XCTAssertEqual(redbird_engine_pcf_phase(e),0,accuracy:1e-9)
            }
        }
    }

    func testCustomPreviewShowsCappedSmoothedFourBeatCurve() {
        var c=PCFConfiguration();c.mode = .custom;c.frequency=0.1;c.amount=1;c.maximumOpening=0.5
        c.steps=Array(repeating:0,count:16);c.steps[8]=1;c.smoothing=0.8
        let p=PCFPreview.make(configuration:c,bpm:120)
        XCTAssertEqual(p.durationBeats,4);XCTAssertEqual(p.triggerBeats.count,16)
        XCTAssertTrue(p.points.allSatisfy{$0.opening>=0 && $0.opening<=0.5})
        XCTAssertTrue(p.points.contains{$0.opening>0.2 && $0.opening<0.5})
        let heights=c.steps;c.importClassic(pattern:37)
        XCTAssertNotEqual(c.steps,heights);XCTAssertEqual(c.steps.count,16)
    }
    func testVersionThreeCannotSilentlyDiscardCustomPCFData() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: RackDocumentCodec.encode(emptySong())) as? [String: Any])
        json["version"] = 3
        json["pcfConfiguration"] = ["mode": "custom", "steps": Array(repeating: 0.5, count: 32)]
        XCTAssertThrowsError(try RackDocumentCodec.decodeSong(JSONSerialization.data(withJSONObject: json)))
    }
}

import Foundation
import AVFoundation
import RedbirdCore

// Deterministic same-input comparison of legacy and native engine. Neither file is claimed to be original Redbird audio.
let args=CommandLine.arguments
let root=URL(fileURLWithPath:args.count>1 ? args[1] : FileManager.default.currentDirectoryPath)
let output=URL(fileURLWithPath:args.count>2 ? args[2] : root.appendingPathComponent(".build/dsp-compare").path)
let rate=args.count>3 ? Double(args[3]) ?? 48000 : 48000
let block=args.count>4 ? Int(args[4]) ?? 256 : 256
func export(_ l:[Float],_ r:[Float],name:String) throws {
    let settings:[String:Any]=[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:rate,AVNumberOfChannelsKey:2,
        AVLinearPCMBitDepthKey:32,AVLinearPCMIsFloatKey:true,AVLinearPCMIsNonInterleaved:false]
    let file=try AVAudioFile(forWriting:output.appendingPathComponent(name),settings:settings,commonFormat:.pcmFormatFloat32,interleaved:false)
    let buffer=AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(l.count))!
    buffer.frameLength=buffer.frameCapacity
    l.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from:$0.baseAddress!,count:l.count) }
    r.withUnsafeBufferPointer { buffer.floatChannelData![1].update(from:$0.baseAddress!,count:r.count) }
    try file.write(from:buffer)
}
do {
    try RenderConfiguration(sampleRate:rate,maxFrames:block).validate()
    let samples=try prepareSamples(urls:Dictionary(uniqueKeysWithValues:(1000...1045).map { ($0,root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
    try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    var rack=RackPatternSnapshot(),bass=FixedPattern(),d8=FixedPattern(),d9=FixedPattern()
    for step in 0..<16 {
        bass.setStep(step,midiNote:36+[0,0,7,0,3,0,10,7][step%8],accent:step%4==0,slide:step%4==2,rest:step%8==7)
        if step%4==0 { d8.setHit(instrument:1,step:step,value:2) }
        d8.setHit(instrument:11,step:step,value:1)
        if step%4==2 { d8.setHit(instrument:10,step:step,value:1) }
        if step%8==4 { d9.setHit(instrument:2,step:step,value:3) }
        if step%4==1 { d9.setHit(instrument:9,step:step,value:1) }
    }
    for unit in UnitID.allCases { rack.setPattern(unit.rawValue<2 ? bass : unit == .tr808 ? d8 : d9,unit:unit,id:PatternID(bank:0,slot:0)!) }
    var report:[[String:Any]]=[]
    for backend in SoundEngineBackend.allCases {
        let k=RenderKernel(backend:backend);try k.prepare(configuration:.init(sampleRate:rate,maxFrames:block),samples:samples)
        _=k.mailbox.publishPatternSnapshot(rack)
        for (id,value) in [(ParameterID.tempo,Float(120)),(.s1Cutoff,0.6),(.s1Resonance,0.65),(.s2Cutoff,0.4),(.s2Waveform,1),
            (.s1PcfOn,1),(.fxPcfOn,1),(.fxPcfPattern,15),(.s2DistOn,1),(.fxDistOn,1),(.fxDistAmount,0.5),(.fxDistShape,0.6),
            (.fxDelayOn,1),(.s1DelaySend,0.2),(.s2DelaySend,0.2),(.d8DelaySend,0.2),(.d9DelaySend,0.2),(.fxDelayFeedback,0.4),(.fxCompOn,1),(.fxMasterCompOn,1)] {
            _=k.mailbox.trySubmit(RenderCommand(kind:1,parameter:id.rawValue,value:value))
        }
        _=k.mailbox.trySubmit(.play(generation:k.mailbox.transportGeneration))
        let frames=Int(rate*8),blocks=(frames+block-1)/block
        var left:[Float]=[],right:[Float]=[];left.reserveCapacity(blocks*block);right.reserveCapacity(blocks*block)
        var l=[Float](repeating:0,count:block),r=l;var times:[Double]=[]
        for _ in 0..<blocks {
            let before=DispatchTime.now().uptimeNanoseconds
            k.render(frameCount:block,left:&l,right:&r)
            times.append(Double(DispatchTime.now().uptimeNanoseconds-before)/1_000_000)
            left+=l;right+=r
        }
        left=Array(left.prefix(frames));right=Array(right.prefix(frames));times.sort()
        let peak=max(left.map(abs).max() ?? 0,right.map(abs).max() ?? 0)
        let rms=sqrt(left.reduce(0.0) { $0+Double($1)*Double($1) }/Double(frames))
        let filename="\(backend.rawValue).wav";try export(left,right,name:filename)
        report.append(["backend":backend.rawValue,"file":filename,"sampleRate":rate,"frames":frames,"blockFrames":block,
            "samplePeak":peak,"rmsLeft":rms,"medianRenderMS":times[times.count/2],"p999RenderMS":times[min(times.count-1,Int(Double(times.count)*0.999))],
            "maxRenderMS":times.last!,"errors":k.telemetry?.errorCount ?? 0])
        guard left.allSatisfy(\.isFinite),right.allSatisfy(\.isFinite),peak>0 else { throw DSPComparisonError.invalidAudio }
    }
    let data=try JSONSerialization.data(withJSONObject:["schemaVersion":1,"originalOutputVerified":false,"comparisons":report],options:[.prettyPrinted,.sortedKeys])
    try data.write(to:output.appendingPathComponent("comparison.json"));print(output.path)
} catch { fputs("DSP comparison failed: \(error)\n",stderr);exit(1) }
enum DSPComparisonError:Error { case invalidAudio }

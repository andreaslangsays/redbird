import Foundation
import RedbirdCore
import os
import Darwin

// Offline measurement of the production kernel; never constructs AVAudioEngine.
let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
let iterations = Int(CommandLine.arguments.dropFirst(2).first ?? "8192") ?? 8192
let rate = Double(CommandLine.arguments.dropFirst(3).first ?? "48000") ?? 48000
let frames = Int(CommandLine.arguments.dropFirst(4).first ?? "256") ?? 256
let backend: SoundEngineBackend = CommandLine.arguments.contains("--cxx") ? .cxxDirect : CommandLine.arguments.contains("--native") ? .nativeReference : .legacy
let guardEnable = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_active").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) }
let guardCount = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_count").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> UInt64).self) }
let log = OSLog(subsystem: "Redbird.FoundationProbe", category: .pointsOfInterest)
do {
    let prepareStart = DispatchTime.now().uptimeNanoseconds
    let samples = try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
    let kernel = RenderKernel(backend: backend)
    try kernel.prepare(configuration: .init(sampleRate: rate, maxFrames: frames), samples: samples)
    var rack = RackPatternSnapshot()
    var acid = FixedPattern(), drum = FixedPattern()
    for step in 0..<16 {
        acid.setStep(step, midiNote: 36 + step % 12, accent: step % 3 == 0, slide: step % 4 == 0, rest: false)
        for inst in 0..<12 { drum.setHit(instrument: inst, step: step, value: 3) }
    }
    for unit in UnitID.allCases { rack.setPattern(unit.rawValue < 2 ? acid : drum, unit: unit, id: PatternID(bank: 0, slot: 0)!) }
    _ = kernel.mailbox.publishPatternSnapshot(rack)
    for (id, value) in [(ParameterID.s1PcfOn, Float(1)), (.d8DistOn, 1), (.d9CompOn, 1), (.s1DelaySend, 0.3), (.s2DelaySend, 0.3), (.d8DelaySend, 0.3), (.d9DelaySend, 0.3), (.fxPcfOn, 1), (.fxDelayOn, 1), (.fxDistOn, 1), (.fxCompOn, 1)] {
        _ = kernel.mailbox.trySubmit(RenderCommand(kind: 1, parameter: id.rawValue, value: value))
    }
    _ = kernel.mailbox.trySubmit(.play(generation: kernel.mailbox.transportGeneration))
    let preparationMS = Double(DispatchTime.now().uptimeNanoseconds - prepareStart) / 1_000_000
    let left = UnsafeMutablePointer<Float>.allocate(capacity: frames), right = UnsafeMutablePointer<Float>.allocate(capacity: frames)
    left.initialize(repeating: 0, count: frames); right.initialize(repeating: 0, count: frames)
    defer { left.deallocate(); right.deallocate() }
    var times = [Double](repeating: 0, count: max(1, iterations))
    var peak: Float = 0
    os_signpost(.begin, log: log, name: "PreparedRender")
    for i in 0..<times.count {
        if i % 64 == 0 {
            _ = kernel.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.s1Cutoff.rawValue, value: Float(i % 100) / 100))
            rack.revision = UInt64(i + 1); _ = kernel.mailbox.publishPatternSnapshot(rack)
        }
        let before = DispatchTime.now().uptimeNanoseconds
        guardEnable?(1)
        kernel.render(frameCount: frames, left: left, right: right)
        guardEnable?(0)
        times[i] = Double(DispatchTime.now().uptimeNanoseconds - before) / 1_000_000
        for frame in 0..<frames { peak = max(peak, abs(left[frame]), abs(right[frame])) }
    }
    os_signpost(.end, log: log, name: "PreparedRender")
    let cold = times[0]; times.sort()
    var object: [String: Any] = ["backend": backend.rawValue, "sampleRate": rate, "frames": frames, "blocks": times.count,
        "prepareMS": preparationMS, "coldBlockMS": cold, "medianMS": times[times.count / 2],
        "p999MS": times[min(times.count - 1, Int(Double(times.count) * 0.999))], "maxMS": times.last!,
        "budgetMS": Double(frames) / rate * 1000, "samplePeak": peak, "errors": kernel.telemetry?.errorCount ?? 0]
    if let guardCount {
        object["renderAllocationCalls"] = guardCount(0); object["renderFreeCalls"] = guardCount(1)
    }
    let output = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: output, as: UTF8.self))
    if let guardCount, guardCount(0) != 0 || guardCount(1) != 0 { exit(2) }
} catch { fputs("Foundation probe failed: \(error)\n", stderr); exit(1) }

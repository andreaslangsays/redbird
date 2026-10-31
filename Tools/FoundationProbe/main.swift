import Foundation
import RedbirdCore
import os
import Darwin

// Offline measurement of the production kernel; never constructs AVAudioEngine.
let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
let iterations = Int(CommandLine.arguments.dropFirst(2).first ?? "8192") ?? 8192
let rate = Double(CommandLine.arguments.dropFirst(3).first ?? "48000") ?? 48000
let frames = Int(CommandLine.arguments.dropFirst(4).first ?? "256") ?? 256
let automationFixture = CommandLine.arguments.contains("--automation")
let songFixture = CommandLine.arguments.contains("--song") || automationFixture
let songWithoutEdits = CommandLine.arguments.contains("--song-no-edits")
func threadMilliseconds() -> Double {
    var time = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
    return Double(time.tv_sec) * 1000 + Double(time.tv_nsec) / 1_000_000
}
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
    var songSnapshots: [RackPatternSnapshot] = []
    if songFixture {
        guard backend == .cxxDirect else { throw NSError(domain: "FoundationProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: "--song requires --cxx"]) }
        let tracks = (0..<4).map { unit in
            (0..<256).map { index in
                SongBlock(id: UInt32(1 + unit * 256 + index), pattern: index % 32, startBeat: Double(index) * 0.5 + Double(unit) / 16, durationBeats: 0.375)
            }
        }
        for variant in 0..<3 {
            var prepared = rack
            for slot in 0..<32 {
                let id = PatternID(bank: slot / 8, slot: slot % 8)!
                for unit in UnitID.allCases {
                    var pattern = FixedPattern(length: unit.rawValue < 2 ? (slot % 2 == 0 ? 3 : 5) : (unit == .tr808 ? 3 : 5), triplet: slot % 3 == 0, revision: UInt64(variant + 1))
                    if unit.rawValue < 2 {
                        pattern.engineOverride = slot % 2 == 0 ? .supersaw : .mini3
                        for step in 0..<5 { pattern.setStep(step, midiNote: 36 + variant * 5 + step * 3, accent: true, slide: step % 2 == 0, rest: false) }
                        if slot % 2 != 0 {
                            let notes: [SynthNoteEvent] = (0..<5).map { note in
                                .init(id: UInt32(note + 1), midiNote: UInt8(48 + note * 3 + variant), startBeat: note == 4 ? 0.2 : 0, durationBeats: 0.25, velocity: 0.8)
                            }
                            let free = TB303Pattern(stepCount: 5, engineOverride: .mini3, freeNotes: notes)
                            prepared.setSynthPattern(try FixedSynthPattern(pattern: free), unit: unit, id: id)
                        }
                    } else {
                        for step in 0..<5 { for instrument in 0..<12 { pattern.setHit(instrument: instrument, step: step, value: 3) } }
                    }
                    prepared.setPattern(pattern, unit: unit, id: id)
                }
            }
            var editedTracks = tracks
            if variant == 2 { for unit in 0..<4 { for index in 0..<256 { editedTracks[unit][index].durationBeats = 0.3125 } } }
            prepared.setSongArrangement(.init(tracks: editedTracks, mode: .song, loop: true))
            // Fresh complete snapshots carry monotonic publication revisions.
            prepared.storage.song.revision = UInt64(variant + 1)
            songSnapshots.append(prepared)
        }
        rack = songSnapshots[0]
        _ = kernel.mailbox.trySubmit(.mixerConfiguration(MixerConfiguration()))
        for id in [ParameterID.s1DistOn, .s1PcfOn, .s1CompOn, .s2DistOn, .s2PcfOn, .s2CompOn, .d8DistOn, .d8PcfOn, .d8CompOn, .d9DistOn, .d9PcfOn, .d9CompOn, .fxMasterCompOn] {
            _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: id.rawValue, value: 1))
        }
    }
    if automationFixture {
        var automation = SongAutomationDocument()
        for (index, id) in [ParameterID.s1Cutoff, .s1Resonance, .s2Cutoff, .s2Resonance].enumerated() {
            let owner = index / 2
            automation.tracks[owner].enabled = true
            let points = (0..<65536).map { SongAutomationPoint(beat: Double($0) / 128, value: $0 % 2 == 0 ? 0.3 : 0.7) }
            automation.tracks[owner].lanes.append(.init(address: id.automationAddress!, baseValue: 0.5, points: points))
        }
        try kernel.automationRuntime.configure(enabledMask: 31, armedMask: 16, documentGeneration: 1)
        try kernel.automationRuntime.publishBank(kernel.automationRuntime.prepareBank(document: automation, documentGeneration: 1, revision: 1, committedTakeIDs: [0,0,0,0,0]))
    }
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
    var cpuTimes = [Double](repeating: 0, count: max(1, iterations))
    _ = threadMilliseconds()
    var peak: Float = 0
    let warmupBlocks = songFixture ? 16 : 0
    for _ in 0..<warmupBlocks { kernel.render(frameCount: frames, left: left, right: right) }
    os_signpost(.begin, log: log, name: "PreparedRender")
    withExtendedLifetime(songSnapshots) {
    for i in 0..<times.count {
        if i % 64 == 0 && !songWithoutEdits {
            _ = kernel.mailbox.trySubmit(RenderCommand(kind: 1, parameter: ParameterID.s1Cutoff.rawValue, value: Float(i % 100) / 100))
            if songFixture {
                // All construction/COW/validation stays on the producer side.
                rack = songSnapshots[(i / 64) % songSnapshots.count]
                // The selected immutable note/arrangement fixture changes while playing.
                rack.storage.song.revision = UInt64(i + 2)
            }
            rack.revision = UInt64(i + 1); _ = kernel.mailbox.publishPatternSnapshot(rack)
        }
        if automationFixture && i % 8 == 0 {
            _ = kernel.mailbox.trySubmit(.init(kind: 1, parameter: ParameterID.fxMasterVolume.rawValue, value: i % 16 == 0 ? 0.8 : 0.9))
        }
        if songFixture && !automationFixture && i % 128 == 0 {
            let beat = Double((i / 128 * 31) % 256) * 0.5
            _ = kernel.mailbox.trySubmit(.init(kind: 13, integer: beat.bitPattern, generation: kernel.mailbox.transportGeneration))
        }
        let before = DispatchTime.now().uptimeNanoseconds
        let beforeCPU = threadMilliseconds()
        guardEnable?(1)
        kernel.render(frameCount: frames, left: left, right: right)
        guardEnable?(0)
        cpuTimes[i] = threadMilliseconds() - beforeCPU
        times[i] = Double(DispatchTime.now().uptimeNanoseconds - before) / 1_000_000
        for frame in 0..<frames { peak = max(peak, abs(left[frame]), abs(right[frame])) }
    }
    }
    os_signpost(.end, log: log, name: "PreparedRender")
    let cold = times[0]
    var callbackGroups: [String: Any] = [:]
    if songFixture {
        for (name, adoption) in [("adoption", true), ("steady", false)] {
            let indices = times.indices.filter { ($0 % 64 == 0 && !songWithoutEdits) == adoption }
            let wall = indices.map { times[$0] }.sorted(), cpu = indices.map { cpuTimes[$0] }.sorted()
            if !wall.isEmpty {
                callbackGroups[name] = ["count": wall.count, "wallMedianMS": wall[wall.count / 2], "wallP99MS": wall[min(wall.count - 1, Int(Double(wall.count) * 0.99))], "wallMaxMS": wall.last!, "cpuMedianMS": cpu[cpu.count / 2], "cpuP99MS": cpu[min(cpu.count - 1, Int(Double(cpu.count) * 0.99))], "cpuMaxMS": cpu.last!]
            }
        }
    }
    times.sort(); cpuTimes.sort()
    var object: [String: Any] = ["backend": backend.rawValue, "sampleRate": rate, "frames": frames, "blocks": times.count,
        "prepareMS": preparationMS, "coldBlockMS": cold, "medianMS": times[times.count / 2],
        "p99MS": times[min(times.count - 1, Int(Double(times.count) * 0.99))],
        "p999MS": times[min(times.count - 1, Int(Double(times.count) * 0.999))], "maxMS": times.last!,
        "budgetMS": Double(frames) / rate * 1000, "samplePeak": peak, "errors": kernel.telemetry?.errorCount ?? 0]
    if automationFixture { object["automationPoints"] = 262144 }
    if songFixture {
        object["songBlocks"] = 1024; object["prebuiltEditSnapshots"] = songSnapshots.count
        object["warmupBlocks"] = warmupBlocks; object["songPositionBeat"] = kernel.telemetry?.songPositionBeat ?? 0
        object["callbackGroups"] = callbackGroups; object["songEditsEnabled"] = !songWithoutEdits
        object["threadCPUP99MS"] = cpuTimes[min(cpuTimes.count - 1, Int(Double(cpuTimes.count) * 0.99))]
        object["threadCPUMaxMS"] = cpuTimes.last!
    }
    if let guardCount {
        object["renderAllocationCalls"] = guardCount(0); object["renderFreeCalls"] = guardCount(1)
    }
    let output = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: output, as: UTF8.self))
    if let guardCount, guardCount(0) != 0 || guardCount(1) != 0 { exit(2) }
} catch { fputs("Foundation probe failed: \(error)\n", stderr); exit(1) }

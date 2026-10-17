import XCTest
import AVFoundation
import Darwin
import RedbirdCore
import RedbirdNativeEngine
import RealtimeSupport
@testable import Redbird

final class AudioBufferAdapterTests: XCTestCase {
    private func adapter(backend: SoundEngineBackend = .legacy) throws -> AudioBufferAdapter {
        let k = RenderKernel(backend: backend)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let samples = try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
        try k.prepare(configuration: .init(sampleRate: 44100, maxFrames: 64), samples: samples)
        var rack = RackPatternSnapshot(); var p = FixedPattern(); p.setStep(0, midiNote: 36, accent: true, slide: false, rest: false)
        rack.setPattern(p, unit: .tb303One, id: PatternID(bank: 0, slot: 0)!)
        _ = k.mailbox.publishPatternSnapshot(rack); _ = k.mailbox.trySubmit(.play(generation: k.mailbox.transportGeneration))
        return AudioBufferAdapter(kernel: k, maximumFrames: 64)
    }
    private func render(channels: Int, planar: Bool) throws -> [[Float]] {
        let a = try adapter(); let frames = 256
        let count = planar ? channels : 1
        let list = AudioBufferList.allocate(maximumBuffers: count)
        var pointers: [UnsafeMutablePointer<Float>] = []
        defer { for p in pointers { p.deallocate() }; list.unsafeMutablePointer.deallocate() }
        for i in 0..<count {
            let size = frames * (planar ? 1 : channels)
            let p = UnsafeMutablePointer<Float>.allocate(capacity: size); p.initialize(repeating: 99, count: size); pointers.append(p)
            list[i] = AudioBuffer(mNumberChannels: UInt32(planar ? 1 : channels), mDataByteSize: UInt32(size * 4), mData: p)
        }
        a.render(frameCount: frames, bufferList: list.unsafeMutablePointer)
        if planar { return pointers.map { Array(UnsafeBufferPointer(start: $0, count: frames)) } }
        return (0..<channels).map { ch in (0..<frames).map { pointers[0][$0 * channels + ch] } }
    }
    func testPlanarInterleavedMonoAndAdditionalChannels() throws {
        let stereo = try render(channels: 2, planar: true)
        XCTAssertEqual(stereo, try render(channels: 2, planar: false))
        let mono = try render(channels: 1, planar: false)
        XCTAssertEqual(mono[0], zip(stereo[0], stereo[1]).map { ($0 + $1) * 0.5 })
        for planar in [true, false] {
            let extra = try render(channels: 4, planar: planar)
            XCTAssertEqual(extra[0], stereo[0]); XCTAssertEqual(extra[1], stereo[1])
            XCTAssertTrue(extra[2].allSatisfy { $0 == 0 }); XCTAssertTrue(extra[3].allSatisfy { $0 == 0 })
        }
        XCTAssertGreaterThan(stereo[0].map { abs($0) }.max() ?? 0, 0)
    }
    func testNullAndUndersizedLayoutsClearOnlyValidMemory() throws {
        let a = try adapter(); let list = AudioBufferList.allocate(maximumBuffers: 2)
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 65); p.initialize(repeating: 99, count: 65)
        defer { p.deallocate(); list.unsafeMutablePointer.deallocate() }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 64 * 4, mData: p)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 64 * 4, mData: nil)
        a.render(frameCount: 64, bufferList: list.unsafeMutablePointer)
        XCTAssertTrue((0..<64).allSatisfy { p[$0] == 0 }); XCTAssertEqual(p[64], 99)
        p.update(repeating: 99, count: 65)
        list[0].mDataByteSize = 32 * 4
        a.render(frameCount: 64, bufferList: list.unsafeMutablePointer)
        XCTAssertTrue((0..<32).allSatisfy { p[$0] == 0 }); XCTAssertEqual(p[32], 99)
    }
    func testRenderAdapterDoesNotAllocateWhenGuardIsInjected() throws {
        #if DEBUG
        throw XCTSkip("Verify allocation behavior using the optimized Release test binary")
        #else
        guard let setSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_active"),
              let countSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_count") else {
            throw XCTSkip("Run with the documented DYLD allocation guard to verify render calls")
        }
        let enable = unsafeBitCast(setSymbol, to: (@convention(c) (Int32) -> Void).self)
        let count = unsafeBitCast(countSymbol, to: (@convention(c) (Int32) -> UInt64).self)
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 256), r = UnsafeMutablePointer<Float>.allocate(capacity: 256)
        l.initialize(repeating: 0, count: 256); r.initialize(repeating: 0, count: 256)
        defer { l.deallocate(); r.deallocate(); list.unsafeMutablePointer.deallocate() }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 1024, mData: l)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 1024, mData: r)
        for backend in SoundEngineBackend.allCases {
            let a = try adapter(backend: backend)
            a.render(frameCount: 64, bufferList: list.unsafeMutablePointer)
            XCTAssertGreaterThan((0..<64).map { abs(l[$0]) }.max() ?? 0, 0, "Guard fixture must render audio, not oversized-buffer silence")
            let allocations = count(0), frees = count(1)
            enable(1)
            for _ in 0..<1024 { a.render(frameCount: 64, bufferList: list.unsafeMutablePointer) }
            enable(0)
            XCTAssertEqual(count(0) - allocations, 0, backend.rawValue)
            XCTAssertEqual(count(1) - frees, 0, backend.rawValue)
        }
        #endif
    }
    func testLiveMIDICommandsDoNotAllocateWhenGuardIsInjected() throws {
        #if DEBUG
        throw XCTSkip("Live MIDI allocation checks require the optimized injected guard")
        #else
        guard let setSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_active"),
              let countSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "rb_guard_count") else {
            throw XCTSkip("Run with DYLD allocation guard")
        }
        let enable = unsafeBitCast(setSymbol, to: (@convention(c) (Int32) -> Void).self)
        let count = unsafeBitCast(countSymbol, to: (@convention(c) (Int32) -> UInt64).self)
        let k = RenderKernel(backend: .cxxDirect)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let samples = try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
        try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 256), samples: samples)
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 256), r = UnsafeMutablePointer<Float>.allocate(capacity: 256)
        l.initialize(repeating: 0, count: 256); r.initialize(repeating: 0, count: 256)
        defer { l.deallocate(); r.deallocate() }
        let generation = k.mailbox.transportGeneration
        let commands: [RenderCommand] = [
            .init(kind: 6, unit: 0, value: 0.8, integer: 60, generation: generation),
            .init(kind: 6, unit: 0, value: 0.8, integer: 64, generation: generation),
            .init(kind: 6, unit: 0, value: 0.8, integer: 67, generation: generation),
            .init(kind: 6, unit: 0, value: 0.8, integer: 71, generation: generation),
            .init(kind: 6, unit: 0, value: 0.8, integer: 74, generation: generation),
            .init(kind: 6, unit: 0, value: 0.8, integer: 76, generation: generation),
            .init(kind: 7, unit: 0, integer: 64, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 48, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 52, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 55, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 59, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 62, generation: generation),
            .init(kind: 6, unit: 1, value: 0.8, integer: 65, generation: generation),
            .init(kind: 7, unit: 1, integer: 52, generation: generation),
            .init(kind: 1, parameter: ParameterID.tempo.rawValue, value: 132),
            .init(kind: 1, parameter: ParameterID.shuffle.rawValue, value: 0.45),
            .init(kind: 6, unit: 2, value: 0.7, integer: 1, generation: generation),
            .init(kind: 6, unit: 3, value: 1, integer: 8, generation: generation),
            .init(kind: 8, generation: generation)
        ]
        for command in commands { _ = k.mailbox.trySubmit(command); k.render(frameCount: 256, left: l, right: r) }
        var scopeOne = RedbirdScopeFrame(), scopeTwo = RedbirdScopeFrame()
        k.setScopeEnabled(unit: 0, enabled: true); k.setScopeEnabled(unit: 1, enabled: true)
        _ = k.copyScope(unit: 0, into: &scopeOne); _ = k.copyScope(unit: 1, into: &scopeTwo)
        let freeChord = try FixedSynthPattern(pattern: TB303Pattern(stepCount: 2, engineOverride: .mini3, freeNotes: [
            SynthNoteEvent(id: 1, midiNote: 60, startBeat: 0, durationBeats: 0.25, velocity: 0.8, isAccent: true),
            SynthNoteEvent(id: 2, midiNote: 64, startBeat: 0, durationBeats: 0.25, velocity: 0.8),
            SynthNoteEvent(id: 3, midiNote: 67, startBeat: 0, durationBeats: 0.25, velocity: 0.8),
            SynthNoteEvent(id: 4, midiNote: 71, startBeat: 0, durationBeats: 0.25, velocity: 0.8),
            SynthNoteEvent(id: 5, midiNote: 74, startBeat: 0, durationBeats: 0.25, velocity: 0.8),
            SynthNoteEvent(id: 6, midiNote: 76, startBeat: 0.125, durationBeats: 0.25, velocity: 0.8, legatoFromID: 1)
        ]))
        // Prepare all bound/unbound and free/legacy snapshots before activating the guard.
        let snapshots: [RackPatternSnapshot] = (0..<12).map { index in
            var rack = RackPatternSnapshot()
            for unit in [UnitID.tb303One, .tb303Two] {
                var pattern = FixedPattern(length: 2)
                let mode = SynthEngineKind(rawValue: index % 6)
                pattern.engineOverride = index % 2 == 0 ? mode : nil
                pattern.setStep(0, midiNote: 48, accent: true, slide: false, rest: false)
                rack.setPattern(pattern, unit: unit, id: PatternID(bank: 0, slot: 0)!)
                if mode != .tb303 && index % 3 != 0 {
                    rack.setSynthPattern(freeChord, unit: unit, id: PatternID(bank: 0, slot: 0)!)
                }
            }
            return rack
        }
        let play = RenderCommand.play(generation: generation)
        let rewind = RenderCommand(kind: 3, generation: generation)
        let allocations = count(0), frees = count(1)
        // Keep the prebuilt command array alive until the guard is disabled: Release
        // ARC may otherwise free the fixture at its last loop use while guarded.
        withExtendedLifetime((commands, snapshots)) {
        enable(1)
        for snapshot in snapshots {
            _ = k.mailbox.publishPatternSnapshot(snapshot)
            _ = k.mailbox.trySubmit(rewind)
            _ = k.mailbox.trySubmit(play)
            for _ in 0..<32 { k.render(frameCount: 256, left: l, right: r) }
        }
        for mode in 0...5 {
            k.setScopeEnabled(unit: 0, enabled: mode % 2 == 0)
            k.setScopeEnabled(unit: 1, enabled: mode % 2 == 0)
            // Enough uninterrupted audio to publish full triggered 8-ms frames before panic.
            for _ in 0..<8 { k.render(frameCount: 256, left: l, right: r) }
            _ = k.copyScope(unit: 0, into: &scopeOne); _ = k.copyScope(unit: 1, into: &scopeTwo)
            _ = k.mailbox.trySubmit(.init(kind:1,parameter:ParameterID.s1Engine.rawValue,value:Float(mode)))
            _ = k.mailbox.trySubmit(.init(kind:1,parameter:ParameterID.s2Engine.rawValue,value:Float(mode)))
            for _ in 0..<64 { for command in commands {
                _ = k.mailbox.trySubmit(command); k.render(frameCount:256,left:l,right:r)
            } }
        }
        enable(0)
        }
        XCTAssertEqual(count(0) - allocations, 0)
        XCTAssertEqual(count(1) - frees, 0)
        #endif
    }
    func testScopeUsesActualNativeAudioAndClearsAcrossPanicAndReprepare() throws {
        let a = try adapter(backend: .cxxDirect)
        let k = a.kernel
        let l = UnsafeMutablePointer<Float>.allocate(capacity: 64)
        let r = UnsafeMutablePointer<Float>.allocate(capacity: 64)
        defer { l.deallocate(); r.deallocate() }
        var frame = RedbirdScopeFrame()
        XCTAssertFalse(k.copyScope(unit: 0, into: &frame))
        k.setScopeEnabled(unit: 0, enabled: true)
        for _ in 0..<28 { k.render(frameCount: 64, left: l, right: r) }
        XCTAssertTrue(k.copyScope(unit: 0, into: &frame))
        XCTAssertEqual(frame.bucketCount, 256)
        XCTAssertEqual(frame.durationSeconds, 0.008, accuracy: 0.00001)
        let oldGeneration = frame.generation
        _ = k.mailbox.trySubmit(.init(kind: 8, generation: k.mailbox.transportGeneration))
        k.render(frameCount: 64, left: l, right: r)
        XCTAssertFalse(k.copyScope(unit: 0, into: &frame))
        XCTAssertEqual(frame.bucketCount, 0)
        XCTAssertGreaterThan(frame.generation, oldGeneration)
        let panicGeneration = frame.generation
        // Same-owner reprepare follows the same gate-close/drain prerequisite as
        // source-node replacement. The UI keeps the kernel, never a native pointer.
        a.close(); a.waitForCallbacks()
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let samples = try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
        try k.prepare(configuration: .init(sampleRate: 48000, maxFrames: 64), samples: samples)
        XCTAssertFalse(k.copyScope(unit: 0, into: &frame))
        XCTAssertGreaterThan(frame.generation, panicGeneration)
        for _ in 0..<30 { k.render(frameCount: 64, left: l, right: r) }
        XCTAssertTrue(k.copyScope(unit: 0, into: &frame), "Enabled preference survives same-owner reprepare")
        XCTAssertEqual(frame.durationSeconds, 0.008, accuracy: 0.00001)
        k.setScopeEnabled(unit: 0, enabled: false)
        XCTAssertFalse(k.copyScope(unit: 0, into: &frame))
        XCTAssertEqual(frame.bucketCount, 0)
        XCTAssertFalse(k.copyScope(unit: 2, into: &frame))
    }

    func testScopeHostCopyCanOverlapClosedGateReprepare() throws {
        let a = try adapter(backend: .cxxDirect)
        let k = a.kernel
        a.close(); a.waitForCallbacks()
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let samples = try prepareSamples(urls: Dictionary(uniqueKeysWithValues: (1000...1045).map { ($0, root.appendingPathComponent("Sources/Assets/Audio/\($0)")) }))
        let finished = expectation(description: "scope consumer finishes while owner is repeatedly prepared")
        DispatchQueue.global().async {
            var frame = RedbirdScopeFrame()
            var generation: UInt64 = 0
            for i in 0..<2000 {
                k.setScopeEnabled(unit: 0, enabled: i % 2 == 0)
                _ = k.copyScope(unit: 0, into: &frame)
                XCTAssertGreaterThanOrEqual(frame.generation, generation)
                generation = frame.generation
                Thread.sleep(forTimeInterval: 0.00002)
            }
            finished.fulfill()
        }
        for rate in [22050.0, 44100, 48000, 96000, 192000] {
            try k.prepare(configuration: .init(sampleRate: rate, maxFrames: 64), samples: samples)
        }
        wait(for: [finished], timeout: 5)
    }

    func testScopeUnavailableForOtherBackends() throws {
        for backend in SoundEngineBackend.allCases where backend != .cxxDirect {
            let a = try adapter(backend: backend)
            var frame = RedbirdScopeFrame()
            a.kernel.setScopeEnabled(unit: 0, enabled: true)
            XCTAssertFalse(a.kernel.copyScope(unit: 0, into: &frame))
            XCTAssertEqual(frame.bucketCount, 0)
        }
    }

    func testClosedCallbackDoesNotRenderOrTouchDSP() throws {
        let a = try adapter(); a.close()
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        let p = UnsafeMutablePointer<Float>.allocate(capacity: 64); p.initialize(repeating: 99, count: 64)
        defer { p.deallocate(); list.unsafeMutablePointer.deallocate() }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 256, mData: p)
        a.render(frameCount: 64, bufferList: list.unsafeMutablePointer)
        XCTAssertTrue((0..<64).allSatisfy { p[$0] == 0 })
    }
}

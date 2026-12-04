import XCTest
import RedbirdCore
import RedbirdNativeEngine

final class LinnDrumTests: XCTestCase {
    private func renderNativeHit(
        engineMode: Int,
        instrument: Int,
        frames: Int = 22050,
        configure: (OpaquePointer) -> Void = { _ in }
    ) throws -> ([Float], [Float]) {
        guard let engine = redbird_engine_create(44100, 512) else {
            throw XCTSkip("Native engine creation failed")
        }
        defer { redbird_engine_destroy(engine) }
        redbird_engine_set_parameter(engine, 0x5000, 0.8)  // master vol
        redbird_engine_set_parameter(engine, 0x100a, 0)    // synth1 mute
        redbird_engine_set_parameter(engine, 0x200a, 0)    // synth2 mute
        redbird_engine_set_parameter(engine, 0x301e, 0)    // 808 mute
        redbird_engine_set_parameter(engine, 0x401f, 1)    // 909 on
        redbird_engine_set_parameter(engine, 0x401c, 0.8)  // 909 vol
        redbird_engine_set_parameter(engine, 0x401d, 0.5)  // 909 pan center
        redbird_engine_set_parameter(engine, 0x7500, Float(engineMode))
        configure(engine)

        redbird_engine_trigger_drum(engine, 3, Int32(instrument), 1.0, -1, -1, -1, false, -1)

        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        var offset = 0
        while offset < frames {
            let chunk = min(512, frames - offset)
            left.withUnsafeMutableBufferPointer { l in
                right.withUnsafeMutableBufferPointer { r in
                    redbird_engine_render(engine, Int32(chunk), l.baseAddress! + offset, r.baseAddress! + offset)
                }
            }
            offset += chunk
        }
        return (left, right)
    }

    private func rms(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        return sqrt(sum / Double(samples.count))
    }

    private func peak(_ samples: [Float]) -> Float {
        samples.reduce(0) { max($0, abs($1)) }
    }

    func testCatalogExposesChipsKitsAndFactoryMappings() {
        XCTAssertGreaterThanOrEqual(LinnDrumCatalog.chips.count, 350)
        XCTAssertEqual(LinnDrumCatalog.kits.count, 20)
        XCTAssertEqual(LinnDrumCatalog.classicKits.count, 10)
        XCTAssertEqual(LinnDrumCatalog.genreKits.count, 10)

        for era in 0..<3 {
            for socket in LinnDrumSocket.allCases {
                XCTAssertNotNil(LinnDrumCatalog.factoryChip(era: era, socket: socket), "Missing factory chip for era \(era) socket \(socket)")
                XCTAssertFalse(LinnDrumCatalog.chips(for: socket, era: era).isEmpty)
            }
        }
        // Percussion swap includes Congas, Cowbell, Cabasa, and Tambourine.
        let perc = LinnDrumCatalog.percussionSetChipIDs(era: 1)
        XCTAssertEqual(perc[LinnDrumSocket.lt.rawValue], "LD_CONGALO")
        XCTAssertEqual(perc[LinnDrumSocket.mt.rawValue], "LD_CONGAHI")
        XCTAssertEqual(perc[LinnDrumSocket.ht.rawValue], "LD_COWBELL")
        XCTAssertEqual(perc[LinnDrumSocket.rs.rawValue], "LD_CABASA")
        XCTAssertEqual(perc[LinnDrumSocket.cp.rawValue], "LD_TAMB")
    }

    func testAllThreeErasProduceFiniteDistinctAudioAcrossAllInstruments() throws {
        for inst in 1...11 {
            let (l80, r80) = try renderNativeHit(engineMode: 1, instrument: inst, frames: 8192)
            let (l82, r82) = try renderNativeHit(engineMode: 2, instrument: inst, frames: 8192)
            let (l84, r84) = try renderNativeHit(engineMode: 3, instrument: inst, frames: 8192)
            for buf in [l80, r80, l82, r82, l84, r84] {
                XCTAssertTrue(buf.allSatisfy(\.isFinite), "Non-finite sample on inst \(inst)")
                XCTAssertGreaterThan(peak(buf), 0.01, "Silent voice on inst \(inst)")
            }
            let diff80_82 = zip(l80, l82).reduce(0.0) { $0 + abs(Double($1.0 - $1.1)) }
            let diff82_84 = zip(l82, l84).reduce(0.0) { $0 + abs(Double($1.0 - $1.1)) }
            XCTAssertGreaterThan(diff80_82, 1.0, "1980 and 1982 should differ for inst \(inst)")
            XCTAssertGreaterThan(diff82_84, 1.0, "1982 and 1984 should differ for inst \(inst)")
        }
    }

    func testSampleClockTuningChangesPlaybackPitchAndLength() throws {
        let (lowL, _) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 22050) { engine in
            redbird_engine_set_parameter(engine, 0x4006, 0.0) // SD Tune -12 st
        }
        let (highL, _) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 22050) { engine in
            redbird_engine_set_parameter(engine, 0x4006, 1.0) // SD Tune +12 st
        }
        // Higher sample clock finishes earlier, so late tail energy is lower than low-tuned snare.
        let lowTail = rms(Array(lowL[12000..<20000]))
        let highTail = rms(Array(highL[12000..<20000]))
        XCTAssertGreaterThan(lowTail, highTail * 1.5, "Down-tuned Linn snare should sustain longer than up-tuned snare")
    }

    func testClosedHiHatDecayAndOpenHatChoke() throws {
        let (shortL, _) = try renderNativeHit(engineMode: 2, instrument: 8, frames: 16384) { engine in
            redbird_engine_set_parameter(engine, 0x4015, 0.0) // CH Decay min
        }
        let (longL, _) = try renderNativeHit(engineMode: 2, instrument: 8, frames: 16384) { engine in
            redbird_engine_set_parameter(engine, 0x4015, 1.0) // CH Decay max
        }
        let shortTail = rms(Array(shortL[4000..<12000]))
        let longTail = rms(Array(longL[4000..<12000]))
        XCTAssertGreaterThan(longTail, shortTail * 3.0, "Hi-Hat Decay knob must lengthen closed hat VCA")

        // Open hat choked by closed hat drops rapidly.
        guard let engine = redbird_engine_create(44100, 512) else { XCTFail(); return }
        defer { redbird_engine_destroy(engine) }
        redbird_engine_set_parameter(engine, 0x5000, 0.8)
        redbird_engine_set_parameter(engine, 0x401f, 1)
        redbird_engine_set_parameter(engine, 0x401c, 0.8)
        redbird_engine_set_parameter(engine, 0x7500, 2) // Linn 1982
        redbird_engine_set_parameter(engine, 0x4016, 1.0) // OH full
        redbird_engine_trigger_drum(engine, 3, 9, 1.0, -1, -1, -1, false, -1) // OH
        var l = [Float](repeating: 0, count: 2048), r = [Float](repeating: 0, count: 2048)
        redbird_engine_render(engine, 512, &l, &r)
        redbird_engine_choke_hi_hats(engine, 3)
        redbird_engine_render(engine, 1536, &l, &r)
        XCTAssertLessThan(rms(Array(l[1024..<1536])), 0.005, "Choked open hat must silence within a few ms")
    }

    func testPerVoiceStereoPanWorksInLegacyAndChannelMixer() throws {
        for channelMixer: Float in [0, 1] {
            let (hardLeftL, hardLeftR) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 8192) { engine in
                redbird_engine_set_parameter(engine, 0x7400, channelMixer)
                redbird_engine_set_parameter(engine, 0x7511, 0.0) // SD Pan hard left
            }
            let (hardRightL, hardRightR) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 8192) { engine in
                redbird_engine_set_parameter(engine, 0x7400, channelMixer)
                redbird_engine_set_parameter(engine, 0x7511, 1.0) // SD Pan hard right
            }
            XCTAssertGreaterThan(rms(hardLeftL), rms(hardLeftR) * 10.0, "Hard left pan failed (mixer=\(channelMixer))")
            XCTAssertGreaterThan(rms(hardRightR), rms(hardRightL) * 10.0, "Hard right pan failed (mixer=\(channelMixer))")
        }
    }

    func testSwappingPromChipsAndKitsChangesAudioOutput() throws {
        let gatedSnare = try XCTUnwrap(LinnDrumCatalog.chip(id: "R_SNGATED"))
        let cowbell = try XCTUnwrap(LinnDrumCatalog.chip(id: "LD_COWBELL"))
        let dmxKick = try XCTUnwrap(LinnDrumCatalog.chip(id: "KDMX_BASS"))

        LinnDrumCatalog.preburnChip(era: 1, socket: .sd, chipID: gatedSnare.id)
        LinnDrumCatalog.preburnChip(era: 1, socket: .ht, chipID: cowbell.id)
        LinnDrumCatalog.preburnChip(era: 1, socket: .bd, chipID: dmxKick.id)

        let (stockSD, _) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 12000)
        let (gatedSD, _) = try renderNativeHit(engineMode: 2, instrument: 2, frames: 12000) { engine in
            redbird_engine_set_parameter(engine, 0x7531, Float(gatedSnare.index + 1))
        }
        let sdDiff = zip(stockSD, gatedSD).reduce(0.0) { $0 + abs(Double($1.0 - $1.1)) }
        XCTAssertGreaterThan(sdDiff, 20.0, "Gated snare PROM chip should audibly differ from stock snare")

        let (stockHT, _) = try renderNativeHit(engineMode: 2, instrument: 5, frames: 12000)
        let (cowbellHT, _) = try renderNativeHit(engineMode: 2, instrument: 5, frames: 12000) { engine in
            redbird_engine_set_parameter(engine, 0x7534, Float(cowbell.index + 1))
        }
        let htDiff = zip(stockHT, cowbellHT).reduce(0.0) { $0 + abs(Double($1.0 - $1.1)) }
        XCTAssertGreaterThan(htDiff, 20.0, "Cowbell PROM installed in HT socket should audibly differ from stock Hi Tom")

        let (stockBD, _) = try renderNativeHit(engineMode: 2, instrument: 1, frames: 12000)
        let (dmxBD, _) = try renderNativeHit(engineMode: 2, instrument: 1, frames: 12000) { engine in
            redbird_engine_set_parameter(engine, 0x7530, Float(dmxKick.index + 1))
        }
        let bdDiff = zip(stockBD, dmxBD).reduce(0.0) { $0 + abs(Double($1.0 - $1.1)) }
        XCTAssertGreaterThan(bdDiff, 20.0, "DMX kit Bass PROM should audibly differ from stock Bass")
    }

    func test1984AccentTriggersRide2Variant() throws {
        guard let engine = redbird_engine_create(44100, 512) else { XCTFail(); return }
        defer { redbird_engine_destroy(engine) }
        redbird_engine_set_parameter(engine, 0x5000, 0.8)
        redbird_engine_set_parameter(engine, 0x401f, 1)
        redbird_engine_set_parameter(engine, 0x401c, 0.8)
        redbird_engine_set_parameter(engine, 0x7500, 3) // Linn 1984

        var softRow: [UInt8] = Array(repeating: 0, count: 12)
        softRow[11] = 1
        redbird_engine_drum_step(engine, 3, &softRow, false)
        var softL = [Float](repeating: 0, count: 4096), softR = [Float](repeating: 0, count: 4096)
        redbird_engine_render(engine, 4096, &softL, &softR)

        redbird_engine_reset(engine)
        var accRow: [UInt8] = Array(repeating: 0, count: 12)
        accRow[11] = 2
        redbird_engine_drum_step(engine, 3, &accRow, false)
        var accL = [Float](repeating: 0, count: 4096), accR = [Float](repeating: 0, count: 4096)
        redbird_engine_render(engine, 4096, &accL, &accR)

        // Normalize both so we verify waveform difference (Ride 2), not just amplitude.
        let sPeak = max(1e-5, peak(softL)), aPeak = max(1e-5, peak(accL))
        let normDiff = zip(softL, accL).reduce(0.0) { $0 + abs(Double($1.0 / sPeak - $1.1 / aPeak)) }
        XCTAssertGreaterThan(normDiff, 50.0, "1984 accented Ride should trigger Ride 2 waveform")
    }

    func testMultibusStemsRouteLinnVoicesToBusses9Through12() throws {
        guard let engine = redbird_engine_create(44100, 512) else { XCTFail(); return }
        defer { redbird_engine_destroy(engine) }
        redbird_engine_set_parameter(engine, 0x5000, 0.8)
        redbird_engine_set_parameter(engine, 0x401f, 1)
        redbird_engine_set_parameter(engine, 0x401c, 0.8)
        redbird_engine_set_parameter(engine, 0x7500, 2) // Linn 1982
        redbird_engine_trigger_drum(engine, 3, 1, 1.0, -1, -1, -1, false, -1) // BD -> bus 9

        var bussesL = (0..<13).map { _ in [Float](repeating: 0, count: 512) }
        var bussesR = (0..<13).map { _ in [Float](repeating: 0, count: 512) }
        let mask: UInt32 = (1 << 9)
        bussesL.withUnsafeMutableBufferPointer { bl in
            bussesR.withUnsafeMutableBufferPointer { br in
                var ptrL: [UnsafeMutablePointer<Float>?] = []
                var ptrR: [UnsafeMutablePointer<Float>?] = []
                for i in 0..<13 {
                    bl[i].withUnsafeMutableBufferPointer { ptrL.append($0.baseAddress) }
                    br[i].withUnsafeMutableBufferPointer { ptrR.append($0.baseAddress) }
                }
                redbird_engine_render_multibus(engine, 512, &ptrL, &ptrR, mask)
            }
        }
        XCTAssertGreaterThan(peak(bussesL[9]), 0.02, "Linn Kick must render on AU stem Bus 9")
        XCTAssertLessThan(peak(bussesL[10]), 0.0001, "Snare stem Bus 10 must remain silent on Kick hit")
    }
}

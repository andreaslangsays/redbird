import Foundation

/// Converts a Classic Redbird song (`RackSongDocument`, including imported `.rbs` songs)
/// into a flexible multi-track `StudioProjectDocument` without altering the original classic file.
public enum ClassicToStudioConverter {
    public static func convert(_ classic: RackSongDocument) -> StudioProjectDocument {
        let paramMap = Dictionary(uniqueKeysWithValues: classic.parameters.map { ($0.address, $0.value) })
        func val(_ id: ParameterID, default fallback: Float) -> Float {
            guard let addr = id.controlAddress else { return fallback }
            return paramMap[addr] ?? fallback
        }

        let tempo = Double(max(20, min(240, val(.tempo, default: 124))))
        var project = StudioProjectDocument(
            title: classic.title.isEmpty ? "Konvertierter Song" : classic.title,
            tempo: tempo,
            cycleEnabled: true,
            cycleStartBeat: 0,
            cycleEndBeat: 16
        )

        // 1. Synth 1 & Synth 2
        let classicSynths: [(name: String, color: StudioTrackColor, patterns: [TB303Pattern], unit: Int)] = [
            ("Synth 1", .cyan, classic.patterns303One, 0),
            ("Synth 2", .violet, classic.patterns303Two, 1)
        ]
        for item in classicSynths {
            let patch = classic.synthPatches?[safe: item.unit] ?? SynthPatch()
            let u = item.unit
            let cfg = SynthTrackConfig(
                engine: patch.kind,
                waveform: val(u == 0 ? .s1Waveform : .s2Waveform, default: 0) >= 0.5 ? 1 : 0,
                tune: val(u == 0 ? .s1Tune : .s2Tune, default: 0.5),
                cutoff: val(u == 0 ? .s1Cutoff : .s2Cutoff, default: 0.5),
                resonance: val(u == 0 ? .s1Resonance : .s2Resonance, default: 0.5),
                envMod: val(u == 0 ? .s1EnvMod : .s2EnvMod, default: 0.5),
                decay: val(u == 0 ? .s1Decay : .s2Decay, default: 0.5),
                accent: val(u == 0 ? .s1Accent : .s2Accent, default: 0.7),
                attack: patch.attack,
                sustain: patch.sustain,
                release: patch.release,
                shape: patch.shape,
                spread: patch.spread,
                motion: patch.motion
            )
            let mixer = StudioTrackMixer(
                volume: val(u == 0 ? .s1Volume : .s2Volume, default: 0.8),
                pan: val(u == 0 ? .s1Pan : .s2Pan, default: 0.5),
                muted: val(u == 0 ? .s1IsMixOn : .s2IsMixOn, default: 1) < 0.5,
                delaySend: val(u == 0 ? .s1DelaySend : .s2DelaySend, default: 0),
                distOn: val(u == 0 ? .s1DistOn : .s2DistOn, default: 0) >= 0.5,
                pcfOn: val(u == 0 ? .s1PcfOn : .s2PcfOn, default: 0) >= 0.5,
                compOn: val(u == 0 ? .s1CompOn : .s2CompOn, default: 0) >= 0.5
            )
            var clips: [TrackClip] = []
            let blocks = classic.arrangement?.tracks[safe: u] ?? []
            if !blocks.isEmpty {
                for block in blocks {
                    let pat = item.patterns[safe: block.pattern] ?? TB303Pattern()
                    clips.append(makeSynthClip(from: pat, slotIndex: block.pattern, startBeat: block.startBeat, durationBeats: block.durationBeats, project: &project))
                }
            } else {
                let sel = classic.selections[safe: u] ?? 0
                let pat = item.patterns[safe: sel] ?? TB303Pattern()
                clips.append(makeSynthClip(from: pat, slotIndex: sel, startBeat: 0, durationBeats: max(4, pat.durationBeats), project: &project))
            }
            project.tracks.append(StudioTrack(name: item.name, color: item.color, instrument: .synth(cfg), mixer: mixer, clips: clips))
        }

        // 2. Drum 1 (808 -> Unified Drum Machine with Classic 808 kit)
        var kit808 = UnifiedDrumKit.classic808()
        if let modID = classic.drumKitIDs?[safe: 0] ?? nil, let preset = BuiltinModCatalog.preset(id: modID) {
            kit808 = .builtinPack(packID: preset.id, name: preset.name, prefer909Mapping: false)
        }
        let mixer808 = StudioTrackMixer(
            volume: val(.d8Volume, default: 0.8),
            pan: val(.d8Pan, default: 0.5),
            muted: val(.d8IsMixOn, default: 1) < 0.5,
            delaySend: val(.d8DelaySend, default: 0),
            distOn: val(.d8DistOn, default: 0) >= 0.5,
            pcfOn: val(.d8PcfOn, default: 0) >= 0.5,
            compOn: val(.d8CompOn, default: 0) >= 0.5
        )
        let clips808 = convert808Clips(classic: classic, project: &project)
        project.tracks.append(StudioTrack(name: kit808.name, color: .amber, instrument: .drums(kit808), mixer: mixer808, clips: clips808))

        // 3. Drum 2 (909 / Linn -> Unified Drum Machine)
        var kit909 = UnifiedDrumKit.classic909()
        if let linn = classic.linnDrumPatch, linn.engine.isLinn {
            kit909 = .linnDrum(era: max(0, linn.engine.rawValue - 1))
        } else if let modID = classic.drumKitIDs?[safe: 1] ?? nil, let preset = BuiltinModCatalog.preset(id: modID) {
            kit909 = .builtinPack(packID: preset.id, name: preset.name, prefer909Mapping: true)
        }
        let mixer909 = StudioTrackMixer(
            volume: val(.d9Volume, default: 0.8),
            pan: val(.d9Pan, default: 0.5),
            muted: val(.d9IsMixOn, default: 1) < 0.5,
            delaySend: val(.d9DelaySend, default: 0),
            distOn: val(.d9DistOn, default: 0) >= 0.5,
            pcfOn: val(.d9PcfOn, default: 0) >= 0.5,
            compOn: val(.d9CompOn, default: 0) >= 0.5
        )
        let clips909 = convert909Clips(classic: classic, project: &project)
        project.tracks.append(StudioTrack(name: kit909.name, color: .crimson, instrument: .drums(kit909), mixer: mixer909, clips: clips909))

        // Master FX
        project.masterFX.masterVolume = val(.fxMasterVolume, default: 0.82)
        project.masterFX.masterCompOn = val(.fxMasterCompOn, default: 0) >= 0.5
        project.masterFX.pcfEnabled = val(.fxPcfOn, default: 0) >= 0.5
        project.masterFX.distEnabled = val(.fxDistOn, default: 0) >= 0.5
        project.masterFX.distAmount = val(.fxDistAmount, default: 0.5)
        project.masterFX.distShape = val(.fxDistShape, default: 0.5)
        project.masterFX.delayEnabled = val(.fxDelayOn, default: 0) >= 0.5
        project.masterFX.delaySteps = max(1, min(16, Int(val(.fxDelaySteps, default: 3).rounded())))
        project.masterFX.delayIsTriplet = val(.fxDelayIsTriplet, default: 0) >= 0.5
        project.masterFX.delayFeedback = val(.fxDelayFeedback, default: 0.4)
        project.masterFX.delayPan = val(.fxDelayPan, default: 0.5)
        project.masterFX.compEnabled = val(.fxCompOn, default: 0) >= 0.5
        project.masterFX.compRatio = val(.fxCompRatio, default: 0.5)
        project.masterFX.compThreshold = val(.fxCompThres, default: 0.5)
        if let pcf = classic.pcfConfiguration {
            project.masterFX.pcfConfiguration = pcf
        }

        let endBeat = max(16.0, project.tracks.flatMap(\.clips).map(\.endBeat).max() ?? 16.0)
        project.cycleEndBeat = endBeat
        project.selectedTrackID = project.tracks.first?.id
        return project
    }

    private static func slotLabel(_ slot: Int) -> String {
        let bank = ["A", "B", "C", "D"][max(0, min(3, slot / 8))]
        return "\(bank)\((slot % 8) + 1)"
    }

    private static func makeSynthClip(from pat: TB303Pattern, slotIndex: Int, startBeat: Double, durationBeats: Double, project: inout StudioProjectDocument) -> TrackClip {
        if let freeNotes = pat.freeNotes, !freeNotes.isEmpty {
            let midi = MIDIRegionData(notes: freeNotes, lengthBeats: max(0.25, pat.durationBeats))
            return TrackClip(name: "MIDI \(slotLabel(slotIndex))", startBeat: startBeat, durationBeats: durationBeats, loopEnabled: true, payload: .midi(midi))
        }
        let stepPat = SynthStepPatternData(name: "Pattern \(slotLabel(slotIndex))", stepCount: pat.stepCount, isTriplet: pat.isTriplet, steps: pat.steps)
        project.synthStepPatterns[stepPat.id] = stepPat
        return TrackClip(name: stepPat.name, startBeat: startBeat, durationBeats: durationBeats, loopEnabled: true, payload: .synthStepPattern(patternID: stepPat.id))
    }

    private static func convert808Pattern(_ pat: TR808Pattern, slotIndex: Int) -> DrumPatternData {
        // Classic 808 instrument rows: 0=AC, 1=BD, 2=SD, 3=LT, 4=MT, 5=HT, 6=RS, 7=CP, 8=CB, 9=CY, 10=OH, 11=CH
        // Unified 808 pad indices:     0=BD, 1=SD, 2=RS, 3=CP, 4=LT, 5=MT, 6=HT, 7=CH, 8=OH, 9=CY, 10=CB, 11=MA
        let map: [(classicRow: Int, pad: Int)] = [
            (1, 0), (2, 1), (6, 2), (7, 3), (3, 4), (4, 5), (5, 6), (11, 7), (10, 8), (9, 9), (8, 10)
        ]
        var result = DrumPatternData(name: "808 \(slotLabel(slotIndex))", stepCount: pat.stepCount, isTriplet: pat.isTriplet)
        for step in 0..<min(64, pat.stepCount) {
            let sharedAccent = pat.steps[0][step]
            for (row, pad) in map {
                if pat.steps[row][step] {
                    result.setCell(pad: pad, step: step, .hit(velocity: sharedAccent ? 118 : 98, accent: sharedAccent))
                }
            }
        }
        return result
    }

    private static func convert909Pattern(_ pat: TR909Pattern, slotIndex: Int) -> DrumPatternData {
        // Classic 909 rows: 0=AC, 1=BD, 2=SD, 3=LT, 4=MT, 5=HT, 6=RS, 7=CP, 8=CH, 9=OH, 10=CR, 11=RD
        // Unified 909 pads: 0=BD, 1=SD, 2=RS, 3=CP, 4=LT, 5=MT, 6=HT, 7=CH, 8=OH, 9=CR, 10=RD
        let map: [(classicRow: Int, pad: Int)] = [
            (1, 0), (2, 1), (6, 2), (7, 3), (3, 4), (4, 5), (5, 6), (8, 7), (9, 8), (10, 9), (11, 10)
        ]
        var result = DrumPatternData(name: "909 \(slotLabel(slotIndex))", stepCount: pat.stepCount, isTriplet: pat.isTriplet)
        for step in 0..<min(64, pat.stepCount) {
            let sharedAccent = pat.steps[0][step] > 0
            for (row, pad) in map {
                let v = pat.steps[row][step]
                guard v > 0 else { continue }
                let isAccent = sharedAccent || v == 2 || v == 4
                let isFlam = v >= 3
                let vel: UInt8 = isAccent ? 118 : (v == 1 ? 94 : 104)
                result.setCell(pad: pad, step: step, .hit(velocity: vel, accent: isAccent, flam: isFlam))
            }
        }
        return result
    }

    private static func convert808Clips(classic: RackSongDocument, project: inout StudioProjectDocument) -> [TrackClip] {
        var cache: [Int: UUID] = [:]
        func patternID(for slot: Int) -> (UUID, DrumPatternData) {
            if let existing = cache[slot], let data = project.drumPatterns[existing] { return (existing, data) }
            let converted = convert808Pattern(classic.patterns808[safe: slot] ?? TR808Pattern(), slotIndex: slot)
            project.drumPatterns[converted.id] = converted
            cache[slot] = converted.id
            return (converted.id, converted)
        }
        let blocks = classic.arrangement?.tracks[safe: 2] ?? []
        if !blocks.isEmpty {
            return blocks.map { block in
                let (pid, pat) = patternID(for: block.pattern)
                return TrackClip(name: pat.name, startBeat: block.startBeat, durationBeats: block.durationBeats, loopEnabled: true, payload: .drumPattern(patternID: pid))
            }
        }
        let sel = classic.selections[safe: 2] ?? 0
        let (pid, pat) = patternID(for: sel)
        return [TrackClip(name: pat.name, startBeat: 0, durationBeats: max(4, pat.durationBeats), loopEnabled: true, payload: .drumPattern(patternID: pid))]
    }

    private static func convert909Clips(classic: RackSongDocument, project: inout StudioProjectDocument) -> [TrackClip] {
        var cache: [Int: UUID] = [:]
        func patternID(for slot: Int) -> (UUID, DrumPatternData) {
            if let existing = cache[slot], let data = project.drumPatterns[existing] { return (existing, data) }
            let converted = convert909Pattern(classic.patterns909[safe: slot] ?? TR909Pattern(), slotIndex: slot)
            project.drumPatterns[converted.id] = converted
            cache[slot] = converted.id
            return (converted.id, converted)
        }
        let blocks = classic.arrangement?.tracks[safe: 3] ?? []
        if !blocks.isEmpty {
            return blocks.map { block in
                let (pid, pat) = patternID(for: block.pattern)
                return TrackClip(name: pat.name, startBeat: block.startBeat, durationBeats: block.durationBeats, loopEnabled: true, payload: .drumPattern(patternID: pid))
            }
        }
        let sel = classic.selections[safe: 3] ?? 0
        let (pid, pat) = patternID(for: sel)
        return [TrackClip(name: pat.name, startBeat: 0, durationBeats: max(4, pat.durationBeats), loopEnabled: true, payload: .drumPattern(patternID: pid))]
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

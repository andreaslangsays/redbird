import Foundation
import RedbirdReferenceDSP

/// Bridges standalone Redbird Web (`.redbirdweb`) sessions into native `RackSongDocument`s
/// so arrangements and patterns authored on iPad or in the browser can be opened and
/// continued directly in the macOS Desktop & AUv3 application.
public enum WebSessionBridge {
    private struct WebNote: Codable {
        var on: Bool
        var note: Int
        var accent: Bool
        var slide: Bool
        var gate: Float?
    }

    private struct WebVoice: Codable {
        var level: Float
        var tune: Int
        var decay: Float
    }

    private struct WebTrack: Codable {
        var type: String
        var pattern: Int
        var level: Float
        var pan: Float
        var mute: Bool
        var solo: Bool
        var wave: String?
        var tune: Int?
        var cutoff: Float?
        var resonance: Float?
        var env: Float?
        var decay: Float?
        var accent: Float?
        var voices: [WebVoice]?
        var synthPatch: SynthPatch?
        var accentRows: [[UInt8]?]?
        var accentLevel: Float?
        var flamTime: Float?
    }

    private struct WebFX: Codable {
        var volume: Float
        var distOn: Bool
        var drive: Float
        var pcfOn: Bool
        var pcfCutoff: Float
        var pcfRes: Float
        var pcfDepth: Float
        var pcfType: String
        var pcfPattern: Int
        var delayOn: Bool
        var delayTime: Int
        var feedback: Float
        var delayMix: Float
        var compOn: Bool
        var threshold: Float
        var ratio: Float
    }

    private struct WebSongSlot: Codable {
        var pattern: Int
        var repeats: Int
    }

    private struct WebTimelineBlock: Codable {
        var id: UInt32?
        var pattern: Int
        var startBeat: Double
        var durationBeats: Double
    }

    private struct WebArrangement: Codable {
        var tracks: [[WebTimelineBlock]]
        var loop: Bool?
    }

    public static func decodeWebSession(_ data: Data) throws -> RackSongDocument {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = raw["version"] as? Int, version == 1,
              raw["format"] == nil,
              let title = raw["title"] as? String, title.count <= 100,
              let tempoNum = raw["tempo"] as? NSNumber,
              let swingNum = raw["swing"] as? NSNumber,
              let mode = raw["mode"] as? String, ["pattern", "song"].contains(mode),
              let tracksArray = raw["tracks"] as? [[String: Any]], tracksArray.count == 4 else {
            throw RackDocumentError.invalid("Unbekanntes Songformat oder Version.")
        }

        let tempo = tempoNum.floatValue
        let swing = swingNum.floatValue
        guard tempo.isFinite, (60...240).contains(tempo),
              swing.isFinite, (0...0.6).contains(swing) else {
            throw RackDocumentError.invalid("Ungültiges Tempo oder Swing in Web-Session.")
        }

        let decoder = JSONDecoder()
        let tracks = try tracksArray.map { dict -> WebTrack in
            let trackData = try JSONSerialization.data(withJSONObject: dict)
            return try decoder.decode(WebTrack.self, from: trackData)
        }
        guard let fxDict = raw["fx"] as? [String: Any] else {
            throw RackDocumentError.invalid("Effektsektion fehlt in Web-Session.")
        }
        let fx = try decoder.decode(WebFX.self, from: JSONSerialization.data(withJSONObject: fxDict))

        guard let songArray = raw["song"] as? [[String: Any]], (1...64).contains(songArray.count) else {
            throw RackDocumentError.invalid("Ungültige Song-Kette in Web-Session.")
        }
        let songSlots = try songArray.map { dict -> WebSongSlot in
            try decoder.decode(WebSongSlot.self, from: JSONSerialization.data(withJSONObject: dict))
        }
        for slot in songSlots {
            guard (0..<8).contains(slot.pattern), (1...8).contains(slot.repeats) else {
                throw RackDocumentError.invalid("Ungültiger Song-Slot in Web-Session.")
            }
        }

        let expectedTypes = ["bass", "bass", "808", "909"]
        for i in 0..<4 {
            let t = tracks[i]
            guard t.type == expectedTypes[i], (0..<8).contains(t.pattern),
                  t.level.isFinite, (0...1).contains(t.level),
                  t.pan.isFinite, (-1...1).contains(t.pan),
                  [t.accentLevel, t.flamTime].compactMap({ $0 }).allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
                throw RackDocumentError.invalid("Ungültige Spurparameter in Web-Session.")
            }
            if let rows = t.accentRows {
                let limit: UInt8 = i == 2 ? 1 : 3
                guard i >= 2, rows.count == 8,
                      rows.compactMap({ $0 }).allSatisfy({ $0.count == 16 && $0.allSatisfy { $0 <= limit } }) else {
                    throw RackDocumentError.invalid("Ungültige Accent-Spur in Web-Session.")
                }
            }
        }

        var patterns303One = Array(repeating: TB303Pattern.empty(), count: 32)
        var patterns303Two = Array(repeating: TB303Pattern.empty(), count: 32)
        var patterns808 = Array(repeating: TR808Pattern.empty(), count: 32)
        var patterns909 = Array(repeating: TR909Pattern.empty(), count: 32)

        for unit in 0..<2 {
            let t = tracks[unit]
            guard let wave = t.wave, ["sawtooth", "square"].contains(wave),
                  let tune = t.tune, (-12...12).contains(tune),
                  let cutoff = t.cutoff, cutoff.isFinite, (0...1).contains(cutoff),
                  let res = t.resonance, res.isFinite, (0...1).contains(res),
                  let env = t.env, env.isFinite, (0...1).contains(env),
                  let decay = t.decay, decay.isFinite, (0...1).contains(decay),
                  let accent = t.accent, accent.isFinite, (0...1).contains(accent),
                  let rawPatterns = tracksArray[unit]["patterns"] as? [[[String: Any]]],
                  rawPatterns.count == 8 else {
                throw RackDocumentError.invalid("Ungültige Synth-Spur in Web-Session.")
            }
            for pIndex in 0..<8 {
                let rawSteps = rawPatterns[pIndex]
                guard rawSteps.count == 16 else {
                    throw RackDocumentError.invalid("Ungültige Step-Anzahl in Web-Synth-Pattern.")
                }
                var steps = (0..<64).map { TB303Step(stepIndex: $0, isRest: true) }
                for sIndex in 0..<16 {
                    let noteObj = try decoder.decode(WebNote.self, from: JSONSerialization.data(withJSONObject: rawSteps[sIndex]))
                    let gate = noteObj.gate ?? 0.6
                    guard (24...84).contains(noteObj.note), gate.isFinite, (0.05...1).contains(gate) else {
                        throw RackDocumentError.invalid("Ungültige Notenhöhe in Web-Synth-Pattern.")
                    }
                    let clampedMidi = min(60, max(24, noteObj.note))
                    let octave = clampedMidi < 36 ? -1 : clampedMidi < 48 ? 0 : 1
                    let noteInOctave = max(0, min(12, clampedMidi - (36 + octave * 12)))
                    steps[sIndex] = TB303Step(
                        stepIndex: sIndex,
                        note: noteInOctave,
                        octave: octave,
                        isAccent: noteObj.accent,
                        isSlide: noteObj.slide,
                        isRest: !noteObj.on
                    )
                    steps[sIndex].gateFraction = gate
                }
                let pat = TB303Pattern(steps: steps, stepCount: 16)
                if unit == 0 { patterns303One[pIndex] = pat } else { patterns303Two[pIndex] = pat }
            }
        }

        // Convert 808 patterns (Web voices: 0:BD, 1:SD, 2:LT, 3:MT, 4:HT, 5:RS, 6:CP, 7:CB, 8:CY, 9:OH, 10:CH)
        guard let raw808Patterns = tracksArray[2]["patterns"] as? [[[Int]]], raw808Patterns.count == 8,
              let voices808 = tracks[2].voices, voices808.count == 11 else {
            throw RackDocumentError.invalid("Ungültige 808-Spur in Web-Session.")
        }
        for v in voices808 {
            guard v.level.isFinite, (0...1).contains(v.level), (-12...12).contains(v.tune), v.decay.isFinite, (0...1).contains(v.decay) else {
                throw RackDocumentError.invalid("Ungültige 808-Stimmenparameter in Web-Session.")
            }
        }
        for pIndex in 0..<8 {
            let matrix = raw808Patterns[pIndex]
            guard matrix.count == 11, matrix.allSatisfy({ $0.count == 16 && $0.allSatisfy({ (0...2).contains($0) }) }) else {
                throw RackDocumentError.invalid("Ungültiges 808-Pattern in Web-Session.")
            }
            var pat = TR808Pattern(stepCount: 16)
            for sIndex in 0..<16 {
                var hasAccent = false
                for vIndex in 0..<11 {
                    let cell = matrix[vIndex][sIndex]
                    if cell > 0 {
                        pat.steps[vIndex + 1][sIndex] = true
                        if cell == 2 { hasAccent = true }
                    }
                }
                pat.steps[0][sIndex] = (tracks[2].accentRows?[pIndex]?[sIndex] ?? (hasAccent ? 1 : 0)) != 0
            }
            patterns808[pIndex] = pat
        }

        // Convert 909 patterns (Web voices: 0:BD, 1:SD, 2:LT, 3:MT, 4:HT, 5:RS, 6:CP, 7:CB->RC, 8:CY->CC, 9:OH, 10:CH)
        // Native 909 rows: 0:AC, 1:BD, 2:SD, 3:LT, 4:MT, 5:HT, 6:RS, 7:CP, 8:CH, 9:OH, 10:CC, 11:RC
        let webTo909Row = [1, 2, 3, 4, 5, 6, 7, 11, 10, 9, 8]
        guard let raw909Patterns = tracksArray[3]["patterns"] as? [[[Int]]], raw909Patterns.count == 8,
              let voices909 = tracks[3].voices, voices909.count == 11 else {
            throw RackDocumentError.invalid("Ungültige 909-Spur in Web-Session.")
        }
        for v in voices909 {
            guard v.level.isFinite, (0...1).contains(v.level), (-12...12).contains(v.tune), v.decay.isFinite, (0...1).contains(v.decay) else {
                throw RackDocumentError.invalid("Ungültige 909-Stimmenparameter in Web-Session.")
            }
        }
        for pIndex in 0..<8 {
            let matrix = raw909Patterns[pIndex]
            guard matrix.count == 11, matrix.allSatisfy({ $0.count == 16 && $0.allSatisfy({ (0...4).contains($0) }) }) else {
                throw RackDocumentError.invalid("Ungültiges 909-Pattern in Web-Session.")
            }
            var pat = TR909Pattern(stepCount: 16)
            for sIndex in 0..<16 {
                var hasAccent = false
                for vIndex in 0..<11 {
                    let cell = matrix[vIndex][sIndex]
                    if cell > 0 {
                        pat.steps[webTo909Row[vIndex]][sIndex] = UInt8(cell)
                        if cell == 2 || cell == 4 { hasAccent = true }
                    }
                }
                pat.steps[0][sIndex] = tracks[3].accentRows?[pIndex]?[sIndex] ?? (hasAccent ? 2 : 0)
            }
            patterns909[pIndex] = pat
        }

        // Validate FX ranges matching Web validateSession
        guard [fx.volume, fx.drive, fx.pcfCutoff, fx.pcfRes, fx.pcfDepth, fx.delayMix].allSatisfy({ $0.isFinite && (0...1).contains($0) }),
              fx.feedback.isFinite, (0...0.85).contains(fx.feedback),
              (0...5).contains(fx.delayTime), (0...54).contains(fx.pcfPattern),
              ["lowpass", "bandpass"].contains(fx.pcfType),
              fx.threshold.isFinite, (-48...0).contains(fx.threshold),
              fx.ratio.isFinite, (1...20).contains(fx.ratio) else {
            throw RackDocumentError.invalid("Ungültige Effektparameter in Web-Session.")
        }

        // Map parameters to native StoredParameter list
        var values = Dictionary(uniqueKeysWithValues: ParameterID.allCases.compactMap { id -> (ParameterID, Float)? in
            guard let native = id.nativeParameter else { return nil }
            return (id, native.defaultValue)
        })

        let anySolo = tracks.contains { $0.solo }
        func isAudible(_ index: Int) -> Float {
            let t = tracks[index]
            return (!t.mute && (!anySolo || t.solo)) ? 1 : 0
        }
        func clamp01(_ v: Float) -> Float { max(0, min(1, v)) }
        func semiToNorm(_ semi: Int) -> Float { clamp01(Float(semi + 12) / 24.0) }
        func panToNorm(_ pan: Float) -> Float { clamp01((pan + 1.0) * 0.5) }

        values[.tempo] = max(20, min(240, tempo))
        values[.shuffle] = clamp01(swing)

        // Synth 1
        values[.s1Tune] = semiToNorm(tracks[0].tune ?? 0)
        values[.s1Cutoff] = clamp01(tracks[0].cutoff ?? 0.52)
        values[.s1Resonance] = clamp01(tracks[0].resonance ?? 0.48)
        values[.s1EnvMod] = clamp01(tracks[0].env ?? 0.6)
        values[.s1Decay] = clamp01(tracks[0].decay ?? 0.35)
        values[.s1Accent] = clamp01(tracks[0].accent ?? 0.55)
        values[.s1Waveform] = tracks[0].wave == "square" ? 1 : 0
        values[.s1Volume] = clamp01(tracks[0].level)
        values[.s1Pan] = panToNorm(tracks[0].pan)
        values[.s1DelaySend] = fx.delayOn ? clamp01(fx.delayMix) : 0
        values[.s1IsMixOn] = isAudible(0)
        values[.s1DistOn] = fx.distOn ? 1 : 0
        values[.s1PcfOn] = fx.pcfOn ? 1 : 0

        // Synth 2
        values[.s2Tune] = semiToNorm(tracks[1].tune ?? 0)
        values[.s2Cutoff] = clamp01(tracks[1].cutoff ?? 0.38)
        values[.s2Resonance] = clamp01(tracks[1].resonance ?? 0.48)
        values[.s2EnvMod] = clamp01(tracks[1].env ?? 0.6)
        values[.s2Decay] = clamp01(tracks[1].decay ?? 0.35)
        values[.s2Accent] = clamp01(tracks[1].accent ?? 0.55)
        values[.s2Waveform] = tracks[1].wave == "square" ? 1 : 0
        values[.s2Volume] = clamp01(tracks[1].level)
        values[.s2Pan] = panToNorm(tracks[1].pan)
        values[.s2DelaySend] = fx.delayOn ? clamp01(fx.delayMix) : 0
        values[.s2IsMixOn] = isAudible(1)
        values[.s2DistOn] = fx.distOn ? 1 : 0
        values[.s2PcfOn] = fx.pcfOn ? 1 : 0

        // 808
        if let accent = tracks[2].accentLevel { values[.d8AccentLevel] = accent }
        values[.d8Volume] = clamp01(tracks[2].level)
        values[.d8Pan] = panToNorm(tracks[2].pan)
        values[.d8DelaySend] = fx.delayOn ? clamp01(fx.delayMix * 0.5) : 0
        values[.d8IsMixOn] = isAudible(2)
        values[.d8DistOn] = fx.distOn ? 1 : 0
        values[.d8PcfOn] = fx.pcfOn ? 1 : 0
        values[.d8BdLevel] = clamp01(voices808[0].level)
        values[.d8BdTone] = semiToNorm(voices808[0].tune)
        values[.d8BdDecay] = clamp01(voices808[0].decay)
        values[.d8SdLevel] = clamp01(voices808[1].level)
        values[.d8SdTune] = semiToNorm(voices808[1].tune)
        values[.d8SdSnappy] = clamp01(voices808[1].decay)
        values[.d8LtLevel] = clamp01(voices808[2].level)
        values[.d8LtTune] = semiToNorm(voices808[2].tune)
        values[.d8MtLevel] = clamp01(voices808[3].level)
        values[.d8MtTune] = semiToNorm(voices808[3].tune)
        values[.d8HtLevel] = clamp01(voices808[4].level)
        values[.d8HtTune] = semiToNorm(voices808[4].tune)
        values[.d8RsLevel] = clamp01(voices808[5].level)
        values[.d8CpLevel] = clamp01(voices808[6].level)
        values[.d8CbLevel] = clamp01(voices808[7].level)
        values[.d8CyLevel] = clamp01(voices808[8].level)
        values[.d8CyTone] = semiToNorm(voices808[8].tune)
        values[.d8CyDecay] = clamp01(voices808[8].decay)
        values[.d8OhLevel] = clamp01(voices808[9].level)
        values[.d8OhDecay] = clamp01(voices808[9].decay)
        values[.d8ChLevel] = clamp01(voices808[10].level)

        // 909
        if let accent = tracks[3].accentLevel { values[.d9AccentLevel] = accent }
        if let flam = tracks[3].flamTime { values[.d9FlamTime] = flam }
        values[.d9Volume] = clamp01(tracks[3].level)
        values[.d9Pan] = panToNorm(tracks[3].pan)
        values[.d9DelaySend] = fx.delayOn ? clamp01(fx.delayMix * 0.5) : 0
        values[.d9IsMixOn] = isAudible(3)
        values[.d9DistOn] = fx.distOn ? 1 : 0
        values[.d9PcfOn] = fx.pcfOn ? 1 : 0
        values[.d9BdLevel] = clamp01(voices909[0].level)
        values[.d9Bdtune] = semiToNorm(voices909[0].tune)
        values[.d9BdDecay] = clamp01(voices909[0].decay)
        values[.d9SdLevel] = clamp01(voices909[1].level)
        values[.d9SdTune] = semiToNorm(voices909[1].tune)
        values[.d9SdSnappy] = clamp01(voices909[1].decay)
        values[.d9LtLevel] = clamp01(voices909[2].level)
        values[.d9LtTune] = semiToNorm(voices909[2].tune)
        values[.d9LtDecay] = clamp01(voices909[2].decay)
        values[.d9MtLevel] = clamp01(voices909[3].level)
        values[.d9MtTune] = semiToNorm(voices909[3].tune)
        values[.d9MtDecay] = clamp01(voices909[3].decay)
        values[.d9HtLevel] = clamp01(voices909[4].level)
        values[.d9HtTune] = semiToNorm(voices909[4].tune)
        values[.d9HtDecay] = clamp01(voices909[4].decay)
        values[.d9RsLevel] = clamp01(voices909[5].level)
        values[.d9CpLevel] = clamp01(voices909[6].level)
        values[.d9RcLevel] = clamp01(voices909[7].level)
        values[.d9RcTune] = semiToNorm(voices909[7].tune)
        values[.d9CcLevel] = clamp01(voices909[8].level)
        values[.d9CcTune] = semiToNorm(voices909[8].tune)
        values[.d9OhDecay] = clamp01(voices909[9].decay)
        values[.d9ChDecay] = clamp01(voices909[10].decay)
        values[.d9HhLevel] = clamp01(max(voices909[9].level, voices909[10].level))

        // Master & FX
        // Web delayTime index: 0:'1/16' (1 step), 1:'1/8' (2 steps), 2:'1/8 D' (3 steps), 3:'1/4' (4 steps), 4:'1/4 D' (6 steps), 5:'1/2' (8 steps)
        let delayStepsMap: [Float] = [1, 2, 3, 4, 6, 8]
        values[.fxMasterVolume] = clamp01(fx.volume)
        values[.fxDistOn] = fx.distOn ? 1 : 0
        values[.fxDistAmount] = clamp01(fx.drive)
        values[.fxPcfOn] = fx.pcfOn ? 1 : 0
        values[.fxPcfFreq] = clamp01(fx.pcfCutoff)
        values[.fxPcfQ] = clamp01(fx.pcfRes)
        values[.fxPcfAmt] = clamp01(fx.pcfDepth)
        values[.fxPcfIsBP] = fx.pcfType == "bandpass" ? 1 : 0
        values[.fxPcfPattern] = Float(max(0, min(54, fx.pcfPattern)))
        values[.fxDelayOn] = fx.delayOn ? 1 : 0
        values[.fxDelaySteps] = delayStepsMap[fx.delayTime]
        values[.fxDelayFeedback] = clamp01(fx.feedback)
        values[.fxCompOn] = fx.compOn ? 1 : 0
        values[.fxMasterCompOn] = fx.compOn ? 1 : 0
        values[.fxCompThres] = clamp01((fx.threshold + 48.0) / 48.0)
        values[.fxCompRatio] = clamp01((fx.ratio - 1.0) / 19.0)

        if let settings = raw["nativeSettings"] {
            let switches: Set<UInt32> = [0x3000, 0x3001, 0x3002, 0x3003, 0x3004, 0x500b]
            let controls: Set<UInt32> = [0x4003, 0x4007, 0x5008, 0x500d, 0x5010]
            guard let extra = settings as? [String: Float] else {
                throw RackDocumentError.invalid("Ungültige native Regler in Web-Session.")
            }
            for (key, value) in extra {
                guard let address = UInt32(key), String(address) == key,
                      (switches.contains(address) && (value == 0 || value == 1)) ||
                          (controls.contains(address) && (0...1).contains(value)),
                      let id = ParameterID.allCases.first(where: { $0.controlAddress == address }) else {
                    throw RackDocumentError.invalid("Ungültige native Regler in Web-Session.")
                }
                values[id] = value
            }
        }

        let parameters = ParameterID.allCases.compactMap { id -> StoredParameter? in
            guard let native = id.nativeParameter else { return nil }
            return StoredParameter(address: UInt32(native.rawValue), value: values[id]!)
        }

        // Build SongArrangement: prefer explicit 4-track `arrangement` if present, otherwise expand `song` slots
        let playbackMode: SongPlaybackMode = mode == "song" ? .song : .pattern
        var arrangementTracks: [[SongBlock]] = Array(repeating: [], count: 4)
        var loopFlag = true
        var nextID: UInt32 = 1

        if let arrDict = raw["arrangement"] as? [String: Any] {
            let webArr = try decoder.decode(WebArrangement.self, from: JSONSerialization.data(withJSONObject: arrDict))
            guard webArr.tracks.count == 4 else {
                throw RackDocumentError.invalid("Ungültige Spur-Anzahl im Web-Arrangement.")
            }
            loopFlag = webArr.loop ?? true
            for u in 0..<4 {
                let sorted = webArr.tracks[u].sorted { $0.startBeat < $1.startBeat }
                for item in sorted {
                    guard (0..<32).contains(item.pattern),
                          item.startBeat.isFinite, item.startBeat >= 0,
                          item.durationBeats.isFinite, item.durationBeats > 0 else {
                        throw RackDocumentError.invalid("Ungültiger Block im Web-Arrangement.")
                    }
                    arrangementTracks[u].append(SongBlock(id: nextID, pattern: item.pattern, startBeat: item.startBeat, durationBeats: item.durationBeats))
                    nextID &+= 1
                }
            }
        } else {
            var beat = 0.0
            for slot in songSlots {
                let duration = Double(slot.repeats * 4)
                for u in 0..<4 {
                    arrangementTracks[u].append(SongBlock(id: nextID, pattern: slot.pattern, startBeat: beat, durationBeats: duration))
                    nextID &+= 1
                }
                beat += duration
            }
        }

        let arrangement = SongArrangement(tracks: arrangementTracks, mode: playbackMode, loop: loopFlag)
        guard arrangement.isValid else {
            throw RackDocumentError.invalid("Ungültiges Song-Arrangement in Web-Session.")
        }

        let selections = tracks.map { max(0, min(31, $0.pattern)) }
        var document = RackSongDocument(
            title: title,
            patterns303One: patterns303One,
            patterns303Two: patterns303Two,
            patterns808: patterns808,
            patterns909: patterns909,
            selections: selections,
            parameters: parameters
        )
        document.arrangement = arrangement
        if tracks[0].synthPatch != nil || tracks[1].synthPatch != nil {
            document.synthPatches = [tracks[0].synthPatch ?? SynthPatch(), tracks[1].synthPatch ?? SynthPatch()]
        }
        document.version = max(document.version, 6)
        try document.validate()
        return document
    }
}

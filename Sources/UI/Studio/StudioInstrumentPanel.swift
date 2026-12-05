import AppKit
import RedbirdCore
import RedbirdNativeEngine
import SwiftUI
import UniformTypeIdentifiers

/// Top adaptive Instrument Panel that dynamically reflects the controls of the
/// currently selected Studio track — compact for TB-303, full-featured for Modern Synths,
/// and a deep Per-Pad Sound Designer for Unified Drum Machines.
@MainActor struct StudioInstrumentPanel: View {
    @ObservedObject var engine: StudioAudioEngine

    var body: some View {
        Group {
            if let track = engine.selectedTrack {
                switch track.instrument {
                case let .synth(config):
                    synthInspector(track: track, config: config)
                case let .drums(kit):
                    drumInspector(track: track, kit: kit)
                }
            } else {
                HStack {
                    Spacer()
                    Text("Wähle links eine Spur aus oder füge eine neue Spur hinzu.")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioPalette.textMuted)
                    Spacer()
                }
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Color.clear)
    }

    // MARK: - Adaptive Synth Inspector

    @ViewBuilder
    private func synthInspector(track: StudioTrack, config: SynthTrackConfig) -> some View {
        let tint = StudioPalette.color(for: track.color)
        let is303 = config.engine == .tb303

        HStack(alignment: .center, spacing: 14) {
            // Left identity, Engine Switcher & Oscilloscope
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4, height: 18)
                    Text(track.name)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Menu {
                        ForEach(SynthEngineKind.allCases) { kind in
                            Button(kind.title) {
                                engine.updateSynthConfig(trackID: track.id, recordUndo: true) { $0.engine = kind }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(config.engine.title)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(tint)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Text(config.engine.synthesisType)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    StudioScopeView(engine: engine, accent: tint)
                        .frame(width: 140, height: 42)
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            Text("OCT \(config.octaveOffset >= 0 ? "+\(config.octaveOffset)" : "\(config.octaveOffset)")")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(StudioPalette.textSecondary)
                        }
                        HStack(spacing: 4) {
                            StudioPillButton(title: "−", compact: true) {
                                engine.updateSynthConfig(trackID: track.id) { $0.octaveOffset = max(-3, $0.octaveOffset - 1) }
                            }
                            StudioPillButton(title: "+", compact: true) {
                                engine.updateSynthConfig(trackID: track.id) { $0.octaveOffset = min(3, $0.octaveOffset + 1) }
                            }
                        }
                    }
                }
            }
            .frame(width: 215, alignment: .leading)

            Divider().background(StudioPalette.border)

            // Adaptive Control Groups
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: 14) {
                    if is303 {
                        // Compact TB-303 Acid Bass Layout
                        controlSection("OSZILLATOR", tint: tint) {
                            VStack(spacing: 4) {
                                StudioPillButton(title: "SAW", active: config.waveform == 0, tint: tint, compact: true) {
                                    engine.updateSynthConfig(trackID: track.id) { $0.waveform = 0 }
                                }
                                StudioPillButton(title: "SQR", active: config.waveform == 1, tint: tint, compact: true) {
                                    engine.updateSynthConfig(trackID: track.id) { $0.waveform = 1 }
                                }
                            }
                            synthKnob(trackID: track.id, label: "TUNE", value: config.tune, tint: tint,
                                      text: { OriginalInstrumentControls.bassTuningText($0) }) { $0.tune = $1 }
                        }

                        controlSection("FILTER & HÜLLKURVE", tint: tint) {
                            synthKnob(trackID: track.id, label: "CUTOFF", value: config.cutoff, tint: tint) { $0.cutoff = $1 }
                            synthKnob(trackID: track.id, label: "RESO", value: config.resonance, tint: tint) { $0.resonance = $1 }
                            synthKnob(trackID: track.id, label: "ENV MOD", value: config.envMod, tint: tint) { $0.envMod = $1 }
                            synthKnob(trackID: track.id, label: "DECAY", value: config.decay, tint: tint) { $0.decay = $1 }
                            synthKnob(trackID: track.id, label: "ACCENT", value: config.accent, tint: tint) { $0.accent = $1 }
                            synthKnob(trackID: track.id, label: "RESO %", value: config.resonanceScale, range: 0...1.5, defaultValue: 1.0, tint: tint,
                                      text: { "\(Int(($0 * 100).rounded()))%" }) { $0.resonanceScale = $1 }
                        }
                    } else {
                        // Full Modern Multi-Engine Synth Layout (shows all engine-specific & character controls!)
                        controlSection("OSZILLATOR · \(config.engine.title.uppercased())", tint: tint) {
                            synthKnob(trackID: track.id, label: "TUNE", value: config.tune, tint: tint,
                                      text: { String(format: "%+.1f st", ($0 - 0.5) * 24) }) { $0.tune = $1 }
                            synthKnob(trackID: track.id, label: config.engine.shapeTitle.uppercased(), value: config.shape, tint: tint) { $0.shape = $1 }
                            synthKnob(trackID: track.id, label: config.engine.spreadTitle.uppercased(), value: config.spread, defaultValue: 0.35, tint: tint) { $0.spread = $1 }
                            synthKnob(trackID: track.id, label: config.engine.motionTitle.uppercased(), value: config.motion, defaultValue: 0.3, tint: tint) { $0.motion = $1 }
                            synthKnob(trackID: track.id, label: "SKEW", value: config.waveSkew, range: -1...1, defaultValue: 0, tint: tint,
                                      text: { String(format: "%+.0f%%", $0 * 100) }) { $0.waveSkew = $1 }
                            synthKnob(trackID: track.id, label: "DRIFT", value: config.analogDrift, defaultValue: 0, tint: tint) { $0.analogDrift = $1 }
                        }

                        controlSection("FILTER", tint: tint) {
                            synthKnob(trackID: track.id, label: "CUTOFF", value: config.cutoff, tint: tint) { $0.cutoff = $1 }
                            synthKnob(trackID: track.id, label: "RESO", value: config.resonance, tint: tint) { $0.resonance = $1 }
                            synthKnob(trackID: track.id, label: "ENV MOD", value: config.envMod, tint: tint) { $0.envMod = $1 }
                            synthKnob(trackID: track.id, label: "RESO %", value: config.resonanceScale, range: 0...1.5, defaultValue: 1.0, tint: tint,
                                      text: { "\(Int(($0 * 100).rounded()))%" }) { $0.resonanceScale = $1 }
                            VStack(spacing: 4) {
                                StudioPillButton(title: "\(config.filterSlope) dB", active: config.filterSlope == 24, tint: tint, compact: true) {
                                    engine.updateSynthConfig(trackID: track.id) { $0.filterSlope = ($0.filterSlope == 24 ? 12 : 24) }
                                }
                                StudioPillButton(title: config.filterAfterVCA ? "VCA→VCF" : "VCF→VCA", active: config.filterAfterVCA, tint: tint, compact: true) {
                                    engine.updateSynthConfig(trackID: track.id) { $0.filterAfterVCA.toggle() }
                                }
                            }
                        }

                        controlSection("AMP ADSR & LEVEL", tint: tint) {
                            synthKnob(trackID: track.id, label: "ATTACK", value: config.attack, defaultValue: 0.01, tint: tint,
                                      text: { String(format: "%.0f ms", (0.001 + 3 * $0 * $0) * 1000) }) { $0.attack = $1 }
                            synthKnob(trackID: track.id, label: "DECAY", value: config.decay, tint: tint,
                                      text: { String(format: "%.0f ms", (0.02 + 2 * $0 * $0) * 1000) }) { $0.decay = $1 }
                            synthKnob(trackID: track.id, label: "SUSTAIN", value: config.sustain, defaultValue: 0.75, tint: tint) { $0.sustain = $1 }
                            synthKnob(trackID: track.id, label: "RELEASE", value: config.release, defaultValue: 0.22, tint: tint,
                                      text: { String(format: "%.0f ms", (0.005 + 4 * $0 * $0) * 1000) }) { $0.release = $1 }
                            synthKnob(trackID: track.id, label: "LEVEL", value: config.accent, defaultValue: 0.8, tint: tint,
                                      text: { $0 <= 0.001 ? "Stumm" : "\(Int(($0 * 100).rounded()))%" }) { $0.accent = $1 }
                        }

                        if config.engine == .junoDCO || config.engine == .wavetable {
                            controlSection("LFO", tint: tint) {
                                synthKnob(trackID: track.id, label: "RATE", value: config.lfoRate, range: 0.25...4.0, defaultValue: 1.0, tint: tint,
                                          text: { String(format: "%.2fx", $0) }) { $0.lfoRate = $1 }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func synthKnob(
        trackID: UUID,
        label: String,
        value: Float,
        range: ClosedRange<Float> = 0...1,
        defaultValue: Float = 0.5,
        tint: Color,
        text: ((Float) -> String)? = nil,
        setter: @escaping (inout SynthTrackConfig, Float) -> Void
    ) -> some View {
        StudioKnob(
            label: label,
            value: Binding(
                get: { value },
                set: { next in engine.updateSynthConfig(trackID: trackID) { setter(&$0, next) } }
            ),
            range: range,
            defaultValue: defaultValue,
            tint: tint,
            size: 38,
            valueText: text
        )
    }

    // MARK: - Unified Drum Machine & Per-Pad Sound Designer

    @ViewBuilder
    private func drumInspector(track: StudioTrack, kit: UnifiedDrumKit) -> some View {
        let tint = StudioPalette.color(for: track.color)
        let padIndex = min(max(0, track.selectedPadIndex), max(0, kit.pads.count - 1))
        let pad = kit.pads[padIndex]
        let padColor = StudioPalette.color(for: pad.color)

        HStack(alignment: .center, spacing: 14) {
            // Left: Kit Selector & Global Drum Controls
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4, height: 18)
                    Text(track.name)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(StudioPalette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Menu {
                        Section("Werk-Kits") {
                            Button("Classic 909") { engine.applyDrumKitPreset(trackID: track.id, kit: .classic909()) }
                            Button("Classic 808") { engine.applyDrumKitPreset(trackID: track.id, kit: .classic808()) }
                            Button("Linn 1982 (LinnDrum)") { engine.applyDrumKitPreset(trackID: track.id, kit: .linnDrum(era: 1)) }
                            Button("Linn 1980 (LM-1)") { engine.applyDrumKitPreset(trackID: track.id, kit: .linnDrum(era: 0)) }
                            Button("Linn 1984 (Linn 9000)") { engine.applyDrumKitPreset(trackID: track.id, kit: .linnDrum(era: 2)) }
                        }
                        Section("Vintage Sound Packs (\(BuiltinModCatalog.presets.count))") {
                            ForEach(BuiltinModCatalog.presets) { preset in
                                Button(preset.name) {
                                    engine.applyDrumKitPreset(trackID: track.id, kit: .builtinPack(packID: preset.id, name: preset.name))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(kit.name)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 8))
                        }
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background(tint)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                HStack(spacing: 10) {
                    StudioKnob(
                        label: "ACC DEPTH",
                        value: Binding(
                            get: { kit.globalAccentDepth },
                            set: { v in engine.updateDrumKit(trackID: track.id) { $0.globalAccentDepth = v } }
                        ),
                        defaultValue: 0.65,
                        tint: tint,
                        size: 30
                    )
                    StudioKnob(
                        label: "FLAM",
                        value: Binding(
                            get: { kit.flamTime },
                            set: { v in engine.updateDrumKit(trackID: track.id) { $0.flamTime = v } }
                        ),
                        defaultValue: 0.40,
                        tint: tint,
                        size: 30,
                        valueText: { "\(Int((10 + $0 * 55).rounded())) ms" }
                    )
                    if kit.pads.count < UnifiedDrumKit.maxPadCount {
                        StudioPillButton(title: "+ Pad", compact: true) {
                            engine.addDrumPad(trackID: track.id)
                        }
                    }
                }
            }
            .frame(width: 220, alignment: .leading)

            Divider().background(StudioPalette.border)

            // Right: Selected Pad Sound Designer (full per-pad controls!)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .center, spacing: 14) {
                    // Pad Identity & Sound Source Picker
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                engine.liveDrumHit(trackID: track.id, pad: padIndex, velocity: 0.9, accent: false, flam: false)
                            } label: {
                                StudioPadIconView(icon: pad.icon, color: padColor, size: 16)
                            }
                            .buttonStyle(.plain)
                            .help("Sound vorhören")

                            VStack(alignment: .leading, spacing: 1) {
                                Text("PAD \(padIndex + 1) · \(pad.name)")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(StudioPalette.textPrimary)
                                Text(padSourceSummary(pad.source))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(StudioPalette.textMuted)
                                    .lineLimit(1)
                            }
                        }

                        HStack(spacing: 5) {
                            padSourceMenu(trackID: track.id, padIndex: padIndex, current: pad.source, tint: padColor)
                            StudioPillButton(title: "Test", active: false, tint: padColor, compact: true) {
                                engine.liveDrumHit(trackID: track.id, pad: padIndex, velocity: 0.9, accent: false, flam: false)
                            }
                            StudioPillButton(title: "Acc", active: false, tint: StudioPalette.accentAmber, compact: true) {
                                engine.liveDrumHit(trackID: track.id, pad: padIndex, velocity: 0.95, accent: true, flam: false)
                            }
                        }
                    }
                    .frame(width: 190, alignment: .leading)

                    controlSection("PITCH & ENV", tint: padColor) {
                        padKnob(trackID: track.id, padIndex: padIndex, label: "TUNE", value: pad.tuneSemitones, range: -24...24, defaultValue: 0, tint: padColor,
                                text: { String(format: "%+.1f st", $0) }) { $0.tuneSemitones = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "ATTACK", value: pad.attack, defaultValue: 0, tint: padColor,
                                text: { String(format: "%.0f ms", (0.0005 + $0 * $0 * 0.08) * 1000) }) { $0.attack = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "DECAY", value: pad.decay, defaultValue: 0.85, tint: padColor,
                                text: { $0 >= 0.98 ? "Voll" : "\(Int(($0 * 100).rounded()))%" }) { $0.decay = $1 }
                    }

                    controlSection("FILTER", tint: padColor) {
                        VStack(spacing: 3) {
                            HStack(spacing: 3) {
                                ForEach([DrumPadFilterMode.off, .lowpass], id: \.id) { mode in
                                    StudioPillButton(title: mode.shortTitle, active: pad.filterMode == mode, tint: padColor, compact: true) {
                                        engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.filterMode = mode }
                                    }
                                }
                            }
                            HStack(spacing: 3) {
                                ForEach([DrumPadFilterMode.highpass, .bandpass], id: \.id) { mode in
                                    StudioPillButton(title: mode.shortTitle, active: pad.filterMode == mode, tint: padColor, compact: true) {
                                        engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.filterMode = mode }
                                    }
                                }
                            }
                        }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "CUTOFF", value: pad.filterCutoff, defaultValue: 1.0, tint: padColor) { $0.filterCutoff = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "RESO", value: pad.filterResonance, defaultValue: 0.0, tint: padColor) { $0.filterResonance = $1 }
                    }

                    controlSection("CHARAKTER & ACCENT", tint: padColor) {
                        padKnob(trackID: track.id, padIndex: padIndex, label: "DRIVE", value: pad.drive, defaultValue: 0, tint: padColor) { $0.drive = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "SNAPPY", value: pad.snappy, defaultValue: 0, tint: padColor) { $0.snappy = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "ACCENT", value: pad.accentAmount, defaultValue: 0.65, tint: StudioPalette.accentAmber) { $0.accentAmount = $1 }
                    }

                    controlSection("MIX & CHOKE", tint: padColor) {
                        padKnob(trackID: track.id, padIndex: padIndex, label: "LEVEL", value: pad.level, defaultValue: 0.82, tint: padColor) { $0.level = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "PAN", value: pad.pan, defaultValue: 0.5, tint: padColor,
                                text: { $0 < 0.48 ? "L\(Int((0.5 - $0) * 200))" : ($0 > 0.52 ? "R\(Int(($0 - 0.5) * 200))" : "C") }) { $0.pan = $1 }
                        padKnob(trackID: track.id, padIndex: padIndex, label: "DELAY", value: pad.delaySend, defaultValue: 0, tint: padColor) { $0.delaySend = $1 }
                        VStack(spacing: 3) {
                            Text("CHOKE")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(StudioPalette.textSecondary)
                            Menu {
                                Button("Aus") { engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.chokeGroup = 0 } }
                                ForEach(1...4, id: \.self) { grp in
                                    Button("Gruppe \(grp)") { engine.updateDrumPad(trackID: track.id, padIndex: padIndex) { $0.chokeGroup = grp } }
                                }
                            } label: {
                                Text(pad.chokeGroup == 0 ? "Aus" : "Grp \(pad.chokeGroup)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(StudioPalette.textPrimary)
                                    .padding(.horizontal, 7)
                                    .frame(height: 22)
                                    .background(StudioPalette.bgElevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func padKnob(
        trackID: UUID,
        padIndex: Int,
        label: String,
        value: Float,
        range: ClosedRange<Float> = 0...1,
        defaultValue: Float = 0.5,
        tint: Color,
        text: ((Float) -> String)? = nil,
        setter: @escaping (inout DrumPadConfig, Float) -> Void
    ) -> some View {
        StudioKnob(
            label: label,
            value: Binding(
                get: { value },
                set: { next in engine.updateDrumPad(trackID: trackID, padIndex: padIndex) { setter(&$0, next) } }
            ),
            range: range,
            defaultValue: defaultValue,
            tint: tint,
            size: 36,
            valueText: text
        )
    }

    private func padSourceSummary(_ source: DrumPadSource) -> String {
        switch source {
        case let .factorySample(id): return "\(UnifiedDrumKit.factorySampleName(for: id)) (#\(id))"
        case let .builtinPackSample(packID, id):
            let name = BuiltinModCatalog.preset(id: packID)?.name ?? packID
            return "\(name) · \(UnifiedDrumKit.factorySampleName(for: id))"
        case let .linnPROM(era, socket, chipID):
            let eraName = ["LM-1", "LinnDrum", "Linn 9000"][max(0, min(2, era))]
            return chipID.map { "\(eraName) · \($0)" } ?? "\(eraName) · Slot \(socket + 1)"
        case let .userKitSample(_, id): return "User-Kit · \(UnifiedDrumKit.factorySampleName(for: id))"
        case let .audioFile(path): return URL(fileURLWithPath: path).lastPathComponent
        }
    }

    private func padSourceMenu(trackID: UUID, padIndex: Int, current: DrumPadSource, tint: Color) -> some View {
        Menu {
            Menu("Werkssamples 808") {
                ForEach([
                    ("808 Kick", 1000), ("808 Snare (Warm)", 1001), ("808 Snare (Mid)", 1003),
                    ("808 Snare (Bright)", 1005), ("808 Snare Noise", 1008),
                    ("808 Low Tom", 1018), ("808 Mid Tom", 1021), ("808 Hi Tom", 1016),
                    ("808 Low Conga", 1017), ("808 Mid Conga", 1020), ("808 Hi Conga", 1015),
                    ("808 Rimshot", 1023), ("808 Claves", 1012), ("808 Clap", 1013),
                    ("808 Maracas", 1019), ("808 Cowbell", 1010), ("808 Cymbal", 1014),
                    ("808 Closed Hat", 1011), ("808 Open Hat", 1022)
                ], id: \.1) { name, id in
                    Button(name) {
                        engine.updateDrumPad(trackID: trackID, padIndex: padIndex, recordUndo: true) { $0.source = .factorySample(id) }
                    }
                }
            }
            Menu("Werkssamples 909") {
                ForEach([
                    ("909 Kick", 1025), ("909 Kick Punch", 1027),
                    ("909 Snare", 1031), ("909 Snare Tight", 1029), ("909 Snare Noise", 1035),
                    ("909 Low Tom", 1037), ("909 Mid Tom", 1038), ("909 Hi Tom", 1039),
                    ("909 Rimshot", 1040), ("909 Clap", 1041),
                    ("909 Closed Hat", 1042), ("909 Open Hat", 1043),
                    ("909 Crash", 1044), ("909 Ride", 1045)
                ], id: \.1) { name, id in
                    Button(name) {
                        engine.updateDrumPad(trackID: trackID, padIndex: padIndex, recordUndo: true) { $0.source = .factorySample(id) }
                    }
                }
            }
            Menu("Linn EPROM Voices") {
                ForEach([("LM-1 (1980)", 0), ("LinnDrum (1982)", 1), ("Linn 9000 (1984)", 2)], id: \.1) { eraTitle, era in
                    Menu(eraTitle) {
                        ForEach([("Bass", 0), ("Snare", 1), ("Low Tom", 2), ("Mid Tom", 3), ("Hi Tom", 4),
                                 ("Sidestick", 5), ("Clap", 6), ("Hi-Hat", 7), ("Crash", 8), ("Ride", 9)], id: \.1) { slotName, socket in
                            Button(slotName) {
                                engine.updateDrumPad(trackID: trackID, padIndex: padIndex, recordUndo: true) {
                                    $0.source = .linnPROM(era: era, socket: socket, chipID: nil)
                                }
                            }
                        }
                    }
                }
            }
            Menu("Vintage Sound Packs") {
                ForEach(BuiltinModCatalog.presets) { preset in
                    Menu(preset.name) {
                        ForEach([
                            ("Kick", 1025), ("Snare", 1031), ("Rimshot", 1040), ("Clap", 1041),
                            ("Low Tom", 1037), ("Mid Tom", 1038), ("Hi Tom", 1039),
                            ("Closed Hat", 1042), ("Open Hat", 1043), ("Crash", 1044), ("Ride", 1045),
                            ("808 Cowbell", 1010)
                        ], id: \.1) { n, id in
                            Button(n) {
                                engine.updateDrumPad(trackID: trackID, padIndex: padIndex, recordUndo: true) {
                                    $0.source = .builtinPackSample(packID: preset.id, sampleID: id)
                                }
                            }
                        }
                    }
                }
            }
            Divider()
            Button("Eigene Audiodatei laden…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.audio, .wav, .aiff]
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url {
                    engine.updateDrumPad(trackID: trackID, padIndex: padIndex, recordUndo: true) {
                        $0.source = .audioFile(path: url.path)
                        $0.name = url.deletingPathExtension().lastPathComponent
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform")
                Text("Klang…")
            }
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(StudioPalette.textPrimary)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(StudioPalette.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(tint.opacity(0.6), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder
    private func controlSection<Content: View>(_ title: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(RackDesign.amber)
            HStack(alignment: .center, spacing: 8) {
                content()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RackDesign.darkChassisDeep.opacity(0.88))
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.92), lineWidth: 1.1))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.08), lineWidth: 0.6).padding(0.8))
    }
}

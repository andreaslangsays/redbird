import RedbirdCore
import SwiftUI

/// Bottom rack dock presentation mode for Studio Mode.
enum StudioBottomDockMode: String, CaseIterable, Identifiable {
    case arrangement = "Track Area"
    case mixer = "Main Mixer"
    case effects = "Effekte"
    case mixerAndEffects = "Mixer + Effekte"

    var id: String { rawValue }
}

/// Classic-styled dynamic N-channel Main Mixer for Redbird Studio Mode.
/// Mirrors Classic Mode's `RackMixerPanel` (VOL fader, PAN, MUTE/SOLO, Delay Send,
/// per-channel DIST/PCF/COMP insert Wet/Dry mix knobs + bypass switches, and Master Bus strip).
@MainActor struct StudioMainMixerView: View {
    @ObservedObject var engine: StudioAudioEngine

    var body: some View {
        let fx = engine.project.masterFX
        VStack(spacing: 0) {
            // Mixer header bar matching Classic RackMixerPanel
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    StudioHardwareLED(isOn: engine.isPlaying, onColor: RackDesign.amber, size: 7)
                    Text("MAIN MIXER")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textPrimary)
                }
                Text("\(engine.project.tracks.count) Kanäle · Kanal-Inserts & Send-Routing")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("Alle Stumm aufheben") { engine.clearAllMutes() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 20))
                Button("Alle Solo aufheben") { engine.clearAllSolos() }
                    .buttonStyle(RackButtonStyle(compact: true, height: 20))
            }
            .padding(.horizontal, 18)
            .frame(height: 28)

            HStack(alignment: .top, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(engine.project.tracks.enumerated()), id: \.element.id) { index, track in
                            channelStrip(track: track, index: index, globalFX: fx)
                        }
                    }
                    .padding(.bottom, 4)
                }

                masterStrip(fx: fx)
                    .frame(width: 214)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .foregroundStyle(StudioPalette.textPrimary)
        .studioRackPanel(screws: true, cornerRadius: 4)
    }

    private func channelStrip(track: StudioTrack, index: Int, globalFX: StudioMasterFX) -> some View {
        let tint = StudioPalette.color(for: track.color)
        let isSelected = engine.selectedTrackID == track.id
        let kindTag = track.kind == .drums ? "DRUM" : "SYNTH"

        return VStack(spacing: 6) {
            // Channel Header
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1.5).fill(tint).frame(width: 3, height: 14)
                Text("\(index + 1). \(track.name)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? RackDesign.amber : StudioPalette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(kindTag)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
            }

            // Upper section: Classic VOL Fader + Segmented VU + PAN + MUTE/SOLO
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .top, spacing: 5) {
                    StudioClassicFader(
                        title: "VOL",
                        value: Binding(
                            get: { track.mixer.volume },
                            set: { v in engine.updateTrackMixer(trackID: track.id) { $0.volume = v } }
                        ),
                        height: 82,
                        defaultValue: 0.80,
                        showMixerGain: true
                    )
                    StudioLevelMeter(level: engine.trackPeaks[track.id] ?? 0, horizontal: false)
                        .frame(width: 7, height: 82)
                        .padding(.top, 14)
                }

                VStack(spacing: 8) {
                    StudioKnob(
                        label: "PAN",
                        value: Binding(
                            get: { track.mixer.pan },
                            set: { v in engine.updateTrackMixer(trackID: track.id) { $0.pan = v } }
                        ),
                        defaultValue: 0.5,
                        tint: RackDesign.cyan,
                        size: 30,
                        valueText: Self.panText
                    )
                    VStack(spacing: 4) {
                        Button("MUTE") {
                            engine.updateTrackMixer(trackID: track.id) { $0.muted.toggle() }
                        }
                        .buttonStyle(RackButtonStyle(selected: track.mixer.muted, tint: RackDesign.red, compact: true, height: 21))
                        .frame(maxWidth: .infinity)

                        Button("SOLO") {
                            engine.updateTrackMixer(trackID: track.id) { $0.soloed.toggle() }
                        }
                        .buttonStyle(RackButtonStyle(selected: track.mixer.soloed, tint: RackDesign.amber, compact: true, height: 21))
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: 62)
            }

            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

            // 4 Send & Insert Mix Knobs (exact Classic RackMixerPanel workflow!)
            HStack(spacing: 4) {
                mixerSendOrInsertKnob(
                    title: "DLY",
                    value: Binding(
                        get: { track.mixer.delaySend },
                        set: { v in engine.updateTrackMixer(trackID: track.id) { $0.delaySend = v } }
                    ),
                    defaultValue: 0,
                    isActive: globalFX.delayEnabled,
                    helpText: globalFX.delayEnabled ? "Delay-Send Pegel" : "Delay-Send (Global DELAY ist AUS)"
                )
                mixerSendOrInsertKnob(
                    title: "PCF",
                    value: Binding(
                        get: { track.mixer.pcfAmount },
                        set: { v in engine.updateTrackMixer(trackID: track.id) { $0.pcfAmount = v } }
                    ),
                    defaultValue: 1,
                    isActive: track.mixer.pcfOn && globalFX.pcfEnabled,
                    helpText: "PCF Insert Wet/Dry Mix"
                )
                mixerSendOrInsertKnob(
                    title: "DST",
                    value: Binding(
                        get: { track.mixer.distAmount },
                        set: { v in engine.updateTrackMixer(trackID: track.id) { $0.distAmount = v } }
                    ),
                    defaultValue: 1,
                    isActive: track.mixer.distOn && globalFX.distEnabled,
                    helpText: "Distortion Insert Wet/Dry Mix"
                )
                mixerSendOrInsertKnob(
                    title: "CMP",
                    value: Binding(
                        get: { track.mixer.compAmount },
                        set: { v in engine.updateTrackMixer(trackID: track.id) { $0.compAmount = v } }
                    ),
                    defaultValue: 1,
                    isActive: track.mixer.compOn && globalFX.compEnabled,
                    helpText: "Compressor Insert Wet/Dry Mix"
                )
            }

            // Per-channel Insert Enable / Bypass buttons ("Einschleifen")
            VStack(spacing: 3) {
                Text("KANAL-EFFEKTE")
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                HStack(spacing: 4) {
                    insertButton("DIST", enabled: track.mixer.distOn, globalOn: globalFX.distEnabled) {
                        engine.updateTrackMixer(trackID: track.id) { $0.distOn.toggle() }
                    }
                    insertButton("PCF", enabled: track.mixer.pcfOn, globalOn: globalFX.pcfEnabled) {
                        engine.updateTrackMixer(trackID: track.id) { $0.pcfOn.toggle() }
                    }
                    insertButton("COMP", enabled: track.mixer.compOn, globalOn: globalFX.compEnabled) {
                        engine.updateTrackMixer(trackID: track.id) { $0.compOn.toggle() }
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(width: 176, height: 244)
        .background(RackDesign.darkChassisDeep)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSelected ? RackDesign.amber.opacity(0.75) : Color.white.opacity(0.10), lineWidth: isSelected ? 1.3 : 1)
        )
        .onTapGesture { engine.selectedTrackID = track.id }
    }

    private func mixerSendOrInsertKnob(
        title: String,
        value: Binding<Float>,
        defaultValue: Float,
        isActive: Bool,
        helpText: String
    ) -> some View {
        StudioKnob(
            label: title,
            value: value,
            defaultValue: defaultValue,
            tint: isActive ? RackDesign.cyan : Color(white: 0.45),
            size: 24
        )
        .opacity(isActive ? 1.0 : 0.48)
        .help(helpText)
    }

    private func insertButton(_ title: String, enabled: Bool, globalOn: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(RackButtonStyle(selected: enabled, tint: globalOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: 20))
            .help(enabled ? (globalOn ? "\(title): im Kanal eingeschleift (aktiv)" : "\(title): im Kanal aktiviert, aber Global \(title) ist AUS") : "\(title) in diesen Kanal einschleifen")
    }

    private func masterStrip(fx: StudioMasterFX) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 4) {
                Text("MASTER")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(RackDesign.amber)
                Spacer(minLength: 2)
                Button("DST") { engine.updateMasterFX { $0.masterDistOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterDistOn, tint: fx.distEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 18))
                    .help("Distortion auf den Main Mix schalten")
                Button("PCF") { engine.updateMasterFX { $0.masterPcfOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterPcfOn, tint: fx.pcfEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 18))
                    .help("PCF Filter auf den Main Mix schalten")
                Button("CMP") { engine.updateMasterFX { $0.masterCompOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterCompOn, tint: fx.compEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 18))
                    .help("Kompressor auf die Master-Summe schalten")
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        StudioLevelMeter(level: engine.masterPeakL, horizontal: false).frame(width: 11, height: 96)
                        StudioLevelMeter(level: engine.masterPeakR, horizontal: false).frame(width: 11, height: 96)
                    }
                    HStack(spacing: 10) {
                        Text("L"); Text("R")
                    }
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textSecondary)
                }

                StudioClassicFader(
                    title: "VOL",
                    value: Binding(get: { fx.masterVolume }, set: { v in engine.updateMasterFX { $0.masterVolume = v } }),
                    height: 92,
                    defaultValue: 0.82,
                    showMixerGain: true
                )

                StudioKnob(
                    label: "PEAK",
                    value: Binding(get: { fx.peakProtection }, set: { v in engine.updateMasterFX { $0.peakProtection = v } }),
                    defaultValue: 0.5,
                    tint: RackDesign.amber,
                    size: 28
                )
                .padding(.top, 20)
                .help("Master Peak-Protection / Soft-Limiter")
            }

            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)

            // Global FX Power Status Matrix (matches Classic MixerGlobalPowerStatus)
            VStack(alignment: .leading, spacing: 4) {
                Text("GLOBAL FX POWER")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                HStack(spacing: 6) {
                    globalPowerMini("DIST", isOn: fx.distEnabled) { engine.updateMasterFX { $0.distEnabled.toggle() } }
                    globalPowerMini("PCF", isOn: fx.pcfEnabled) { engine.updateMasterFX { $0.pcfEnabled.toggle() } }
                }
                HStack(spacing: 6) {
                    globalPowerMini("DELAY", isOn: fx.delayEnabled) { engine.updateMasterFX { $0.delayEnabled.toggle() } }
                    globalPowerMini("COMP", isOn: fx.compEnabled) { engine.updateMasterFX { $0.compEnabled.toggle() } }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(height: 244)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func globalPowerMini(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                StudioHardwareLED(isOn: isOn, onColor: RackDesign.amber, size: 6)
                Text(title)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isOn ? StudioPalette.textPrimary : StudioPalette.textMuted)
                Spacer(minLength: 2)
                Text(isOn ? "AN" : "AUS")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(isOn ? RackDesign.amber : StudioPalette.textMuted)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 20)
            .background(Color.black.opacity(0.45))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(isOn ? RackDesign.amber.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private static func panText(_ value: Float) -> String {
        let offset = Int(((value - 0.5) * 200).rounded())
        if offset == 0 { return "Mitte" }
        return "\(abs(offset))%\(offset < 0 ? "L" : "R")"
    }
}

/// Classic 19-inch Horizontal Master & Insert Effects Rack for Studio Mode.
/// Mirrors Classic Mode's `RackHorizontalEffectsBar` (DISTORTION, PCF with 55 Patterns + LP/BP,
/// Tempo DELAY with Steps & Triplet, COMPRESSOR with Master Bus + per-track routing chips).
@MainActor struct StudioMasterFXView: View {
    @ObservedObject var engine: StudioAudioEngine

    var body: some View {
        let fx = engine.project.masterFX
        VStack(spacing: 0) {
            // Header bar matching Classic RackHorizontalEffectsBar
            HStack(spacing: 12) {
                Text("MASTER-EFFEKTE")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)

                HStack(spacing: 6) {
                    quickPowerPill("DIST", isOn: fx.distEnabled) { engine.updateMasterFX { $0.distEnabled.toggle() } }
                    quickPowerPill("PCF", isOn: fx.pcfEnabled) { engine.updateMasterFX { $0.pcfEnabled.toggle() } }
                    quickPowerPill("DELAY", isOn: fx.delayEnabled) { engine.updateMasterFX { $0.delayEnabled.toggle() } }
                    quickPowerPill("COMP", isOn: fx.compEnabled) { engine.updateMasterFX { $0.compEnabled.toggle() } }
                }

                Spacer(minLength: 8)
                Text("Distortion · Pattern Controlled Filter · Tempo Delay · Compressor")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 18)
            .frame(height: 28)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    distortionSection(fx: fx).frame(width: 236)
                    pcfSection(fx: fx).frame(width: 452)
                    delaySection(fx: fx).frame(width: 320)
                    compressorSection(fx: fx).frame(width: 266)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
        }
        .foregroundStyle(StudioPalette.textPrimary)
        .studioRackPanel(screws: true, cornerRadius: 4)
    }

    private func quickPowerPill(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle().fill(isOn ? Color.green : Color.gray.opacity(0.4)).frame(width: 6, height: 6)
                Text(title).font(.system(size: 9, weight: .semibold, design: .monospaced))
            }
        }
        .buttonStyle(RackButtonStyle(selected: isOn, compact: true, height: 19))
    }

    // MARK: - 1. Distortion
    private func distortionSection(fx: StudioMasterFX) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                fxPowerHeader("DISTORTION", isOn: fx.distEnabled) {
                    engine.updateMasterFX { $0.distEnabled.toggle() }
                }
                Spacer(minLength: 4)
                Button("MASTER") { engine.updateMasterFX { $0.masterDistOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterDistOn, tint: fx.distEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 19))
                    .help("Distortion auf den gesamten Main Mix schalten")
            }
            HStack(spacing: 20) {
                StudioKnob(
                    label: "AMOUNT",
                    value: Binding(get: { fx.distAmount }, set: { v in engine.updateMasterFX { $0.distAmount = v } }),
                    defaultValue: 0.35,
                    tint: RackDesign.cyan,
                    size: 36
                )
                StudioKnob(
                    label: "SHAPE",
                    value: Binding(get: { fx.distShape }, set: { v in engine.updateMasterFX { $0.distShape = v } }),
                    defaultValue: 0.5,
                    tint: RackDesign.cyan,
                    size: 36
                )
            }
            Spacer(minLength: 0)
            trackRoutingStrip(
                label: "INSERT",
                globalOn: fx.distEnabled,
                isRouted: { $0.mixer.distOn },
                toggle: { id in engine.updateTrackMixer(trackID: id) { $0.distOn.toggle() } }
            )
        }
        .padding(10)
        .frame(height: 146)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    // MARK: - 2. Pattern Controlled Filter (PCF)
    private func pcfSection(fx: StudioMasterFX) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                fxPowerHeader("PCF", isOn: fx.pcfEnabled) {
                    engine.updateMasterFX { $0.pcfEnabled.toggle() }
                }
                Button("MASTER") { engine.updateMasterFX { $0.masterPcfOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterPcfOn, tint: fx.pcfEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 19))
                    .help("PCF Filter auf den gesamten Main Mix schalten")
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Button("LP") { engine.updateMasterFX { $0.pcfIsBP = false } }
                        .buttonStyle(RackButtonStyle(selected: !fx.pcfIsBP, compact: true, height: 19))
                    Button("BP") { engine.updateMasterFX { $0.pcfIsBP = true } }
                        .buttonStyle(RackButtonStyle(selected: fx.pcfIsBP, compact: true, height: 19))
                }
            }

            HStack(alignment: .center, spacing: 14) {
                // Pattern Stepper + Track Routing
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("PATTERN (01–55)")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioPalette.textMuted)
                        HStack(spacing: 4) {
                            Button { engine.updateMasterFX { $0.pcfPattern = max(0, $0.pcfPattern - 1) } } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(RackButtonStyle(compact: true, height: 22))
                            StudioLEDWindow(text: String(format: "%02d", fx.pcfPattern + 1), color: RackDesign.cyan, fontSize: 14, width: 42, height: 22)
                            Button { engine.updateMasterFX { $0.pcfPattern = min(54, $0.pcfPattern + 1) } } label: {
                                Image(systemName: "chevron.right")
                            }
                            .buttonStyle(RackButtonStyle(compact: true, height: 22))
                        }
                    }

                    trackRoutingStrip(
                        label: "INSERT",
                        globalOn: fx.pcfEnabled,
                        isRouted: { $0.mixer.pcfOn },
                        toggle: { id in engine.updateTrackMixer(trackID: id) { $0.pcfOn.toggle() } }
                    )
                }
                .frame(width: 170, alignment: .leading)

                // 4 Classic PCF Vertical Mini-Faders (FREQ, Q, AMT, DEC)
                HStack(spacing: 12) {
                    StudioClassicFader(
                        title: "FREQ",
                        value: Binding(get: { fx.pcfFreq }, set: { v in engine.updateMasterFX { $0.pcfFreq = v } }),
                        height: 62,
                        defaultValue: 0.5,
                        showMixerGain: false
                    )
                    StudioClassicFader(
                        title: "Q",
                        value: Binding(get: { fx.pcfQ }, set: { v in engine.updateMasterFX { $0.pcfQ = v } }),
                        height: 62,
                        defaultValue: 0.5,
                        showMixerGain: false
                    )
                    StudioClassicFader(
                        title: "AMT",
                        value: Binding(get: { fx.pcfAmt }, set: { v in engine.updateMasterFX { $0.pcfAmt = v } }),
                        height: 62,
                        defaultValue: 0.5,
                        showMixerGain: false
                    )
                    StudioClassicFader(
                        title: "DEC",
                        value: Binding(get: { fx.pcfDec }, set: { v in engine.updateMasterFX { $0.pcfDec = v } }),
                        height: 62,
                        defaultValue: 0.5,
                        showMixerGain: false
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(height: 146)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    // MARK: - 3. Tempo Delay
    private func delaySection(fx: StudioMasterFX) -> some View {
        VStack(spacing: 7) {
            fxPowerHeader("DELAY", isOn: fx.delayEnabled) {
                engine.updateMasterFX { $0.delayEnabled.toggle() }
            }
            HStack(spacing: 14) {
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        Button { engine.updateMasterFX { $0.delaySteps = max(1, $0.delaySteps - 1) } } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(RackButtonStyle(compact: true, height: 20))
                        StudioLEDWindow(text: String(format: "%02d", fx.delaySteps), color: RackDesign.cyan, fontSize: 14, width: 34, height: 20)
                        Button { engine.updateMasterFX { $0.delaySteps = min(16, $0.delaySteps + 1) } } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(RackButtonStyle(compact: true, height: 20))
                    }
                    Text("STEPS")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textSecondary)
                    HStack(spacing: 3) {
                        Button("16TH") { engine.updateMasterFX { $0.delayIsTriplet = false } }
                            .buttonStyle(RackButtonStyle(selected: !fx.delayIsTriplet, compact: true, height: 19))
                        Button("3-LET") { engine.updateMasterFX { $0.delayIsTriplet = true } }
                            .buttonStyle(RackButtonStyle(selected: fx.delayIsTriplet, compact: true, height: 19))
                    }
                }
                .frame(width: 108)

                HStack(spacing: 14) {
                    StudioKnob(
                        label: "PAN",
                        value: Binding(get: { fx.delayPan }, set: { v in engine.updateMasterFX { $0.delayPan = v } }),
                        defaultValue: 0.5,
                        tint: RackDesign.cyan,
                        size: 36
                    )
                    StudioKnob(
                        label: "F.BACK",
                        value: Binding(get: { fx.delayFeedback }, set: { v in engine.updateMasterFX { $0.delayFeedback = v } }),
                        defaultValue: 0.4,
                        tint: RackDesign.cyan,
                        size: 36
                    )
                }
            }
            Spacer(minLength: 0)
            trackRoutingStrip(
                label: "SEND",
                globalOn: fx.delayEnabled,
                isRouted: { $0.mixer.delaySend > 0.01 },
                toggle: { id in
                    engine.updateTrackMixer(trackID: id) { $0.delaySend = $0.delaySend > 0.01 ? 0.0 : 0.35 }
                }
            )
        }
        .padding(10)
        .frame(height: 146)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    // MARK: - 4. Compressor
    private func compressorSection(fx: StudioMasterFX) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                fxPowerHeader("COMPRESSOR", isOn: fx.compEnabled) {
                    engine.updateMasterFX { $0.compEnabled.toggle() }
                }
                Spacer(minLength: 4)
                Button("MASTER") { engine.updateMasterFX { $0.masterCompOn.toggle() } }
                    .buttonStyle(RackButtonStyle(selected: fx.masterCompOn, tint: fx.compEnabled ? RackDesign.orange : Color(white: 0.48), compact: true, height: 19))
                    .help("Kompressor auf die Master-Summe schalten")
            }
            HStack(spacing: 22) {
                StudioKnob(
                    label: "RATIO",
                    value: Binding(get: { fx.compRatio }, set: { v in engine.updateMasterFX { $0.compRatio = v } }),
                    defaultValue: 0.5,
                    tint: RackDesign.cyan,
                    size: 36
                )
                StudioKnob(
                    label: "THRESH",
                    value: Binding(get: { fx.compThreshold }, set: { v in engine.updateMasterFX { $0.compThreshold = v } }),
                    defaultValue: 0.5,
                    tint: RackDesign.cyan,
                    size: 36
                )
            }
            Spacer(minLength: 0)
            trackRoutingStrip(
                label: "INSERT",
                globalOn: fx.compEnabled,
                isRouted: { $0.mixer.compOn },
                toggle: { id in engine.updateTrackMixer(trackID: id) { $0.compOn.toggle() } }
            )
        }
        .padding(10)
        .frame(height: 146)
        .background(RackDesign.graphite)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func fxPowerHeader(_ title: String, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 7) {
                StudioHardwareLED(isOn: isOn, onColor: Color.green, size: 9)
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioPalette.textPrimary)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
    }

    /// Dynamic N-track insert/send patch strip ("Einschleifen") directly on each FX module.
    private func trackRoutingStrip(
        label: String,
        globalOn: Bool,
        isRouted: @escaping (StudioTrack) -> Bool,
        toggle: @escaping (UUID) -> Void
    ) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                .foregroundStyle(StudioPalette.textMuted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(Array(engine.project.tracks.enumerated()), id: \.element.id) { idx, track in
                        let routed = isRouted(track)
                        let tag = (track.kind == .drums ? "D" : "S") + "\(idx + 1)"
                        Button(tag) { toggle(track.id) }
                            .buttonStyle(RackButtonStyle(selected: routed, tint: globalOn ? RackDesign.orange : Color(white: 0.48), compact: true, height: 17))
                            .help("\(track.name): \(routed ? (globalOn ? "aktiv eingeschleift" : "geroutet, aber Effekt global AUS") : "in Effekt einschleifen")")
                    }
                }
            }
        }
    }
}

/// Combined drawer host for backwards compatibility & unified Mixer + FX dock rendering.
@MainActor struct StudioMixerDrawerView: View {
    @ObservedObject var engine: StudioAudioEngine
    var mode: StudioBottomDockMode = .mixerAndEffects

    var body: some View {
        switch mode {
        case .mixer:
            StudioMainMixerView(engine: engine)
        case .effects:
            StudioMasterFXView(engine: engine)
        case .mixerAndEffects:
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 6) {
                    StudioMainMixerView(engine: engine)
                    StudioMasterFXView(engine: engine)
                }
                .padding(.vertical, 2)
            }
        case .arrangement:
            EmptyView()
        }
    }
}

import AppKit
import RedbirdCore
import SwiftUI
import UniformTypeIdentifiers

/// Main 4-zone DAW workspace for Redbird Studio Mode:
/// - Top bar: Global Transport, BPM, Metronome, Undo/Redo, Mixer toggle, File/Export, Mode Switch
/// - Left sidebar: Dynamic Track List (+ Spur)
/// - Top right: Adaptive Instrument Panel (controls scale to selected Synth or Drum Pad)
/// - Center: Large shared Editor (Piano Roll for Synths, Icon-Drum-Editor for Drums)
/// - Bottom: Bank-free Track Area / Arrangement with additional compact lane headers
@MainActor public struct StudioWorkspaceView: View {
    @ObservedObject var engine: StudioAudioEngine
    @Binding var workspaceMode: WorkspaceMode

    @State private var bottomDockMode: StudioBottomDockMode = .arrangement
    @State private var bottomDockHeight: CGFloat = 248
    @State private var sidebarWidth: CGFloat = 248
    @State private var instrumentPanelHeight: CGFloat = 150
    @State private var isExporting: Bool = false
    @State private var alertMessage: String?

    public init(engine: StudioAudioEngine, workspaceMode: Binding<WorkspaceMode>) {
        self.engine = engine
        self._workspaceMode = workspaceMode
    }

    private func selectDockMode(_ next: StudioBottomDockMode) {
        if bottomDockMode == next && next != .arrangement {
            bottomDockMode = .arrangement
            bottomDockHeight = 248
            return
        }
        bottomDockMode = next
        switch next {
        case .arrangement: bottomDockHeight = 248
        case .mixer: bottomDockHeight = 312
        case .effects: bottomDockHeight = 216
        case .mixerAndEffects: bottomDockHeight = 420
        }
    }

    public var body: some View {
        HStack(spacing: 0) {
            WoodCheekView(width: 16, isLeft: true)

            VStack(spacing: 0) {
                topTransportBar

                GeometryReader { geo in
                    HStack(spacing: 4) {
                        // Left: Dynamic Track Sidebar (Classic Rack Bay)
                        StudioTrackListView(engine: engine)
                            .frame(width: sidebarWidth)
                            .studioRackPanel(screws: false, cornerRadius: 4)

                        // Vertical resize rail
                        verticalDivider(width: $sidebarWidth, min: 204, max: 340)

                        // Right 3-tier vertical rack stack: Instrument Panel + Shared Center Editor + Bottom Rack Dock
                        VStack(spacing: 4) {
                            StudioInstrumentPanel(engine: engine)
                                .frame(height: instrumentPanelHeight)
                                .studioRackPanel(screws: true, cornerRadius: 4)

                            horizontalDivider(height: $instrumentPanelHeight, min: 114, max: 215, invert: false)

                            // Large Center Editor (Piano Roll for Synths, Icon-Drum-Editor for Drums)
                            centerEditorHost
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .studioRackPanel(screws: false, cornerRadius: 4)

                            horizontalDivider(height: $bottomDockHeight, min: 160, max: max(260, geo.size.height * 0.62), invert: true)

                            // Bottom Rack Dock: Track Area | Main Mixer | Master-Effekte | Mixer + Effekte
                            bottomRackDock
                                .frame(height: min(bottomDockHeight, max(180, geo.size.height * 0.65)))
                        }
                    }
                    .padding(6)
                }
            }
            .background(StudioPalette.bgCanvas)

            WoodCheekView(width: 16, isLeft: false)
        }
        .background(StudioPalette.bgCanvas)
        .foregroundStyle(StudioPalette.textPrimary)
        .preferredColorScheme(.dark)
        .background(StudioKeyboardMonitor(engine: engine))
        .navigationTitle("Redbird Studio · \(engine.project.title)")
        .alert("Redbird Studio", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: - Bottom Rack Dock (Arrangement / Main Mixer / Master-Effekte / Mixer + Effekte)

    private var bottomRackDock: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(StudioBottomDockMode.allCases) { mode in
                    Button(mode.rawValue) {
                        selectDockMode(mode)
                    }
                    .buttonStyle(RackButtonStyle(selected: bottomDockMode == mode, tint: RackDesign.orange, compact: true, height: 21))
                }

                Spacer(minLength: 8)

                // Live FX Bus quick indicators in the dock strip
                let fx = engine.project.masterFX
                HStack(spacing: 5) {
                    Text("FX BUS:")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textMuted)
                    dockFXBadge("DIST", isOn: fx.distEnabled) { engine.updateMasterFX { $0.distEnabled.toggle() } }
                    dockFXBadge("PCF", isOn: fx.pcfEnabled) { engine.updateMasterFX { $0.pcfEnabled.toggle() } }
                    dockFXBadge("DELAY", isOn: fx.delayEnabled) { engine.updateMasterFX { $0.delayEnabled.toggle() } }
                    dockFXBadge("COMP", isOn: fx.compEnabled) { engine.updateMasterFX { $0.compEnabled.toggle() } }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RackDesign.chassisGradient)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black).frame(height: 1.2)
            }

            Group {
                switch bottomDockMode {
                case .arrangement:
                    StudioTrackAreaView(engine: engine)
                case .mixer:
                    StudioMainMixerView(engine: engine)
                case .effects:
                    StudioMasterFXView(engine: engine)
                case .mixerAndEffects:
                    StudioMixerDrawerView(engine: engine, mode: .mixerAndEffects)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.92), lineWidth: 1.2))
    }

    private func dockFXBadge(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                StudioHardwareLED(isOn: isOn, onColor: Color.green, size: 6)
                Text(title).font(.system(size: 8.5, weight: .bold, design: .monospaced))
            }
        }
        .buttonStyle(RackButtonStyle(selected: isOn, tint: RackDesign.amber, compact: true, height: 19))
    }

    // MARK: - Top Transport & Mode Bar (Identical Classic Rack Header Aesthetics)

    private var topTransportBar: some View {
        HStack(spacing: 10) {
            // Classic Redbird Emblem + Brand + Mode Switcher
            HStack(spacing: 8) {
                RedbirdEmblemView(size: 26, glow: true)
                HStack(spacing: 0) {
                    Text("RED").foregroundStyle(Color(white: 0.84))
                    Text("BIRD").foregroundStyle(RackDesign.orange)
                }
                .font(.system(size: 16, weight: .heavy, design: .rounded))

                Text("v2.0.3")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(RackDesign.amber)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(RackDesign.amber.opacity(0.35), lineWidth: 0.8))

                HStack(spacing: 3) {
                    Button("STUDIO") { workspaceMode = .studio }
                        .buttonStyle(RackButtonStyle(selected: workspaceMode == .studio, tint: RackDesign.orange, compact: true, height: 22))
                    Button("CLASSIC") { workspaceMode = .classic }
                        .buttonStyle(RackButtonStyle(selected: workspaceMode == .classic, tint: RackDesign.orange, compact: true, height: 22))
                }
                .help("Zwischen Studio Mode (DAW) und Classic Mode (ReBirth Rack) umschalten")
            }

            Rectangle().fill(Color.black.opacity(0.8)).frame(width: 1.5, height: 24)

            // Classic Hardware Transport Controls
            HStack(spacing: 4) {
                Button { engine.returnToZero() } label: {
                    Image(systemName: "backward.end.fill").font(.system(size: 10.5))
                }
                .buttonStyle(RackButtonStyle(compact: true, height: 24))
                .help("Zum Anfang springen")

                Button { engine.togglePlayback() } label: {
                    Image(systemName: engine.isPlaying ? "stop.fill" : "play.fill").font(.system(size: 11))
                }
                .buttonStyle(RackButtonStyle(selected: engine.isPlaying, tint: RackDesign.amber, compact: true, height: 24))
                .help("Wiedergabe starten / stoppen (Leertaste)")

                Button {
                    engine.isRecording.toggle()
                    if engine.isRecording && !engine.isPlaying { engine.startPlayback() }
                } label: {
                    HStack(spacing: 4) {
                        Circle().fill(engine.isRecording ? Color.black : RackDesign.red).frame(width: 7, height: 7)
                        Text("REC")
                    }
                }
                .buttonStyle(RackButtonStyle(selected: engine.isRecording, tint: RackDesign.red, compact: true, height: 24))
                .help("Freie Aufnahme auf scharfgeschaltete Spur (REC)")
            }

            // Recessed Classic LED Position & Tempo Display
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Text("POS")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textMuted)
                    StudioLEDWindow(text: formattedPosition(engine.playheadBeat), color: RackDesign.amber, fontSize: 12.5, width: 68, height: 22)
                }

                HStack(spacing: 4) {
                    Text("BPM")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioPalette.textMuted)
                    StudioLEDWindow(text: String(format: "%5.1f", engine.project.tempo), color: RackDesign.red, fontSize: 12.5, width: 52, height: 22)
                    Stepper("", value: Binding(
                        get: { engine.project.tempo },
                        set: { engine.setTempo($0) }
                    ), in: 20...240, step: 1)
                    .labelsHidden()
                    .controlSize(.mini)
                }

                StudioPillButton(title: "CLICK", active: engine.project.metronomeEnabled, tint: RackDesign.amber, compact: true) {
                    engine.toggleMetronome()
                }
                .help("Metronom umschalten")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RackDesign.darkChassisDeep)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.9), lineWidth: 1))

            // Undo / Redo
            HStack(spacing: 3) {
                Button { engine.undo() } label: {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 10))
                }
                .buttonStyle(RackButtonStyle(compact: true, height: 24))
                .disabled(!engine.canUndo)
                .opacity(engine.canUndo ? 1 : 0.42)
                .help("Rückgängig (⌘Z)")

                Button { engine.redo() } label: {
                    Image(systemName: "arrow.uturn.forward").font(.system(size: 10))
                }
                .buttonStyle(RackButtonStyle(compact: true, height: 24))
                .disabled(!engine.canRedo)
                .opacity(engine.canRedo ? 1 : 0.42)
                .help("Wiederholen (⇧⌘Z)")
            }

            Spacer(minLength: 4)

            if let msg = engine.statusMessage {
                Text(msg)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(RackDesign.amber)
                    .lineLimit(1)
            }

            // Segmented Hardware Stereo VU Mini Meter
            VStack(spacing: 2) {
                StudioLevelMeter(level: engine.masterPeakL, horizontal: true).frame(width: 74, height: 6)
                StudioLevelMeter(level: engine.masterPeakR, horizontal: true).frame(width: 74, height: 6)
            }

            // Project & Export Menu (Classic Rack Button Styling)
            Menu {
                Button("Neues Studio-Projekt") { engine.newProject() }
                Button("Studio-Projekt öffnen…") { openProjectPanel() }
                Button("Studio-Projekt speichern…") { saveProjectPanel() }
                Divider()
                Menu("Classic-Song importieren") {
                    ForEach(FactorySongPreset.allCases) { preset in
                        Button(preset.title) {
                            if let loaded = try? preset.load(), case let .native(doc) = loaded {
                                engine.importClassicSong(doc)
                            }
                        }
                    }
                    Divider()
                    Button("Classic .redbirdsong-Datei importieren…") { importClassicFilePanel() }
                }
                Divider()
                Button(isExporting ? "Exportiere WAV…" : "Als WAV exportieren…") { exportWAVPanel() }
                    .disabled(isExporting)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "folder")
                    Text("PROJEKT ▾")
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(white: 0.88))
                .padding(.horizontal, 8).frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 3.5)
                        .fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                )
                .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(Color.black, lineWidth: 1.1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            // Quick Mixer & Effects Hardware Toggles
            HStack(spacing: 4) {
                StudioPillButton(
                    title: "MIXER",
                    active: bottomDockMode == .mixer || bottomDockMode == .mixerAndEffects,
                    tint: RackDesign.orange,
                    compact: true
                ) {
                    selectDockMode(.mixer)
                }
                StudioPillButton(
                    title: "FX",
                    active: bottomDockMode == .effects || bottomDockMode == .mixerAndEffects,
                    tint: RackDesign.amber,
                    compact: true
                ) {
                    selectDockMode(.effects)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(RackDesign.chassisGradient)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Rectangle().fill(Color.black).frame(height: 1.5)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.8)
            }
        }
    }

    // MARK: - Center Shared Editor Host

    @ViewBuilder
    private var centerEditorHost: some View {
        if let track = engine.selectedTrack {
            switch track.instrument {
            case let .drums(kit):
                StudioDrumEditorView(engine: engine, track: track, kit: kit)
            case let .synth(config):
                StudioPianoRollView(engine: engine, track: track, synthConfig: config)
            }
        } else {
            VStack(spacing: 8) {
                Spacer()
                Text("Füge links eine Spur hinzu, um den Editor zu starten.")
                    .foregroundStyle(StudioPalette.textMuted)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(StudioPalette.bgDeep)
        }
    }

    // MARK: - Resizable Split Dividers

    private func verticalDivider(width: Binding<CGFloat>, min minW: CGFloat, max maxW: CGFloat) -> some View {
        Rectangle()
            .fill(StudioPalette.borderStrong)
            .frame(width: 4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        width.wrappedValue = Swift.max(minW, Swift.min(maxW, width.wrappedValue + g.translation.width))
                    }
            )
    }

    private func horizontalDivider(height: Binding<CGFloat>, min minH: CGFloat, max maxH: CGFloat, invert: Bool) -> some View {
        Rectangle()
            .fill(StudioPalette.borderStrong)
            .frame(height: 4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        let delta = invert ? -g.translation.height : g.translation.height
                        height.wrappedValue = Swift.max(minH, Swift.min(maxH, height.wrappedValue + delta))
                    }
            )
    }

    private func formattedPosition(_ beat: Double) -> String {
        let bpb = max(1, engine.project.beatsPerBar)
        let totalSixteenths = Int(max(0, beat * 4.0))
        let bar = totalSixteenths / (bpb * 4) + 1
        let beatInBar = (totalSixteenths / 4) % bpb + 1
        let sixteenth = (totalSixteenths % 4) + 1
        return String(format: "%03d.%d.%d", bar, beatInBar, sixteenth)
    }

    // MARK: - File Panels

    private func saveProjectPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(engine.project.title).redbirdstudio"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do { try engine.saveProject(to: url) }
            catch { alertMessage = error.localizedDescription }
        }
    }

    private func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do { try engine.openProject(from: url) }
            catch { alertMessage = error.localizedDescription }
        }
    }

    private func importClassicFilePanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let classic = try RackDocumentCodec.decodeSong(data)
                engine.importClassicSong(classic)
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    private func exportWAVPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(engine.project.title).wav"
        panel.allowedContentTypes = [.wav]
        if panel.runModal() == .OK, let url = panel.url {
            isExporting = true
            Task {
                do {
                    try await engine.exportWAV(to: url, tailSeconds: 2.0)
                    engine.statusMessage = "WAV exportiert: \(url.lastPathComponent)"
                } catch {
                    alertMessage = error.localizedDescription
                }
                isExporting = false
            }
        }
    }
}

/// Captures macOS keyboard input in Studio Mode for Transport (Space), Undo/Redo,
/// and live musical computer-keyboard playing & recording (German layout A..Ä / W..P).
private struct StudioKeyboardMonitor: NSViewRepresentable {
    let engine: StudioAudioEngine

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(engine: engine)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.engine = engine
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.uninstall()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        weak var engine: StudioAudioEngine?
        private var keyDownMonitor: Any?
        private var keyUpMonitor: Any?
        private var activeKeys: [UInt16: UInt8] = [:]

        // Standard German keyboard musical mapping matching Classic Redbird (C..F+)
        private static let keyToSemitone: [String: Int] = [
            "a": 0, "w": 1, "s": 2, "e": 3, "d": 4, "f": 5, "t": 6,
            "g": 7, "z": 8, "h": 9, "u": 10, "j": 11, "k": 12,
            "o": 13, "l": 14, "p": 15, "ö": 16, "ä": 17
        ]

        func install(engine: StudioAudioEngine) {
            self.engine = engine
            guard keyDownMonitor == nil else { return }
            keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let engine = self.engine else { return event }
                // Do not steal keystrokes while editing text fields
                if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                    return event
                }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "z" {
                    Task { @MainActor in engine.undo() }
                    return nil
                }
                if mods == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "z" {
                    Task { @MainActor in engine.redo() }
                    return nil
                }
                if event.keyCode == 49 && mods.isEmpty { // Space
                    if !event.isARepeat {
                        Task { @MainActor in engine.togglePlayback() }
                    }
                    return nil
                }
                if mods.isEmpty, !event.isARepeat,
                   let chars = event.charactersIgnoringModifiers?.lowercased(),
                   let semi = Self.keyToSemitone[chars] {
                    Task { @MainActor in
                        let octOffset: Int = {
                            if let track = engine.selectedTrack, case let .synth(cfg) = track.instrument {
                                return cfg.octaveOffset
                            }
                            return 0
                        }()
                        let midi = UInt8(max(0, min(127, 48 + octOffset * 12 + semi)))
                        self.activeKeys[event.keyCode] = midi
                        engine.liveNoteOn(midiNote: midi, velocity: 0.88, accent: false)
                    }
                    return nil
                }
                return event
            }

            keyUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { [weak self] event in
                guard let self, let engine = self.engine,
                      let midi = self.activeKeys.removeValue(forKey: event.keyCode) else { return event }
                Task { @MainActor in
                    engine.liveNoteOff(midiNote: midi)
                }
                return nil
            }
        }

        func uninstall() {
            if let m = keyDownMonitor { NSEvent.removeMonitor(m); keyDownMonitor = nil }
            if let m = keyUpMonitor { NSEvent.removeMonitor(m); keyUpMonitor = nil }
        }

        deinit {
            uninstall()
        }
    }
}

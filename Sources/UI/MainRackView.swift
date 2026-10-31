import RedbirdCore
import SwiftUI
import AppKit

@MainActor public struct MainRackView: View {
    @StateObject private var audioEngine = AudioEngine(backend: .cxxDirect, settings: .shared)
    @State private var lastSourceRequestID: UInt64?
    @State private var drumEditorTarget: Int? = 2
    @State private var showAudioError = false
    @State private var canvasHeight: CGFloat = 1140
    @State private var isFullScreen = false
    @State private var hasRestoredProject = false
    @AppStorage("rackReferenceZoomMode") private var zoomMode: String = "fit"
    public init() {}
    public var body: some View {
        GeometryReader { geometry in
            let scale = RackDesignLayout.effectiveScale(mode: zoomMode, available: geometry.size, contentHeight: canvasHeight)
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    designCanvas.id("rackTop").frame(width: RackDesignLayout.width)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: RackDesignLayout.width * scale, height: canvasHeight * scale, alignment: .topLeading)
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .top)
                }.background(Color(white: 0.05))
                    .scrollIndicators(.automatic)
                    .onAppear { DispatchQueue.main.async { proxy.scrollTo("rackTop", anchor: .top) } }
                    .onReceive(audioEngine.songState.$sourceEditorRequest.compactMap { $0 }) { request in
                        guard lastSourceRequestID != request.requestID else { return }
                        lastSourceRequestID = request.requestID
                        if request.unit >= 2 { drumEditorTarget = request.unit }
                        // Allow the requested editor and the measured rack height to lay out first.
                        DispatchQueue.main.async {
                            DispatchQueue.main.async {
                                guard audioEngine.songState.sourceEditorRequest?.requestID == request.requestID else { return }
                                proxy.scrollTo(request.anchorID, anchor: .top)
                            }
                        }
                    }
            }
            .background(RackWindowHost(rackSize: CGSize(width: RackDesignLayout.width, height: 1140 + RackMixerPanel.collapsedHeight), zoomMode: zoomMode, isFullScreen: $isFullScreen))
        }
        .environmentObject(MIDIManager.shared.rackLearn)
        .environment(\.computerKeyboardAvailable,true)
        .background(ComputerKeyboardInput(engine:audioEngine,store:.shared,manager:.shared))
        .background(RackMIDILearnShortcuts(learn: MIDIManager.shared.rackLearn))
        .navigationTitle(audioEngine.documentTitle + (KitReviewStore.isReviewBuild ? " · Klangset-Test" : ""))
        .focusedSceneValue(\.audioTransport, audioEngine).preferredColorScheme(.dark)
        .onAppear {
            showAudioError = audioEngine.preparationError != nil
            if !hasRestoredProject {
                hasRestoredProject = true
                audioEngine.restoreLastProjectIfAvailable()
            }
        }
        .onChange(of: audioEngine.preparationError) { showAudioError = $0 != nil }
        .alert("Audio konnte nicht vorbereitet werden", isPresented: $showAudioError) { Button("OK", role: .cancel) {} } message: { Text(audioEngine.preparationError ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            audioEngine.autoSaveCurrentSession()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            audioEngine.autoSaveCurrentSession()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            audioEngine.autoSaveCurrentSession()
        }
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { _ in
            audioEngine.autoSaveCurrentSession()
        }
    }
    private var designCanvas: some View {
        VStack(spacing: 0) {
            RackReferenceHeader(engine: audioEngine, zoomMode: $zoomMode).zIndex(10)
            SongArrangementPanel(engine: audioEngine)
            SongAutomationPanel(state: audioEngine.automationState)
            RackMixerPanel(engine:audioEngine)
            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 4) {
                    RackSynthPanel(engine: audioEngine, state: audioEngine.synth1State, playback: audioEngine.playbackIndicators[0], initiallyExpanded: true)
                    RackSynthPanel(engine: audioEngine, state: audioEngine.synth2State, playback: audioEngine.playbackIndicators[1])
                    HStack(spacing: 6) {
                        Rack808Panel(engine: audioEngine, editorTarget: $drumEditorTarget).frame(width: 672)
                        Rack909Panel(engine: audioEngine, editorTarget: $drumEditorTarget).frame(width: 554)
                    }
                    if let target = drumEditorTarget {
                        Group {
                            if target == 2 {
                                DrumGridEditor(state808: audioEngine.tr808State, playback: audioEngine.playbackIndicators[2], audition: { audioEngine.controller.liveNoteOn(unit: 2, note: $0, velocity: 0.8) }, columnWidth: 72, target: $drumEditorTarget)
                            } else {
                                DrumGridEditor(state909: audioEngine.tr909State, playback: audioEngine.playbackIndicators[3], audition: { audioEngine.controller.liveNoteOn(unit: 3, note: $0, velocity: 0.8) }, columnWidth: 72, target: $drumEditorTarget)
                            }
                        }.id(SongSourceEditorRequest.anchorID(for: target)).modifier(RackPanelSurface())
                    }
                }.frame(width: RackDesignLayout.instrumentsWidth)

                RackEffectsHost(engine: audioEngine)
            }.padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 8)
                .background {
                    HStack(spacing: 0) {
                        WoodCheekView(width: 20, isLeft: true)
                        Color(white: 0.045)
                        WoodCheekView(width: 20, isLeft: false)
                    }.allowsHitTesting(false)
                }
        }.fixedSize(horizontal: false, vertical: true)
            .background(GeometryReader { content in Color.clear.preference(key: RackHeightPreference.self, value: content.size.height) })
            .onPreferenceChange(RackHeightPreference.self) { if abs(canvasHeight - $0) > 0.5 { canvasHeight = $0 } }
    }
}
private struct RackHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

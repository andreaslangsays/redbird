import RedbirdCore
import SwiftUI
import AppKit

@MainActor public struct MainRackView: View {
    @StateObject private var audioEngine = AudioEngine(backend: .cxxDirect, settings: .shared)
    @State private var lastSourceRequestID: UInt64?
    @State private var showAudioError = false
    @State private var leftColumnHeight: CGFloat = 824
    @State private var rightColumnHeight: CGFloat = 958
    @State private var isFullScreen = false
    @State private var hasRestoredProject = false
    @AppStorage("rackReferenceZoomMode") private var zoomMode: String = "fit"
    @AppStorage("rackTwoColumnLayout") private var twoColumnLayout: Bool = true
    public init() {}
    private var activeCanvasWidth: CGFloat {
        RackDesignLayout.canvasWidth(twoColumns: twoColumnLayout)
    }
    private var canvasHeight: CGFloat {
        if twoColumnLayout {
            return RackDesignLayout.twoColumnHeaderHeight + max(leftColumnHeight, rightColumnHeight)
        } else {
            return RackDesignLayout.headerHeight + leftColumnHeight + rightColumnHeight
        }
    }
    public var body: some View {
        GeometryReader { geometry in
            let scale = RackDesignLayout.effectiveScale(
                mode: zoomMode,
                available: geometry.size,
                contentHeight: canvasHeight,
                contentWidth: activeCanvasWidth,
                isFullScreen: isFullScreen,
                twoColumns: twoColumnLayout
            )
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    designCanvas.id("rackTop")
                        .fixedSize()
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: activeCanvasWidth * scale, height: canvasHeight * scale, alignment: .topLeading)
                        .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .top)
                }.background(Color(white: 0.05))
                    .scrollIndicators(.automatic)
                    .onAppear { DispatchQueue.main.async { proxy.scrollTo("rackTop", anchor: .top) } }
                    .onReceive(audioEngine.songState.$sourceEditorRequest.compactMap { $0 }) { request in
                        guard lastSourceRequestID != request.requestID else { return }
                        lastSourceRequestID = request.requestID
                        // Allow the requested editor and the measured rack height to lay out first.
                        DispatchQueue.main.async {
                            DispatchQueue.main.async {
                                guard audioEngine.songState.sourceEditorRequest?.requestID == request.requestID else { return }
                                proxy.scrollTo(request.anchorID, anchor: .top)
                            }
                        }
                    }
            }
            .background(
                RackWindowHost(
                    rackSize: CGSize(
                        width: activeCanvasWidth,
                        height: twoColumnLayout ? 1004 : (920 + RackMixerPanel.collapsedHeight)
                    ),
                    zoomMode: zoomMode,
                    isFullScreen: $isFullScreen
                )
            )
        }
        .environmentObject(MIDIManager.shared.rackLearn)
        .environment(\.computerKeyboardAvailable,true)
        .background(ComputerKeyboardInput(engine:audioEngine,store:.shared,manager:.shared))
        .background(RackMIDILearnShortcuts(learn: MIDIManager.shared.rackLearn))
        .navigationTitle(audioEngine.documentTitle + (KitReviewStore.isReviewBuild ? " · Klangset-Test" : ""))
        .focusedSceneValue(\.audioTransport, audioEngine).preferredColorScheme(.dark)
        .onAppear {
            if UserDefaults.standard.object(forKey: "rackTwoColumnDefaultsApplied") == nil {
                UserDefaults.standard.set(true, forKey: "rackTwoColumnDefaultsApplied")
                UserDefaults.standard.set(true, forKey: "rackSongExpanded")
                UserDefaults.standard.set(true, forKey: "rackSongAutomationExpanded")
                UserDefaults.standard.set(true, forKey: "rackMixerExpanded")
            }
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
        VStack(alignment: .leading, spacing: 0) {
            RackReferenceHeader(engine: audioEngine, zoomMode: $zoomMode, twoColumns: $twoColumnLayout).zIndex(10)
            RackColumnsLayout(twoColumns: twoColumnLayout) {
                RackLeftColumnHost(engine: audioEngine).equatable()
                RackRightColumnHost(engine: audioEngine).equatable()
            }
        }
        .transaction { $0.animation = nil }
        .onPreferenceChange(RackLeftHeightPreference.self) { if abs(leftColumnHeight - $0) > 1.0 { leftColumnHeight = $0 } }
        .onPreferenceChange(RackRightHeightPreference.self) { if abs(rightColumnHeight - $0) > 1.0 { rightColumnHeight = $0 } }
    }
}

struct RackColumnsLayout: Layout {
    let twoColumns: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let childProposal = ProposedViewSize(width: RackDesignLayout.width, height: nil)
        guard subviews.count >= 2 else {
            return subviews.first?.sizeThatFits(childProposal) ?? .zero
        }
        let s0 = subviews[0].sizeThatFits(childProposal)
        let s1 = subviews[1].sizeThatFits(childProposal)
        if twoColumns {
            return CGSize(
                width: RackDesignLayout.width * 2 + RackDesignLayout.columnSpacing,
                height: max(s0.height, s1.height)
            )
        } else {
            return CGSize(
                width: RackDesignLayout.width,
                height: s0.height + s1.height
            )
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let childProposal = ProposedViewSize(width: RackDesignLayout.width, height: nil)
        guard subviews.count >= 2 else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: childProposal)
            return
        }
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: childProposal)
        if twoColumns {
            let rightOrigin = CGPoint(x: bounds.minX + RackDesignLayout.width + RackDesignLayout.columnSpacing, y: bounds.minY)
            subviews[1].place(at: rightOrigin, anchor: .topLeading, proposal: childProposal)
        } else {
            let s0 = subviews[0].sizeThatFits(childProposal)
            let bottomOrigin = CGPoint(x: bounds.minX, y: bounds.minY + s0.height)
            subviews[1].place(at: bottomOrigin, anchor: .topLeading, proposal: childProposal)
        }
    }
}

@MainActor struct RackLeftColumnHost: View, Equatable {
    let engine: AudioEngine
    nonisolated static func == (lhs: RackLeftColumnHost, rhs: RackLeftColumnHost) -> Bool {
        lhs.engine === rhs.engine
    }
    var body: some View {
        VStack(spacing: 0) {
            SongArrangementPanel(engine: engine)
            SongAutomationPanel(state: engine.automationState)
            RackMixerPanel(engine: engine)
        }
        .frame(width: RackDesignLayout.width)
        .background(GeometryReader { g in Color.clear.preference(key: RackLeftHeightPreference.self, value: g.size.height) })
    }
}

@MainActor struct RackRightColumnHost: View, Equatable {
    let engine: AudioEngine

    nonisolated static func == (lhs: RackRightColumnHost, rhs: RackRightColumnHost) -> Bool {
        lhs.engine === rhs.engine
    }

    var body: some View {
        RackRightColumnContent(engine: engine)
            .background(GeometryReader { g in Color.clear.preference(key: RackRightHeightPreference.self, value: g.size.height) })
    }
}

@MainActor private struct RackRightColumnContent: View {
    let engine: AudioEngine
    @State private var drumEditorTarget: Int? = 2
    @State private var lastSourceRequestID: UInt64?

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(spacing: 3) {
                RackSynthPanel(engine: engine, state: engine.synth1State, playback: engine.playbackIndicators[0], initiallyExpanded: true)
                RackSynthPanel(engine: engine, state: engine.synth2State, playback: engine.playbackIndicators[1])
                HStack(spacing: 6) {
                    Rack808Panel(engine: engine, editorTarget: $drumEditorTarget).frame(width: 672)
                    Rack909Panel(engine: engine, editorTarget: $drumEditorTarget).frame(width: 554)
                }
                if let target = drumEditorTarget {
                    DrumGridEditor(
                        state808: target == 2 ? engine.tr808State : nil,
                        state909: target == 2 ? nil : engine.tr909State,
                        playback: engine.playbackIndicators[target == 2 ? 2 : 3],
                        audition: { engine.controller.liveNoteOn(unit: target == 2 ? 2 : 3, note: $0, velocity: 0.8) },
                        columnWidth: 72,
                        target: $drumEditorTarget,
                        extraObserved808: engine.tr808State,
                        extraObserved909: engine.tr909State
                    )
                    .id(SongSourceEditorRequest.anchorID(for: target))
                    .modifier(RackPanelSurface())
                }
            }.frame(width: RackDesignLayout.instrumentsWidth)

            RackEffectsHost(engine: engine)
        }.padding(.horizontal, 24).padding(.vertical, 3)
            .frame(width: RackDesignLayout.width)
            .background {
                HStack(spacing: 0) {
                    WoodCheekView(width: 20, isLeft: true)
                    Color(white: 0.045)
                    WoodCheekView(width: 20, isLeft: false)
                }.allowsHitTesting(false)
            }
            .onReceive(engine.songState.$sourceEditorRequest.compactMap { $0 }) { request in
                guard lastSourceRequestID != request.requestID else { return }
                lastSourceRequestID = request.requestID
                if request.unit >= 2 { drumEditorTarget = request.unit }
            }
    }
}
struct RackLeftHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct RackRightHeightPreference: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

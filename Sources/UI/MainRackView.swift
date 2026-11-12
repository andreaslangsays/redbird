import RedbirdCore
import SwiftUI
import AppKit

@MainActor public struct MainRackView: View {
    @StateObject private var audioEngine = AudioEngine(backend: .cxxDirect, settings: .shared)
    @State private var lastSourceRequestID: UInt64?
    @State private var showAudioError = false
    @State private var leftColumnHeight: CGFloat = 958
    @State private var rightColumnHeight: CGFloat = 824
    @State private var isFullScreen = false
    @State private var hasRestoredProject = false
    @AppStorage("rackReferenceZoomMode") private var zoomMode: String = "fit"
    @AppStorage("rackColumnLayoutMode") private var columnLayoutMode: String = "auto"
    public init() {}

    private func resolveTwoColumns(for width: CGFloat) -> Bool {
        switch columnLayoutMode {
        case "two": return true
        case "one": return false
        default: return width >= 1600
        }
    }

    public var body: some View {
        GeometryReader { geometry in
            let isTwoColumns = resolveTwoColumns(for: geometry.size.width)
            let activeCanvasWidth = RackDesignLayout.canvasWidth(twoColumns: isTwoColumns)
            let contentColumnsHeight = isTwoColumns
                ? max(leftColumnHeight, rightColumnHeight)
                : (leftColumnHeight + rightColumnHeight)
            let headerH = isTwoColumns ? RackDesignLayout.twoColumnHeaderHeight : RackDesignLayout.headerHeight
            let baseCanvasHeight = headerH + contentColumnsHeight
            let scale = RackDesignLayout.effectiveScale(
                mode: zoomMode,
                available: geometry.size,
                contentHeight: baseCanvasHeight,
                contentWidth: activeCanvasWidth,
                isFullScreen: isFullScreen,
                twoColumns: isTwoColumns
            )
            let availableUnscaledHeight = geometry.size.height / max(0.01, scale)
            let effectiveCanvasHeight = max(baseCanvasHeight, availableUnscaledHeight)

            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        rackChassisBackground(twoColumns: isTwoColumns, headerHeight: headerH, minHeight: effectiveCanvasHeight - headerH)
                        designCanvas(isTwoColumns: isTwoColumns, activeWidth: activeCanvasWidth)
                    }
                    .id("rackTop")
                    .fixedSize()
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: activeCanvasWidth * scale, height: effectiveCanvasHeight * scale, alignment: .topLeading)
                    .frame(minWidth: geometry.size.width, minHeight: geometry.size.height, alignment: .top)
                }
                .background(Color(white: 0.045))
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
                        height: isTwoColumns ? 1004 : (920 + RackMixerPanel.collapsedHeight)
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
        .sheet(isPresented: $audioEngine.showsAudioExport) { AudioExportPanel(engine: audioEngine) }
        .sheet(isPresented: $audioEngine.showsDrumKitEditor) { DrumKitEditor(engine: audioEngine) }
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

    @ViewBuilder
    private func rackChassisBackground(twoColumns: Bool, headerHeight: CGFloat, minHeight: CGFloat) -> some View {
        if twoColumns {
            HStack(spacing: RackDesignLayout.columnSpacing) {
                rackColumnChassis(height: minHeight)
                rackColumnChassis(height: minHeight)
            }
            .offset(y: headerHeight)
            .allowsHitTesting(false)
        } else {
            rackColumnChassis(height: minHeight)
                .offset(y: headerHeight)
                .allowsHitTesting(false)
        }
    }

    private func rackColumnChassis(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            WoodCheekView(width: 20, isLeft: true)
            RackBayChassisBackground()
            WoodCheekView(width: 20, isLeft: false)
        }
        .frame(width: RackDesignLayout.width, height: height)
    }

    private func designCanvas(isTwoColumns: Bool, activeWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RackReferenceHeader(
                engine: audioEngine,
                zoomMode: $zoomMode,
                layoutMode: $columnLayoutMode,
                isTwoColumnsOverride: isTwoColumns
            ).zIndex(10)
            RackColumnsLayout(twoColumns: isTwoColumns) {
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
        RackInstrumentsColumn(engine: engine)
            .background(GeometryReader { g in Color.clear.preference(key: RackLeftHeightPreference.self, value: g.size.height) })
    }
}

@MainActor struct RackRightColumnHost: View, Equatable {
    let engine: AudioEngine

    nonisolated static func == (lhs: RackRightColumnHost, rhs: RackRightColumnHost) -> Bool {
        lhs.engine === rhs.engine
    }

    var body: some View {
        VStack(spacing: 0) {
            SongArrangementPanel(engine: engine)
            SongAutomationPanel(state: engine.automationState)
            RackMixerPanel(engine: engine)
            RackHorizontalEffectsBar(engine: engine)
        }
        .frame(width: RackDesignLayout.width)
        .background(GeometryReader { g in Color.clear.preference(key: RackRightHeightPreference.self, value: g.size.height) })
    }
}

@MainActor private struct RackInstrumentsColumn: View {
    let engine: AudioEngine
    @ObservedObject private var songState: SongState
    @State private var lastSourceRequestID: UInt64?

    init(engine: AudioEngine) {
        self.engine = engine
        self.songState = engine.songState
    }

    var body: some View {
        VStack(spacing: 3) {
            RackSynthPanel(engine: engine, state: engine.synth1State, playback: engine.playbackIndicators[0], initiallyExpanded: true)
            RackSynthPanel(engine: engine, state: engine.synth2State, playback: engine.playbackIndicators[1])
            HStack(spacing: 6) {
                Rack808Panel(engine: engine, editorTarget: $songState.activeDrumEditorUnit).frame(width: 672)
                Rack909Panel(engine: engine, editorTarget: $songState.activeDrumEditorUnit).frame(width: 554)
            }
            if let target = songState.activeDrumEditorUnit {
                DrumGridEditor(
                    state808: target == 2 ? engine.tr808State : nil,
                    state909: target == 2 ? nil : engine.tr909State,
                    playback: engine.playbackIndicators[target == 2 ? 2 : 3],
                    audition: { engine.controller.liveNoteOn(unit: target == 2 ? 2 : 3, note: $0, velocity: 0.8) },
                    columnWidth: 72,
                    target: $songState.activeDrumEditorUnit,
                    extraObserved808: engine.tr808State,
                    extraObserved909: engine.tr909State
                )
                .id(SongSourceEditorRequest.anchorID(for: target))
                .modifier(RackPanelSurface())
            } else {
                RackCollapsedDrumRail(activeUnit: $songState.activeDrumEditorUnit)
            }
        }
        .frame(width: RackDesignLayout.instrumentsWidth)
        .padding(.horizontal, 24)
        .padding(.vertical, 3)
        .frame(width: RackDesignLayout.width)
        .onReceive(songState.$sourceEditorRequest.compactMap { $0 }) { request in
            guard lastSourceRequestID != request.requestID else { return }
            lastSourceRequestID = request.requestID
            if request.unit >= 2 { songState.activeDrumEditorUnit = request.unit }
        }
    }
}

struct RackBayChassisBackground: View {
    var body: some View {
        ZStack(alignment: .leading) {
            RackDesign.chassisGradient

            // Rack ear mounting rails on left and right
            HStack(spacing: 0) {
                rackRailStrip(isLeft: true)
                Spacer(minLength: 0)
                rackRailStrip(isLeft: false)
            }

            // Subtle horizontal 1U rack separator grooves
            Canvas { context, size in
                let step: CGFloat = 44
                var y: CGFloat = step
                var path = Path()
                while y < size.height {
                    path.move(to: CGPoint(x: 20, y: y))
                    path.addLine(to: CGPoint(x: size.width - 20, y: y))
                    y += step
                }
                context.stroke(path, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
            }
        }
    }

    private func rackRailStrip(isLeft: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.16), Color(white: 0.10), Color(white: 0.08)],
                startPoint: isLeft ? .leading : .trailing,
                endPoint: isLeft ? .trailing : .leading
            )
            // Screw holes spaced every 44 pt
            Canvas { context, size in
                let step: CGFloat = 44
                var y: CGFloat = 22
                while y < size.height {
                    let rect = CGRect(x: 7, y: y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(white: 0.04)))
                    context.stroke(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.9)), lineWidth: 0.8)
                    context.stroke(Path(ellipseIn: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(Color.white.opacity(0.12)), lineWidth: 0.5)
                    y += step
                }
            }
        }
        .frame(width: 20)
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

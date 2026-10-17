import AppKit
import SwiftUI
import RedbirdCore
import RedbirdNativeEngine

/// Scope frames and display invalidations remain entirely inside this native view.
@MainActor final class NativeSynthScopeView: NSView {
    private var source: RenderKernel?
    private var unit = 0
    private var enabled = false
    private var frameStorage = RedbirdScopeFrame()
    private var generation: UInt64?
    private var envelope: NSBezierPath?
    private var waveform: NSBezierPath?
    private var timer: Timer?
    private var notifications: [NSObjectProtocol] = []
    private var lastReadTime: TimeInterval = -.infinity
    private(set) var captureActive = false
    private(set) var displayRevision = 0
    private(set) var readCount = 0
    private(set) var timerCreationCount = 0
    func isConfigured(to source: RenderKernel) -> Bool { self.source === source }
    var hasEnvelope: Bool { envelope != nil }
    var hasTimer: Bool { timer != nil }
    override var isOpaque: Bool { true }

    func configure(source: RenderKernel, unit: Int, enabled: Bool) {
        precondition((0..<2).contains(unit))
        if self.source !== source || self.unit != unit {
            self.source?.setScopeEnabled(unit: self.unit, enabled: false)
            self.source = source; self.unit = unit
            captureActive = false; generation = nil; lastReadTime = -.infinity
            clearDisplay()
        }
        self.enabled = enabled
        if timer == nil {
            timerCreationCount += 1
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll(at: ProcessInfo.processInfo.systemUptime) }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        synchronizeVisibility()
    }
    func disconnect() {
        source?.setScopeEnabled(unit: unit, enabled: false)
        source = nil; captureActive = false
        timer?.invalidate(); timer = nil
        removeNotifications()
        clearDisplay()
    }
    deinit {
        timer?.invalidate()
        source?.setScopeEnabled(unit: unit, enabled: false)
        for token in notifications { NotificationCenter.default.removeObserver(token) }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeNotifications()
        if let window {
            for name in [NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didChangeOcclusionStateNotification] {
                notifications.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.synchronizeVisibility() }
                })
            }
        }
        synchronizeVisibility()
    }
    override func viewDidHide() { super.viewDidHide(); synchronizeVisibility() }
    override func viewDidUnhide() { super.viewDidUnhide(); synchronizeVisibility() }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // Paths use normalized coordinates and are transformed only while drawing.
        needsDisplay = true
        synchronizeVisibility()
    }
    private func removeNotifications() {
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        notifications.removeAll()
    }
    private func synchronizeVisibility() {
        let visible = window.map { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) } ?? false
        // AppKit can report a nonempty visibleRect for an unclipped child
        // outside its window. Intersect with the actual content viewport too.
        let inWindow = window?.contentView.map { content in
            !content.bounds.intersection(convert(bounds, to: content)).isEmpty
        } ?? false
        let active = enabled && source != nil && visible && inWindow && !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
        guard active != captureActive else { return }
        captureActive = active
        source?.setScopeEnabled(unit: unit, enabled: active)
        if !active { clearDisplay() }
    }
    func poll(at now: TimeInterval) {
        synchronizeVisibility()
        guard captureActive, let source, now - lastReadTime >= 0.05 else { return }
        lastReadTime = now; readCount += 1
        let copied = source.copyScope(unit: unit, into: &frameStorage)
        if generation != frameStorage.generation {
            generation = frameStorage.generation
            clearDisplay()
        }
        guard copied, frameStorage.bucketCount > 0 else { return }
        let count = min(256, Int(frameStorage.bucketCount))
        let path = NSBezierPath()
        let trace = NSBezierPath()
        withUnsafeBytes(of: &frameStorage) { bytes in
            let low = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.minimum)!).assumingMemoryBound(to: Float.self)
            let high = bytes.baseAddress!.advanced(by: MemoryLayout<RedbirdScopeFrame>.offset(of: \.maximum)!).assumingMemoryBound(to: Float.self)
            for i in 0..<count {
                let x = CGFloat(i) / CGFloat(max(1, count - 1))
                let bottom = CGFloat(max(-1, min(1, low[i] * 2)))
                let top = CGFloat(max(-1, min(1, high[i] * 2)))
                path.move(to: NSPoint(x: x, y: bottom))
                path.line(to: NSPoint(x: x, y: top))
                let midpoint = NSPoint(x: x, y: CGFloat(max(-1, min(1, (low[i] + high[i])))))
                if i == 0 { trace.move(to: midpoint) } else { trace.line(to: midpoint) }
            }
        }
        envelope = path; waveform = trace; displayRevision += 1; needsDisplay = true
    }
    private func clearDisplay() {
        envelope = nil; waveform = nil; displayRevision += 1; needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.035, alpha: 1).setFill(); bounds.fill()
        let zero = NSBezierPath()
        zero.move(to: NSPoint(x: 0,y: bounds.midY)); zero.line(to: NSPoint(x: bounds.width,y: bounds.midY))
        NSColor(calibratedWhite: 0.3, alpha: 1).setStroke(); zero.lineWidth = 1; zero.stroke()
        guard let envelope else { return }
        let transform = AffineTransform(m11: bounds.width, m12: 0, m21: 0, m22: bounds.height * 0.45, tX: 0, tY: bounds.midY)
        NSColor(calibratedRed: 0.42, green: 0.9, blue: 0.76, alpha: 1).setStroke()
        // Transform geometry before stroking so horizontal and vertical parts
        // both retain a visible one-point width at every scope aspect ratio.
        for path in [envelope, waveform].compactMap({ $0 }) {
            let drawing = path.copy() as! NSBezierPath
            drawing.transform(using: transform)
            drawing.lineWidth = 1
            drawing.stroke()
        }
    }
}

/// Observe host lifecycle changes at the small display boundary. A panel with
/// unchanged instrument/presentation inputs may otherwise skip its body after
/// a kernel replacement, retaining the stopped source in its representable.
@MainActor struct ObservedSynthScope: View {
    @ObservedObject var engine: AudioEngine
    let unit: Int
    let enabled: Bool
    var body: some View {
        NativeSynthScope(source: engine.synthScopeSource, unit: unit, enabled: enabled)
    }
}

@MainActor struct NativeSynthScope: NSViewRepresentable {
    let source: RenderKernel
    let unit: Int
    let enabled: Bool
    func makeNSView(context: Context) -> NativeSynthScopeView { NativeSynthScopeView() }
    func updateNSView(_ view: NativeSynthScopeView, context: Context) { view.configure(source: source, unit: unit, enabled: enabled) }
    static func dismantleNSView(_ view: NativeSynthScopeView, coordinator: ()) { view.disconnect() }
}

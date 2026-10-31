import SwiftUI
import AppKit

enum NativeControlKind: Equatable { case knob, fader(height: Double) }
struct NativeControlTracking {
    let kind: NativeControlKind
    var defaultValue: Float = 0.8
    private(set) var value: Float = 0, isTracking=false
    private var startValue: Float = 0, startY: Double = 0
    mutating func begin(current: Float,y: Double,reset: Bool,fine: Bool) -> Float {
        isTracking=true;startY=y
        if reset { value=defaultValue }
        else if case let .fader(height)=kind, !fine { value=FaderInteraction.startValue(current:current,at:y,height:height) }
        else { value=current }
        startValue=value
        return value
    }
    mutating func move(y: Double,fine: Bool) -> Float {
        guard isTracking else { return value }
        switch kind {
        case .knob:value=max(0,min(1,startValue-Float(y-startY)*(fine ? 0.0015 : 0.007)))
        case let .fader(height):value=FaderInteraction.drag(start:startValue,translation:y-startY,height:height,fine:fine)
        }
        return value
    }
    mutating func end() { isTracking=false }
}

/// Direct continuous control input without creating 125+ AppKit NSView bridges in the rack.
@MainActor struct NativeControlSurface: View {
    @Environment(\.isEnabled) private var isEnabled
    let kind: NativeControlKind
    let logicalHeight: CGFloat
    @Binding var value: Float
    let defaultValue: Float
    var onValueChanged: ((Float)->Void)? = nil
    let onTrackingChanged: (Bool)->Void
    var onHoverChanged: ((Bool)->Void)? = nil
    @State private var tracking = NativeControlTracking(kind: .knob)

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        let flags = NSEvent.modifierFlags
                        let fine = flags.contains(.shift)
                        let y = Double(gesture.location.y)
                        let next: Float
                        if !tracking.isTracking {
                            var newTracking = NativeControlTracking(kind: kind, defaultValue: defaultValue)
                            let clickCount = NSApp.currentEvent?.clickCount ?? 1
                            let reset = clickCount >= 2 || flags.contains(.option)
                            next = newTracking.begin(current: value, y: y, reset: reset, fine: fine)
                            tracking = newTracking
                            onTrackingChanged(true)
                        } else {
                            var updated = tracking
                            next = updated.move(y: y, fine: fine)
                            tracking = updated
                        }
                        if value != next {
                            value = next
                            onValueChanged?(next)
                        }
                    }
                    .onEnded { _ in
                        if tracking.isTracking {
                            var updated = tracking
                            updated.end()
                            tracking = updated
                            onTrackingChanged(false)
                        }
                    }
            )
    }
}

/// A step action is committed on mouse-down. The enclosing SwiftUI Button retains keyboard/AX semantics.
@MainActor struct NativePressSurface: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let action: ()->Void
    let onPressedChanged: (Bool)->Void
    func makeNSView(context: Context) -> NativePressView { NativePressView() }
    func updateNSView(_ view: NativePressView,context: Context) { view.inputEnabled=isEnabled;view.action=action;view.onPressedChanged=onPressedChanged }
}
@MainActor final class NativePressView: NSView {
    var inputEnabled=true
    var action: (() -> Void)?, onPressedChanged: ((Bool)->Void)?
    override init(frame frameRect: NSRect) { super.init(frame:frameRect);setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { guard inputEnabled else { return };onPressedChanged?(true);action?() }
    override func mouseUp(with event: NSEvent) { onPressedChanged?(false) }
}

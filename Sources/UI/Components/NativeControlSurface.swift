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

/// Direct AppKit input. No drag recognizer or double-tap arbitration in the continuous-control path.
@MainActor struct NativeControlSurface: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    let kind: NativeControlKind
    let logicalHeight: CGFloat
    @Binding var value: Float
    let defaultValue: Float
    var onValueChanged: ((Float)->Void)? = nil
    let onTrackingChanged: (Bool)->Void
    var onHoverChanged: ((Bool)->Void)? = nil
    func makeNSView(context: Context) -> NativeContinuousView { NativeContinuousView() }
    func updateNSView(_ view: NativeContinuousView,context: Context) {
        view.inputEnabled=isEnabled
        view.kind=kind;view.logicalHeight=logicalHeight;view.currentValue=value;view.defaultValue=defaultValue
        view.onChange={ next in if value != next { value=next;onValueChanged?(next) } }
        view.onTrackingChanged=onTrackingChanged;view.onHoverChanged=onHoverChanged
    }
}
@MainActor final class NativeContinuousView: NSView {
    var inputEnabled=true
    var kind: NativeControlKind = .knob, logicalHeight: CGFloat=1
    var currentValue: Float=0, defaultValue: Float=0.8
    var onChange: ((Float)->Void)?, onTrackingChanged: ((Bool)->Void)?, onHoverChanged: ((Bool)->Void)?
    private var tracking=NativeControlTracking(kind:.knob)
    private var hoverArea: NSTrackingArea?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { inputEnabled }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override init(frame frameRect: NSRect) { super.init(frame:frameRect);setAccessibilityElement(false) }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
    private func y(_ event: NSEvent) -> Double {
        Double(convert(event.locationInWindow,from:nil).y/max(1,bounds.height)*logicalHeight)
    }
    override func mouseDown(with event: NSEvent) {
        guard inputEnabled else { return }
        window?.makeFirstResponder(self)
        tracking=NativeControlTracking(kind:kind,defaultValue:defaultValue)
        let next=tracking.begin(current:currentValue,y:y(event),reset:event.clickCount==2 || event.modifierFlags.contains(.option),fine:event.modifierFlags.contains(.shift))
        onTrackingChanged?(true);deliver(next)
    }
    override func mouseDragged(with event: NSEvent) { deliver(tracking.move(y:y(event),fine:event.modifierFlags.contains(.shift))) }
    override func mouseUp(with event: NSEvent) { tracking.end();onTrackingChanged?(false) }
    private func deliver(_ value: Float) { guard inputEnabled, currentValue != value else { return };currentValue=value;onChange?(value) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123,125:deliver(max(0,currentValue-0.02))
        case 124,126:deliver(min(1,currentValue+0.02))
        default:super.keyDown(with:event)
        }
    }
    override func updateTrackingAreas() {
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area=NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area);hoverArea=area;super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { onHoverChanged?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChanged?(false) }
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

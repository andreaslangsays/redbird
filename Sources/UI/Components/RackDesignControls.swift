import SwiftUI
import AppKit
import Combine
import RedbirdCore

enum RackDesignLayout {
    static let width: CGFloat = 1476
    static let columnSpacing: CGFloat = 8
    static let twoColumnWidth: CGFloat = width * 2 + columnSpacing
    static let headerHeight: CGFloat = 76
    static let twoColumnHeaderHeight: CGFloat = 46
    static let instrumentsWidth: CGFloat = 1232
    static let patternRailWidth: CGFloat = 160
    static let synthHeight: CGFloat = 156
    static let pianoHeight: CGFloat = 200
    static let minPianoHeight: CGFloat = 168
    static let maxPianoHeight: CGFloat = 720
    static func canvasWidth(twoColumns: Bool) -> CGFloat {
        twoColumns ? twoColumnWidth : width
    }
    static func synthPanelHeight(expanded: Bool, editorHeight: CGFloat = pianoHeight) -> CGFloat {
        synthHeight + (expanded ? editorHeight : 24)
    }
    static let drumHeight: CGFloat = 224
    static let drumBodyHeight: CGFloat = 198
    static let drumGridHeight: CGFloat = 192

    static func scale(mode: String, available: CGSize, contentHeight: CGFloat, contentWidth: CGFloat = width) -> CGFloat {
        let baseW = max(1, contentWidth)
        if mode == "fit" { return max(0.1, min(available.width / baseW, available.height / max(1, contentHeight))) }
        if mode == "width" { return max(0.1, available.width / baseW) }
        return max(0.1, CGFloat(Double(mode) ?? 1))
    }

    /// Determines the scale for rendering the rack canvas.
    /// In fullscreen or two-column mode, "fit" scales to show the entire open rack at once so as many elements as possible are visible side by side.
    /// In single-column windowed mode, "fit" scales down to window width on narrow windows (allowing vertical scroll) and avoids over-magnifying above 1x if vertical content would clip.
    static func effectiveScale(
        mode: String,
        available: CGSize,
        contentHeight: CGFloat,
        contentWidth: CGFloat = width,
        isFullScreen: Bool = false,
        twoColumns: Bool = false
    ) -> CGFloat {
        let baseW = max(1, contentWidth)
        if mode == "fit" {
            let safeW = available.width.isFinite && available.width > 1 ? available.width : baseW
            let safeH = available.height.isFinite && available.height > 1 ? available.height : max(1, contentHeight)
            let widthScale = max(0.1, safeW / baseW)
            let heightScale = max(0.1, safeH / max(1, contentHeight))
            if isFullScreen || twoColumns {
                return max(0.45, min(widthScale, heightScale))
            }
            if widthScale > 1.0 {
                return max(1.0, min(widthScale, heightScale))
            }
            return widthScale
        }
        return scale(mode: mode, available: available, contentHeight: contentHeight, contentWidth: baseW)
    }
}

enum RackDesign {
    static let darkChassis = Color(red: 0.10, green: 0.11, blue: 0.12)
    static let darkChassisDeep = Color(red: 0.065, green: 0.07, blue: 0.075)
    static let graphite = Color(red: 0.12, green: 0.13, blue: 0.14)
    static let red = Color(red: 0.94, green: 0.18, blue: 0.14) // Redbird Crimson
    static let amber = Color(red: 1.0, green: 0.68, blue: 0.14) // Glowing Amber
    static let orange = Color(red: 1.0, green: 0.48, blue: 0.10) // Studio Orange
    static let cyan = Color(red: 1.0, green: 0.62, blue: 0.15) // Replaced with warm golden-amber hardware glow
    
    static let chassisGradient = LinearGradient(
        stops: [
            .init(color: Color(red: 0.16, green: 0.17, blue: 0.18), location: 0),
            .init(color: Color(red: 0.12, green: 0.13, blue: 0.14), location: 0.12),
            .init(color: Color(red: 0.09, green: 0.095, blue: 0.10), location: 0.88),
            .init(color: Color(red: 0.065, green: 0.07, blue: 0.075), location: 1.0)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
    
    static let metal = LinearGradient(
        stops: [
            .init(color: Color(white: 0.68), location: 0),
            .init(color: Color(white: 0.78), location: 0.12),
            .init(color: Color(white: 0.66), location: 0.6),
            .init(color: Color(white: 0.58), location: 1)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

struct RackButtonStyle: ButtonStyle {
    var selected = false
    var tint = RackDesign.orange
    var compact = false
    var height: CGFloat? = nil
    func makeBody(configuration: Configuration) -> some View {
        let topColor = selected ? tint.opacity(0.98) : Color(white: 0.25)
        let bottomColor = selected ? tint.opacity(0.78) : Color(white: 0.08)
        return configuration.label
            .font(.system(size: compact ? 9.5 : 12, weight: .semibold, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(selected ? Color.black : Color(white: 0.88))
            .padding(.horizontal, compact ? 5 : 9).frame(height: height ?? (compact ? 22 : 26))
            .background(
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(LinearGradient(colors: [topColor, bottomColor], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3.5)
                    .strokeBorder(selected ? tint : Color.black, lineWidth: 1.1)
            )
            .opacity(configuration.isPressed ? 0.82 : 1)
    }
}

struct RackPanelSurface: ViewModifier {
    var metal = false
    func body(content: Content) -> some View {
        content
            .background {
                if metal {
                    RackDesign.metal
                } else {
                    RackDesign.chassisGradient
                }
            }
            .overlay {
                // Fast batched horizontal brushed lines + 4 corner mounting screws in a single Canvas (1 node instead of 265)
                Canvas { context, size in
                    var lines = Path()
                    var y: CGFloat = 1.5
                    while y < size.height {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                        y += 3.0
                    }
                    context.stroke(lines, with: .color(Color.white.opacity(metal ? 0.045 : 0.022)), lineWidth: 0.5)

                    let centers = [
                        CGPoint(x: 12.5, y: 12.5),
                        CGPoint(x: size.width - 12.5, y: 12.5),
                        CGPoint(x: 12.5, y: size.height - 12.5),
                        CGPoint(x: size.width - 12.5, y: size.height - 12.5)
                    ]
                    var holes = Path()
                    var heads = Path()
                    var slots = Path()
                    for c in centers {
                        holes.addEllipse(in: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13))
                        heads.addEllipse(in: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
                        slots.move(to: CGPoint(x: c.x - 2.6, y: c.y + 1.8))
                        slots.addLine(to: CGPoint(x: c.x + 2.6, y: c.y - 1.8))
                    }
                    context.fill(holes, with: .color(Color.black.opacity(0.85)))
                    context.fill(heads, with: .color(Color(white: 0.35)))
                    context.stroke(heads, with: .color(Color(white: 0.52)), lineWidth: 1.0)
                    context.stroke(slots, with: .color(Color.black.opacity(0.92)), lineWidth: 1.4)
                }.allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.9), lineWidth: 1.2))
    }
}

@MainActor struct RackKnob: View {
    let title: String
    let diameter: CGFloat
    let tint: Color
    let dark: Bool
    let defaultValue: Float
    let binding: Binding<Float>
    let formatter: ((Float) -> String)?
    let accessibilityTitle: String
    @StateObject private var observer: ParameterValueObserver
    @State private var tracking = false

    init(_ title: String, value: Binding<Float>, publisher: AnyPublisher<Float, Never>, diameter: CGFloat = 48, tint: Color = RackDesign.cyan, dark: Bool = false, defaultValue: Float = 0.5, formatter: ((Float) -> String)? = nil, accessibilityTitle: String? = nil) {
        self.title = title; self.binding = value; self.diameter = diameter; self.tint = tint
        self.dark = dark; self.defaultValue = defaultValue; self.formatter = formatter
        self.accessibilityTitle = accessibilityTitle ?? title
        _observer = StateObject(wrappedValue: ParameterValueObserver(initial: value.wrappedValue, publisher: publisher))
    }

    var body: some View {
        VStack(spacing: diameter < 30 ? 2 : 4) {
            Text(title).font(.system(size: diameter < 30 ? 7.5 : 10, weight: .bold, design: .monospaced))
                .foregroundStyle(dark ? Color(white: 0.85) : Color(white: 0.15)).lineLimit(1).minimumScaleFactor(0.75)
            RackKnobFace(value: observer.value, diameter: diameter, tint: tint).equatable()
                .overlay(NativeControlSurface(kind: .knob, logicalHeight: diameter, value: Binding(get: { observer.value }, set: { binding.wrappedValue = $0 }), defaultValue: defaultValue, onTrackingChanged: { tracking = $0 }))
                .overlay(alignment: .top) {
                    if tracking {
                        Text(formatter?(observer.value) ?? "\(Int((observer.value * 100).rounded())) %")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(5).background(Color.black.opacity(0.92)).foregroundStyle(tint)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(tint.opacity(0.4), lineWidth: 0.8))
                            .shadow(color: tint.opacity(0.35), radius: 3)
                            .fixedSize().offset(y: -28).allowsHitTesting(false)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityTitle)
                .accessibilityValue(formatter?(observer.value) ?? "\(Int((observer.value * 100).rounded())) Prozent")
                .accessibilityAdjustableAction { direction in
                    binding.wrappedValue = max(0, min(1, observer.value + (direction == .increment ? 0.02 : -0.02)))
                }
                .help("\(title): ziehen · Umschalt: fein · Doppelklick: Standard")
        }
    }
}

struct RackKnobFace: View, Equatable {
    let value: Float
    let diameter: CGFloat
    let tint: Color
    var body: some View {
        Canvas { context, size in
            let d = min(size.width, size.height)
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerRect = CGRect(x: center.x - d * 0.5, y: center.y - d * 0.5, width: d, height: d)

            // Drop shadow & outer rim
            context.fill(Path(ellipseIn: outerRect.offsetBy(dx: 0, dy: 1.5)), with: .color(Color.black.opacity(0.6)))
            context.fill(Path(ellipseIn: outerRect), with: .color(Color(white: 0.15)))
            context.stroke(Path(ellipseIn: outerRect.insetBy(dx: 0.6, dy: 0.6)), with: .color(.black), lineWidth: 1.1)

            // Value arc
            let arcRadius = d * 0.44
            let trackStroke = max(2, d * 0.08)
            var trackArc = Path()
            trackArc.addArc(center: center, radius: arcRadius, startAngle: .degrees(135), endAngle: .degrees(45), clockwise: false)
            context.stroke(trackArc, with: .color(Color.black.opacity(0.85)), style: StrokeStyle(lineWidth: trackStroke, lineCap: .round))

            let clamped = Double(max(0, min(1, value)))
            if clamped > 0.001 {
                var valArc = Path()
                valArc.addArc(center: center, radius: arcRadius, startAngle: .degrees(135), endAngle: .degrees(135 + clamped * 270), clockwise: false)
                context.stroke(valArc, with: .color(tint), style: StrokeStyle(lineWidth: trackStroke, lineCap: .round))
            }

            // Inner rotor face
            let inset = d * 0.14
            let innerRect = outerRect.insetBy(dx: inset, dy: inset)
            context.fill(Path(ellipseIn: innerRect), with: .color(Color(white: 0.28)))
            context.stroke(Path(ellipseIn: innerRect), with: .color(Color.black.opacity(0.9)), lineWidth: 1)
            context.stroke(Path(ellipseIn: innerRect.insetBy(dx: 1, dy: 1)), with: .color(Color.white.opacity(0.16)), lineWidth: 0.8)

            // Indicator notch
            let angle = (-135.0 + clamped * 270.0 - 90.0) * .pi / 180.0
            let rStart = d * 0.10
            let rEnd = d * 0.34
            var notch = Path()
            notch.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * rStart, y: center.y + CGFloat(sin(angle)) * rStart))
            notch.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * rEnd, y: center.y + CGFloat(sin(angle)) * rEnd))
            context.stroke(notch, with: .color(RackDesign.red), style: StrokeStyle(lineWidth: max(1.8, d * 0.065), lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
    }
}

@MainActor struct RackDescriptorKnob<State: ObservableObject>: View {
    let state: State
    let control: RackControlDescriptor<State>
    var dark = false
    var body: some View {
        RackKnob(control.title, value: state.controlBinding(control.path), publisher: state[keyPath: control.publisher].eraseToAnyPublisher(), diameter: 19, tint: RackDesign.orange, dark: dark, defaultValue: control.defaultValue, accessibilityTitle: MIDIParameterChoice.title(control.id.controlAddress!))
            .midiLearnParameter(control.id)
    }
}

@MainActor struct RackPotentiometer: View {
    let binding: Binding<Float>
    let defaultValue: Float
    let diameter: CGFloat
    let tint: Color
    let tooltip: ((Float) -> String)?
    let accessibilityLabel: String
    let accessibilityValue: String
    var onStep: ((Int) -> Void)? = nil

    @State private var tracking = false
    @State private var hovering = false

    init(
        value: Binding<Float>,
        defaultValue: Float = 0.5,
        diameter: CGFloat = 26,
        tint: Color = RackDesign.amber,
        tooltip: ((Float) -> String)? = nil,
        accessibilityLabel: String = "Potentiometer",
        accessibilityValue: String = "",
        onStep: ((Int) -> Void)? = nil
    ) {
        self.binding = value
        self.defaultValue = defaultValue
        self.diameter = diameter
        self.tint = tint
        self.tooltip = tooltip
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityValue = accessibilityValue
        self.onStep = onStep
    }

    var body: some View {
        RackKnobFace(value: binding.wrappedValue, diameter: diameter, tint: tint)
            .overlay(
                NativeControlSurface(
                    kind: .knob,
                    logicalHeight: diameter,
                    value: binding,
                    defaultValue: defaultValue,
                    onTrackingChanged: { tracking = $0 },
                    onHoverChanged: { hovering = $0 }
                )
            )
            .overlay(alignment: .top) {
                if tracking, let tooltipText = tooltip?(binding.wrappedValue) {
                    Text(tooltipText)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.92))
                        .foregroundStyle(tint)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(tint.opacity(0.4), lineWidth: 0.8))
                        .shadow(color: tint.opacity(0.35), radius: 3)
                        .fixedSize()
                        .offset(y: -26)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(accessibilityValue)
            .accessibilityAdjustableAction { direction in
                if let onStep {
                    onStep(direction == .increment ? 1 : -1)
                } else {
                    binding.wrappedValue = max(0, min(1, binding.wrappedValue + (direction == .increment ? 0.02 : -0.02)))
                }
            }
            .help("\(accessibilityLabel): ziehen · Umschalt: fein · Doppelklick: Standard")
    }
}

extension SequencerClock {
    public static let minBPM: Double = 20.0
    public static let maxBPM: Double = 240.0
    public static let defaultBPM: Double = 120.0
    public static let defaultNormalizedBPM: Float = Float((120.0 - 20.0) / (240.0 - 20.0)) // 100/220 ≈ 0.4545455

    public func setNormalizedBPM(_ normalized: Float, fine: Bool = false) {
        let raw = Self.minBPM + Double(max(0.0, min(1.0, normalized))) * (Self.maxBPM - Self.minBPM)
        let clamped = max(Self.minBPM, min(Self.maxBPM, raw))
        if fine {
            bpm = (clamped * 10.0).rounded() / 10.0
        } else {
            bpm = clamped.rounded()
        }
    }

    public func setNormalizedShuffle(_ normalized: Float, fine: Bool = false) {
        let clamped = max(0.0, min(1.0, normalized))
        if fine {
            shuffle = (clamped * 200.0).rounded() / 200.0
        } else {
            shuffle = (clamped * 100.0).rounded() / 100.0
        }
    }

    public var bpmPotentiometerBinding: Binding<Float> {
        Binding(
            get: { Float(max(0.0, min(1.0, (self.bpm - Self.minBPM) / (Self.maxBPM - Self.minBPM)))) },
            set: { self.setNormalizedBPM($0, fine: NSEvent.modifierFlags.contains(.shift)) }
        )
    }

    public var shufflePotentiometerBinding: Binding<Float> {
        Binding(
            get: { max(0.0, min(1.0, self.shuffle)) },
            set: { self.setNormalizedShuffle($0, fine: NSEvent.modifierFlags.contains(.shift)) }
        )
    }
}

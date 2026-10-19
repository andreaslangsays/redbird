import SwiftUI
import AppKit
import Combine
import RedbirdCore

enum RackDesignLayout {
    static let width: CGFloat = 1476
    static let headerHeight: CGFloat = 100
    static let instrumentsWidth: CGFloat = 1232
    static let patternRailWidth: CGFloat = 160
    static let synthHeight: CGFloat = 188
    static let pianoHeight: CGFloat = 222
    static let minPianoHeight: CGFloat = 180
    static let maxPianoHeight: CGFloat = 720
    static func synthPanelHeight(expanded: Bool, editorHeight: CGFloat = pianoHeight) -> CGFloat {
        synthHeight + (expanded ? editorHeight : 28)
    }
    static let drumHeight: CGFloat = 258
    static let drumGridHeight: CGFloat = 226

    static func scale(mode: String, available: CGSize, contentHeight: CGFloat) -> CGFloat {
        if mode == "fit" { return max(0.1, min(available.width / width, available.height / max(1, contentHeight))) }
        if mode == "width" { return max(0.1, available.width / width) }
        return max(0.1, CGFloat(Double(mode) ?? 1))
    }

    /// Determines the scale for rendering the rack canvas.
    /// When mode is "fit" or "width", it scales to available width so the rack remains readable
    /// and allows vertical scrolling when available vertical space does not suffice.
    static func effectiveScale(mode: String, available: CGSize, contentHeight: CGFloat) -> CGFloat {
        if mode == "fit" {
            let widthScale = max(0.1, available.width / width)
            // Scale to width; if the scaled content height exceeds available height,
            // vertical space is insufficient and the ScrollView will scroll vertically.
            return widthScale
        }
        return scale(mode: mode, available: available, contentHeight: contentHeight)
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
        configuration.label
            .font(.system(size: compact ? 9.5 : 12, weight: .semibold, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(selected ? Color.black : Color(white: 0.88))
            .padding(.horizontal, compact ? 5 : 11).frame(height: height ?? (compact ? 23 : 30))
            .background(
                Group {
                    if selected {
                        LinearGradient(
                            stops: [
                                .init(color: tint.opacity(0.98), location: 0),
                                .init(color: tint, location: 0.3),
                                .init(color: tint.opacity(0.78), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .shadow(color: tint.opacity(0.65), radius: 4)
                    } else {
                        LinearGradient(
                            stops: [
                                .init(color: Color(white: 0.26), location: 0),
                                .init(color: Color(white: 0.18), location: 0.18),
                                .init(color: Color(white: 0.11), location: 0.85),
                                .init(color: Color(white: 0.07), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 3.5))
            .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.black, lineWidth: 1.2))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(
                        selected ? Color.white.opacity(0.4) : Color.white.opacity(configuration.isPressed ? 0.03 : 0.12),
                        lineWidth: 1
                    )
                    .padding(1)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1)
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
                // Subtle horizontal hairline brushed texture
                Canvas { context, size in
                    for row in 0..<Int(size.height * 2) {
                        let brightness = sin(Double(row) * 12.9898) * 0.5 + 0.5
                        let alpha = metal ? (brightness * 0.07) : (brightness * 0.035)
                        context.fill(Path(CGRect(x: 0, y: CGFloat(row) / 2, width: size.width, height: 0.35)), with: .color(Color.white.opacity(alpha)))
                    }
                }.allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.9), lineWidth: 1.2))
            .overlay(
                RoundedRectangle(cornerRadius: 3)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(metal ? 0.28 : 0.14), Color.clear, Color.black.opacity(0.5)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .padding(1)
            )
            // 4 corner rack mounting screws
            .overlay(alignment: .topLeading) { screw.padding(6) }
            .overlay(alignment: .topTrailing) { screw.padding(6) }
            .overlay(alignment: .bottomLeading) { screw.padding(6) }
            .overlay(alignment: .bottomTrailing) { screw.padding(6) }
    }
    
    private var screw: some View {
        ZStack {
            // Dark recessed outer hole
            Circle().fill(Color.black.opacity(0.85)).frame(width: 13, height: 13)
            // Specular machined washer rim
            Circle().stroke(
                LinearGradient(
                    colors: [Color(white: 0.55), Color(white: 0.15), Color(white: 0.40)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.2
            ).frame(width: 12, height: 12)
            // Convex screw head
            Circle().fill(
                LinearGradient(
                    colors: [Color(white: 0.50), Color(white: 0.20), Color(white: 0.36)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            ).frame(width: 10, height: 10)
            // Screw slot with depth highlight & shadow
            Rectangle().fill(Color.black.opacity(0.95)).frame(width: 6.5, height: 1.4).rotationEffect(.degrees(-35))
            Rectangle().fill(Color.white.opacity(0.4)).frame(width: 6.5, height: 0.5).offset(y: -0.6).rotationEffect(.degrees(-35))
        }
        .allowsHitTesting(false)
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
    @State private var hovering = false

    init(_ title: String, value: Binding<Float>, publisher: AnyPublisher<Float, Never>, diameter: CGFloat = 48, tint: Color = RackDesign.cyan, dark: Bool = false, defaultValue: Float = 0.5, formatter: ((Float) -> String)? = nil, accessibilityTitle: String? = nil) {
        self.title = title; self.binding = value; self.diameter = diameter; self.tint = tint
        self.dark = dark; self.defaultValue = defaultValue; self.formatter = formatter
        self.accessibilityTitle = accessibilityTitle ?? title
        _observer = StateObject(wrappedValue: ParameterValueObserver(initial: value.wrappedValue, publisher: publisher))
    }

    var body: some View {
        VStack(spacing: diameter < 30 ? 3 : 7) {
            Text(title).font(.system(size: diameter < 30 ? 7.5 : 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(dark ? Color(white: 0.85) : Color(white: 0.15)).lineLimit(1).minimumScaleFactor(0.75)
            RackKnobFace(value: observer.value, diameter: diameter, tint: tint).equatable()
                .overlay(NativeControlSurface(kind: .knob, logicalHeight: diameter, value: Binding(get: { observer.value }, set: { binding.wrappedValue = $0 }), defaultValue: defaultValue, onTrackingChanged: { tracking = $0 }, onHoverChanged: { hovering = $0 }))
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
        ZStack {
            // Tactile drop shadow
            Circle().fill(Color.black.opacity(0.65)).frame(width: diameter, height: diameter).offset(y: 2)
            
            // Machined knurled fluted rim (dark metallic ridges)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.22), Color(white: 0.08), Color(white: 0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay(
                    Circle().stroke(Color.black, lineWidth: 1.2)
                )
            
            // LED Value indicator arc with soft bloom
            Circle().trim(from: 0, to: 0.75).stroke(Color.black.opacity(0.85), lineWidth: max(2, diameter * 0.08)).rotationEffect(.degrees(135)).padding(diameter * 0.06)
            Circle().trim(from: 0, to: CGFloat(max(0, min(1, value))) * 0.75)
                .stroke(tint, style: StrokeStyle(lineWidth: max(2, diameter * 0.08), lineCap: .round))
                .shadow(color: tint.opacity(0.75), radius: 2.5)
                .rotationEffect(.degrees(135))
                .padding(diameter * 0.06)
            
            // Spun aluminum rotor face
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.42), Color(white: 0.28), Color(white: 0.16), Color(white: 0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(diameter * 0.14)
                .overlay(
                    Circle().stroke(Color.black.opacity(0.9), lineWidth: 1).padding(diameter * 0.14)
                )
                .overlay(
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.8).padding(diameter * 0.17)
                )
            
            // High-visibility glowing red notch indicator (inspired by Redbird potentiometer)
            Capsule()
                .fill(RackDesign.red)
                .shadow(color: RackDesign.red.opacity(0.85), radius: 1.5)
                .frame(width: max(1.8, diameter * 0.065), height: diameter * 0.26)
                .offset(y: -diameter * 0.22)
                .rotationEffect(.degrees(-135 + Double(value) * 270))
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

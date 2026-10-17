import SwiftUI
import Combine
import RedbirdCore

enum RackDesignLayout {
    static let width: CGFloat = 1476
    static let headerHeight: CGFloat = 100
    static let instrumentsWidth: CGFloat = 1232
    static let patternRailWidth: CGFloat = 160
    static let synthHeight: CGFloat = 188
    static let pianoHeight: CGFloat = 222
    static func synthPanelHeight(expanded: Bool) -> CGFloat { synthHeight + (expanded ? pianoHeight : 28) }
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
    static let graphite = Color(red: 0.13, green: 0.15, blue: 0.16)
    static let cyan = Color(red: 0.13, green: 0.79, blue: 0.9)
    static let orange = Color(red: 1, green: 0.48, blue: 0.12)
    static let metal = LinearGradient(stops: [.init(color: Color(white: 0.72), location: 0), .init(color: Color(white: 0.83), location: 0.12), .init(color: Color(white: 0.74), location: 0.6), .init(color: Color(white: 0.68), location: 1)], startPoint: .top, endPoint: .bottom)
}

struct RackButtonStyle: ButtonStyle {
    var selected = false
    var tint = RackDesign.orange
    var compact = false
    var height: CGFloat? = nil
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 9.5 : 12, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(selected ? Color.black : Color(white: 0.88))
            .padding(.horizontal, compact ? 4 : 10).frame(height: height ?? (compact ? 23 : 30))
            .background(LinearGradient(stops: selected ? [.init(color: tint.opacity(0.95), location: 0), .init(color: tint, location: 0.25), .init(color: tint.opacity(0.73), location: 1)] : [.init(color: Color(white: 0.28), location: 0), .init(color: Color(white: 0.2), location: 0.2), .init(color: Color(white: 0.13), location: 1)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.85), lineWidth: 1))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(configuration.isPressed ? 0.02 : 0.1), lineWidth: 1).padding(1))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct RackPanelSurface: ViewModifier {
    var metal = false
    func body(content: Content) -> some View {
        content
            .background {
                if metal { RackDesign.metal } else {
                    LinearGradient(colors: [RackDesign.graphite, Color(white: 0.09)], startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay {
                if metal {
                    Canvas { context, size in
                        for row in 0..<Int(size.height * 2) {
                            let brightness = sin(Double(row) * 12.9898) * 0.5 + 0.5
                            context.fill(Path(CGRect(x: 0, y: CGFloat(row) / 2, width: size.width, height: 0.35)), with: .color(Color.white.opacity(brightness * 0.075)))
                        }
                    }.allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black, lineWidth: 1))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(metal ? 0.25 : 0.09), lineWidth: 1).padding(1))
            .overlay(alignment: .topLeading) { screw.padding(5) }
            .overlay(alignment: .topTrailing) { screw.padding(5) }
    }
    private var screw: some View {
        Circle().fill(LinearGradient(colors: [Color(white: 0.48), Color(white: 0.09), Color(white: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 12, height: 12)
            .overlay(Circle().stroke(Color.black.opacity(0.9), lineWidth: 1).padding(2))
            .overlay(Rectangle().fill(Color(white: 0.04)).frame(width: 7, height: 2).rotationEffect(.degrees(-35)))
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
            Text(title).font(.system(size: diameter < 30 ? 7 : 11, weight: .semibold))
                .foregroundStyle(dark ? Color(white: 0.8) : Color(white: 0.12)).lineLimit(1).minimumScaleFactor(0.75)
            RackKnobFace(value: observer.value, diameter: diameter, tint: tint).equatable()
                .overlay(NativeControlSurface(kind: .knob, logicalHeight: diameter, value: Binding(get: { observer.value }, set: { binding.wrappedValue = $0 }), defaultValue: defaultValue, onTrackingChanged: { tracking = $0 }, onHoverChanged: { hovering = $0 }))
                .overlay(alignment: .top) {
                    if tracking {
                        Text(formatter?(observer.value) ?? "\(Int((observer.value * 100).rounded())) %")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(5).background(Color.black).foregroundStyle(tint)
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

private struct RackKnobFace: View, Equatable {
    let value: Float
    let diameter: CGFloat
    let tint: Color
    var body: some View {
        ZStack {
            Circle().fill(Color.black.opacity(0.5)).offset(y: 2)
            Circle().fill(LinearGradient(colors: [Color(white: 0.1), Color(white: 0.43), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().trim(from: 0, to: 0.75).stroke(Color.black.opacity(0.7), lineWidth: 2).rotationEffect(.degrees(135)).padding(2)
            Circle().trim(from: 0, to: CGFloat(max(0, min(1, value))) * 0.75).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(135)).padding(2)
            Circle().fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.24), Color(white: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)).padding(5)
                .overlay(Circle().stroke(Color.black.opacity(0.8), lineWidth: 1).padding(5))
                .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1).padding(7))
            Capsule().fill(Color(white: 0.92)).frame(width: 2, height: diameter * 0.24)
                .offset(y: -diameter * 0.22).rotationEffect(.degrees(-135 + Double(value) * 270))
        }.frame(width: diameter, height: diameter)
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

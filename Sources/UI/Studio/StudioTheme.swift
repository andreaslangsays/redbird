import AppKit
import Combine
import RedbirdCore
import RedbirdNativeEngine
import SwiftUI

enum StudioPalette {
    /// Identical hardware palette to Classic Mode (`RackDesign`)
    static let bgCanvas = Color(white: 0.045)
    static let bgDeep = RackDesign.darkChassisDeep
    static let bgPanel = RackDesign.darkChassis
    static let bgElevated = RackDesign.graphite
    static let bgHeader = Color(red: 0.11, green: 0.12, blue: 0.13)
    static let border = Color.white.opacity(0.095)
    static let borderStrong = Color.black.opacity(0.92)
    static let textPrimary = Color(red: 0.88, green: 0.87, blue: 0.85)
    static let textSecondary = Color(white: 0.66)
    static let textMuted = Color(white: 0.48)
    static let accentAmber = RackDesign.amber
    static let accentOrange = RackDesign.orange
    static let accentCrimson = RackDesign.red
    static let accentCyan = RackDesign.cyan // Warm golden-amber hardware glow (matches Classic RackDesign.cyan)

    static func color(for trackColor: StudioTrackColor) -> Color {
        switch trackColor {
        case .crimson: return RackDesign.red
        case .amber: return RackDesign.amber
        case .gold: return Color(red: 0.94, green: 0.78, blue: 0.24)
        case .emerald: return Color(red: 0.46, green: 0.78, blue: 0.42)
        case .cyan: return RackDesign.orange
        case .cobalt: return Color(red: 0.42, green: 0.60, blue: 0.88)
        case .violet: return Color(red: 0.72, green: 0.50, blue: 0.86)
        case .magenta: return Color(red: 0.88, green: 0.36, blue: 0.56)
        }
    }
}

/// Brushed dark-graphite 19-inch hardware panel surface matching Classic Mode's `RackPanelSurface`.
struct StudioRackPanelModifier: ViewModifier {
    var screws: Bool = true
    var cornerRadius: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .background(RackDesign.chassisGradient)
            .overlay {
                Canvas { context, size in
                    var lines = Path()
                    var y: CGFloat = 1.5
                    while y < size.height {
                        lines.move(to: CGPoint(x: 0, y: y))
                        lines.addLine(to: CGPoint(x: size.width, y: y))
                        y += 3.0
                    }
                    context.stroke(lines, with: .color(Color.white.opacity(0.022)), lineWidth: 0.5)

                    if screws, size.width >= 90, size.height >= 48 {
                        let centers = [
                            CGPoint(x: 10.5, y: 10.5),
                            CGPoint(x: size.width - 10.5, y: 10.5),
                            CGPoint(x: 10.5, y: size.height - 10.5),
                            CGPoint(x: size.width - 10.5, y: size.height - 10.5)
                        ]
                        var holes = Path()
                        var heads = Path()
                        var slots = Path()
                        for c in centers {
                            holes.addEllipse(in: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11))
                            heads.addEllipse(in: CGRect(x: c.x - 4.2, y: c.y - 4.2, width: 8.4, height: 8.4))
                            slots.move(to: CGPoint(x: c.x - 2.2, y: c.y + 1.5))
                            slots.addLine(to: CGPoint(x: c.x + 2.2, y: c.y - 1.5))
                        }
                        context.fill(holes, with: .color(Color.black.opacity(0.82)))
                        context.fill(heads, with: .color(Color(white: 0.34)))
                        context.stroke(heads, with: .color(Color(white: 0.50)), lineWidth: 0.9)
                        context.stroke(slots, with: .color(Color.black.opacity(0.92)), lineWidth: 1.2)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.8)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius).stroke(Color.black.opacity(0.92), lineWidth: 1.2))
    }
}

extension View {
    func studioRackPanel(screws: Bool = true, cornerRadius: CGFloat = 4) -> some View {
        modifier(StudioRackPanelModifier(screws: screws, cornerRadius: cornerRadius))
    }
}

/// Recessed black hardware LED readout window matching Classic Mode displays.
struct StudioLEDWindow: View {
    let text: String
    var color: Color = RackDesign.amber
    var fontSize: CGFloat = 13
    var width: CGFloat? = nil
    var height: CGFloat = 22

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.45), radius: 2.5)
            .padding(.horizontal, 6)
            .frame(width: width, height: height)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 2.5))
            .overlay(
                RoundedRectangle(cornerRadius: 2.5)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
            )
    }
}

/// Hardware status LED square matching Classic `RackHorizontalEffectsBar` power indicators.
struct StudioHardwareLED: View {
    let isOn: Bool
    var onColor: Color = Color.green
    var size: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: 1.8)
            .fill(isOn ? onColor : Color(white: 0.20))
            .frame(width: size, height: size)
            .overlay(RoundedRectangle(cornerRadius: 1.8).stroke(Color.black, lineWidth: 1.3))
            .shadow(color: isOn ? onColor.opacity(0.65) : .clear, radius: 3)
    }
}

/// Hardware rotary knob using the exact Classic Redbird `RackKnobFace` + `NativeControlSurface`
/// (dark milled rim, glowing value arc, brushed rotor, crimson indicator notch, Shift fine-tune,
/// double-click reset, and floating monospace readout tooltip).
struct StudioKnob: View {
    let label: String
    @Binding var value: Float
    var range: ClosedRange<Float> = 0...1
    var defaultValue: Float = 0.5
    var tint: Color = RackDesign.amber
    var size: CGFloat = 38
    var valueText: ((Float) -> String)? = nil

    @State private var tracking = false

    private var normalizedBinding: Binding<Float> {
        let span = max(1e-6, range.upperBound - range.lowerBound)
        return Binding(
            get: { max(0, min(1, (value - range.lowerBound) / span)) },
            set: { norm in
                let clamped = max(0, min(1, norm))
                value = range.lowerBound + clamped * span
            }
        )
    }

    private var normalizedDefault: Float {
        let span = max(1e-6, range.upperBound - range.lowerBound)
        return max(0, min(1, (defaultValue - range.lowerBound) / span))
    }

    private var formattedValue: String {
        if let valueText { return valueText(value) }
        return "\(Int((normalizedBinding.wrappedValue * 100).rounded())) %"
    }

    var body: some View {
        VStack(spacing: size < 30 ? 2 : 3.5) {
            Text(label)
                .font(.system(size: size < 30 ? 7.5 : 9.0, weight: .bold, design: .monospaced))
                .foregroundStyle(Color(white: 0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            RackKnobFace(value: normalizedBinding.wrappedValue, diameter: size, tint: tint).equatable()
                .overlay(
                    NativeControlSurface(
                        kind: .knob,
                        logicalHeight: size,
                        value: normalizedBinding,
                        defaultValue: normalizedDefault,
                        onTrackingChanged: { tracking = $0 }
                    )
                )
                .overlay(alignment: .top) {
                    if tracking {
                        Text(formattedValue)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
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
                .accessibilityLabel(label)
                .accessibilityValue(formattedValue)
                .accessibilityAdjustableAction { direction in
                    let step = (range.upperBound - range.lowerBound) * 0.02
                    value = max(range.lowerBound, min(range.upperBound, value + (direction == .increment ? step : -step)))
                }
                .help("\(label): ziehen · Umschalt: fein · Doppelklick: Standard")

            Text(formattedValue)
                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                .foregroundStyle(StudioPalette.textMuted)
                .lineLimit(1)
        }
        .frame(minWidth: size + 10)
    }
}

/// Vertical hardware fader matching Classic `RackFader` (9 scale ticks, black slot, brushed silver cap).
struct StudioClassicFader: View {
    let title: String
    @Binding var value: Float
    var height: CGFloat = 62
    var defaultValue: Float = 0.8
    var showMixerGain: Bool = true

    @State private var tracking = false

    private var readout: String {
        showMixerGain ? OriginalInstrumentControls.mixerAttenuationText(value) : "\(Int((value * 100).rounded())) %"
    }

    var body: some View {
        VStack(spacing: 4) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.85))
            }
            ZStack(alignment: .top) {
                Canvas { context, size in
                    for tick in 0...8 {
                        let position = CGFloat(tick) * (height - 8) / 8 + 4
                        var marks = Path()
                        marks.move(to: CGPoint(x: 0, y: position))
                        marks.addLine(to: CGPoint(x: 6, y: position))
                        marks.move(to: CGPoint(x: size.width - 6, y: position))
                        marks.addLine(to: CGPoint(x: size.width, y: position))
                        context.stroke(marks, with: .color(Color.white.opacity(0.3)), lineWidth: 0.7)
                    }
                }
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.black)
                    .frame(width: 4, height: height)
                VStack(spacing: 1) {
                    Rectangle().fill(Color.white.opacity(0.6)).frame(height: 1)
                    Rectangle().fill(Color.black.opacity(0.65)).frame(height: 1)
                    Rectangle().fill(Color.white.opacity(0.6)).frame(height: 1)
                }
                .padding(.horizontal, 3)
                .frame(width: 24, height: 13)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.86), Color(white: 0.43), Color(white: 0.64)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
                .offset(y: (1 - CGFloat(max(0, min(1, value)))) * (height - 13))
            }
            .frame(width: 28, height: height)
            .contentShape(Rectangle())
            .overlay(
                NativeControlSurface(
                    kind: .fader(height: Double(height)),
                    logicalHeight: height,
                    value: $value,
                    defaultValue: defaultValue,
                    onTrackingChanged: { tracking = $0 }
                )
            )
            .overlay(alignment: .top) {
                if tracking {
                    Text(readout)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.92))
                        .foregroundStyle(RackDesign.amber)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .fixedSize()
                        .offset(y: -24)
                        .allowsHitTesting(false)
                }
            }
            if showMixerGain {
                Text(readout)
                    .font(.system(size: 7.5, design: .monospaced))
                    .foregroundStyle(StudioPalette.textMuted)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }
}

/// Compact horizontal hardware fader with the Classic brushed-metal cap for sidebar track rows.
struct StudioCompactHorizontalFader: View {
    @Binding var value: Float
    var defaultValue: Float = 0.8
    var tint: Color = RackDesign.amber

    var body: some View {
        GeometryReader { geo in
            let capW: CGFloat = 14
            let travel = max(1, geo.size.width - capW)
            let clamped = CGFloat(max(0, min(1, value)))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.black.opacity(0.85))
                    .frame(height: 4)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.12), lineWidth: 0.6))
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint.opacity(0.75))
                    .frame(width: max(2, clamped * geo.size.width), height: 2.5)
                HStack(spacing: 1) {
                    Rectangle().fill(Color.white.opacity(0.6)).frame(width: 1)
                    Rectangle().fill(Color.black.opacity(0.65)).frame(width: 1)
                    Rectangle().fill(Color.white.opacity(0.6)).frame(width: 1)
                }
                .padding(.vertical, 2)
                .frame(width: capW, height: 13)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.86), Color(white: 0.43), Color(white: 0.64)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(Rectangle().stroke(Color.black, lineWidth: 1))
                .offset(x: clamped * travel)
            }
            .frame(height: 15)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let next = Float(max(0, min(1, (g.location.x - capW * 0.5) / travel)))
                        value = next
                    }
            )
            .onTapGesture(count: 2) { value = defaultValue }
        }
        .frame(height: 15)
    }
}

/// Hardware toggle button matching Classic `RackButtonStyle`.
struct StudioPillButton: View {
    let title: String
    var active: Bool = false
    var tint: Color = RackDesign.orange
    var compact: Bool = false
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(RackButtonStyle(selected: active, tint: tint, compact: compact, height: compact ? 20 : 24))
    }
}

/// Segmented Classic hardware peak VU meter for track headers and mixer strips.
struct StudioLevelMeter: View {
    let level: Float
    var horizontal: Bool = true

    private var clamped: Double {
        max(0, min(1, sqrt(Double(max(0, level)))))
    }

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 2), with: .color(Color.black.opacity(0.88)))
            let segments = horizontal ? max(8, Int(size.width / 5)) : max(10, Int(size.height / 5))
            let gap: CGFloat = 1.2
            let lit = Int((clamped * Double(segments)).rounded())
            for i in 0..<segments {
                let frac = Double(i) / Double(max(1, segments - 1))
                let segColor: Color = frac > 0.82 ? RackDesign.red : (frac > 0.60 ? RackDesign.amber : Color(red: 0.32, green: 0.85, blue: 0.36))
                let active = i < lit
                let rect: CGRect
                if horizontal {
                    let w = (size.width - CGFloat(segments + 1) * gap) / CGFloat(segments)
                    let x = gap + CGFloat(i) * (w + gap)
                    rect = CGRect(x: x, y: 1, width: max(1, w), height: max(1, size.height - 2))
                } else {
                    let h = (size.height - CGFloat(segments + 1) * gap) / CGFloat(segments)
                    let y = size.height - gap - CGFloat(i + 1) * h - CGFloat(i) * gap
                    rect = CGRect(x: 1, y: y, width: max(1, size.width - 2), height: max(1, h))
                }
                ctx.fill(Path(roundedRect: rect, cornerRadius: 0.8), with: .color(active ? segColor : segColor.opacity(0.14)))
            }
            ctx.stroke(Path(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.5, dy: 0.5), cornerRadius: 2), with: .color(Color.white.opacity(0.12)), lineWidth: 0.8)
        }
    }
}

/// Crisp custom icon view for Drum Machine pads in the Drum Editor & Pad Designer.
struct StudioPadIconView: View {
    let icon: DrumPadIcon
    let color: Color
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: icon.symbolName)
            .font(.system(size: size * 0.85, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size + 4, height: size + 4)
            .background(color.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

/// Live oscilloscope reading directly from `StudioRenderKernel.copyScope(into:)`.
struct StudioScopeView: View {
    let engine: StudioAudioEngine
    let accent: Color
    @State private var minimums: [Float] = []
    @State private var maximums: [Float] = []
    private let timer = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.black.opacity(0.75)))
            var midLine = Path()
            midLine.move(to: CGPoint(x: 0, y: size.height * 0.5))
            midLine.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
            ctx.stroke(midLine, with: .color(Color.white.opacity(0.08)), lineWidth: 1)

            let count = min(minimums.count, maximums.count)
            guard count > 1 else { return }
            var wave = Path()
            let midY = size.height * 0.5
            let scaleY = size.height * 0.44
            for i in 0..<count {
                let x = CGFloat(i) / CGFloat(count - 1) * size.width
                let lo = midY - CGFloat(max(-1, min(1, maximums[i]))) * scaleY
                let hi = midY - CGFloat(max(-1, min(1, minimums[i]))) * scaleY
                wave.move(to: CGPoint(x: x, y: lo))
                wave.addLine(to: CGPoint(x: x, y: max(lo + 1.2, hi)))
            }
            ctx.stroke(wave, with: .color(accent), lineWidth: 1.4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(StudioPalette.borderStrong, lineWidth: 1))
        .onReceive(timer) { _ in
            var frame = RedbirdScopeFrame()
            if engine.kernel.copyScope(into: &frame), frame.bucketCount > 0 {
                let n = min(256, Int(frame.bucketCount))
                var mins = [Float](repeating: 0, count: n)
                var maxs = [Float](repeating: 0, count: n)
                withUnsafeBytes(of: frame.minimum) { raw in
                    let ptr = raw.bindMemory(to: Float.self)
                    for i in 0..<n { mins[i] = ptr[i] }
                }
                withUnsafeBytes(of: frame.maximum) { raw in
                    let ptr = raw.bindMemory(to: Float.self)
                    for i in 0..<n { maxs[i] = ptr[i] }
                }
                minimums = mins
                maximums = maxs
            }
        }
    }
}

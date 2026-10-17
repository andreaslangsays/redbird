import RedbirdCore
import SwiftUI
import AppKit

/// High-performance Metal-accelerated RetroKnob with authentic tactile skeuomorphism,
/// shift-key precision control, floating value tooltip, and multi-size rendering.
public struct RetroKnob: View {
    public let title: String
    @Binding public var value: Float // 0.0 to 1.0
    public let diameter: CGFloat
    public let defaultValue: Float
    public var valueFormatter: ((Float)->String)? = nil
    public var onValueChanged: ((Float) -> Void)? = nil

    @State private var isDragging: Bool = false
    @State private var isHovering: Bool = false

    public init(
        title: String = "",
        value: Binding<Float>,
        diameter: CGFloat = 26,
        defaultValue: Float = 0.5,
        onValueChanged: ((Float) -> Void)? = nil,
        valueFormatter: ((Float)->String)? = nil
    ) {
        self.title = title
        self._value = value
        self.diameter = diameter
        self.defaultValue = defaultValue
        self.onValueChanged = onValueChanged
        self.valueFormatter = valueFormatter
    }

    public var body: some View {
        VStack(spacing: 1.5) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 7.0, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.15))
                    .lineLimit(1)
            }

            ZStack {
                // Floating precision value tooltip during drag
                if isDragging {
                    VStack {
                        Text(valueFormatter?(value) ?? "\(Int(round(value * 100)))%")
                            .font(.system(size: 8, weight: .black, design: .monospaced))
                            .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.2))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.black.opacity(0.85))
                                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                            )
                            .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                            .offset(y: -(diameter / 2 + 13))
                            .zIndex(100)
                    }
                    .transition(.opacity)
                }

                KnobFace(value:value,diameter:diameter,isDragging:isDragging,isHovering:isHovering).equatable()
            }
            .contentShape(Rectangle())
            .overlay(NativeControlSurface(kind:.knob,logicalHeight:diameter+(diameter<16 ? 5 : 8),value:$value,defaultValue:defaultValue,onValueChanged:onValueChanged,onTrackingChanged:{ isDragging=$0 },onHoverChanged:{ isHovering=$0 }))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title.isEmpty ? "Instrumentregler" : title)
            .accessibilityValue(valueFormatter?(value) ?? "\(Int((value*100).rounded())) Prozent")
            .accessibilityAdjustableAction { direction in
                value = max(0,min(1,value+(direction == .increment ? 0.02 : -0.02)));onValueChanged?(value)
            }
        }
    }
}

private struct KnobFace: View, Equatable {
    let value: Float, diameter: CGFloat, isDragging: Bool, isHovering: Bool
    var body: some View {
        if let frame = FilmstripAtlas.shared.knobFrame(value: value, diameter: diameter) {
            ZStack {
                Image(decorative: frame, scale: 2.0)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: diameter, height: diameter)
                
                if isHovering || isDragging {
                    Circle()
                        .stroke(Color.orange.opacity(isDragging ? 0.8 : 0.4), lineWidth: 0.8)
                        .frame(width: diameter, height: diameter)
                }
            }
            .frame(width: diameter, height: diameter)
        } else {
            // Fallback to vector canvas
            Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = diameter / 2
                    let val = max(0.0, min(1.0, Double(value)))

                    // 1. Perimeter tick marks
                    let isSmall = diameter < 16
                    let numTicks = isSmall ? 5 : 9
                    let tickDist = radius + (isSmall ? 2.0 : 3.5)
                    let tickSize: CGFloat = isSmall ? 1.0 : 1.5

                    for i in 0..<numTicks {
                        let frac = Double(i) / Double(numTicks - 1)
                        let angleDeg = -135.0 + frac * 270.0 - 90.0
                        let angleRad = angleDeg * .pi / 180.0
                        let tickX = center.x + tickDist * cos(angleRad)
                        let tickY = center.y + tickDist * sin(angleRad)

                        let tickColor = (isDragging && frac <= val) ? Color(red: 0.95, green: 0.65, blue: 0.2) : Color(white: 0.35)
                        context.fill(
                            Path(ellipseIn: CGRect(x: tickX - tickSize / 2, y: tickY - tickSize / 2, width: tickSize, height: tickSize)),
                            with: .color(tickColor)
                        )
                    }

                    // 2. Drop shadow
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius + 1.2, width: diameter, height: diameter)),
                        with: .color(Color.black.opacity(0.40))
                    )

                    // 3. Milled metallic outer ring (specular luster)
                    let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)
                    let outerGradient = Gradient(colors: [
                        Color(white: 0.60),
                        Color(white: 0.22),
                        Color(white: 0.68),
                        Color(white: 0.18)
                    ])
                    context.fill(
                        Path(ellipseIn: outerRect),
                        with: .linearGradient(outerGradient, startPoint: CGPoint(x: outerRect.minX, y: outerRect.minY), endPoint: CGPoint(x: outerRect.maxX, y: outerRect.maxY))
                    )

                    // Hover / active glow highlight ring
                    if isHovering || isDragging {
                        context.stroke(
                            Path(ellipseIn: outerRect),
                            with: .color(Color.orange.opacity(isDragging ? 0.8 : 0.4)),
                            lineWidth: 0.8
                        )
                    }

                    // 4. Brushed aluminum inner face
                    let innerMargin: CGFloat = isSmall ? 1.5 : 2.2
                    let innerRadius = max(2.0, radius - innerMargin)
                    let innerRect = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
                    let innerGradient = Gradient(colors: [
                        Color(white: 0.96),
                        Color(white: 0.78),
                        Color(white: 0.60),
                        Color(white: 0.38)
                    ])
                    context.fill(
                        Path(ellipseIn: innerRect),
                        with: .radialGradient(innerGradient, center: center, startRadius: 0, endRadius: innerRadius)
                    )

                    // Inner rim highlight stroke
                    context.stroke(
                        Path(ellipseIn: innerRect),
                        with: .color(Color.white.opacity(0.75)),
                        lineWidth: 0.5
                    )

                    // 5. High-contrast Pointer Line Indicator
                    let pointerAngleDeg = -135.0 + (val * 270.0) - 90.0
                    let pointerAngleRad = pointerAngleDeg * .pi / 180.0
                    let pStartX = center.x + (innerRadius * 0.20) * cos(pointerAngleRad)
                    let pStartY = center.y + (innerRadius * 0.20) * sin(pointerAngleRad)
                    let pEndX = center.x + (innerRadius * 0.94) * cos(pointerAngleRad)
                    let pEndY = center.y + (innerRadius * 0.94) * sin(pointerAngleRad)

                    var pointerPath = Path()
                    pointerPath.move(to: CGPoint(x: pStartX, y: pStartY))
                    pointerPath.addLine(to: CGPoint(x: pEndX, y: pEndY))

                    let pWidth: CGFloat = isSmall ? 1.4 : max(1.6, diameter * 0.08)
                    // Dark base stroke
                    context.stroke(pointerPath, with: .color(Color.black.opacity(0.85)), lineWidth: pWidth + 0.6)
                    // High-contrast bright pointer line
                    let pColor = isDragging ? Color(red: 1.0, green: 0.85, blue: 0.3) : Color.white
                    context.stroke(pointerPath, with: .color(pColor), lineWidth: pWidth)
                }
                .frame(width: diameter + (diameter < 16 ? 5 : 8), height: diameter + (diameter < 16 ? 5 : 8))
        }
    }
}

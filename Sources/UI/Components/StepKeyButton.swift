import RedbirdCore
import SwiftUI

/// Tactile button style with realistic mechanical depression on press
public struct TactileKeyButtonStyle: PrimitiveButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        ImmediateButtonLabel(label:configuration.label,action:configuration.trigger)
    }
}
private struct ImmediateButtonLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let label: PrimitiveButtonStyleConfiguration.Label
    let action: ()->Void
    @State private var pressed=false
    var body: some View {
        label
            .overlay(NativePressSurface(action:action,onPressedChanged:{ pressed=$0 }))
            .scaleEffect(pressed ? 0.94 : 1)
            .offset(y:pressed ? 0.8 : 0)
            .transaction { $0.animation=nil }
            .accessibilityAction { if isEnabled { action() } }
    }
}

/// Vintage mechanical step button with embedded LED indicator,
/// molded keycap bevels, and tactile click response.
public struct StepKeyButton: View {
    public let label: String
    public let icon: String?
    public let isLedOn: Bool
    public let ledColor: LEDColor
    public let width: CGFloat
    public let height: CGFloat
    public let action: () -> Void
    
    public init(
        label: String = "",
        icon: String? = nil,
        isLedOn: Bool = false,
        ledColor: LEDColor = .red,
        width: CGFloat = 20,
        height: CGFloat = 18,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.icon = icon
        self.isLedOn = isLedOn
        self.ledColor = ledColor
        self.width = width
        self.height = height
        self.action = action
    }
    
    public var body: some View {
        Button(action: action) {
            StepKeyFace(label:label,icon:icon,isLedOn:isLedOn,ledColor:ledColor,width:width,height:height).equatable()
        }
        .buttonStyle(TactileKeyButtonStyle())
    }
}

private struct StepKeyFace: View, Equatable {
    let label: String
    let icon: String?
    let isLedOn: Bool
    let ledColor: LEDColor
    let width: CGFloat
    let height: CGFloat
    var body: some View {
            ZStack {
                // Keycap body with bevel gradient and drop shadow
                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(white: 0.95),
                                Color(white: 0.82),
                                Color(white: 0.70)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(Color(white: 0.38), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 0.8, x: 0, y: 1)
                
                VStack(spacing: 1) {
                    RetroLED(isOn: isLedOn, color: ledColor, diameter: 4.2)
                        .padding(.top, 1)
                    
                    if let icon = icon {
                        Text(icon)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(Color(white: 0.15))
                    } else if !label.isEmpty {
                        Text(label)
                            .font(.system(size: 6.5, weight: .black, design: .monospaced))
                            .foregroundColor(Color(white: 0.15))
                    }
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
    }
}

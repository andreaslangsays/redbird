import RedbirdCore
import SwiftUI
import AppKit

/// High-precision Retro Fader with brushed aluminum cap, scale marks,
/// Shift fine-tuning, floating dB tooltip, and double-click reset.
public struct RetroFader: View {
    public let title: String
    @Binding public var value: Float // 0.0 to 1.0
    public let height: CGFloat
    public let width: CGFloat
    public let defaultValue: Float
    
    @State private var isDragging: Bool = false
    
    public init(
        title: String = "",
        value: Binding<Float>,
        height: CGFloat = 65,
        width: CGFloat = 16,
        defaultValue: Float = 0.8
    ) {
        self.title = title
        self._value = value
        self.height = height
        self.width = width
        self.defaultValue = defaultValue
    }
    
    public var body: some View {
        VStack(spacing: 2) {
            if !title.isEmpty {
                Text(title)
                    .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.15))
            }
            
            ZStack(alignment: .bottom) {
                // Floating dB value tooltip during drag
                if isDragging {
                    let dbVal = (value > 0.001) ? 20.0 * log10(Double(value) / 0.8) : -60.0
                    let dbText = (value > 0.001) ? String(format: "%+.1f dB", dbVal) : "-∞ dB"
                    Text(dbText)
                        .font(.system(size: 7.5, weight: .black, design: .monospaced))
                        .foregroundColor(Color(red: 1.0, green: 0.85, blue: 0.2))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.black.opacity(0.85))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.3), lineWidth: 0.5))
                        )
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                        .offset(y: -height - 12)
                        .zIndex(100)
                        .transition(.opacity)
                }
                
                FaderFace(value: value, height: height, width: width, isDragging: isDragging).equatable()
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .overlay(NativeControlSurface(kind:.fader(height:Double(height)),logicalHeight:height,value:$value,defaultValue:defaultValue,onTrackingChanged:{ isDragging=$0 }))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title.isEmpty ? "Lautstärke" : title)
            .accessibilityValue("\(Int(value*100)) Prozent")
            .accessibilityAdjustableAction { direction in
                value = max(0,min(1,value+(direction == .increment ? 0.02 : -0.02)))
            }
            .focusable()
            .onMoveCommand { direction in
                value = max(0,min(1,value+(direction == .up || direction == .right ? 0.02 : -0.02)))
            }
            .help("Klick oder ziehen; Umschalt für Feinjustierung, Doppelklick zum Zurücksetzen")
        }
    }
}

private struct FaderFace: View, Equatable {
    let value: Float
    let height: CGFloat
    let width: CGFloat
    let isDragging: Bool
    var body: some View {
        ZStack(alignment:.bottom) {
                // Background slot track
                RoundedRectangle(cornerRadius: 1.0)
                    .fill(Color(white: 0.08))
                    .frame(width: 3, height: height)
                    .overlay(
                        RoundedRectangle(cornerRadius: 1.0)
                            .stroke(Color(white: 0.25), lineWidth: 0.5)
                    )
                
                // Scale tick marks along the side
                HStack(spacing: 3) {
                    VStack(spacing: height / 6.5) {
                        ForEach(0..<6, id: \.self) { _ in
                            Rectangle()
                                .fill(Color(white: 0.35))
                                .frame(width: 2, height: 1)
                        }
                    }
                    Spacer().frame(width: 3)
                    VStack(spacing: height / 6.5) {
                        ForEach(0..<6, id: \.self) { _ in
                            Rectangle()
                                .fill(Color(white: 0.35))
                                .frame(width: 2, height: 1)
                        }
                    }
                }
                .frame(height: height)
                
                // Draggable fader cap
                let capHeight: CGFloat = 14
                let capWidth: CGFloat = 11
                let clampedValue = max(0.0, min(1.0, value))
                let travel = height - capHeight
                let yOffset = -(CGFloat(clampedValue) * travel)
                
                ZStack {
                    // Drop shadow
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.black.opacity(0.55))
                        .frame(width: capWidth, height: capHeight)
                        .offset(y: 1.0)
                    
                    // Fader knob body (brushed metal look)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(white: 0.65),
                                    Color(white: 0.30),
                                    Color(white: 0.50),
                                    Color(white: 0.25)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: capWidth, height: capHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 1.5)
                                .stroke(isDragging ? Color.orange.opacity(0.8) : Color(white: 0.70), lineWidth: 0.5)
                        )
                    
                    // Grip lines
                    HStack(spacing: 1.0) {
                        Rectangle().fill(Color.black.opacity(0.35)).frame(width: 0.8, height: capHeight - 4)
                        Rectangle().fill(Color.black.opacity(0.35)).frame(width: 0.8, height: capHeight - 4)
                    }
                    
                    // Crisp white center line indicator
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: capWidth - 2, height: 1.2)
                        .shadow(color: .black.opacity(0.8), radius: 0.5, y: 0.5)
                }
                .offset(y: yOffset)
        }
        .frame(width: width, height: height)
    }
}

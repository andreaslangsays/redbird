import RedbirdCore
import SwiftUI

/// Authentic Acid Bass 13-Key Mini Keyboard with integrated note LEDs
public struct MiniKeyboard: View {
    public let activeNoteIndex: Int // 0 to 12 (active pitch for the current step)
    public let onSelectNote: (Int) -> Void
    
    // Key geometry
    private let whiteKeyWidth: CGFloat = 16
    private let whiteKeyHeight: CGFloat = 38
    private let blackKeyWidth: CGFloat = 11
    private let blackKeyHeight: CGFloat = 22
    
    public init(activeNoteIndex: Int, onSelectNote: @escaping (Int) -> Void) {
        self.activeNoteIndex = activeNoteIndex
        self.onSelectNote = onSelectNote
    }
    
    // White keys: C(0), D(2), E(4), F(5), G(7), A(9), B(11), C'(12)
    private let whiteKeyNotes = [0, 2, 4, 5, 7, 9, 11, 12]
    
    // Black keys with their slot positions:
    // C#(1) after C(0) -> slot 0
    // D#(3) after D(2) -> slot 1
    // F#(6) after F(5) -> slot 3
    // G#(8) after G(7) -> slot 4
    // A#(10) after A(9) -> slot 5
    private let blackKeyData: [(note: Int, whiteKeySlot: Int)] = [
        (1, 0),
        (3, 1),
        (6, 3),
        (8, 4),
        (10, 5)
    ]
    
    public var body: some View {
        ZStack(alignment: .topLeading) {
            // White keys row
            HStack(spacing: 1.5) {
                ForEach(whiteKeyNotes, id: \.self) { note in
                    WhiteKeyView(
                        isLedOn: activeNoteIndex == note,
                        width: whiteKeyWidth,
                        height: whiteKeyHeight
                    ) {
                        onSelectNote(note)
                    }
                }
            }
            
            // Black keys overlay
            ForEach(blackKeyData, id: \.note) { item in
                let xOffset = CGFloat(item.whiteKeySlot) * (whiteKeyWidth + 1.5) + whiteKeyWidth - (blackKeyWidth / 2) + 0.75
                BlackKeyView(
                    isLedOn: activeNoteIndex == item.note,
                    width: blackKeyWidth,
                    height: blackKeyHeight
                ) {
                    onSelectNote(item.note)
                }
                .offset(x: xOffset, y: 0)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(white: 0.12))
                .shadow(color: .black.opacity(0.8), radius: 1, x: 0, y: 1)
        )
    }
}

private struct WhiteKeyView: View {
    let isLedOn: Bool
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Spacer()
                RetroLED(isOn: isLedOn, color: .red, diameter: 5)
                    .padding(.bottom, 4)
            }
            .frame(width: width, height: height)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.98), Color(white: 0.88), Color(white: 0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .cornerRadius(2)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(Color(white: 0.4), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.3), radius: 0.5, x: 0, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileKeyButtonStyle())
    }
}

private struct BlackKeyView: View {
    let isLedOn: Bool
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Spacer()
                RetroLED(isOn: isLedOn, color: .red, diameter: 4)
                    .padding(.bottom, 3)
            }
            .frame(width: width, height: height)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.35), Color(white: 0.16), Color(white: 0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .cornerRadius(2)
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(Color.black, lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.6), radius: 0.5, x: 0, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileKeyButtonStyle())
    }
}

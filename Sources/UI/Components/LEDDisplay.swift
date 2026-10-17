import RedbirdCore
import SwiftUI

/// Metal-accelerated 7-Segment Retro Digital LED Display using Canvas
public struct LEDDisplay: View {
    public let text: String
    public let digitCount: Int
    public let fontSize: CGFloat
    public let ledColor: Color
    
    public init(
        text: String,
        digitCount: Int = 3,
        fontSize: CGFloat = 16,
        ledColor: Color = Color(red: 1.0, green: 0.15, blue: 0.15)
    ) {
        self.text = text
        self.digitCount = digitCount
        self.fontSize = fontSize
        self.ledColor = ledColor
    }
    
    public var body: some View {
        LEDDisplayFace(text:text,digitCount:digitCount,fontSize:fontSize,ledColor:ledColor).equatable()
    }
}

private struct LEDDisplayFace: View, Equatable {
    let text: String
    let digitCount: Int
    let fontSize: CGFloat
    let ledColor: Color
    public var body: some View {
        let formatted = String(repeating: " ", count: max(0, digitCount - text.count)) + text
        let digitW = fontSize * 0.58
        let spacing = fontSize * 0.18
        let totalW = CGFloat(digitCount) * digitW + CGFloat(max(0, digitCount - 1)) * spacing + fontSize * 0.4
        let totalH = fontSize + fontSize * 0.35
        
        Canvas { context, size in
            // Dark display glass background
            let bgRect = CGRect(origin: .zero, size: size)
            context.fill(Path(roundedRect: bgRect, cornerRadius: 2.5), with: .color(Color(red: 0.08, green: 0.02, blue: 0.02)))
            context.stroke(Path(roundedRect: bgRect, cornerRadius: 2.5), with: .color(Color.black), lineWidth: 1.0)
            
            var xOffset = fontSize * 0.2
            let yOffset = fontSize * 0.18
            let inactiveColor = Color(red: 0.20, green: 0.04, blue: 0.04)
            
            for idx in 0..<digitCount {
                let char: Character = idx < formatted.count ? formatted[formatted.index(formatted.startIndex, offsetBy: idx)] : " "
                let segs = segmentsForChar(char)
                drawDigit(
                    in: &context,
                    origin: CGPoint(x: xOffset, y: yOffset),
                    width: digitW,
                    height: fontSize,
                    segments: segs,
                    activeColor: ledColor,
                    inactiveColor: inactiveColor
                )
                xOffset += digitW + spacing
            }
        }
        .frame(width: totalW, height: totalH)
    }
    
    private func drawDigit(
        in context: inout GraphicsContext,
        origin: CGPoint,
        width w: CGFloat,
        height h: CGFloat,
        segments: [Bool],
        activeColor: Color,
        inactiveColor: Color
    ) {
        let t = h * 0.12 // segment thickness
        let halfH = (h - t * 2) / 2
        
        // Seg 0: Top Horizontal (A)
        drawHorizSegment(&context, rect: CGRect(x: origin.x + t * 0.3, y: origin.y, width: w - t * 0.6, height: t), isLit: segments[0], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 1: Top Right Vertical (B)
        drawVertSegment(&context, rect: CGRect(x: origin.x + w - t, y: origin.y + t * 0.4, width: t, height: halfH), isLit: segments[1], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 2: Bottom Right Vertical (C)
        drawVertSegment(&context, rect: CGRect(x: origin.x + w - t, y: origin.y + t + halfH, width: t, height: halfH), isLit: segments[2], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 3: Bottom Horizontal (D)
        drawHorizSegment(&context, rect: CGRect(x: origin.x + t * 0.3, y: origin.y + h - t, width: w - t * 0.6, height: t), isLit: segments[3], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 4: Bottom Left Vertical (E)
        drawVertSegment(&context, rect: CGRect(x: origin.x, y: origin.y + t + halfH, width: t, height: halfH), isLit: segments[4], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 5: Top Left Vertical (F)
        drawVertSegment(&context, rect: CGRect(x: origin.x, y: origin.y + t * 0.4, width: t, height: halfH), isLit: segments[5], activeColor: activeColor, inactiveColor: inactiveColor)
        // Seg 6: Center Horizontal (G)
        drawHorizSegment(&context, rect: CGRect(x: origin.x + t * 0.3, y: origin.y + halfH + t * 0.5, width: w - t * 0.6, height: t), isLit: segments[6], activeColor: activeColor, inactiveColor: inactiveColor)
    }
    
    private func drawHorizSegment(_ context: inout GraphicsContext, rect: CGRect, isLit: Bool, activeColor: Color, inactiveColor: Color) {
        let path = Path(roundedRect: rect, cornerRadius: rect.height / 2)
        context.fill(path, with: .color(isLit ? activeColor : inactiveColor))
    }
    
    private func drawVertSegment(_ context: inout GraphicsContext, rect: CGRect, isLit: Bool, activeColor: Color, inactiveColor: Color) {
        let path = Path(roundedRect: rect, cornerRadius: rect.width / 2)
        context.fill(path, with: .color(isLit ? activeColor : inactiveColor))
    }
    
    private func segmentsForChar(_ c: Character) -> [Bool] {
        switch c {
        case "0": return [true, true, true, true, true, true, false]
        case "1": return [false, true, true, false, false, false, false]
        case "2": return [true, true, false, true, true, false, true]
        case "3": return [true, true, true, true, false, false, true]
        case "4": return [false, true, true, false, false, true, true]
        case "5": return [true, false, true, true, false, true, true]
        case "6": return [true, false, true, true, true, true, true]
        case "7": return [true, true, true, false, false, false, false]
        case "8": return [true, true, true, true, true, true, true]
        case "9": return [true, true, true, true, false, true, true]
        case "-": return [false, false, false, false, false, false, true]
        default:  return [false, false, false, false, false, false, false]
        }
    }
}

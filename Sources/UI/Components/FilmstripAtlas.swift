import Foundation
import CoreGraphics
import AppKit

/// Ultra-performant O(1) Filmstrip Atlas inspired by Redbird's CFilmStrip / CBitmapSequence.
/// Pre-slices and caches pre-rendered knob and fader animation frames to eliminate all runtime vector math,
/// path rasterization, trigonometric calculations, and gradient shader overhead in the UI render loop.
public final class FilmstripAtlas: @unchecked Sendable {
    public static let shared = FilmstripAtlas()
    
    // Original 1997 authentic frames (from Redbird resources)
    private var originalSmallKnobFrames: [CGImage] = [] // 12062.png (30 frames)
    private var originalFaderFrames: [CGImage] = []     // 12557.png (33 frames)
    
    // High-resolution multi-sampled Retina frame cache (31 frames per diameter)
    private var retinaKnobCache: [Int: [CGImage]] = [:]
    private let lock = NSLock()
    
    private init() {
        loadOriginalStrips()
        prewarmRetinaKnobs()
    }
    
    // MARK: - Asset Loading & Slicing
    private func loadOriginalStrips() {
        // Look in main bundle or module resources
        let candidateURLs = [
            Bundle.main.url(forResource: "12062", withExtension: "png", subdirectory: "Assets/Original"),
            Bundle.main.url(forResource: "12062", withExtension: "png"),
            Bundle.allBundles.compactMap { $0.url(forResource: "12062", withExtension: "png", subdirectory: "Assets/Original") }.first,
            Bundle.allBundles.compactMap { $0.url(forResource: "12062", withExtension: "png") }.first
        ].compactMap { $0 }
        
        if let url = candidateURLs.first, let provider = CGDataProvider(url: url as CFURL),
           let image = CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
            originalSmallKnobFrames = sliceVerticalStrip(image: image, frameCount: 30, frameHeight: 17)
        }
        
        let faderURLs = [
            Bundle.main.url(forResource: "12557", withExtension: "png", subdirectory: "Assets/Original"),
            Bundle.main.url(forResource: "12557", withExtension: "png"),
            Bundle.allBundles.compactMap { $0.url(forResource: "12557", withExtension: "png", subdirectory: "Assets/Original") }.first,
            Bundle.allBundles.compactMap { $0.url(forResource: "12557", withExtension: "png") }.first
        ].compactMap { $0 }
        
        if let url = faderURLs.first, let provider = CGDataProvider(url: url as CFURL),
           let image = CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
            originalFaderFrames = sliceVerticalStrip(image: image, frameCount: 33, frameHeight: 24)
        }
    }
    
    private func sliceVerticalStrip(image: CGImage, frameCount: Int, frameHeight: Int) -> [CGImage] {
        var frames: [CGImage] = []
        let width = image.width
        for i in 0..<frameCount {
            let y = i * frameHeight
            let rect = CGRect(x: 0, y: y, width: width, height: frameHeight)
            if let crop = image.cropping(to: rect) {
                frames.append(crop)
            }
        }
        return frames
    }
    
    // MARK: - Retina Pre-rendering (31 pre-baked frames for standard diameters)
    private func prewarmRetinaKnobs() {
        for dia in [16, 20, 26, 32] {
            retinaKnobCache[dia] = renderKnobFilmstrip(diameter: CGFloat(dia), frameCount: 31)
        }
    }
    
    private func renderKnobFilmstrip(diameter: CGFloat, frameCount: Int) -> [CGImage] {
        var frames: [CGImage] = []
        let scale: CGFloat = 2.0 // @2x Retina backing
        let pixelSize = Int(ceil(diameter * scale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        
        for f in 0..<frameCount {
            let frac = Double(f) / Double(max(1, frameCount - 1))
            guard let context = CGContext(
                data: nil,
                width: pixelSize,
                height: pixelSize,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            
            context.scaleBy(x: scale, y: scale)
            let center = CGPoint(x: diameter / 2.0, y: diameter / 2.0)
            let radius = diameter / 2.0
            
            // 1. Drop Shadow
            context.setFillColor(CGColor(gray: 0.0, alpha: 0.35))
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius + 1.0, width: diameter, height: diameter))
            
            // 2. Milled outer ring
            context.setFillColor(CGColor(gray: 0.38, alpha: 1.0))
            context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter))
            
            // 3. Brushed aluminum inner face
            let isSmall = diameter < 18
            let innerMargin: CGFloat = isSmall ? 1.5 : 2.2
            let innerRadius = max(2.0, radius - innerMargin)
            context.setFillColor(CGColor(gray: 0.82, alpha: 1.0))
            context.fillEllipse(in: CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2))
            
            // 4. Center jewel / indent
            let jewelRadius = max(1.5, innerRadius * 0.45)
            context.setFillColor(CGColor(gray: 0.25, alpha: 1.0))
            context.fillEllipse(in: CGRect(x: center.x - jewelRadius, y: center.y - jewelRadius, width: jewelRadius * 2, height: jewelRadius * 2))
            
            // 5. High-contrast needle pointer indicator notch (0.5 = 12 o'clock straight UP)
            let angleDeg = 90.0 + (0.5 - frac) * 270.0
            let angleRad = angleDeg * .pi / 180.0
            let notchStart = jewelRadius + 1.0
            let notchEnd = innerRadius - 0.5
            let x1 = center.x + notchStart * cos(angleRad)
            let y1 = center.y + notchStart * sin(angleRad)
            let x2 = center.x + notchEnd * cos(angleRad)
            let y2 = center.y + notchEnd * sin(angleRad)
            
            context.setStrokeColor(CGColor(red: 1.0, green: 0.55, blue: 0.05, alpha: 1.0)) // Authentic Roland orange/red notch
            context.setLineWidth(isSmall ? 1.2 : 1.8)
            context.setLineCap(.round)
            context.strokeLineSegments(between: [CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2)])
            
            if let image = context.makeImage() {
                frames.append(image)
            }
        }
        return frames
    }
    
    // MARK: - Public O(1) Frame Access
    
    /// Returns the exact pre-rendered knob CGImage slice in O(1) time.
    public func knobFrame(value: Float, diameter: CGFloat, useOriginal1997: Bool = false) -> CGImage? {
        let clamped = max(0.0, min(1.0, value))
        
        // 1997 authentic original strip
        if useOriginal1997 && !originalSmallKnobFrames.isEmpty {
            let idx = min(originalSmallKnobFrames.count - 1, Int(round(clamped * Float(originalSmallKnobFrames.count - 1))))
            return originalSmallKnobFrames[idx]
        }
        
        // High-DPI Retina pre-rendered cache
        let key = Int(round(diameter))
        lock.lock()
        var frames = retinaKnobCache[key]
        if frames == nil {
            frames = renderKnobFilmstrip(diameter: diameter, frameCount: 31)
            retinaKnobCache[key] = frames
        }
        lock.unlock()
        
        guard let list = frames, !list.isEmpty else { return nil }
        let idx = min(list.count - 1, Int(round(clamped * Float(list.count - 1))))
        return list[idx]
    }
    
    /// Returns the pre-rendered fader frame in O(1) time.
    public func faderFrame(value: Float) -> CGImage? {
        guard !originalFaderFrames.isEmpty else { return nil }
        let clamped = max(0.0, min(1.0, value))
        let idx = min(originalFaderFrames.count - 1, Int(round(clamped * Float(originalFaderFrames.count - 1))))
        return originalFaderFrames[idx]
    }
}

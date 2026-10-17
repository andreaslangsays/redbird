import Foundation
/// Shared interaction geometry; all positions are local SwiftUI coordinates.
enum FaderInteraction {
    static func startValue(current: Float, at y: Double, height: Double) -> Float {
        let center = height-8-Double(max(0,min(1,current)))*max(1,height-16)
        return abs(y-center) <= 8 ? current : value(at: y, height: height)
    }
    static func value(at y: Double, height: Double) -> Float {
        Float(max(0,min(1,(height-8-y)/max(1,height-16))))
    }
    static func drag(start: Float, translation: Double, height: Double, fine: Bool) -> Float {
        max(0,min(1,start-Float(translation/max(1,height-16))*(fine ? 0.25 : 1)))
    }
}

import SwiftUI
import RedbirdCore

struct RackSynthPalette {
    let surface: Color
    let foreground: Color
    let accent: Color
    let dark: Bool
}

enum RackSynthCatalog {
    static func palette(kind: SynthEngineKind) -> RackSynthPalette {
        switch kind {
        case .tb303: return .init(surface: Color(white: 0.74), foreground: Color(white: 0.12), accent: RackDesign.cyan, dark: false)
        case .mini3: return .init(surface: Color(red: 0.55, green: 0.39, blue: 0.24), foreground: Color(white: 0.94), accent: Color(red: 1, green: 0.74, blue: 0.37), dark: true)
        case .junoDCO: return .init(surface: Color(red: 0.23, green: 0.29, blue: 0.36), foreground: Color(white: 0.94), accent: Color(red: 0.56, green: 0.82, blue: 0.9), dark: true)
        case .supersaw: return .init(surface: Color(red: 0.28, green: 0.39, blue: 0.53), foreground: Color(white: 0.94), accent: Color(red: 0.67, green: 0.83, blue: 1), dark: true)
        case .fm2: return .init(surface: Color(red: 0.39, green: 0.30, blue: 0.49), foreground: Color(white: 0.94), accent: Color(red: 0.86, green: 0.68, blue: 1), dark: true)
        case .wavetable: return .init(surface: Color(red: 0.19, green: 0.39, blue: 0.40), foreground: Color(white: 0.94), accent: Color(red: 0.49, green: 0.92, blue: 0.83), dark: true)
        }
    }
    static func hasWaveformSelector(kind: SynthEngineKind) -> Bool { kind == .tb303 }
    static func controls(kind: SynthEngineKind, unit: Int) -> [RackControlDescriptor<TB303State>] {
        precondition((0..<2).contains(unit))
        let ids: [ParameterID] = unit == 0
            ? [.s1Tune,.s1Cutoff,.s1Resonance,.s1EnvMod,.s1Decay,.s1Accent,.s1Attack,.s1Sustain,.s1Release,.s1Shape,.s1Spread,.s1Motion]
            : [.s2Tune,.s2Cutoff,.s2Resonance,.s2EnvMod,.s2Decay,.s2Accent,.s2Attack,.s2Sustain,.s2Release,.s2Shape,.s2Spread,.s2Motion]
        let common: [RackControlDescriptor<TB303State>] = [
            .init("TUNE",ids[0],\.tune,\.$tune), .init("CUTOFF",ids[1],\.cutoff,\.$cutoff),
            .init("RESO",ids[2],\.resonance,\.$resonance), .init("ENV MOD",ids[3],\.envMod,\.$envMod),
            .init("DECAY",ids[4],\.decay,\.$decay), .init(kind == .tb303 ? "ACCENT" : "LEVEL",ids[5],\.accent,\.$accent)
        ]
        guard kind != .tb303 else { return common }
        return common + [
            .init("ATTACK",ids[6],\.attack,\.$attack,0.01), .init("SUSTAIN",ids[7],\.sustain,\.$sustain,0.75),
            .init("RELEASE",ids[8],\.release,\.$release,0.2), .init(kind.shapeTitle.uppercased(),ids[9],\.shape,\.$shape),
            .init(kind.spreadTitle.uppercased(),ids[10],\.spread,\.$spread,0.35), .init(kind.motionTitle.uppercased(),ids[11],\.motion,\.$motion,0.3)
        ]
    }
    static func formattedValue(kind: SynthEngineKind, parameter: ParameterID, value: Float) -> String {
        let v = max(0, min(1, value))
        if kind != .tb303, (parameter == .s1Accent || parameter == .s2Accent), v == 0 { return "Stumm" }
        switch parameter {
        case .s1Tune,.s2Tune: return kind == .tb303 ? OriginalInstrumentControls.bassTuningText(v) : String(format: "%+.1f st", (v - 0.5) * 24)
        case .s1Attack,.s2Attack: return String(format: "%.0f ms", (0.001 + 3*v*v)*1000)
        case .s1Release,.s2Release: return String(format: "%.0f ms", (0.005 + 4*v*v)*1000)
        case .s1Decay,.s2Decay:
            if kind != .tb303 { return String(format: "%.0f ms", (0.02 + 2*v*v)*1000) }
        case .s1Shape,.s2Shape:
            if kind == .fm2 { return "\(1 + min(7, Int(v * 8))):1" }
            if kind == .junoDCO { return String(format: "%.0f %%", 10 + 80*v) }
        case .s1Spread,.s2Spread:
            if kind == .fm2 { return String(format: "%.2f", v * 8) }
        default: break
        }
        return String(format: "%.0f %%", v * 100)
    }
}

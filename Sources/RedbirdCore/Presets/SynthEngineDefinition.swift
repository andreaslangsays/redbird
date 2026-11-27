public extension SynthEngineKind {
    var lfoRateParameter: ParameterID? {
        switch self {
        case .junoDCO: return .lfoRateJunoDCO
        case .wavetable: return .lfoRateWavetable
        default: return nil
        }
    }

    var synthesisType: String {
        switch self {
        case .tb303: return "OpenRB · ReBirth 2.0 · monophon"
        case .mini3: return "Subtraktiv · 3 VCOs · 5 Stimmen"
        case .junoDCO: return "Subtraktiv · DCO mit Suboszillator · 5 Stimmen"
        case .supersaw: return "Subtraktiv · 7 verstimmte Oszillatoren · 5 Stimmen"
        case .fm2: return "Phasenmodulation · 2 Operatoren · 5 Stimmen"
        case .wavetable: return "Wavetable-Morphing · 5 Stimmen"
        }
    }

    var oscillatorDefinition: String {
        switch self {
        case .tb303: return "Der Wave-Schalter wählt Sägezahn oder Rechteck. OpenRB berechnet die Stimme intern mit 44,1 kHz."
        case .mini3: return "Zwei gegeneinander verstimmte Hauptoszillatoren und ein dritter eine Oktave tiefer. Osc Mix blendet PolyBLEP-Sägezahn und 22-%-Puls. Osc 3 Level mischt die tiefe Stimme dazu."
        case .junoDCO: return "Sägezahn und Puls zu gleichen Teilen plus Rechteck-Suboszillator eine Oktave tiefer. Pulse Width stellt 10–90 % Tastgrad ein. Der Hochpass entfernt den Gleichanteil vor der weiteren Verarbeitung."
        case .supersaw: return "Sieben PolyBLEP-Sägezähne, davon einer in der Mitte und drei verstimmte Paare. Center Mix gewichtet Mitte und Seiten. Stereo Width verteilt die Paare auf das Stereobild."
        case .fm2: return "Sinus-Träger mit sinusförmigem Phasenmodulator. FM Ratio wählt 1:1 bis 8:1. FM Index regelt den Hub, Harmonics moduliert zusätzliche Phasenanteile."
        case .wavetable: return "Wave Position morpht zwischen Sinus, Dreieck, Rechteck und Sägezahn. Das harmonische Band folgt der Tonhöhe. Ein Sinus-Suboszillator liegt eine Oktave tiefer."
        }
    }

    var modulationDefinition: String {
        switch self {
        case .tb303: return "Slide verbindet Tonhöhen über gebundene Noten. Filterhüllkurve und Accent modulieren das Tiefpassfilter."
        case .mini3: return "Tonhöhe und Glide steuern die VCOs. Eine abklingende Filterhüllkurve steuert den Cutoff. Die ADSR-Hüllkurve steuert den VCA. Kein eigener LFO."
        case .junoDCO: return "Tonhöhe und Glide steuern den DCO. Die Filterhüllkurve steuert den Cutoff, die ADSR-Hüllkurve den VCA. Ein Dreieck-LFO moduliert die Stereodelays des Chorus hinter VCF und VCA."
        case .supersaw: return "Tonhöhe und Glide steuern die sieben Oszillatoren. Die Filterhüllkurve steuert die Filter des Mittensignals und des Seitensignals. Beide laufen über die ADSR-Lautstärke. Kein eigener LFO."
        case .fm2: return "Die Filterhüllkurve moduliert Cutoff und Phasenhub. Der Träger speist das resonante Filter und den ADSR-VCA. Kein eigener LFO."
        case .wavetable: return "Sinus-LFO und Filterhüllkurve modulieren die Tabellenposition. Die Filterhüllkurve steuert zusätzlich den Cutoff. Die ADSR-Hüllkurve steuert den VCA."
        }
    }

    func signalPath(filterAfterVCA: Bool) -> String {
        let stages = filterAfterVCA ? "VCA → VCF" : "VCF → VCA"
        switch self {
        case .tb303: return "Oszillator → Vorfilter → Resonanzfilter → DC-Blocker → Mixer"
        case .mini3: return "3 VCOs → Oszillatormischer → \(stages) → Mixer"
        case .junoDCO: return "DCO + Sub → DC-Hochpass → \(stages) → Stereo-Chorus → Mixer"
        case .supersaw: return "7 Sägezähne → Mitte/Seite → \(stages) → Stereo-Summe → Mixer"
        case .fm2: return "Modulator ↝ Träger → \(stages) → Mixer"
        case .wavetable: return "Wavetable + Sub → \(stages) → Mixer"
        }
    }
}

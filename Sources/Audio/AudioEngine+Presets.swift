import Foundation
import RedbirdCore

@MainActor extension AudioEngine {
    func instrumentPreset(unit: Int, name: String) throws -> InstrumentSoundPreset {
        guard soundEngineBackend == .cxxDirect, (0..<4).contains(unit) else { throw RackDocumentError.invalid("Preset-Export benötigt die produktive C++-Engine und ein gültiges Instrument.") }
        let family: InstrumentFamily = unit < 2 ? .tb303 : unit == 2 ? .tr808 : .tr909
        var kit: DrumKitManifest?
        if family != .tb303 {
            if let id = builtinModID(unit: unit), let mod = BuiltinModCatalog.preset(id: id) { kit = mod.kit(family) }
            else if usesFactoryKit(family) { kit = .original(family) }
            else { throw RackDocumentError.invalid("Eigene Drumkits werden im Drumkit-Editor als .redbirdkit gesichert. Wähle für dieses Instrument-Preset ein Werkssample-Set oder ein Mod-Klangset.") }
        }
        let offset: UInt32 = unit == 1 ? 0x1000 : 0
        let addresses = Set(family.soundIDs.map { UInt32($0.nativeParameter!.rawValue) })
        let parameters = parameterBindings().compactMap { binding -> StoredParameter? in
            let address = UInt32(binding.id.nativeParameter!.rawValue)
            guard address >= offset, addresses.contains(address - offset) else { return nil }
            return .init(address: address - offset, value: binding.read())
        }
        var preset = InstrumentSoundPreset(metadata: .init(name: name), family: family, engine: family == .tb303 ? .cxx303 : .cxxDrums,
                                           parameters: parameters, kit: kit)
        if unit < 2 { let patch = unit == 0 ? synth1State.synthPatch : synth2State.synthPatch; preset.engine = patch.kind.descriptor; if patch.kind != .tb303 { preset.synthPatch = patch } }
        if unit == 3 {
            let patch = tr909State.linnDrumPatch
            preset.engine = patch.engine.descriptor
            if patch != LinnDrumPatch() { preset.linnDrumPatch = patch }
        }
        try preset.validate(); return preset
    }
    func rackPreset(name: String) throws -> RackSoundPreset {
        let instruments = try (0..<4).map { try instrumentPreset(unit: $0, name: ["TB-303 1", "TB-303 2", "TR-808", "TR-909"][$0]) }
        let ids = Set(PresetParameterSchema.mixerEffectsIDs)
        let mixer = parameterBindings().filter { ids.contains($0.id) }.map { StoredParameter(address: UInt32($0.id.nativeParameter!.rawValue), value: $0.read()) }
        var preset = RackSoundPreset(metadata: .init(name: name), instruments: instruments, mixerEffects: mixer)
        preset.mixerConfiguration=mixerState.configuration
        try preset.validate(); return preset
    }
    /// Full validation and compatibility checks precede any model/transport change.
    func restorePreset(_ document: PresetDocument, unit: Int?) throws {
        try document.validate()
        guard soundEngineBackend == .cxxDirect else { throw RackDocumentError.invalid("Dieses Preset benötigt die produktive C++-Engine.") }
        var assignments: [StoredParameter] = []
        var kitIDs = loadedModIDs
        switch document.kind {
        case .instrument:
            guard let unit, (0..<4).contains(unit), let preset = document.instrument else { throw RackDocumentError.invalid("Zielinstrument fehlt.") }
            try checkCompatible(preset, unit: unit)
            assignments = translated(preset, unit: unit)
            if let kit = preset.kit { kitIDs[unit - 2] = kit.builtinLibrary == .factorySamples ? nil : kit.builtinLibrary.id }
        case .rack:
            guard let preset = document.rack else { throw RackDocumentError.invalid("Rack-Preset fehlt.") }
            guard preset.effectsEngine == .cxxEffects else { throw RackDocumentError.invalid("Diese Effekt-Engine ist noch nicht verfügbar.") }
            for i in 0..<4 { try checkCompatible(preset.instruments[i], unit: i); assignments += translated(preset.instruments[i], unit: i) }
            for i in 2..<4 { if let kit = preset.instruments[i].kit { kitIDs[i - 2] = kit.builtinLibrary == .factorySamples ? nil : kit.builtinLibrary.id } }
            assignments += preset.mixerEffects
        case .kit:
            throw RackDocumentError.invalid("Drumkit-Pakete öffnest du im Drumkit-Editor.")
        }
        if document.kind == .rack || (unit ?? 0) >= 2 { try restoreBuiltinKits(kitIDs, unit: document.kind == .rack ? nil : unit) }
        // AU host controls have their own dirty queue. Finish the take before a preset
        // recall so the imported control batch cannot be mistaken for live gestures.
        if audioUnitHost != nil { try automationState.session.disarmAll(); automationState.synchronize() }
        controller.withParameterSource(.restore) {
        if document.kind == .rack { restoreMixer(document.rack?.mixerConfiguration) }
        let synthUnits = document.kind == .rack ? [0, 1] : (unit.map { $0 < 2 ? [$0] : [] } ?? [])
        withSynthControlRestore(units: synthUnits) {
            if document.kind == .instrument, let unit, unit < 2, let preset = document.instrument {
                if unit == 0 { synth1State.synthPatch = preset.synthPatch ?? SynthPatch() } else { synth2State.synthPatch = preset.synthPatch ?? SynthPatch() }
            } else if document.kind == .instrument, unit == 3, let preset = document.instrument {
                tr909State.linnDrumPatch = preset.linnDrumPatch ?? LinnDrumPatch()
            } else if let rack = document.rack {
                synth1State.synthPatch = rack.instruments[0].synthPatch ?? SynthPatch(); synth2State.synthPatch = rack.instruments[1].synthPatch ?? SynthPatch()
                tr909State.linnDrumPatch = rack.instruments[3].linnDrumPatch ?? LinnDrumPatch()
            }
            let values = Dictionary(uniqueKeysWithValues: assignments.map { ($0.address, $0.value) })
            if document.kind == .rack {
                synth1State.pcfOn = false; synth2State.pcfOn = false; tr808State.pcfOn = false; tr909State.pcfOn = false
                synth1State.compOn = false; synth2State.compOn = false; tr808State.compOn = false; tr909State.compOn = false; fxState.masterCompOn = false
            }
            for binding in parameterBindings() {
                if let value = values[UInt32(binding.id.nativeParameter!.rawValue)] { binding.write(value) }
            }
        }
        }
    }
    private func checkCompatible(_ preset: InstrumentSoundPreset, unit: Int) throws {
        let expected: InstrumentFamily = unit < 2 ? .tb303 : unit == 2 ? .tr808 : .tr909
        guard preset.family == expected else { throw RackDocumentError.invalid("Preset gehört zu einem anderen Instrumententyp.") }
        let expectedEngine: EngineDescriptor = expected == .tb303
            ? (preset.synthPatch?.kind.descriptor ?? .cxx303)
            : (expected == .tr909 ? (preset.linnDrumPatch?.engine.descriptor ?? .cxxDrums) : .cxxDrums)
        guard preset.engine == expectedEngine else { throw RackDocumentError.invalid("Diese Engine oder Engine-Version ist noch nicht verfügbar: \(preset.engine.id) v\(preset.engine.version).") }
        if let kit = preset.kit {
            guard usesFactoryKit(expected) || builtinModID(unit: unit) != nil else {
                throw RackDocumentError.invalid("Die aktuell geladenen Samples gehören zu keinem registrierten Drumkit.")
            }
            let known = kit.builtinLibrary == .factorySamples || (kit.builtinLibrary.version == 1 && BuiltinModCatalog.preset(id: kit.builtinLibrary.id) != nil)
            guard known, kit.assets.isEmpty, kit.slots.allSatisfy({ $0.builtinSampleID == $0.sampleID && $0.assetID == nil }) else { throw RackDocumentError.invalid("Bitte eigene Samples über ein .redbirdkit-Paket im Drumkit-Editor laden.") }
        }
    }
    private func usesFactoryKit(_ family: InstrumentFamily) -> Bool {
        let factory = DrumSampleManager.bundledURLs()
        return family.sampleIDs.allSatisfy { id in
            guard let current = presetSampleURLs[id], let original = factory[id] else { return false }
            return current.standardizedFileURL.resolvingSymlinksInPath() == original.standardizedFileURL.resolvingSymlinksInPath()
        }
    }
    private func translated(_ preset: InstrumentSoundPreset, unit: Int) -> [StoredParameter] {
        preset.parameters.map { .init(address: $0.address + (unit == 1 ? 0x1000 : 0), value: $0.value) }
    }
}

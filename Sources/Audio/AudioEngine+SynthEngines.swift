import Combine
import RedbirdCore

extension AudioEngine {
    func bindSynthEngines() {
        for (i,s) in [synth1State,synth2State].enumerated() {
            let ids: [ParameterID] = i == 0 ? [.s1Engine,.s1Attack,.s1Release,.s1Sustain,.s1Shape,.s1Spread,.s1Motion] : [.s2Engine,.s2Attack,.s2Release,.s2Sustain,.s2Shape,.s2Spread,.s2Motion]
            let publishers: [AnyPublisher<Float,Never>] = [s.$engineKind.map { Float($0.rawValue) }.eraseToAnyPublisher(),s.$attack.eraseToAnyPublisher(),s.$release.eraseToAnyPublisher(),s.$sustain.eraseToAnyPublisher(),s.$shape.eraseToAnyPublisher(),s.$spread.eraseToAnyPublisher(),s.$motion.eraseToAnyPublisher()]
            s.$effectiveEngineKind.removeDuplicates().sink { [weak self,weak s] kind in
                guard let self,let s else { return }
                let common: [ParameterID] = i == 0 ? [.s1Tune,.s1Cutoff,.s1Resonance,.s1EnvMod,.s1Decay,.s1Accent] : [.s2Tune,.s2Cutoff,.s2Resonance,.s2EnvMod,.s2Decay,.s2Accent]
                let ranges = kind == .tb303 ? self.appliedSettings?.bassRanges ?? Array(repeating:NormalizedControlRange(),count:6) : Array(repeating:NormalizedControlRange(),count:6)
                s.controlRanges=ranges
                for j in common.indices { self.controller.parameterLimits[common[j]]=ranges[j] }
            }.store(in:&cancellables)
            for j in ids.indices { publishers[j].removeDuplicates().sink { [weak self] in self?.controller.setParameter(ids[j],value:$0) }.store(in:&cancellables) }
        }
    }
    /// Import already-validated sounds without stale active-303 editor limits
    /// truncating values intended for the next render block's modern engine.
    func withSynthControlRestore(units: [Int], _ restore: () -> Void) {
        let states = [synth1State, synth2State]
        let ids: [[ParameterID]] = [[.s1Tune,.s1Cutoff,.s1Resonance,.s1EnvMod,.s1Decay,.s1Accent], [.s2Tune,.s2Cutoff,.s2Resonance,.s2EnvMod,.s2Decay,.s2Accent]]
        let previous = units.map { states[$0].controlRanges }
        for unit in units {
            states[unit].controlRanges = Array(repeating: NormalizedControlRange(), count: 6)
            for id in ids[unit] { controller.parameterLimits[id] = NormalizedControlRange() }
        }
        restore()
        for (index, unit) in units.enumerated() {
            states[unit].controlRanges = previous[index]
            for j in 0..<6 { controller.parameterLimits[ids[unit][j]] = previous[index][j] }
        }
    }
    func synthParameterBindings() -> [RackParameterBinding] {
        [synth1State,synth2State].enumerated().flatMap { i,s -> [RackParameterBinding] in
            let ids: [ParameterID] = i == 0 ? [.s1Attack,.s1Release,.s1Sustain,.s1Shape,.s1Spread,.s1Motion] : [.s2Attack,.s2Release,.s2Sustain,.s2Shape,.s2Spread,.s2Motion]
            let keys: [ReferenceWritableKeyPath<TB303State,Float>] = [\.attack,\.release,\.sustain,\.shape,\.spread,\.motion]
            return ids.indices.map { j in .init(id:ids[j],read:{s[keyPath:keys[j]]},write:{s[keyPath:keys[j]]=$0}) }
        }
    }
}

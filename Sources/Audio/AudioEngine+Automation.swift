import RedbirdCore

@MainActor extension AudioEngine {
    func prepareAutomationFeedbackBindings() {
        automationFeedbackBindings = parameterBindings() + customPCFParameterBindings() + synthParameterBindings() + linnDrumParameterBindings()
        for (index, state) in [synth1State, synth2State].enumerated() {
            automationFeedbackBindings.append(.init(id: index == 0 ? .s1Engine : .s2Engine,
                read: { Float(state.engineKind.rawValue) },
                write: { state.engineKind = SynthEngineKind(rawValue: Int($0)) ?? .tb303 }))
        }
    }

    /// Presentation only. Playback is scheduled in the kernel, including when the editor is closed.
    func synchronizeAutomation() {
        let snapshot = automationState.synchronize()
        guard let status = snapshot.status, status.currentValues.count >= 256 else { return }
        let wasPlaying = automationWasPlaying
        automationWasPlaying = status.playingSong
        guard status.playingSong || wasPlaying else { return }
        let parameters = Set(snapshot.document.tracks.filter(\.enabled).flatMap(\.lanes).compactMap {
            ParameterID.automationParameter(address: $0.address)
        })
        guard !parameters.isEmpty else { return }
        func latched(_ id: ParameterID) -> Bool {
            let index = Int(id.rawValue)
            return status.latchedParameterBits[index / 64] & (UInt64(1) << (index % 64)) != 0
        }
        let previousFeedback = suppressAUParameterFeedback
        let previousRouting = isUpdatingFXRouting
        suppressAUParameterFeedback = true
        isUpdatingFXRouting = true
        defer { suppressAUParameterFeedback = previousFeedback; isUpdatingFXRouting = previousRouting }
        controller.withParameterSource(.playback) {
            withSynthControlRestore(units: [0, 1]) {
                if parameters.contains(.mixerEnabled) || parameters.contains(where: { $0.mixerLocation != nil }) {
                    if status.currentValues[Int(ParameterID.mixerEnabled.rawValue)] < 0.5 {
                        restoreMixer(nil)
                    } else {
                        var mixer = mixerState.configuration ?? MixerConfiguration()
                        for id in ParameterID.mixerMixIDs where !latched(id) {
                            mixer.setParameter(id, value: status.currentValues[Int(id.rawValue)])
                        }
                        if mixerState.configuration != mixer { mixerState.configuration = mixer }
                    }
                }
                for binding in automationFeedbackBindings where parameters.contains(binding.id) && !latched(binding.id) {
                    let value = status.currentValues[Int(binding.id.rawValue)]
                    if value.isFinite && abs(binding.read() - value) > 0.00001 { binding.write(value) }
                }
            }
        }
    }
}

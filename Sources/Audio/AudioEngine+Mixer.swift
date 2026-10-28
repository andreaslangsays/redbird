import Combine
import RedbirdCore

@MainActor extension AudioEngine {
    func bindMixer() {
        mixerState.$configuration.filter { $0?.isValid != false }.removeDuplicates().sink { [weak self] configuration in
            guard let self,!self.suppressAUParameterFeedback else { return }
            self.controller.setMixerConfiguration(configuration)
        }.store(in:&cancellables)
    }
    func restoreMixer(_ configuration: MixerConfiguration?) {
        guard configuration?.isValid != false else { return }
        if mixerState.configuration != configuration { mixerState.configuration=configuration }
        else if !suppressAUParameterFeedback { controller.setMixerConfiguration(configuration) }
        if configuration == nil {
            var found=false
            for state in mixerChannels where state.compOn { if found { state.compOn=false } else { found=true } }
            if found { fxState.masterCompOn=false }
        }
    }
    private var mixerChannels:[any RackMixState] { [synth1State,synth2State,tr808State,tr909State] }
    func clearMixerMutes() { for state in mixerChannels { state.isMixOn=true } }
    private func routeOn(_ state:any RackMixState,effect:MixerEffect)->Bool {
        switch effect { case .distortion:return state.distOn;case .pcf:return state.pcfOn;case .compressor:return state.compOn }
    }
    func mixerMix(unit:Int,effect:MixerEffect)->Float {
        guard (0..<4).contains(unit) else { return 0 }
        return mixerState.configuration?.channels[unit][effect] ?? (routeOn(mixerChannels[unit],effect:effect) ? 1:0)
    }
    func setMixerMix(unit:Int,effect:MixerEffect,value:Float) {
        guard (0..<4).contains(unit),value.isFinite else { return }
        var configuration=mixerState.configuration ?? MixerConfiguration(channels:mixerChannels.map { state in
            ChannelEffectMix(distortion:state.distOn ? 1:0,pcf:state.pcfOn ? 1:0,compressor:state.compOn ? 1:0)
        })
        configuration.channels[unit][effect]=max(0,min(1,value))
        if configuration != mixerState.configuration { mixerState.configuration=configuration }
    }
    func mixerMixPublisher(unit:Int,effect:MixerEffect)->AnyPublisher<Float,Never> {
        guard (0..<4).contains(unit) else { return Just(0).eraseToAnyPublisher() }
        let flag:AnyPublisher<Bool,Never>
        switch unit {
        case 0: flag=mixerFlagPublisher(synth1State,effect:effect)
        case 1: flag=mixerFlagPublisher(synth2State,effect:effect)
        case 2: flag=mixerFlagPublisher(tr808State,effect:effect)
        default:flag=mixerFlagPublisher(tr909State,effect:effect)
        }
        return mixerState.$configuration.combineLatest(flag).map { configuration,on in
            configuration?.channels[unit][effect] ?? (on ? 1:0)
        }.removeDuplicates().eraseToAnyPublisher()
    }
    func mixerParameterBindings()->[RackParameterBinding] {
        ParameterID.mixerMixIDs.map { id in
            let location=id.mixerLocation!
            return RackParameterBinding(id:id,read:{ self.mixerMix(unit:location.unit,effect:location.effect) },write:{ self.setMixerMix(unit:location.unit,effect:location.effect,value:$0) })
        }
    }
}
@MainActor private func mixerFlagPublisher(_ state:TB303State,effect:MixerEffect)->AnyPublisher<Bool,Never> {
    switch effect { case .distortion:return state.$distOn.eraseToAnyPublisher();case .pcf:return state.$pcfOn.eraseToAnyPublisher();case .compressor:return state.$compOn.eraseToAnyPublisher() }
}
@MainActor private func mixerFlagPublisher(_ state:TR808State,effect:MixerEffect)->AnyPublisher<Bool,Never> {
    switch effect { case .distortion:return state.$distOn.eraseToAnyPublisher();case .pcf:return state.$pcfOn.eraseToAnyPublisher();case .compressor:return state.$compOn.eraseToAnyPublisher() }
}
@MainActor private func mixerFlagPublisher(_ state:TR909State,effect:MixerEffect)->AnyPublisher<Bool,Never> {
    switch effect { case .distortion:return state.$distOn.eraseToAnyPublisher();case .pcf:return state.$pcfOn.eraseToAnyPublisher();case .compressor:return state.$compOn.eraseToAnyPublisher() }
}

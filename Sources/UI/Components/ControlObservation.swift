import SwiftUI
import Combine

/// One control subscribes to its value, rather than all changes in an instrument model.
@MainActor final class ParameterValueObserver: ObservableObject {
    @Published private(set) var value: Float
    private var subscription: AnyCancellable?
    init(initial: Float, publisher: AnyPublisher<Float,Never>) {
        value=initial
        subscription=publisher.removeDuplicates().sink { [weak self] value in
            guard let self, self.value != value else { return }
            self.value=value
        }
    }
}

/// Only discrete presentation/edit changes invalidate the full panel. Continuous controls own their observation.
@MainActor final class RackPresentationObserver: ObservableObject {
    private var subscriptions: [AnyCancellable] = []
    private init(_ publishers: [AnyPublisher<Void,Never>]) {
        subscriptions=publishers.map { $0.sink { [weak self] _ in self?.objectWillChange.send() } }
    }
    private static func changes<P: Publisher>(_ publisher: P) -> AnyPublisher<Void,Never> where P.Output: Equatable,P.Failure == Never {
        publisher.removeDuplicates().dropFirst().map { _ in () }.eraseToAnyPublisher()
    }
    static func bass(_ s: TB303State) -> RackPresentationObserver {
        RackPresentationObserver([changes(s.$engineKind),changes(s.$effectiveEngineKind),changes(s.$playingPatternIndex),changes(s.$patterns),changes(s.$selectedBank),changes(s.$selectedPatternInBank),changes(s.$editStepIndex),changes(s.$isPitchMode),changes(s.$waveform),changes(s.$isMixOn),changes(s.$distOn),changes(s.$pcfOn),changes(s.$compOn)])
    }
    static func drums808(_ s: TR808State) -> RackPresentationObserver {
        RackPresentationObserver([changes(s.$patterns),changes(s.$selectedBank),changes(s.$selectedPatternInBank),changes(s.$selectedInstrument),changes(s.$ltIsConga),changes(s.$mtIsConga),changes(s.$htIsConga),changes(s.$rsIsClaves),changes(s.$cpIsMaracas),changes(s.$isMixOn),changes(s.$distOn),changes(s.$pcfOn),changes(s.$compOn)])
    }
    static func drums909(_ s: TR909State) -> RackPresentationObserver {
        RackPresentationObserver([changes(s.$patterns),changes(s.$selectedBank),changes(s.$selectedPatternInBank),changes(s.$selectedInstrument),changes(s.$flamButtonActive),changes(s.$engineKind),changes(s.$linnChipIDs),changes(s.$isMixOn),changes(s.$distOn),changes(s.$pcfOn),changes(s.$compOn)])
    }
    static func customPCF(_ s: MasterFXState) -> RackPresentationObserver { RackPresentationObserver([changes(s.$pcfConfiguration)]) }
    static func effects(_ s: MasterFXState) -> RackPresentationObserver {
        RackPresentationObserver([changes(s.$masterCompOn),changes(s.$pcfOn),changes(s.$pcfPattern),changes(s.$pcfConfiguration),changes(s.$pcfIsBP),changes(s.$delayOn),changes(s.$delaySteps),changes(s.$delayIsTriplet),changes(s.$distOn),changes(s.$compOn)])
    }
}

@MainActor extension ObservableObject {
    func controlBinding<Value>(_ path: ReferenceWritableKeyPath<Self,Value>) -> Binding<Value> {
        Binding(get:{ self[keyPath:path] },set:{ self[keyPath:path]=$0 })
    }
}

@MainActor struct ObservedKnob: View {
    let title: String, diameter: CGFloat, defaultValue: Float
    let binding: Binding<Float>
    let onValueChanged: ((Float)->Void)?
    let valueFormatter: ((Float)->String)?
    @StateObject private var observer: ParameterValueObserver
    init(title: String="", value: Binding<Float>, publisher: AnyPublisher<Float,Never>, diameter: CGFloat=26, defaultValue: Float=0.5, onValueChanged: ((Float)->Void)?=nil,valueFormatter: ((Float)->String)?=nil) {
        self.title=title;self.diameter=diameter;self.defaultValue=defaultValue;binding=value;self.onValueChanged=onValueChanged;self.valueFormatter=valueFormatter
        _observer=StateObject(wrappedValue:ParameterValueObserver(initial:value.wrappedValue,publisher:publisher))
    }
    var body: some View {
        RetroKnob(title:title,value:Binding(get:{observer.value},set:{binding.wrappedValue=$0}),diameter:diameter,defaultValue:defaultValue,onValueChanged:onValueChanged,valueFormatter:valueFormatter)
    }
}
@MainActor struct ObservedFader: View {
    let title: String, height: CGFloat, width: CGFloat, defaultValue: Float
    let binding: Binding<Float>
    @StateObject private var observer: ParameterValueObserver
    init(title: String="", value: Binding<Float>, publisher: AnyPublisher<Float,Never>, height: CGFloat=65, width: CGFloat=16, defaultValue: Float=0.8) {
        self.title=title;self.height=height;self.width=width;self.defaultValue=defaultValue;binding=value
        _observer=StateObject(wrappedValue:ParameterValueObserver(initial:value.wrappedValue,publisher:publisher))
    }
    var body: some View {
        RetroFader(title:title,value:Binding(get:{observer.value},set:{binding.wrappedValue=$0}),height:height,width:width,defaultValue:defaultValue)
    }
}

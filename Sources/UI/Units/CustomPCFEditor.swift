import SwiftUI
import Combine
import RedbirdCore

@MainActor struct CustomPCFGraph: View {
    let configuration: PCFConfiguration
    let preview: PCFPreview
    @StateObject private var playhead: ParameterValueObserver
    init(state: MasterFXState, bpm: Double, sampleRate: Double) {
        configuration = state.pcfConfiguration
        preview = PCFPreview.make(configuration: configuration, bpm: bpm, sampleRate: sampleRate)
        _playhead = StateObject(wrappedValue: ParameterValueObserver(initial: state.pcfPlayhead, publisher: state.$pcfPlayhead.eraseToAnyPublisher()))
    }
    var body: some View {
        Canvas { context, size in
            let width = size.width / CGFloat(configuration.steps.count)
            for (i,value) in configuration.steps.enumerated() {
                let rect = CGRect(x:CGFloat(i)*width+1,y:size.height*(1-CGFloat(value)),width:max(1,width-2),height:size.height*CGFloat(value))
                context.fill(Path(rect),with:.color(RackDesign.cyan.opacity(0.25)))
            }
            var curve = Path()
            for (i,p) in preview.points.enumerated() {
                let point = CGPoint(x:size.width*p.beat/4,y:size.height*(1-p.opening))
                if i == 0 { curve.move(to:point) } else { curve.addLine(to:point) }
            }
            context.stroke(curve,with:.color(RackDesign.cyan),lineWidth:1.5)
            var cursor = Path(); let x = size.width*CGFloat(playhead.value)
            cursor.move(to:CGPoint(x:x,y:0));cursor.addLine(to:CGPoint(x:x,y:size.height))
            context.stroke(cursor,with:.color(.white.opacity(0.7)),lineWidth:1)
        }.background(Color.black.opacity(0.75))
         .accessibilityLabel("Custom-PCF Verlauf, \(configuration.steps.count) Schritte")
    }
}

@MainActor struct CustomPCFEditor: View {
    let state: MasterFXState
    let bpm: Double
    let sampleRate: Double
    @Environment(\.dismiss) private var dismiss
    @StateObject private var presentation: RackPresentationObserver
    @State private var previous: (Int,Float)?
    init(state: MasterFXState, bpm: Double, sampleRate: Double) {
        self.state=state;self.bpm=bpm;self.sampleRate=sampleRate
        _presentation = StateObject(wrappedValue: RackPresentationObserver.customPCF(state))
    }
    var body: some View {
        let _ = presentation
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("Custom-PCF · Pattern bearbeiten").font(.title2.bold())
                Spacer()
                Picker("Schritte",selection:Binding(get:{state.pcfConfiguration.steps.count},set:{state.pcfConfiguration.resize(to:$0)})) {
                    ForEach([16,32,64],id:\.self) { Text("\($0) Schritte").tag($0) }
                }.frame(width:170)
            }
            Text("Klicken und ziehen zeichnet Stepwerte. Die Linie zeigt die resultierende Filteröffnung über vier Beats.")
                .foregroundStyle(.secondary)
            GeometryReader { geometry in
                CustomPCFGraph(state:state,bpm:bpm,sampleRate:sampleRate)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged { event in
                        let count=state.pcfConfiguration.steps.count
                        let step=max(0,min(count-1,Int(event.location.x/max(1,geometry.size.width)*CGFloat(count))))
                        let value=Float(max(0,min(1,1-event.location.y/max(1,geometry.size.height))))
                        let start=previous ?? (step,value)
                        state.pcfConfiguration.paint(from:start.0,value:start.1,to:step,value:value)
                        previous=(step,value)
                    }.onEnded { _ in previous=nil })
            }.frame(height:190)
            HStack { Text("1");Spacer();Text("4 Beats · \(bpm,specifier:"%.1f") BPM");Spacer();Text("\(state.pcfConfiguration.steps.count)") }
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            control("Übergänge",path:\.smoothing,text:String(format:"%.1f ms",PCFConfiguration.smoothingSeconds(state.pcfConfiguration.smoothing)*1000))
            control("Max. Filteröffnung",path:\.maximumOpening,text:percent(state.pcfConfiguration.maximumOpening))
            control("Max. Resonanz",path:\.maximumResonance,text:percent(state.pcfConfiguration.maximumResonance))
            HStack {
                Button("Leeren") { state.pcfConfiguration.steps = Array(repeating:0,count:state.pcfConfiguration.steps.count) }
                Button("Aus Classic übernehmen") {
                    state.pcfConfiguration.importClassic(pattern:state.pcfPattern)
                    state.pcfConfiguration.frequency=state.pcfFreq;state.pcfConfiguration.resonance=state.pcfQ
                    state.pcfConfiguration.amount=state.pcfAmt;state.pcfConfiguration.bandpass=state.pcfIsBP
                }
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:760).preferredColorScheme(.dark)
    }
    private func percent(_ value:Float)->String { "\(Int((value*100).rounded())) %" }
    private func control(_ title:String,path:WritableKeyPath<PCFConfiguration,Float>,text:String)->some View {
        HStack {
            Text(title).frame(width:140,alignment:.leading)
            Slider(value:Binding(get:{state.pcfConfiguration[keyPath:path]},set:{state.pcfConfiguration[keyPath:path]=$0}),in:0...1)
                .accessibilityLabel(title)
            Text(text).monospacedDigit().frame(width:75,alignment:.trailing)
        }
    }
}

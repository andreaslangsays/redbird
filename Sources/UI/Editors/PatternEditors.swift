import SwiftUI
import Combine
import AppKit
import RedbirdCore

@MainActor private final class PatternEditorObserver: ObservableObject {
    private var subscriptions=Set<AnyCancellable>()
    init(_ publishers:[AnyPublisher<Void,Never>]) {
        for p in publishers { p.sink { [weak self] in self?.objectWillChange.send() }.store(in:&subscriptions) }
    }
}
private func patternChanges<T>(_ p:Published<T>.Publisher)->AnyPublisher<Void,Never>{p.dropFirst().map{_ in ()}.eraseToAnyPublisher()}

@MainActor private final class PatternEditorClipboard:ObservableObject {
    static let shared=PatternEditorClipboard()
    @Published var bass:TB303Pattern?
    @Published var drum808:TR808Pattern?
    @Published var drum909:TR909Pattern?
}
@MainActor struct CompactEditorToggle: View {
    let title: String
    @Binding var expanded: Bool
    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 2) {
                Image(systemName: "square.grid.3x3")
                Text(title)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
            }
            .font(.system(size: 6.5, weight: .semibold))
            .padding(.horizontal, 3).frame(height: 13)
            .background(expanded ? Color.orange : Color(white: 0.22))
            .foregroundStyle(expanded ? Color.black : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }.buttonStyle(.plain)
            .accessibilityLabel(title == "Piano" ? "Piano Roll" : "Drum-Raster")
            .accessibilityValue(expanded ? "geöffnet" : "geschlossen")
            .help("Pattern-Editor öffnen oder schließen")
    }
}
@MainActor private struct EditorPlayhead: View {
    @StateObject private var playback:LegacyPlaybackObserver
    let selected:Int, column:CGFloat, height:CGFloat
    init(playback: PlaybackIndicator, selected: Int, column: CGFloat, height: CGFloat) {
        _playback=StateObject(wrappedValue:LegacyPlaybackObserver(playback))
        self.selected=selected; self.column=column; self.height=height
    }
    var body:some View {
        if playback.isPlaying && playback.pattern == selected {
            Rectangle().fill(Color.orange).frame(width:2,height:height).offset(x:CGFloat(playback.step)*column)
                .accessibilityLabel("Editor-Abspielschritt \(playback.step+1)")
        }
    }
}
private func noteLabel(_ midi:Int)->String { ["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][midi%12]+"\(midi/12-1)" }
private func blackKey(_ midi:Int)->Bool{[1,3,6,8,10].contains(midi%12)}

@MainActor struct SynthPatternLengthControls: View {
    let state: TB303State
    let bpm: Double
    var body: some View {
        RackPopupMenu(state.currentPattern.mode == .free ? "Free" : "Pattern", width: 72, items: [
            RackPopupItem("Pattern") { state.setPatternMode(.pattern) },
            RackPopupItem("Free") { state.setPatternMode(.free) }
        ]).accessibilityLabel("Pattern / Free")
        if state.currentPattern.mode == .free {
            Button("−16") { state.resizeCurrentPattern(steps: state.displayedStepCount - 16, bpm: bpm) }
            TextField("Steps", value: Binding(get: { state.displayedStepCount }, set: { state.resizeCurrentPattern(steps: $0, bpm: bpm) }), format: .number.grouping(.never))
                .frame(width: 55).textFieldStyle(.roundedBorder).accessibilityLabel("Free Länge in Steps")
            Button("+16") { state.resizeCurrentPattern(steps: state.displayedStepCount + 16, bpm: bpm) }
            Text("≈ \(String(format: "%.1f", state.currentPattern.durationBeats * 60 / max(20, bpm))) s")
                .font(.system(size: 9)).accessibilityLabel("Dauer bei aktuellem Tempo")
        } else {
            RackPopupMenu("Länge \(state.currentPattern.stepCount)", items: (1...64).map { count in
                RackPopupItem("\(count) Steps") { state.resizeCurrentPattern(steps: count, bpm: bpm) }
            })
        }
    }
}

/// Step pages are separate from the pattern bank and retain absolute step numbers.
struct CompactStepPagePicker: View {
    @Binding var page: Int
    var body: some View {
        HStack(spacing: 3) {
            Text("STEPS").font(.system(size: 6, weight: .bold))
            ForEach(0..<4, id: \.self) { index in
                Button("\(index * 16 + 1)–\(index * 16 + 16)") { page = index }
                    .buttonStyle(.plain).font(.system(size: 7, weight: page == index ? .bold : .regular))
                    .foregroundStyle(page == index ? Color.orange : Color.gray)
                    .accessibilityLabel("Step-Seite \(index * 16 + 1) bis \(index * 16 + 16)")
                    .accessibilityAddTraits(page == index ? .isSelected : [])
            }
        }.frame(height: 10)
    }
}

@MainActor struct PianoRollEditor:View {
    let state:TB303State, playback:PlaybackIndicator
    let audition:(Int)->Void
    let columnWidth: CGFloat
    let bpm: Double
    let editorHeight: CGFloat
    let onClose: (() -> Void)?
    @StateObject private var quantization: SynthQuantizationActions
    @StateObject private var observer:PatternEditorObserver
    @State private var zoom:CGFloat=1
    @State private var followPlayhead: Bool = true
    @State private var lastFollowPage: Int = -1
    @State private var followTrigger: Int = 0
    @State private var noteHeight: CGFloat = 8
    @ObservedObject private var clipboard=PatternEditorClipboard.shared
    @State private var editor = StepPianoRollEditorState()
    init(state:TB303State,playback:PlaybackIndicator,audition:@escaping(Int)->Void,columnWidth:CGFloat=45,bpm:Double=120,editorHeight:CGFloat=RackDesignLayout.pianoHeight,onClose:(()->Void)?=nil,quantization:SynthQuantizationActions?=nil){
        _quantization=StateObject(wrappedValue:quantization ?? SynthQuantizationActions(state:state))
        self.state=state;self.playback=playback;self.audition=audition
        self.columnWidth=columnWidth
        self.bpm=bpm
        self.editorHeight=editorHeight
        self.onClose=onClose
        _observer=StateObject(wrappedValue:PatternEditorObserver([patternChanges(state.$patterns),patternChanges(state.$selectedBank),patternChanges(state.$selectedPatternInBank),patternChanges(state.$snap)]))
    }
    private var col:CGFloat{columnWidth*zoom}
    private var gridViewportHeight: CGFloat { max(80, editorHeight - 96) }
    private var totalCanvasHeight: CGFloat { 37.0 * noteHeight }
    var body:some View {
        let _=observer
        VStack(spacing:2){
            HStack(spacing:8){
                Text("PIANO ROLL · \(String(Character(UnicodeScalar(65+state.selectedBank)!)))\(state.selectedPatternInBank+1)").font(.system(size:13,weight:.medium))
                Spacer()
                Button {
                    followPlayhead.toggle()
                    if followPlayhead {
                        followTrigger &+= 1
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.right.to.line")
                        Text("Follow")
                    }
                }
                .buttonStyle(RackButtonStyle(selected: followPlayhead, tint: RackDesign.amber, compact: true))
                .help("Playhead bei Wiedergabe automatisch folgen (pausiert bei manuellem Scrollen)")
                RackPopupMenu(
                    noteHeight == 8 ? "Tasten: Klein" : (noteHeight == 12 ? "Tasten: Groß" : "Tasten: Normal"),
                    width: 98,
                    items: [
                        RackPopupItem("Tasten: Klein (8 pt · 3 Oktaven komplett)") { noteHeight = 8 },
                        RackPopupItem("Tasten: Normal (10 pt)") { noteHeight = 10 },
                        RackPopupItem("Tasten: Groß (12 pt)") { noteHeight = 12 }
                    ]
                )
                .help("Tastenhöhe und sichtbare Oktavenanzahl anpassen")
                SynthPatternLengthControls(state: state, bpm: bpm)
                RackPopupMenu("Zoom", width:85, items:[CGFloat(1),1.5,2].map { level in RackPopupItem("\(Int(level*100)) %") { zoom=level } })
                Button("Kopieren"){clipboard.bass=state.currentPattern};Button("Einfügen"){if let p=clipboard.bass{editor.reset();state.currentPattern=p}}.disabled(clipboard.bass == nil)
                Text("⌘⌫ Löschen").font(.system(size: 10))
                if let onClose {Button(action:onClose){Image(systemName:"chevron.up")}.accessibilityLabel("Piano Roll schließen")}
            }.buttonStyle(RackButtonStyle(compact:true)).font(.system(size:11)).padding(.horizontal,10).frame(height:24).background(RackDesign.graphite)
            HStack {
                PatternShiftControls { steps in
                    let success = state.shiftCurrentPattern(steps: steps)
                    if success { editor.reset() }
                    return success
                }
                SynthQuantizationControls(state: state, actions: quantization, selectedNoteID: editor.selectedStep.flatMap { index in
                    state.currentPattern.steps[index].isRest ? nil : UInt32(index + 1)
                }, showsGrid: true)
                Spacer()
            }
            .buttonStyle(RackButtonStyle(compact: true)).font(.system(size: 11))
            .padding(.horizontal, 10).frame(height: 24).background(RackDesign.graphite)
            ScrollViewReader { horizProxy in
                ScrollView(.horizontal){
                    VStack(spacing:2){
                        HStack(spacing:0){
                            Text("Note").frame(width:62)
                            ZStack(alignment: .topLeading) {
                                HStack(spacing: 0) {
                                    ForEach(0..<4, id: \.self) { page in
                                        Color.clear.frame(width: col * 16, height: 14).id("piano_step_\(page * 16)")
                                    }
                                }
                                Canvas { context, size in
                                    let activeCount = state.currentPattern.stepCount
                                    for i in 0..<64 {
                                        context.draw(
                                            Text("\(i+1)").font(.system(size: 8)).foregroundColor(i < activeCount ? .white : .gray),
                                            at: CGPoint(x: CGFloat(i) * col + col * 0.5, y: 7)
                                        )
                                    }
                                }
                                .frame(width: col * 64, height: 14)
                                .allowsHitTesting(false)
                            }
                        }.font(.system(size:8)).frame(height:14)
                        ScrollViewReader{proxy in
                            ScrollView(.vertical){
                                HStack(spacing:0){
                                    ZStack(alignment: .topLeading) {
                                        Color.clear
                                            .frame(width: 1, height: noteHeight)
                                            .offset(y: CGFloat(60 - 36) * noteHeight)
                                            .id(36)
                                        Canvas { context, size in
                                            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.8)))
                                            var dividers = Path()
                                            for row in 0..<37 {
                                                let midi = 60 - row
                                                let y = CGFloat(row) * noteHeight
                                                if blackKey(midi) {
                                                    context.fill(Path(CGRect(x: 0, y: y, width: 38, height: noteHeight)), with: .color(Color(white: 0.08)))
                                                }
                                                dividers.move(to: CGPoint(x: 0, y: y + noteHeight))
                                                dividers.addLine(to: CGPoint(x: size.width, y: y + noteHeight))
                                                if midi % 12 == 0 {
                                                    context.draw(
                                                        Text(noteLabel(midi)).font(.system(size: noteHeight < 10 ? 7 : 8)).foregroundColor(Color(white: 0.3)),
                                                        at: CGPoint(x: size.width - 10, y: y + noteHeight * 0.5)
                                                    )
                                                }
                                            }
                                            context.stroke(dividers, with: .color(Color.black.opacity(0.3)), lineWidth: 0.5)
                                        }
                                        .frame(width: 62, height: totalCanvasHeight)
                                        .contentShape(Rectangle())
                                        .gesture(
                                            DragGesture(minimumDistance: 0)
                                                .onEnded { value in
                                                    let row = Int(value.location.y / max(1, noteHeight))
                                                    let midi = max(24, min(60, 60 - row))
                                                    audition(midi)
                                                }
                                        )
                                        .accessibilityLabel("Klaviatur C1 bis C4 vorhören")
                                    }
                                    .frame(width: 62, height: totalCanvasHeight)
                                    ZStack(alignment:.topLeading){
                                        pianoCanvas
                                        EditorPlayhead(playback:playback,selected:state.activePatternIndex,column:col,height:totalCanvasHeight).allowsHitTesting(false)
                                    }.frame(width:col*64,height:totalCanvasHeight)
                                }
                            }.frame(height:gridViewportHeight).onAppear{proxy.scrollTo(36,anchor:.center)}
                        }
                        flagRow("Accent",slide:false);flagRow("Slide",slide:true)
                    }
                }
                .background(PianoRollScrollObserver(onScroll: {
                    followPlayhead = false
                    editor.cancel()
                }, onOffset: { _ in }, onViewportChange: { editor.cancel() }))
                .simultaneousGesture(DragGesture(minimumDistance: 3).onChanged { _ in followPlayhead = false })
                .onReceive(playback.$step) { step in
                    guard followPlayhead, playback.isPlaying, playback.pattern == state.activePatternIndex else { return }
                    let page = step / 16
                    if lastFollowPage != page {
                        lastFollowPage = page
                        editor.cancel()
                        horizProxy.scrollTo("piano_step_\(page * 16)", anchor: .leading)
                    }
                }
                .onChange(of: followTrigger) { _ in
                    guard followPlayhead else { return }
                    let page = playback.step / 16
                    lastFollowPage = page
                    editor.cancel()
                    horizProxy.scrollTo("piano_step_\(page * 16)", anchor: .leading)
                }
            }
        }.padding(.vertical,3).frame(height:editorHeight).background(Color(white:0.08)).foregroundColor(.white)
            .onChange(of: state.activePatternIndex) { _ in editor.reset() }
            .onChange(of: state.currentPattern) { _ in editor.cancel() }
            .onChange(of: zoom) { _ in editor.cancel() }
            .onChange(of: noteHeight) { _ in editor.cancel() }
            .help("Leer: Klick setzt, Ziehen zeichnet Gate · Note: Ziehen verschiebt · Rechter Rand: Gate · Accent: Anschlag · ⌘⌫: Auswahl löschen · Esc: Abbrechen")
    }
    private func flagRow(_ title:String,slide:Bool)->some View {
        HStack(spacing:0){
            Text(title).font(.system(size:9)).frame(width:62)
            Canvas { context, size in
                let steps = state.currentPattern.steps
                let activeCount = state.currentPattern.stepCount
                let boxSize: CGFloat = 11
                for i in 0..<64 {
                    let active = i < steps.count && (slide ? steps[i].isSlide : steps[i].isAccent)
                    let rect = CGRect(x: CGFloat(i) * col + (col - boxSize) * 0.5, y: (size.height - boxSize) * 0.5, width: boxSize, height: boxSize)
                    let path = Path(roundedRect: rect, cornerRadius: 1)
                    let color = i >= activeCount ? Color(white: 0.16) : (active ? RackDesign.orange : Color(white: 0.27))
                    context.fill(path, with: .color(color))
                    context.stroke(Path(rect), with: .color(Color.black.opacity(0.6)), lineWidth: 0.8)
                }
            }
            .frame(width: col * 64, height: 15)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        let i = Int(value.location.x / max(1, col))
                        guard (0..<state.currentPattern.stepCount).contains(i) else { return }
                        let step = state.currentPattern.steps[i]
                        if slide {
                            state.editPianoStep(i, slide: !step.isSlide)
                        } else {
                            state.editPianoStep(i, accent: !step.isAccent)
                        }
                    }
            )
            .accessibilityLabel("\(title) Steps")
        }
    }
    private var pianoCanvas:some View {
        Canvas{context,size in
            let pattern = editor.preview ?? state.currentPattern
            let stepCount = pattern.stepCount
            let steps = pattern.steps
            let selectedStep = editor.selectedStep

            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.14)))
            var blackRows = Path()
            var gridLines = Path()
            for row in 0..<37 {
                let y = CGFloat(row) * noteHeight
                if blackKey(60 - row) {
                    blackRows.addRect(CGRect(x: 0, y: y, width: size.width, height: noteHeight))
                }
                gridLines.move(to: CGPoint(x: 0, y: y))
                gridLines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.fill(blackRows, with: .color(Color(white: 0.115)))
            context.stroke(gridLines, with: .color(Color.white.opacity(0.05)), lineWidth: 0.5)

            var barLines = Path()
            var beatLines = Path()
            var stepLines = Path()
            for i in 0..<64 {
                let x = CGFloat(i) * col
                if i % 16 == 0 {
                    barLines.move(to: CGPoint(x: x, y: 0))
                    barLines.addLine(to: CGPoint(x: x, y: size.height))
                } else if i % 4 == 0 {
                    beatLines.move(to: CGPoint(x: x, y: 0))
                    beatLines.addLine(to: CGPoint(x: x, y: size.height))
                } else {
                    stepLines.move(to: CGPoint(x: x, y: 0))
                    stepLines.addLine(to: CGPoint(x: x, y: size.height))
                }
            }
            context.stroke(stepLines, with: .color(Color.white.opacity(0.08)), lineWidth: 0.5)
            context.stroke(beatLines, with: .color(Color.white.opacity(0.25)), lineWidth: 0.5)
            context.stroke(barLines, with: .color(Color.white.opacity(0.5)), lineWidth: 0.5)

            if stepCount < 64 {
                let inactiveX = CGFloat(stepCount) * col
                context.fill(Path(CGRect(x: inactiveX, y: 0, width: size.width - inactiveX, height: size.height)), with: .color(.black.opacity(0.55)))
            }

            let palette:[Color] = [Color(red:0.87,green:0.36,blue:0.33),Color(red:0.89,green:0.63,blue:0.28),Color(red:0.76,green:0.72,blue:0.25),Color(red:0.4,green:0.74,blue:0.36),Color(red:0.27,green:0.72,blue:0.56),Color(red:0.3,green:0.64,blue:0.79),Color(red:0.77,green:0.38,blue:0.64)]
            for i in 0..<min(64, stepCount) {
                let s = steps[i]
                if !s.isRest {
                    let rect=CGRect(x:CGFloat(i)*col+1,y:CGFloat(60-s.midiNoteNumber)*noteHeight+2,width:max(5,col*CGFloat(s.isSlide ? 1:s.gateFraction)-2),height:max(4, noteHeight - 4))
                    context.fill(Path(rect),with:.color(palette[s.midiNoteNumber%palette.count]))
                    if selectedStep == i { context.stroke(Path(rect), with: .color(.white), lineWidth: 1.2) }
                    context.stroke(Path(CGRect(x:rect.maxX-3,y:rect.minY+1,width:1,height:max(2, noteHeight - 2))),with:.color(.black.opacity(0.5)),lineWidth:1)
                }
            }
        }
        .overlay {
            PianoRollInputSurface(onBegin: { point, _ in
                editor.begin(at: point, pattern: state.currentPattern, patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight)
                editor.update(at: point, patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight)
            }, onDrag: { point in
                editor.update(at: point, patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight)
            }, onEnd: { point in
                if let pattern = editor.end(at: point, patternIndex: state.activePatternIndex, columnWidth: col, noteHeight: noteHeight, currentPattern: state.currentPattern), pattern != state.currentPattern {
                    state.currentPattern = pattern
                    if let index = editor.selectedStep { audition(pattern.steps[index].midiNoteNumber) }
                }
            }, onCancel: { editor.cancel() }, onDelete: {
                if let index = editor.selectedStep { state.editPianoStep(index, rest: true); editor.reset() }
            })
        }
        .accessibilityLabel("Piano Roll: 64 Steps, Tonbereich C1 bis C4; Anschlag über Accent")
    }
}

@MainActor struct DrumGridEditor:View {
    let state808:TR808State?,state909:TR909State?,playback:PlaybackIndicator
    let audition:(Int)->Void
    @StateObject private var observer:PatternEditorObserver
    @State private var zoom:CGFloat=1
    @State private var brush:UInt8=1
    @ObservedObject private var clipboard=PatternEditorClipboard.shared
    @State private var paint:UInt8?
    let columnWidth: CGFloat
    let target: Binding<Int?>?
    init(state808:TR808State?=nil,state909:TR909State?=nil,playback:PlaybackIndicator,audition:@escaping(Int)->Void,columnWidth:CGFloat=45,target:Binding<Int?>?=nil,extraObserved808:TR808State?=nil,extraObserved909:TR909State?=nil){
        self.state808=state808;self.state909=state909;self.playback=playback;self.audition=audition
        self.columnWidth=columnWidth
        self.target=target
        var publishers: [AnyPublisher<Void, Never>] = []
        if let s8 = extraObserved808 ?? state808 {
            publishers += [patternChanges(s8.$patterns),patternChanges(s8.$selectedBank),patternChanges(s8.$selectedPatternInBank),patternChanges(s8.$ltIsConga),patternChanges(s8.$mtIsConga),patternChanges(s8.$htIsConga),patternChanges(s8.$rsIsClaves),patternChanges(s8.$cpIsMaracas)]
        }
        if let s9 = extraObserved909 ?? state909 {
            publishers += [patternChanges(s9.$patterns),patternChanges(s9.$selectedBank),patternChanges(s9.$selectedPatternInBank),patternChanges(s9.$engineKind),patternChanges(s9.$linnChipIDs)]
        }
        _observer=StateObject(wrappedValue:PatternEditorObserver(publishers))
    }
    private var col:CGFloat{columnWidth*zoom}
    private var length:Int{state808?.currentPattern.stepCount ?? state909!.currentPattern.stepCount}
    private var selection:Int{state808?.activePatternIndex ?? state909!.activePatternIndex}
    private func value(_ row:Int,_ step:Int)->UInt8{state808.map{$0.currentPattern.steps[row][step] ? 1:0} ?? state909!.currentPattern.steps[row][step]}
    private func edit(_ row:Int,_ step:Int,_ v:UInt8){if let state808{state808.editGridStep(instrument:row,step:step,value:min(1,v))}else{state909?.editGridStep(instrument:row,step:step,value:row==0 ? min(1,v):v)}}
    private func label(_ row:Int)->String {
        if let s=state808 {return ["AC","BD","SD",s.ltIsConga ? "LC":"LT",s.mtIsConga ? "MC":"MT",s.htIsConga ? "HC":"HT",s.rsIsClaves ? "CL":"RS",s.cpIsMaracas ? "MA":"CP","CB","CY","OH","CH"][row]}
        if let s9=state909 { return s9.channelDisplayLabel(for: row) }
        return TR909Instrument(rawValue:row)!.label
    }
    var body:some View {
        let _=observer
        VStack(spacing:2){
            HStack(spacing:8){
                Text("DRUM GRID · \(["A","B","C","D"][selection/8])\(selection%8+1)").font(.system(size:13,weight:.medium))
                if let target {
                    Button("Drum 1"){target.wrappedValue=2}.buttonStyle(RackButtonStyle(selected:state808 != nil,compact:true)).accessibilityLabel("Drumeditor Drum 1")
                    Button("Drum 2"){target.wrappedValue=3}.buttonStyle(RackButtonStyle(selected:state909 != nil,compact:true)).accessibilityLabel("Drumeditor Drum 2")
                }
                Spacer()
                RackPopupMenu("Länge \(length)", items:(1...64).map { count in RackPopupItem("\(count) Steps") { if let state808 {state808.resizeCurrentPattern(steps: count)} else {state909?.resizeCurrentPattern(steps: count)} } })
                RackPopupMenu("Zoom", width:85, items:[CGFloat(1),1.5,2].map { level in RackPopupItem("\(Int(level*100)) %") { zoom=level } })
                Button("Kopieren"){if let s=state808{clipboard.drum808=s.currentPattern}else{clipboard.drum909=state909?.currentPattern}}
                Button("Einfügen"){if let p=clipboard.drum808{state808?.currentPattern=p};if let p=clipboard.drum909{state909?.currentPattern=p}}.disabled(state808 != nil ? clipboard.drum808 == nil : clipboard.drum909 == nil)
                PatternShiftControls { steps in
                    paint = nil
                    return state808?.shiftCurrentPattern(steps: steps) ?? state909?.shiftCurrentPattern(steps: steps) ?? false
                }
                Button("Leeren"){state808?.clearCurrentPattern();state909?.clearCurrentPattern()}
                if state909 != nil {
                    HStack(spacing:2){ForEach(UInt8(1)...UInt8(3),id:\.self){kind in
                        Button(["Hit","Accent","Flam"][Int(kind)-1]){brush=kind}.buttonStyle(RackButtonStyle(selected:brush==kind,compact:true))
                    }}
                }
                if let target {Button {target.wrappedValue=nil} label:{Image(systemName:"chevron.up")}.accessibilityLabel("Drum-Raster schließen")}
            }.buttonStyle(RackButtonStyle(compact:true)).font(.system(size:11)).padding(.horizontal,10).frame(height:24).background(RackDesign.graphite)
            ScrollView(.horizontal){
                VStack(spacing:2){
                    HStack(spacing:0){
                        Text("Drum").frame(width:48)
                        Canvas { context, size in
                            for i in 0..<64 {
                                context.draw(
                                    Text("\(i+1)").font(.system(size: 8)).foregroundColor(i < length ? .white : .gray),
                                    at: CGPoint(x: CGFloat(i) * col + col * 0.5, y: 6)
                                )
                            }
                        }
                        .frame(width: col * 64, height: 12)
                        .allowsHitTesting(false)
                    }.font(.system(size:8))
                    HStack(spacing:0){
                        VStack(spacing:0){ForEach(0..<12,id:\.self){row in Button { if row>0{audition(row)} } label:{Text(label(row)).font(.system(size:9.5)).frame(width:48,height:12).background(Color(white:row%2==0 ? 0.15:0.12))}.buttonStyle(.plain).accessibilityLabel("\(label(row)) vorhören")}}
                        ZStack(alignment:.topLeading){
                            Canvas{c,size in
                                let activeLen = length
                                let activeWidth = CGFloat(activeLen) * col
                                let steps808 = state808?.currentPattern.steps
                                let steps909 = state909?.currentPattern.steps

                                c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
                                if activeLen > 0 {
                                    var evenRows = Path()
                                    var oddRows = Path()
                                    for row in 0..<12 {
                                        let r = CGRect(x: 0, y: CGFloat(row) * 12 + 1, width: activeWidth, height: 10)
                                        if row % 2 == 0 { evenRows.addRect(r) } else { oddRows.addRect(r) }
                                    }
                                    c.fill(evenRows, with: .color(Color(white: 0.12)))
                                    c.fill(oddRows, with: .color(Color(white: 0.14)))

                                    var beatCols = Path()
                                    var barCols = Path()
                                    for step in stride(from: 0, to: activeLen, by: 4) {
                                        let r = CGRect(x: CGFloat(step) * col + 1, y: 0, width: col - 2, height: size.height)
                                        if step % 16 == 0 { barCols.addRect(r) } else { beatCols.addRect(r) }
                                    }
                                    c.fill(beatCols, with: .color(Color(white: 0.17)))
                                    c.fill(barCols, with: .color(Color(white: 0.24)))

                                    var gridMask = Path()
                                    for step in 0...activeLen {
                                        let x = CGFloat(step) * col
                                        gridMask.move(to: CGPoint(x: x, y: 0))
                                        gridMask.addLine(to: CGPoint(x: x, y: size.height))
                                    }
                                    for row in 0...12 {
                                        let y = CGFloat(row) * 12
                                        gridMask.move(to: CGPoint(x: 0, y: y))
                                        gridMask.addLine(to: CGPoint(x: activeWidth, y: y))
                                    }
                                    c.stroke(gridMask, with: .color(.black), lineWidth: 2)
                                }

                                var yellowDots = Path()
                                var cyanDots = Path()
                                var orangeDots = Path()
                                var purpleDots = Path()
                                for row in 0..<12 {
                                    for step in 0..<min(64, activeLen) {
                                        let v: UInt8
                                        if let s8 = steps808 {
                                            v = s8[row][step] ? 1 : 0
                                        } else if let s9 = steps909 {
                                            v = s9[row][step]
                                        } else {
                                            v = 0
                                        }
                                        if v > 0 {
                                            let hitSize: CGFloat = v == 2 ? 8 : 6
                                            let midX = CGFloat(step) * col + col * 0.5
                                            let midY = CGFloat(row) * 12 + 6
                                            let dot = CGRect(x: midX - hitSize * 0.5, y: midY - hitSize * 0.5, width: hitSize, height: hitSize)
                                            if row == 0 {
                                                yellowDots.addRect(dot)
                                            } else if v == 3 {
                                                purpleDots.addRect(dot)
                                                purpleDots.addRect(dot.offsetBy(dx: 5, dy: 0))
                                            } else if v == 2 {
                                                orangeDots.addRect(dot)
                                            } else {
                                                cyanDots.addRect(dot)
                                            }
                                        }
                                    }
                                }
                                if !yellowDots.isEmpty { c.fill(yellowDots, with: .color(.yellow)) }
                                if !cyanDots.isEmpty { c.fill(cyanDots, with: .color(.cyan)) }
                                if !orangeDots.isEmpty { c.fill(orangeDots, with: .color(.orange)) }
                                if !purpleDots.isEmpty { c.fill(purpleDots, with: .color(.purple)) }
                            }.gesture(DragGesture(minimumDistance:0).onChanged{g in
                                guard g.location.x>=0,g.location.y>=0,g.location.x<col*64,g.location.y<144 else{return}
                                let step=Int(g.location.x/col),row=Int(g.location.y/12)
                                guard (0..<length).contains(step),(0..<12).contains(row)else{return}
                                if paint == nil {let target:UInt8 = row==0 ? 1:brush;paint=value(row,step)==target ? 0:target}
                                edit(row,step,paint!)
                            }.onEnded{_ in paint=nil})
                            EditorPlayhead(playback:playback,selected:selection,column:col,height:144)
                                .id(state808 != nil ? 2 : 3)
                                .allowsHitTesting(false)
                        }.frame(width:col*64,height:144)
                    }
                }
            }
        }.padding(.vertical,2).frame(height:RackDesignLayout.drumGridHeight).background(Color(white:0.08)).foregroundColor(.white)
            .transaction { $0.animation = nil }
            .help("Klick oder Ziehen: Steps zeichnen/löschen · links: vorhören · Cyan: Hit · Orange: Accent · Violett: Flam")
    }
}

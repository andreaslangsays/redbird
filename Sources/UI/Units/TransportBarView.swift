import RedbirdCore
import SwiftUI

public struct TransportBarView: View {
    @ObservedObject public var clock: SequencerClock
    public let onPlay: () -> Void
    public let onStop: () -> Void
    public let onRewind: () -> Void
    public let onLoadSongRequested: () -> Void
    public let onLoadDemoSongRequested: () -> Void
    
    @State private var isSongMode: Bool = false
    
    public init(
        clock: SequencerClock,
        onPlay: @escaping () -> Void,
        onStop: @escaping () -> Void,
        onRewind: @escaping () -> Void,
        onLoadSongRequested: @escaping () -> Void,
        onLoadDemoSongRequested: @escaping () -> Void = {}
    ) {
        self.clock = clock
        self.onPlay = onPlay
        self.onStop = onStop
        self.onRewind = onRewind
        self.onLoadSongRequested = onLoadSongRequested
        self.onLoadDemoSongRequested = onLoadDemoSongRequested
    }
    
    public var body: some View {
        HStack(spacing: 8) {
            // MARK: Title & Song Menu
            HStack(spacing: 5) {
                Button(action: onLoadSongRequested) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 10))
                        .foregroundColor(Color(white: 0.25))
                        .padding(3)
                        .background(
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(white: 0.85))
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.4), lineWidth: 0.5))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Song öffnen (.rb338song / .rbs)")
                
                Button(action: onLoadDemoSongRequested) {
                    Text("DEMO")
                        .font(.system(size: 6.5, weight: .heavy, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                        .padding(.horizontal, 3)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(white: 0.85))
                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.4), lineWidth: 0.5))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Original-Demosong laden")
                
                VStack(alignment: .leading, spacing: 0) {
                    Text("Redbird")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundColor(Color(white: 0.2))
                    Text("Techno Microcomposer")
                        .font(.system(size: 6, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.4))
                }
            }
            .frame(width: 140, alignment: .leading)
            .padding(.leading, 6)
            
            Spacer()
            
            // MARK: Sync & Tempo
            HStack(spacing: 6) {
                RetroKnob(title: "SHUF", value: $clock.shuffle, diameter: 16, defaultValue: 0.0).midiLearnParameter(.shuffle)
                
                VStack(spacing: 1) {
                    Text("TEMPO")
                        .font(.system(size: 6, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.2))
                    
                    HStack(spacing: 2) {
                        LEDDisplay(text: String(format: "%03d", Int(clock.bpm)), digitCount: 3, fontSize: 13).midiLearnParameter(.tempo)
                        
                        VStack(spacing: 1) {
                            Button {
                                clock.bpm = min(240.0, clock.bpm + 1.0)
                            } label: {
                                Image(systemName: "triangle.fill")
                                    .font(.system(size: 5))
                                    .frame(width: 10, height: 7)
                                    .background(Color(white: 0.85))
                                    .cornerRadius(1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            
                            Button {
                                clock.bpm = max(60.0, clock.bpm - 1.0)
                            } label: {
                                Image(systemName: "triangle.fill")
                                    .font(.system(size: 5))
                                    .rotationEffect(.degrees(180))
                                    .frame(width: 10, height: 7)
                                    .background(Color(white: 0.85))
                                    .cornerRadius(1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            
            Spacer()
            
            // MARK: Transport Buttons (Play, Stop, Rewind)
            HStack(spacing: 3) {
                // Play Button
                Button(action: onPlay) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.35), lineWidth: 0.5))
                        
                        Image(systemName: "play.fill")
                            .font(.system(size: 9))
                            .foregroundColor(clock.isPlaying ? Color(red: 0.1, green: 0.85, blue: 0.1) : Color(white: 0.2))
                            .shadow(color: clock.isPlaying ? Color.green : .clear, radius: 2)
                    }
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                
                // Stop Button
                Button(action: onStop) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.35), lineWidth: 0.5))
                        
                        Rectangle()
                            .fill(!clock.isPlaying ? Color.red : Color(white: 0.2))
                            .frame(width: 8, height: 8)
                            .shadow(color: !clock.isPlaying ? Color.red.opacity(0.8) : .clear, radius: 2)
                    }
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                
                // Rewind Button
                Button(action: onRewind) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                            .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.35), lineWidth: 0.5))
                        
                        Image(systemName: "backward.fill")
                            .font(.system(size: 7))
                            .foregroundColor(Color(white: 0.2))
                    }
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            
            Spacer()
            
            // MARK: Pattern / Song mode selector
            HStack(spacing: 4) {
                Text("Pattern")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.2))
                
                RetroLED(isOn: !isSongMode, color: .green, diameter: 5)
                
                Button {
                    isSongMode.toggle()
                } label: {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(white: 0.8))
                        .frame(width: 14, height: 12)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.4), lineWidth: 0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                
                RetroLED(isOn: isSongMode, color: .yellow, diameter: 5)
                
                Text("Song")
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(white: 0.2))
            }
            
            Spacer()
            
            // MARK: Loop / Bar Counters
            HStack(spacing: 4) {
                VStack(spacing: 1) {
                    Text("Bar")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                    LEDDisplay(text: String(format: "%03d", clock.songBar), digitCount: 3, fontSize: 10)
                }
                
                VStack(spacing: 1) {
                    Text("Start")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                    LEDDisplay(text: "001", digitCount: 3, fontSize: 10)
                }
                
                VStack(spacing: 1) {
                    Text("Length")
                        .font(.system(size: 5.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(white: 0.25))
                    LEDDisplay(text: "004", digitCount: 3, fontSize: 10)
                }
            }
            .padding(.trailing, 6)
        }
        .frame(height: 44)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.72, green: 0.74, blue: 0.76),
                    Color(red: 0.60, green: 0.62, blue: 0.64),
                    Color(red: 0.54, green: 0.56, blue: 0.58)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(
            Rectangle()
                .stroke(Color.black, lineWidth: 1)
        )
    }
}

import Foundation

/// Represents a fully loaded Redbird Song (.RBS)
public struct RBSSong {
    public var title: String
    public var bpm: Double
    public var modName: String
    
    // Synth Units
    public var synth1Patterns: [TB303Pattern] // 32 patterns
    public var synth1Waveform: TB303Waveform
    public var synth1Tune: Float
    public var synth1Cutoff: Float
    public var synth1Reso: Float
    public var synth1EnvMod: Float
    public var synth1Decay: Float
    public var synth1Accent: Float
    public var synth1SelectedPattern: Int
    
    public var synth2Patterns: [TB303Pattern] // 32 patterns
    public var synth2Waveform: TB303Waveform
    public var synth2Tune: Float
    public var synth2Cutoff: Float
    public var synth2Reso: Float
    public var synth2EnvMod: Float
    public var synth2Decay: Float
    public var synth2Accent: Float
    public var synth2SelectedPattern: Int
    
    // TR-808 Drum Machine
    public var tr808Patterns: [TR808Pattern] // 32 patterns
    public var tr808SelectedPattern: Int
    public var tr808Accent: Float
    public var tr808BdTone: Float
    public var tr808BdDecay: Float
    public var tr808BdLevel: Float
    public var tr808SdTune: Float
    public var tr808SdSnappy: Float
    public var tr808SdLevel: Float
    public var tr808LtTune: Float
    public var tr808LtLevel: Float
    public var tr808LtIsConga: Bool
    public var tr808MtTune: Float
    public var tr808MtLevel: Float
    public var tr808MtIsConga: Bool
    public var tr808HtTune: Float
    public var tr808HtLevel: Float
    public var tr808HtIsConga: Bool
    public var tr808RsLevel: Float
    public var tr808RsIsClaves: Bool
    public var tr808CpLevel: Float
    public var tr808CpIsMaracas: Bool
    public var tr808CbLevel: Float
    public var tr808CyTone: Float
    public var tr808CyDecay: Float
    public var tr808CyLevel: Float
    public var tr808OhDecay: Float
    public var tr808OhLevel: Float
    public var tr808ChLevel: Float
    
    // TR-909 Drum Machine
    public var tr909Patterns: [TR909Pattern] // 32 patterns
    public var tr909SelectedPattern: Int
    public var tr909FlamTime: Float
    public var tr909Accent: Float
    public var tr909BdTune: Float
    public var tr909BdAttack: Float
    public var tr909BdDecay: Float
    public var tr909BdLevel: Float
    public var tr909SdTune: Float
    public var tr909SdTone: Float
    public var tr909SdSnappy: Float
    public var tr909SdLevel: Float
    public var tr909LtTune: Float
    public var tr909LtDecay: Float
    public var tr909LtLevel: Float
    public var tr909MtTune: Float
    public var tr909MtDecay: Float
    public var tr909MtLevel: Float
    public var tr909HtTune: Float
    public var tr909HtDecay: Float
    public var tr909HtLevel: Float
    public var tr909RsLevel: Float
    public var tr909CpLevel: Float
    public var tr909ChDecay: Float
    public var tr909OhDecay: Float
    public var tr909HhLevel: Float
    public var tr909CcTune: Float
    public var tr909CcLevel: Float
    public var tr909RcTune: Float
    public var tr909RcLevel: Float
    
    // Master & Effects
    public var masterVolume: Float
    public var masterCompOn: Bool
    
    public var delayOn: Bool
    public var delaySteps: Int
    public var delayIsTriplet: Bool
    public var delayFeedback: Float
    public var delayPan: Float
    
    public var pcfOn: Bool
    public var pcfPattern: Int
    public var pcfIsBP: Bool
    public var pcfFreq: Float
    public var pcfQ: Float
    public var pcfAmt: Float
    public var pcfDec: Float
    
    public var distOn: Bool
    public var distAmount: Float
    public var distShape: Float
    
    public var compOn: Bool
    public var compRatio: Float
    public var compThres: Float
    
    // Channel Mixer Strips
    public var synth1MixOn: Bool
    public var synth1Volume: Float
    public var synth1Pan: Float
    public var synth1DelaySend: Float
    public var synth1DistOn: Bool
    
    public var synth2MixOn: Bool
    public var synth2Volume: Float
    public var synth2Pan: Float
    public var synth2DelaySend: Float
    public var synth2DistOn: Bool
    
    public var tr808MixOn: Bool
    public var tr808Volume: Float
    public var tr808Pan: Float
    public var tr808DelaySend: Float
    public var tr808DistOn: Bool
    
    public var tr909MixOn: Bool
    public var tr909Volume: Float
    public var tr909Pan: Float
    public var tr909DelaySend: Float
    public var tr909DistOn: Bool
    
    public var pcfRoutedChannel: Int // 0=None, 1=Synth1, 2=Synth2, 3=808, 4=909
    
    public init(
        title: String = "Untitled Song",
        bpm: Double = 140.0,
        modName: String = "Standard Redbird",
        synth1Patterns: [TB303Pattern] = (0..<32).map { _ in TB303Pattern() },
        synth1Waveform: TB303Waveform = .sawtooth,
        synth1Tune: Float = 0.5,
        synth1Cutoff: Float = 0.5,
        synth1Reso: Float = 0.5,
        synth1EnvMod: Float = 0.5,
        synth1Decay: Float = 0.5,
        synth1Accent: Float = 0.5,
        synth1SelectedPattern: Int = 0,
        synth2Patterns: [TB303Pattern] = (0..<32).map { _ in TB303Pattern() },
        synth2Waveform: TB303Waveform = .sawtooth,
        synth2Tune: Float = 0.5,
        synth2Cutoff: Float = 0.5,
        synth2Reso: Float = 0.5,
        synth2EnvMod: Float = 0.5,
        synth2Decay: Float = 0.5,
        synth2Accent: Float = 0.5,
        synth2SelectedPattern: Int = 0,
        tr808Patterns: [TR808Pattern] = (0..<32).map { _ in TR808Pattern() },
        tr808SelectedPattern: Int = 0,
        tr808Accent: Float = 0.58,
        tr808BdTone: Float = 0.88,
        tr808BdDecay: Float = 0.55,
        tr808BdLevel: Float = 0.85,
        tr808SdTune: Float = 0.74,
        tr808SdSnappy: Float = 0.55,
        tr808SdLevel: Float = 0.80,
        tr808LtTune: Float = 0.75,
        tr808LtLevel: Float = 0.70,
        tr808LtIsConga: Bool = false,
        tr808MtTune: Float = 0.75,
        tr808MtLevel: Float = 0.70,
        tr808MtIsConga: Bool = false,
        tr808HtTune: Float = 0.75,
        tr808HtLevel: Float = 0.70,
        tr808HtIsConga: Bool = false,
        tr808RsLevel: Float = 0.75,
        tr808RsIsClaves: Bool = false,
        tr808CpLevel: Float = 0.75,
        tr808CpIsMaracas: Bool = false,
        tr808CbLevel: Float = 0.70,
        tr808CyTone: Float = 0.70,
        tr808CyDecay: Float = 0.55,
        tr808CyLevel: Float = 0.70,
        tr808OhDecay: Float = 0.65,
        tr808OhLevel: Float = 0.75,
        tr808ChLevel: Float = 0.75,
        tr909Patterns: [TR909Pattern] = (0..<32).map { _ in TR909Pattern() },
        tr909SelectedPattern: Int = 0,
        tr909FlamTime: Float = 0.40,
        tr909Accent: Float = 0.58,
        tr909BdTune: Float = 0.50,
        tr909BdAttack: Float = 0.65,
        tr909BdDecay: Float = 0.55,
        tr909BdLevel: Float = 0.85,
        tr909SdTune: Float = 0.50,
        tr909SdTone: Float = 0.55,
        tr909SdSnappy: Float = 0.65,
        tr909SdLevel: Float = 0.80,
        tr909LtTune: Float = 0.50,
        tr909LtDecay: Float = 0.50,
        tr909LtLevel: Float = 0.70,
        tr909MtTune: Float = 0.50,
        tr909MtDecay: Float = 0.50,
        tr909MtLevel: Float = 0.70,
        tr909HtTune: Float = 0.50,
        tr909HtDecay: Float = 0.50,
        tr909HtLevel: Float = 0.70,
        tr909RsLevel: Float = 0.75,
        tr909CpLevel: Float = 0.75,
        tr909ChDecay: Float = 0.50,
        tr909OhDecay: Float = 0.65,
        tr909HhLevel: Float = 0.75,
        tr909CcTune: Float = 0.50,
        tr909CcLevel: Float = 0.75,
        tr909RcTune: Float = 0.50,
        tr909RcLevel: Float = 0.75,
        masterVolume: Float = 0.80,
        masterCompOn: Bool = false,
        delayOn: Bool = true,
        delaySteps: Int = 3,
        delayIsTriplet: Bool = false,
        delayFeedback: Float = 0.45,
        delayPan: Float = 0.50,
        pcfOn: Bool = true,
        pcfPattern: Int = 5,
        pcfIsBP: Bool = false,
        pcfFreq: Float = 0.50,
        pcfQ: Float = 0.50,
        pcfAmt: Float = 0.50,
        pcfDec: Float = 0.50,
        distOn: Bool = true,
        distAmount: Float = 0.30,
        distShape: Float = 0.50,
        compOn: Bool = true,
        compRatio: Float = 0.50,
        compThres: Float = 0.50,
        synth1MixOn: Bool = true,
        synth1Volume: Float = 0.80,
        synth1Pan: Float = 0.50,
        synth1DelaySend: Float = 0.0,
        synth1DistOn: Bool = false,
        synth2MixOn: Bool = true,
        synth2Volume: Float = 0.80,
        synth2Pan: Float = 0.50,
        synth2DelaySend: Float = 0.0,
        synth2DistOn: Bool = false,
        tr808MixOn: Bool = true,
        tr808Volume: Float = 0.80,
        tr808Pan: Float = 0.50,
        tr808DelaySend: Float = 0.0,
        tr808DistOn: Bool = false,
        tr909MixOn: Bool = true,
        tr909Volume: Float = 0.80,
        tr909Pan: Float = 0.50,
        tr909DelaySend: Float = 0.0,
        tr909DistOn: Bool = false,
        pcfRoutedChannel: Int = 0
    ) {
        self.title = title
        self.bpm = bpm
        self.modName = modName
        self.synth1Patterns = synth1Patterns
        self.synth1Waveform = synth1Waveform
        self.synth1Tune = synth1Tune
        self.synth1Cutoff = synth1Cutoff
        self.synth1Reso = synth1Reso
        self.synth1EnvMod = synth1EnvMod
        self.synth1Decay = synth1Decay
        self.synth1Accent = synth1Accent
        self.synth1SelectedPattern = synth1SelectedPattern
        self.synth2Patterns = synth2Patterns
        self.synth2Waveform = synth2Waveform
        self.synth2Tune = synth2Tune
        self.synth2Cutoff = synth2Cutoff
        self.synth2Reso = synth2Reso
        self.synth2EnvMod = synth2EnvMod
        self.synth2Decay = synth2Decay
        self.synth2Accent = synth2Accent
        self.synth2SelectedPattern = synth2SelectedPattern
        self.tr808Patterns = tr808Patterns
        self.tr808SelectedPattern = tr808SelectedPattern
        self.tr808Accent = tr808Accent
        self.tr808BdTone = tr808BdTone
        self.tr808BdDecay = tr808BdDecay
        self.tr808BdLevel = tr808BdLevel
        self.tr808SdTune = tr808SdTune
        self.tr808SdSnappy = tr808SdSnappy
        self.tr808SdLevel = tr808SdLevel
        self.tr808LtTune = tr808LtTune
        self.tr808LtLevel = tr808LtLevel
        self.tr808LtIsConga = tr808LtIsConga
        self.tr808MtTune = tr808MtTune
        self.tr808MtLevel = tr808MtLevel
        self.tr808MtIsConga = tr808MtIsConga
        self.tr808HtTune = tr808HtTune
        self.tr808HtLevel = tr808HtLevel
        self.tr808HtIsConga = tr808HtIsConga
        self.tr808RsLevel = tr808RsLevel
        self.tr808RsIsClaves = tr808RsIsClaves
        self.tr808CpLevel = tr808CpLevel
        self.tr808CpIsMaracas = tr808CpIsMaracas
        self.tr808CbLevel = tr808CbLevel
        self.tr808CyTone = tr808CyTone
        self.tr808CyDecay = tr808CyDecay
        self.tr808CyLevel = tr808CyLevel
        self.tr808OhDecay = tr808OhDecay
        self.tr808OhLevel = tr808OhLevel
        self.tr808ChLevel = tr808ChLevel
        self.tr909Patterns = tr909Patterns
        self.tr909SelectedPattern = tr909SelectedPattern
        self.tr909FlamTime = tr909FlamTime
        self.tr909Accent = tr909Accent
        self.tr909BdTune = tr909BdTune
        self.tr909BdAttack = tr909BdAttack
        self.tr909BdDecay = tr909BdDecay
        self.tr909BdLevel = tr909BdLevel
        self.tr909SdTune = tr909SdTune
        self.tr909SdTone = tr909SdTone
        self.tr909SdSnappy = tr909SdSnappy
        self.tr909SdLevel = tr909SdLevel
        self.tr909LtTune = tr909LtTune
        self.tr909LtDecay = tr909LtDecay
        self.tr909LtLevel = tr909LtLevel
        self.tr909MtTune = tr909MtTune
        self.tr909MtDecay = tr909MtDecay
        self.tr909MtLevel = tr909MtLevel
        self.tr909HtTune = tr909HtTune
        self.tr909HtDecay = tr909HtDecay
        self.tr909HtLevel = tr909HtLevel
        self.tr909RsLevel = tr909RsLevel
        self.tr909CpLevel = tr909CpLevel
        self.tr909ChDecay = tr909ChDecay
        self.tr909OhDecay = tr909OhDecay
        self.tr909HhLevel = tr909HhLevel
        self.tr909CcTune = tr909CcTune
        self.tr909CcLevel = tr909CcLevel
        self.tr909RcTune = tr909RcTune
        self.tr909RcLevel = tr909RcLevel
        
        self.masterVolume = masterVolume
        self.masterCompOn = masterCompOn
        self.delayOn = delayOn
        self.delaySteps = delaySteps
        self.delayIsTriplet = delayIsTriplet
        self.delayFeedback = delayFeedback
        self.delayPan = delayPan
        self.pcfOn = pcfOn
        self.pcfPattern = pcfPattern
        self.pcfIsBP = pcfIsBP
        self.pcfFreq = pcfFreq
        self.pcfQ = pcfQ
        self.pcfAmt = pcfAmt
        self.pcfDec = pcfDec
        self.distOn = distOn
        self.distAmount = distAmount
        self.distShape = distShape
        self.compOn = compOn
        self.compRatio = compRatio
        self.compThres = compThres
        
        self.synth1MixOn = synth1MixOn
        self.synth1Volume = synth1Volume
        self.synth1Pan = synth1Pan
        self.synth1DelaySend = synth1DelaySend
        self.synth1DistOn = synth1DistOn
        
        self.synth2MixOn = synth2MixOn
        self.synth2Volume = synth2Volume
        self.synth2Pan = synth2Pan
        self.synth2DelaySend = synth2DelaySend
        self.synth2DistOn = synth2DistOn
        
        self.tr808MixOn = tr808MixOn
        self.tr808Volume = tr808Volume
        self.tr808Pan = tr808Pan
        self.tr808DelaySend = tr808DelaySend
        self.tr808DistOn = tr808DistOn
        
        self.tr909MixOn = tr909MixOn
        self.tr909Volume = tr909Volume
        self.tr909Pan = tr909Pan
        self.tr909DelaySend = tr909DelaySend
        self.tr909DistOn = tr909DistOn
        self.pcfRoutedChannel = pcfRoutedChannel
    }
}

/// Parser for authentic Redbird .RBS song files.
public enum RBSParser {
    public static func parse(data: Data, filename: String = "") -> RBSSong? {
        guard data.count > 32 else { return nil }
        
        // IFF Header check
        let magic = String(decoding: data[0..<4], as: UTF8.self)
        guard magic == "CAT " else { return nil }
        
        let subType = String(decoding: data[8..<12], as: UTF8.self)
        guard subType == "RB40" || subType == "RB33" else { return nil }
        
        var song = RBSSong(title: (filename as NSString).deletingPathExtension)
        
        // Scan for chunks
        var pos = 12
        var synthChunks: [Data] = []
        var chunk808: Data?
        var chunk909: Data?
        var chunkMixr: Data?
        var chunkDely: Data?
        var chunkPcf: Data?
        var chunkDist: Data?
        var chunkComp: Data?
        
        while pos + 8 <= data.count {
            let chunkId = String(decoding: data[pos..<pos+4], as: UTF8.self)
            let chunkLen = Int(data[pos+4]) << 24 | Int(data[pos+5]) << 16 | Int(data[pos+6]) << 8 | Int(data[pos+7])
            pos += 8
            
            if chunkId == "CAT " || chunkId == "FORM" || chunkId == "LIST" {
                pos += 4 // Skip sub type
                continue
            }
            
            guard pos + chunkLen <= data.count else { break }
            let chunkData = data.subdata(in: pos..<(pos + chunkLen))
            
            if chunkId == "GLOB" && chunkData.count >= 48 {
                let rawBpm = UInt32(chunkData[2]) << 24 | UInt32(chunkData[3]) << 16 | UInt32(chunkData[4]) << 8 | UInt32(chunkData[5])
                let bpmVal = Double(rawBpm) / 1000.0
                if bpmVal >= 40.0 && bpmVal <= 300.0 {
                    song.bpm = bpmVal
                }
                
                let modSlice = chunkData[16..<min(chunkData.count, 48)]
                if let nullIdx = modSlice.firstIndex(of: 0) {
                    song.modName = String(decoding: chunkData[16..<nullIdx], as: UTF8.self)
                }
            } else if chunkId == "303 " && chunkData.count >= 1097 {
                synthChunks.append(chunkData)
            } else if chunkId == "808 " && chunkData.count >= 6238 {
                chunk808 = chunkData
            } else if chunkId == "909 " && chunkData.count >= 6239 {
                chunk909 = chunkData
            } else if chunkId == "MIXR" && chunkData.count >= 64 {
                chunkMixr = chunkData
            } else if chunkId == "DELY" && chunkData.count >= 5 {
                chunkDely = chunkData
            } else if chunkId == "PCF " && chunkData.count >= 7 {
                chunkPcf = chunkData
            } else if chunkId == "DIST" && chunkData.count >= 3 {
                chunkDist = chunkData
            } else if chunkId == "COMP" && chunkData.count >= 3 {
                chunkComp = chunkData
            }
            
            pos += chunkLen
            if chunkLen % 2 != 0 {
                pos += 1 // IFF word alignment
            }
        }
        
        // Parse Synth 1 & 2
        if let s1 = synthChunks.first {
            parse303Chunk(data: s1, into: &song, synthUnit: 1)
        }
        if synthChunks.count > 1 {
            parse303Chunk(data: synthChunks[1], into: &song, synthUnit: 2)
        }
        
        // Parse TR-808
        if let d8 = chunk808 {
            parse808Chunk(data: d8, into: &song)
        }
        
        // Parse TR-909
        if let d9 = chunk909 {
            parse909Chunk(data: d9, into: &song)
        }
        
        // Parse Master Mixer & FX
        if let dMix = chunkMixr {
            parseMixrChunk(data: dMix, into: &song)
        }
        if let dDel = chunkDely {
            parseDelyChunk(data: dDel, into: &song)
        }
        if let dPcf = chunkPcf {
            parsePcfChunk(data: dPcf, into: &song)
        }
        if let dDst = chunkDist {
            parseDistChunk(data: dDst, into: &song)
        }
        if let dCmp = chunkComp {
            parseCompChunk(data: dCmp, into: &song)
        }
        
        return song
    }
    
    private static func parse303Chunk(data: Data, into song: inout RBSSong, synthUnit: Int) {
        guard data.count >= 1097 else { return }
        
        let waveRaw = data[0]
        let wave: TB303Waveform = (waveRaw == 1) ? .square : .sawtooth
        let patIdx = Int(data[1])
        let tune = Float(data[2]) / 127.0
        let cutoff = Float(data[3]) / 127.0
        let reso = Float(data[4]) / 127.0
        let envMod = Float(data[5]) / 127.0
        let decay = Float(data[6]) / 127.0
        let accent = Float(data[7]) / 127.0
        
        var patterns: [TB303Pattern] = []
        let patData = data.subdata(in: 9..<1097)
        
        for p in 0..<32 {
            let offset = p * 34
            guard offset + 34 <= patData.count else { break }
            let isTriplet = (patData[offset] == 1)
            let stepCount = Int(patData[offset + 1])
            
            var steps: [TB303Step] = []
            for s in 0..<16 {
                let sOffset = offset + 2 + s * 2
                let note = Int(patData[sOffset])
                let flags = patData[sOffset + 1]
                
                let isAccent = (flags & 1) != 0
                let isSlide = (flags & 2) != 0
                let isDown = (flags & 4) != 0
                let isUp = (flags & 8) != 0
                let isRest = (flags & 16) != 0
                
                let step = TB303Step(
                    stepIndex: s,
                    note: note,
                    isAccent: isAccent,
                    isSlide: isSlide,
                    isRest: isRest,
                    isDown: isDown,
                    isUp: isUp
                )
                steps.append(step)
            }
            
            let pattern = TB303Pattern(steps: steps, stepCount: max(1, min(16, stepCount)), isTriplet: isTriplet)
            patterns.append(pattern)
        }
        
        if synthUnit == 1 {
            song.synth1Waveform = wave
            song.synth1SelectedPattern = min(31, patIdx)
            song.synth1Tune = tune
            song.synth1Cutoff = cutoff
            song.synth1Reso = reso
            song.synth1EnvMod = envMod
            song.synth1Decay = decay
            song.synth1Accent = accent
            song.synth1Patterns = patterns
        } else {
            song.synth2Waveform = wave
            song.synth2SelectedPattern = min(31, patIdx)
            song.synth2Tune = tune
            song.synth2Cutoff = cutoff
            song.synth2Reso = reso
            song.synth2EnvMod = envMod
            song.synth2Decay = decay
            song.synth2Accent = accent
            song.synth2Patterns = patterns
        }
    }
    
    private static func parse808Chunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 6238 else { return }
        
        // Header (30 bytes)
        song.tr808SelectedPattern = min(31, Int(data[1]))
        song.tr808Accent = Float(data[2]) / 127.0
        song.tr808BdTone = Float(data[3]) / 127.0
        song.tr808BdDecay = Float(data[4]) / 127.0
        song.tr808BdLevel = Float(data[5]) / 127.0
        song.tr808SdTune = Float(data[6]) / 127.0
        song.tr808SdSnappy = Float(data[7]) / 127.0
        song.tr808SdLevel = Float(data[8]) / 127.0
        song.tr808LtTune = Float(data[9]) / 127.0
        song.tr808LtLevel = Float(data[10]) / 127.0
        song.tr808LtIsConga = (data[11] == 1)
        song.tr808MtTune = Float(data[12]) / 127.0
        song.tr808MtLevel = Float(data[13]) / 127.0
        song.tr808MtIsConga = (data[14] == 1)
        song.tr808HtTune = Float(data[15]) / 127.0
        song.tr808HtLevel = Float(data[16]) / 127.0
        song.tr808HtIsConga = (data[17] == 1)
        song.tr808RsLevel = Float(data[18]) / 127.0
        song.tr808RsIsClaves = (data[19] == 1)
        song.tr808CpLevel = Float(data[20]) / 127.0
        song.tr808CpIsMaracas = (data[21] == 1)
        song.tr808CbLevel = Float(data[22]) / 127.0
        song.tr808CyTone = Float(data[23]) / 127.0
        song.tr808CyDecay = Float(data[24]) / 127.0
        song.tr808CyLevel = Float(data[25]) / 127.0
        song.tr808OhDecay = Float(data[26]) / 127.0
        song.tr808OhLevel = Float(data[27]) / 127.0
        song.tr808ChLevel = Float(data[29]) / 127.0
        
        // 32 patterns x 194 bytes
        var patterns: [TR808Pattern] = []
        for p in 0..<32 {
            let offset = 30 + p * 194
            guard offset + 194 <= data.count else { break }
            let isTriplet = (data[offset] == 1)
            let stepCount = max(1, min(16, Int(data[offset + 1])))
            
            var steps = [[Bool]](repeating: [Bool](repeating: false, count: 16), count: 12)
            for s in 0..<16 {
                let stepOffset = offset + 2 + s * 12
                for inst in 0..<12 {
                    steps[inst][s] = (data[stepOffset + inst] > 0)
                }
            }
            patterns.append(TR808Pattern(steps: steps, stepCount: stepCount, isTriplet: isTriplet))
        }
        song.tr808Patterns = patterns
    }
    
    private static func parse909Chunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 6239 else { return }
        
        // Header (31 bytes)
        song.tr909SelectedPattern = min(31, Int(data[1]))
        song.tr909FlamTime = Float(data[2]) / 127.0
        song.tr909Accent = Float(data[3]) / 127.0
        song.tr909BdTune = Float(data[4]) / 127.0
        song.tr909BdAttack = Float(data[5]) / 127.0
        song.tr909BdDecay = Float(data[6]) / 127.0
        song.tr909BdLevel = Float(data[7]) / 127.0
        song.tr909SdTune = Float(data[8]) / 127.0
        song.tr909SdTone = Float(data[9]) / 127.0
        song.tr909SdSnappy = Float(data[10]) / 127.0
        song.tr909SdLevel = Float(data[11]) / 127.0
        song.tr909LtTune = Float(data[12]) / 127.0
        song.tr909LtDecay = Float(data[13]) / 127.0
        song.tr909LtLevel = Float(data[14]) / 127.0
        song.tr909MtTune = Float(data[15]) / 127.0
        song.tr909MtDecay = Float(data[16]) / 127.0
        song.tr909MtLevel = Float(data[17]) / 127.0
        song.tr909HtTune = Float(data[18]) / 127.0
        song.tr909HtDecay = Float(data[19]) / 127.0
        song.tr909HtLevel = Float(data[20]) / 127.0
        song.tr909RsLevel = Float(data[21]) / 127.0
        song.tr909CpLevel = Float(data[22]) / 127.0
        song.tr909ChDecay = Float(data[23]) / 127.0
        song.tr909OhDecay = Float(data[24]) / 127.0
        song.tr909HhLevel = Float(data[25]) / 127.0
        song.tr909CcTune = Float(data[26]) / 127.0
        song.tr909CcLevel = Float(data[27]) / 127.0
        song.tr909RcTune = Float(data[28]) / 127.0
        song.tr909RcLevel = Float(data[29]) / 127.0
        
        // 32 patterns x 194 bytes
        var patterns: [TR909Pattern] = []
        for p in 0..<32 {
            let offset = 31 + p * 194
            guard offset + 194 <= data.count else { break }
            let isTriplet = (data[offset] == 1)
            let stepCount = max(1, min(16, Int(data[offset + 1])))
            
            var steps = [[UInt8]](repeating: [UInt8](repeating: 0, count: 16), count: 12)
            for s in 0..<16 {
                let stepOffset = offset + 2 + s * 12
                for inst in 0..<12 {
                    steps[inst][s] = data[stepOffset + inst]
                }
            }
            patterns.append(TR909Pattern(steps: steps, stepCount: stepCount, isTriplet: isTriplet))
        }
        song.tr909Patterns = patterns
    }
    
    private static func parseMixrChunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 64 else { return }
        song.masterVolume = Float(data[0]) / 127.0
        song.pcfRoutedChannel = Int(data[1]) // 0=None, 1=Synth1, 2=Synth2, 3=808, 4=909
        
        // Synth 1 Strip (bytes 16..27)
        song.synth1MixOn = (data[16] == 1)
        song.synth1Volume = Float(data[17]) / 127.0
        song.synth1Pan = Float(data[18]) / 127.0
        song.synth1DelaySend = Float(data[19]) / 127.0
        song.synth1DistOn = (data[20] == 1)
        
        // Synth 2 Strip (bytes 28..39)
        song.synth2MixOn = (data[28] == 1)
        song.synth2Volume = Float(data[29]) / 127.0
        song.synth2Pan = Float(data[30]) / 127.0
        song.synth2DelaySend = Float(data[31]) / 127.0
        song.synth2DistOn = (data[32] == 1)
        
        // TR-808 Strip (bytes 40..51)
        song.tr808MixOn = (data[40] == 1)
        song.tr808Volume = Float(data[41]) / 127.0
        song.tr808Pan = Float(data[42]) / 127.0
        song.tr808DelaySend = Float(data[43]) / 127.0
        song.tr808DistOn = (data[44] == 1)
        
        // TR-909 Strip (bytes 52..63)
        song.tr909MixOn = (data[52] == 1)
        song.tr909Volume = Float(data[53]) / 127.0
        song.tr909Pan = Float(data[54]) / 127.0
        song.tr909DelaySend = Float(data[55]) / 127.0
        song.tr909DistOn = (data[56] == 1)
    }
    
    private static func parseDelyChunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 5 else { return }
        song.delayOn = (data[0] == 1)
        song.delaySteps = max(1, min(16, Int(data[1])))
        song.delayIsTriplet = (data[2] == 1)
        song.delayFeedback = Float(data[3]) / 127.0
        song.delayPan = Float(data[4]) / 127.0
    }
    
    private static func parsePcfChunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 7 else { return }
        song.pcfOn = (data[0] == 1)
        song.pcfFreq = Float(data[1]) / 127.0
        song.pcfQ = Float(data[2]) / 127.0
        song.pcfAmt = Float(data[3]) / 127.0
        song.pcfDec = Float(data[4]) / 127.0
        song.pcfPattern = min(54, Int(data[5]))
        song.pcfIsBP = (data[6] == 1)
    }
    
    private static func parseDistChunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 3 else { return }
        song.distOn = (data[0] == 1)
        song.distAmount = Float(data[1]) / 127.0
        song.distShape = Float(data[2]) / 127.0
    }
    
    private static func parseCompChunk(data: Data, into song: inout RBSSong) {
        guard data.count >= 3 else { return }
        song.compOn = (data[0] == 1)
        song.compRatio = Float(data[1]) / 127.0
        song.compThres = Float(data[2]) / 127.0
    }
}

import AudioToolbox
import CoreAudio
import Combine
import Foundation

struct AudioOutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let sampleRate: Double
}

/// Hardware queries run on the host thread, never from render or the meter timer.
enum AudioOutputDevices {
    static func resolve(uid: String?, devices: [AudioOutputDevice], defaultID: AudioDeviceID) -> AudioOutputDevice? {
        if let uid, let selected = devices.first(where: { $0.uid == uid }) { return selected }
        return devices.first { $0.id == defaultID }
    }
    static func number<T>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, initial: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = initial, size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0)
        }
        return result == noErr ? value : nil
    }
    static func string(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let result = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0) }
        guard result == noErr else { return nil }
        return value as String
    }
    static var defaultID: AudioDeviceID { number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0)) ?? 0 }
    static func list() -> [AudioOutputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        guard size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let result = ids.withUnsafeMutableBytes { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, $0.baseAddress!) }
        guard result == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0,
                  number(id, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1,
                  let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName),
                  let rate = number(id, kAudioDevicePropertyNominalSampleRate, initial: Double(0)), rate.isFinite, rate > 0 else { return nil }
            return AudioOutputDevice(id: id, uid: uid, name: name, sampleRate: rate)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func currentID(_ unit: AudioUnit?) -> AudioDeviceID? {
        guard let unit else { return nil }
        var id: AudioDeviceID = 0, size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, &size) == noErr else { return nil }
        return id
    }
    static func select(_ device: AudioDeviceID, unit: AudioUnit?) throws {
        guard let unit else { throw NSError(domain: "Redbird.AudioOutput", code: -1, userInfo: [NSLocalizedDescriptionKey: "Audio-Ausgang ist noch nicht verfügbar."]) }
        var id = device
        let result = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard result == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result), userInfo: [NSLocalizedDescriptionKey: "Audio-Ausgang konnte nicht gewählt werden (\(result))."]) }
    }
}

@MainActor final class AudioOutputState: ObservableObject {
    static let shared = AudioOutputState()
    private static let key = "Redbird.AudioOutput.UID"
    @Published private(set) var devices: [AudioOutputDevice] = []
    @Published private(set) var selectedUID: String
    @Published private(set) var currentName = "Audio-Engine nicht aktiv"
    @Published private(set) var sampleRate: Double = 0
    @Published private(set) var bufferFrames: UInt32?
    @Published private(set) var problem: String?
    private weak var engine: AudioEngine?
    private var listener: AudioObjectPropertyListenerBlock?
    var savedUID: String? { selectedUID.isEmpty ? nil : selectedUID }
    var unavailable: Bool { savedUID != nil && !devices.contains(where: { $0.uid == savedUID }) }

    private init() {
        selectedUID = UserDefaults.standard.string(forKey: Self.key) ?? ""
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.hardwareChanged() }
        }
        self.listener = listener
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main, listener)
        }
    }
    func report(_ message: String) { problem = message }
    func attach(_ engine: AudioEngine) { self.engine = engine; refresh() }
    func refresh() {
        devices = AudioOutputDevices.list()
        let id = engine?.currentAudioOutputID
        currentName = devices.first { $0.id == id }?.name ?? "Kein Audio-Ausgang aktiv"
        sampleRate = engine?.outputSampleRate ?? 0
        bufferFrames = engine?.outputBufferFrames
    }
    func select(uid: String) {
        guard let engine else { problem = "Standalone-Audio-Engine ist noch nicht aktiv."; return }
        do {
            let available = AudioOutputDevices.list()
            guard let device = AudioOutputDevices.resolve(uid: uid.isEmpty ? nil : uid, devices: available, defaultID: AudioOutputDevices.defaultID),
                  uid.isEmpty || device.uid == uid else { throw NSError(domain: "Redbird.AudioOutput", code: -2, userInfo: [NSLocalizedDescriptionKey: "Das gewählte Gerät ist nicht mehr verfügbar."]) }
            try engine.selectAudioOutput(device)
            selectedUID = uid
            UserDefaults.standard.set(uid, forKey: Self.key)
            problem = engine.preparationError
        } catch { problem = error.localizedDescription }
        refresh()
    }
    private func hardwareChanged() {
        refresh()
        guard let engine, let target = AudioOutputDevices.resolve(uid: savedUID, devices: devices, defaultID: AudioOutputDevices.defaultID), engine.currentAudioOutputID != target.id else { return }
        do { try engine.selectAudioOutput(target); problem = nil }
        catch { problem = error.localizedDescription }
        refresh()
    }
}

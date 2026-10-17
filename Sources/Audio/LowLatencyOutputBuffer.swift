import AudioToolbox
import CoreAudio

/// Negotiate on the host thread. Device refusal is nonfatal; only read-back
/// values describe the actual buffer. No calls from render or telemetry polling.
enum LowLatencyOutputBuffer {
    static func configure(read: () -> UInt32?, request: (UInt32) -> Bool) -> UInt32? {
        var actual = read()
        for frames: UInt32 in [64, 128, 256] {
            // Never enlarge an already smaller buffer or repeat its current size.
            if let actual, actual > 0, frames >= actual { continue }
            guard request(frames) else { continue }
            actual = read()
            if let actual, actual > 0, actual <= frames { return actual }
        }
        return actual
    }

    static func configure(audioUnit: AudioUnit?) -> UInt32? {
        guard let audioUnit else { return nil }
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioUnitGetProperty(audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                                   kAudioUnitScope_Global, 0, &device, &size) == noErr,
              device != kAudioObjectUnknown else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var writable: DarwinBoolean = false
        let canWrite = AudioObjectIsPropertySettable(device, &address, &writable) == noErr && writable.boolValue
        return configure(read: {
            var frames: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &frames) == noErr,
                  frames > 0 else { return nil }
            return frames
        }, request: { preferred in
            guard canWrite else { return false }
            var frames = preferred
            return AudioObjectSetPropertyData(device, &address, 0, nil,
                UInt32(MemoryLayout<UInt32>.size), &frames) == noErr
        })
    }
}

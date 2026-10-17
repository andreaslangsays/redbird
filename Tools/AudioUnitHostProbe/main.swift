import AppKit
import CoreAudioKit
import AVFoundation
import AudioToolbox
import RedbirdCore

// Explicit local QA only: instantiate the registered, packaged AU out of process.
_ = NSApplication.shared
var finished = false
var result: Int32 = 1
var retainedView: NSViewController?
func fail(_ reason: String) { print("FAIL: \(reason)"); finished = true }
var description = RackAudioUnit.componentDescription
if let subtype = ProcessInfo.processInfo.environment["RB_AU_SUBTYPE"], subtype.utf8.count == 4 {
    description.componentSubType = subtype.utf8.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
}
AUAudioUnit.instantiate(with: description, options: [.loadOutOfProcess]) { au, error in
    guard let au else { fail("instantiate: \(String(describing: error))"); return }
    DispatchQueue.main.async {
        do {
            try au.allocateRenderResources()
            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2),
                  let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 256), let midi = au.scheduleMIDIEventBlock else { fail("buffers/MIDI"); return }
            pcm.frameLength = 256
            var bytes: [UInt8] = [0x90, 48, 110]
            bytes.withUnsafeMutableBufferPointer { midi(64, 0, 3, $0.baseAddress!) }
            var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
            time.mSampleTime = 0; time.mFlags = .sampleTimeValid
            let status = au.renderBlock(&flags, &time, 256, 0, pcm.mutableAudioBufferList, nil)
            guard status == noErr, let samples = pcm.floatChannelData else { fail("render status \(status)"); return }
            let prefixSilent = (0..<64).allSatisfy { samples[0][$0] == 0 }
            let audible = (64..<256).contains { abs(samples[0][$0]) > 0.0001 }
            guard prefixSilent && audible else { fail("MIDI offset/audio"); return }
            guard let data = au.fullStateForDocument?["rackSong"] as? Data else { fail("state"); return }
            _ = try RackDocumentCodec.decodeSong(data)
            print("PASS: registered AU, out-of-process MIDI offset/audio, valid host state")
            au.requestViewController { controller in
                DispatchQueue.main.async {
                    guard let controller else { fail("host view controller unavailable"); return }
                    retainedView = controller
                    _ = controller.view
                    print("PASS: host requested AU view controller \(controller.view.frame.size)")
                    au.deallocateRenderResources()
                    result = 0; finished = true
                }
            }
        } catch { fail(error.localizedDescription) }
    }
}
let deadline = Date().addingTimeInterval(30)
while !finished && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
if !finished { print("FAIL: AU host probe timed out") }
exit(result)

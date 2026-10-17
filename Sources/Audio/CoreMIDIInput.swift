import Foundation
import CoreMIDI
import RedbirdCore

struct MIDIInputSource: Identifiable, Equatable {
    let id: Int32
    let name: String
    let endpoint: MIDIEndpointRef
}
struct ReceivedMIDI: Sendable {
    let message: MIDIMessage
    let connection: UInt64
}
/// Bounded ingress on the CoreMIDI receive thread; no work here touches the render mailbox.
final class MIDIIngress: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [ReceivedMIDI] = []
    private var scheduled = false
    private var overflow = false
    private let capacity = 2048
    var onDrain: (@MainActor ([ReceivedMIDI], Bool) -> Void)?
    init() { pending.reserveCapacity(capacity) }
    private func takeBatch() -> ([ReceivedMIDI], Bool) {
        lock.lock(); defer { lock.unlock() }
        let batch = pending; let didOverflow = overflow
        pending.removeAll(keepingCapacity: true); overflow = false; scheduled = false
        return (batch, didOverflow)
    }
    func enqueue(_ messages: [MIDIMessage], connection: UInt64, truncated: Bool) {
        lock.lock()
        if truncated || pending.count + messages.count > capacity {
            pending.removeAll(keepingCapacity: true); overflow = true
        } else {
            for message in messages { pending.append(.init(message: message, connection: connection)) }
        }
        let needsSchedule = !scheduled
        scheduled = true
        lock.unlock()
        if needsSchedule {
            // Schedule directly on the main run loop, including tracking modes.
            // No extra Swift task scheduling hop; the mailbox still has one producer.
            let runLoop = CFRunLoopGetMain()
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let (batch, didOverflow) = self.takeBatch()
                    self.onDrain?(batch, didOverflow)
                }
            }
            CFRunLoopWakeUp(runLoop)
        }
    }
}
private final class MIDIReceiveBatch {
    var messages: [MIDIMessage] = []
    var truncated = false
    init() { messages.reserveCapacity(32) }
}

/// UMP input asks CoreMIDI to convert sources to MIDI 1.0; Apple parses variable event packets.
@MainActor final class CoreMIDIInput {
    private var client: MIDIClientRef = 0
    private var port: MIDIPortRef = 0
    private var endpoint: MIDIEndpointRef = 0
    private var connection: UInt64 = 1
    private let ingress = MIDIIngress()
    var onSourcesChanged: (() -> Void)?
    var onMessages: (([MIDIMessage], Bool) -> Void)?
    var connectedEndpoint: MIDIEndpointRef { endpoint }
    private(set) var error: String?
    init() {
        ingress.onDrain = { [weak self] received, overflow in
            guard let self else { return }
            let messages = received.filter { $0.connection == self.connection && self.endpoint != 0 }.map(\.message)
            if !messages.isEmpty || overflow { self.onMessages?(messages, overflow) }
        }
        let status = MIDIClientCreateWithBlock("Redbird Live MIDI" as CFString, &client) { [weak self] _ in
            Task { @MainActor [weak self] in self?.onSourcesChanged?() }
        }
        guard status == noErr else { error = "CoreMIDI-Client: \(status)"; return }
        let ingress = self.ingress
        let portStatus = MIDIInputPortCreateWithProtocol(client, "Live input" as CFString, ._1_0, &port) { list, context in
            let batch = MIDIReceiveBatch()
            MIDIEventListForEachEvent(list, { context, _, message in
                guard let context, message.type == .channelVoice1 else { return }
                let batch = Unmanaged<MIDIReceiveBatch>.fromOpaque(context).takeUnretainedValue()
                guard batch.messages.count < 2048 else { batch.truncated = true; return }
                let voice = message.channelVoice1
                let status = UInt8(voice.status.rawValue) << 4 | voice.channel
                let first: UInt8, second: UInt8
                switch status & 0xF0 {
                case 0x80, 0x90: first = voice.note.number; second = voice.note.velocity
                case 0xB0: first = voice.controlChange.index; second = voice.controlChange.data
                default: return
                }
                if let event = MIDIMessage.decode(status: status, data1: first, data2: second) { batch.messages.append(event) }
            }, Unmanaged.passUnretained(batch).toOpaque())
            ingress.enqueue(batch.messages, connection: UInt64(UInt(bitPattern: context)), truncated: batch.truncated)
        }
        if portStatus != noErr { error = "CoreMIDI-Port: \(portStatus)" }
    }
    deinit {
        if port != 0 { MIDIPortDispose(port) }
        if client != 0 { MIDIClientDispose(client) }
    }
    func sources() -> [MIDIInputSource] {
        (0..<MIDIGetNumberOfSources()).compactMap { i in
            let endpoint = MIDIGetSource(i)
            var uniqueID: Int32 = 0
            guard endpoint != 0, MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &uniqueID) == noErr else { return nil }
            var name: Unmanaged<CFString>?
            MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
            return .init(id: uniqueID, name: name?.takeRetainedValue() as String? ?? "MIDI \(uniqueID)", endpoint: endpoint)
        }
    }
    /// Invalidates deliveries from the old source before connecting the replacement.
    func connect(_ source: MIDIInputSource?) {
        guard source?.endpoint ?? 0 != endpoint else { return }
        connection &+= 1
        if endpoint != 0 { MIDIPortDisconnectSource(port, endpoint) }
        endpoint = 0
        guard let source, port != 0 else { return }
        let status = MIDIPortConnectSource(port, source.endpoint, UnsafeMutableRawPointer(bitPattern: UInt(connection)))
        if status == noErr { endpoint = source.endpoint; error = nil }
        else { error = "MIDI-Verbindung: \(status)" }
    }
}

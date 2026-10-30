import RealtimeSupport

/// Host-only conversion; published storage owns all its notes and ordering indices.
final class SynthNotesOwner {
    let pointer: OpaquePointer
    init(_ pointer: OpaquePointer) { self.pointer = pointer }
    deinit { rt_notes_release(pointer); rt_notes_collect() }
}
public struct FixedSynthPattern {
    public var storage = rt_empty_synth_pattern()
    var owner: SynthNotesOwner?

    public init(pattern: TB303Pattern) throws {
        try FreeSynthPatternEditing.validate(pattern)
        guard pattern.freeNotes != nil || pattern.mode == .free else { return }
        let notes = FreeSynthPatternEditing.audibleNotes(pattern)
        storage.hasFreeNotes = 1
        storage.noteCount = UInt32(notes.count)
        let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        // Transfer ownership at an exact legato boundary without releasing the
        // native envelope first. Prepared here, never searched in the callback.
        var continuationEnds: [UInt32: Float] = [:]
        for arrival in notes {
            guard let id = arrival.legatoFromID, let predecessor = byID[id] else { continue }
            let end = predecessor.startBeat + predecessor.durationBeats
            let connected = arrival.legatoFromPreviousLoop
                ? end == pattern.durationBeats && arrival.startBeat == 0
                : end == arrival.startBeat
            if connected {
                continuationEnds[id] = arrival.legatoFromPreviousLoop ? Float(pattern.durationBeats)
                    : min(Float(arrival.startBeat), Float(pattern.durationBeats).nextDown)
            }
        }
        var converted = notes.map { note -> RTSynthNote in
            var result = RTSynthNote()
            result.noteID = note.id; result.legatoFromID = note.legatoFromID ?? 0
            let end = Float(pattern.durationBeats)
            result.startBeat = min(Float(note.startBeat), end.nextDown)
            result.durationBeats = max(Float.leastNonzeroMagnitude, Float(note.durationBeats))
            result.velocity = note.velocity; result.note = note.midiNote; result.flags = (note.isAccent ? 1 : 0) | (note.legatoFromPreviousLoop ? 2 : 0) | (continuationEnds[note.id] != nil ? 4 : 0)
            // Float rounding at a valid right edge must not carry it over the loop.
            if note.startBeat + note.durationBeats == pattern.durationBeats || result.startBeat + result.durationBeats > end {
                result.durationBeats = end - result.startBeat
            }
            if let arrival = continuationEnds[note.id] {
                // Derive the end in the SAME Float domain as the successor.
                // Independent rounding of start and duration can differ by one
                // ULP, invalidating a transfer or scheduling an early reattack.
                result.durationBeats = max(Float.leastNonzeroMagnitude, arrival - result.startBeat)
            }
            return result
        }
        converted.sort { $0.startBeat == $1.startBeat ? $0.noteID < $1.noteID : $0.startBeat < $1.startBeat }
        let endOrder = converted.indices.sorted {
            let a = converted[$0], b = converted[$1]
            let aEnd = a.startBeat + a.durationBeats, bEnd = b.startBeat + b.durationBeats
            return aEnd == bEnd ? a.noteID < b.noteID : aEnd < bEnd
        }.map { UInt32($0) }
        if converted.count > Int(RT_SYNTH_NOTE_CAPACITY) {
            guard let pointer = converted.withUnsafeBufferPointer({ notes in endOrder.withUnsafeBufferPointer { order in
                rt_notes_create(notes.baseAddress, order.baseAddress, UInt32(converted.count))
            } }) else { throw RackDocumentError.invalid("Freie Noten konnten nicht vorbereitet werden.") }
            owner = SynthNotesOwner(pointer); storage.extended = pointer
            return
        }
        withUnsafeMutableBytes(of: &storage.notes) { raw in
            let destination = raw.bindMemory(to: RTSynthNote.self)
            for index in converted.indices { destination[index] = converted[index] }
        }
        withUnsafeMutableBytes(of: &storage.endOrder) { raw in
            for index in endOrder.indices { raw[index] = UInt8(endOrder[index]) }
        }
    }
}

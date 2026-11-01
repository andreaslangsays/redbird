import Combine
import Foundation
import RedbirdCore

struct SongSourceEditorRequest: Equatable {
    let unit: Int
    let requestID: UInt64
    var anchorID: String { Self.anchorID(for: unit) }
    static func anchorID(for unit: Int) -> String { "song-source-editor-\(unit)" }
}

/// Committed edits publish exactly one validated arrangement. The audio clock has its own publisher.
@MainActor final class SongState: ObservableObject {
    @Published private(set) var arrangement = SongArrangement()
    @Published private(set) var selectedBlockID: UInt32?
    @Published private(set) var error: String?
    @Published var playheadBeat: Double = 0
    @Published var activeDrumEditorUnit: Int? = 2
    @Published private(set) var sourceEditorRequest: SongSourceEditorRequest?
    private var sourceRequestID: UInt64 = 0
    /// UI edit sessions must not survive replacing a document, even with equal blocks.
    private(set) var documentGeneration: UInt64 = 0
    private var undoHistory: [SongArrangement] = []
    private var redoHistory: [SongArrangement] = []
    private var nextID: UInt32 = 1

    var canUndo: Bool { !undoHistory.isEmpty }
    var canRedo: Bool { !redoHistory.isEmpty }
    var selectedBlock: SongBlock? { selectedBlockID.flatMap { block(id: $0)?.block } }

    func requestSourceEditor(unit: Int) {
        guard (0..<4).contains(unit) else { return }
        if unit >= 2 {
            activeDrumEditorUnit = unit
        }
        sourceRequestID &+= 1
        sourceEditorRequest = SongSourceEditorRequest(unit: unit, requestID: sourceRequestID)
    }

    func select(id: UInt32?) {
        let valid = id.flatMap { block(id: $0)?.block.id }
        if selectedBlockID != valid { selectedBlockID = valid }
    }
    func block(id: UInt32) -> (unit: Int, block: SongBlock)? {
        for unit in arrangement.tracks.indices {
            if let value = arrangement.tracks[unit].first(where: { $0.id == id }) { return (unit, value) }
        }
        return nil
    }
    @discardableResult func load(_ value: SongArrangement) -> Bool {
        guard value.isValid else { return reject() }
        documentGeneration &+= 1
        undoHistory.removeAll(); redoHistory.removeAll()
        selectedBlockID = nil; error = nil
        arrangement = value
        return true
    }
    @discardableResult func setMode(_ mode: SongPlaybackMode) -> Bool {
        var value = arrangement; value.mode = mode; return commit(value)
    }
    @discardableResult func setLoop(_ loop: Bool) -> Bool {
        var value = arrangement; value.loop = loop; return commit(value)
    }
    @discardableResult func insert(unit: Int, pattern: Int, startBeat: Double, durationBeats: Double) -> UInt32? {
        guard (0..<4).contains(unit), arrangement.tracks[unit].count < 256 else { reject(); return nil }
        let id = allocateID()
        var value = arrangement
        value.tracks[unit].append(SongBlock(id: id, pattern: pattern, startBeat: startBeat, durationBeats: durationBeats))
        value.tracks[unit].sort { $0.startBeat < $1.startBeat }
        guard commit(value) else { return nil }
        select(id: id); return id
    }
    @discardableResult func move(id: UInt32, startBeat: Double) -> Bool {
        update(id: id) { $0.startBeat = startBeat }
    }
    @discardableResult func resize(id: UInt32, durationBeats: Double) -> Bool {
        update(id: id) { $0.durationBeats = durationBeats }
    }
    @discardableResult func setPattern(id: UInt32, pattern: Int) -> Bool {
        update(id: id) { $0.pattern = pattern }
    }
    @discardableResult func repeatBlock(id: UInt32, patternLength: Double, count: Int) -> Bool {
        guard patternLength.isFinite, patternLength > 0, count > 0 else { return reject() }
        return resize(id: id, durationBeats: patternLength * Double(count))
    }
    @discardableResult func duplicate(id: UInt32) -> UInt32? {
        guard let source = block(id: id) else { reject(); return nil }
        return insert(unit: source.unit, pattern: source.block.pattern, startBeat: source.block.endBeat,
                      durationBeats: source.block.durationBeats)
    }
    @discardableResult func delete(id: UInt32) -> Bool {
        guard let source = block(id: id) else { return false }
        var value = arrangement; value.tracks[source.unit].removeAll { $0.id == id }
        guard commit(value) else { return false }
        if selectedBlockID == id { select(id: nil) }
        return true
    }
    @discardableResult func deleteSelected() -> Bool {
        guard let id = selectedBlockID else { return false }
        return delete(id: id)
    }
    @discardableResult func deleteLast(unit: Int) -> Bool {
        guard arrangement.tracks.indices.contains(unit), let last = arrangement.tracks[unit].last else { return false }
        return delete(id: last.id)
    }
    @discardableResult func clearTrack(unit: Int) -> Bool {
        guard arrangement.tracks.indices.contains(unit), !arrangement.tracks[unit].isEmpty else { return false }
        var value = arrangement; value.tracks[unit].removeAll()
        return commit(value)
    }
    @discardableResult func clearAll() -> Bool {
        guard !arrangement.tracks.allSatisfy(\.isEmpty) else { return false }
        var value = arrangement; value.tracks = Array(repeating: [], count: 4)
        return commit(value)
    }
    /// Explicitly replaces the arrangement with four references; never invoked by loading old documents.
    @discardableResult func seed(patterns: [Int], lengths: [Double]) -> Bool {
        guard patterns.count == 4, lengths.count == 4 else { return reject() }
        var value = arrangement
        value.tracks = (0..<4).map { [SongBlock(id: allocateID(), pattern: patterns[$0], startBeat: 0, durationBeats: lengths[$0])] }
        return commit(value)
    }
    func undo() {
        guard let previous = undoHistory.popLast() else { return }
        redoHistory.append(arrangement); error = nil; arrangement = previous; reconcileSelection()
    }
    func redo() {
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(arrangement); error = nil; arrangement = next; reconcileSelection()
    }
    private func update(id: UInt32, edit: (inout SongBlock) -> Void) -> Bool {
        guard let source = block(id: id), let index = arrangement.tracks[source.unit].firstIndex(where: { $0.id == id }) else { return reject() }
        var value = arrangement
        edit(&value.tracks[source.unit][index]); value.tracks[source.unit].sort { $0.startBeat < $1.startBeat }
        return commit(value)
    }
    private func commit(_ value: SongArrangement) -> Bool {
        guard value.isValid else { return reject() }
        error = nil
        guard value != arrangement else { return true }
        undoHistory.append(arrangement)
        if undoHistory.count > 128 { undoHistory.removeFirst() }
        redoHistory.removeAll(); arrangement = value
        reconcileSelection(); return true
    }
    @discardableResult private func reject() -> Bool {
        error = "Änderung abgewiesen: keine Überlappungen, gültige Pattern und Beat-Grenzen; maximal 256 Blöcke je Spur."
        return false
    }
    private func reconcileSelection() { if let id = selectedBlockID, block(id: id) == nil { selectedBlockID = nil } }
    private func allocateID() -> UInt32 {
        let used = Set(arrangement.tracks.flatMap { $0 }.map(\.id))
        while nextID == 0 || used.contains(nextID) { nextID &+= 1 }
        let result = nextID; nextID &+= 1; return result
    }
}

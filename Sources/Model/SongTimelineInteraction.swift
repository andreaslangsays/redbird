import Combine
import Foundation
import RedbirdCore

/// Slot identity determines color everywhere; labels remain the primary identifier.
struct SongPatternTint: Hashable {
    let hue: Double
    let saturation: Double
    let brightness: Double
    init(slot: Int) {
        let slot = max(0, min(31, slot))
        hue = Double((slot * 11) % 32) / 32
        saturation = 0.46 + Double(slot / 8) * 0.025
        brightness = 0.86
    }
}

enum SongTimelineHit: Equatable {
    case empty(unit: Int, beat: Double)
    case block(id: UInt32, resizing: Bool)
}

struct SongTimelineLayout {
    let arrangement: SongArrangement
    let pointsPerBeat: Double
    let raster: Double
    let patterns: [Int]
    let lengths: [[Double]]
    static let rowHeight: CGFloat = 52
    static let blockHeight: CGFloat = 42

    var isValid: Bool { pointsPerBeat.isFinite && pointsPerBeat > 0 && raster.isFinite && raster > 0 }
    func containingBeat(x: CGFloat) -> Double {
        guard isValid, x.isFinite else { return 0 }
        return max(0, floor(Double(x) / pointsPerBeat / raster) * raster)
    }
    func rect(_ block: SongBlock, unit: Int) -> CGRect {
        CGRect(x: block.startBeat * pointsPerBeat, y: Double(unit) * 52 + 5,
               width: max(10, block.durationBeats * pointsPerBeat), height: 42)
    }
    func hit(at point: CGPoint) -> SongTimelineHit? {
        guard isValid, point.x.isFinite, point.y.isFinite, point.x >= 0, point.y >= 0, point.y < 208 else { return nil }
        let unit = Int(point.y / Self.rowHeight)
        guard arrangement.tracks.indices.contains(unit) else { return nil }
        for block in arrangement.tracks[unit].reversed() {
            let frame = rect(block, unit: unit)
            if frame.contains(point) {
                return .block(id: block.id, resizing: point.x >= frame.maxX - min(9, frame.width / 2))
            }
        }
        return .empty(unit: unit, beat: containingBeat(x: point.x))
    }
    func length(unit: Int, pattern: Int) -> Double {
        guard lengths.indices.contains(unit), lengths[unit].indices.contains(pattern) else { return 4 }
        let value = lengths[unit][pattern]
        return value.isFinite && value > 0 ? value : 4
    }
    func accepts(_ block: SongBlock, unit: Int) -> Bool {
        block.startBeat.isFinite && block.startBeat >= 0 && block.durationBeats.isFinite && block.durationBeats > 0 && block.endBeat <= 65536 &&
        arrangement.tracks.indices.contains(unit) && !arrangement.tracks[unit].contains {
            $0.id != block.id && block.startBeat < $0.endBeat && block.endBeat > $0.startBeat
        }
    }
}

struct SongTimelinePreview: Equatable {
    let unit: Int
    let block: SongBlock
    let valid: Bool
    var inserting: Bool { block.id == 0 }
}

/// Pointer coordinates belong to a fixed lane surface, never the moving block.
/// Each session freezes its original geometry and publishes only at mouse-up.
@MainActor final class SongTimelineInteraction: ObservableObject {
    let state: SongState
    @Published private(set) var preview: SongTimelinePreview?
    @Published private(set) var hovered: SongTimelineHit?
    var onEditPattern: ((UInt32) -> Void)?
    var onOpenSource: ((UInt32) -> Void)?
    private enum Operation { case insert, move, resize }
    private struct Session {
        let layout: SongTimelineLayout
        let anchor: CGPoint
        let original: SongBlock
        let unit: Int
        let operation: Operation
        let clickCount: Int
        let documentGeneration: UInt64
        var moved = false
    }
    private var session: Session?
    var tracking: Bool { session != nil }
    var dragging: Bool { session?.moved == true }
    var resizing: Bool { session?.operation == .resize }

    init(state: SongState) { self.state = state }
    func hover(at point: CGPoint?, layout: SongTimelineLayout) {
        let next = layout.arrangement == state.arrangement ? point.flatMap { layout.hit(at: $0) } : nil
        if hovered != next { hovered = next }
    }
    func begin(at point: CGPoint, layout: SongTimelineLayout, clickCount: Int = 1) {
        cancel()
        guard let hit = layout.hit(at: point), layout.arrangement == state.arrangement else { return }
        let unit: Int, block: SongBlock, operation: Operation
        switch hit {
        case let .empty(track, beat):
            guard layout.patterns.indices.contains(track) else { return }
            unit = track
            let pattern = layout.patterns[track]
            block = .init(id: 0, pattern: pattern, startBeat: beat, durationBeats: layout.length(unit: track, pattern: pattern))
            operation = .insert
        case let .block(id, resizing):
            guard let source = state.block(id: id) else { return }
            unit = source.unit; block = source.block; operation = resizing ? .resize : .move
            state.select(id: id)
        }
        session = Session(layout: layout, anchor: point, original: block, unit: unit, operation: operation, clickCount: clickCount, documentGeneration: state.documentGeneration)
        preview = .init(unit: unit, block: block, valid: layout.accepts(block, unit: unit))
    }
    func drag(to point: CGPoint) {
        guard var session, point.x.isFinite, point.y.isFinite else { return }
        let dx = point.x - session.anchor.x, dy = point.y - session.anchor.y
        if hypot(dx, dy) >= 3 { session.moved = true }
        self.session = session
        var block = session.original
        if session.moved {
            let delta = (Double(dx) / session.layout.pointsPerBeat / session.layout.raster).rounded() * session.layout.raster
            switch session.operation {
            case .insert: block.startBeat = session.layout.containingBeat(x: point.x)
            case .move: block.startBeat = max(0, session.original.startBeat + delta)
            case .resize: block.durationBeats = max(min(session.original.durationBeats, session.layout.raster), session.original.durationBeats + delta)
            }
        }
        let next = SongTimelinePreview(unit: session.unit, block: block, valid: session.layout.accepts(block, unit: session.unit))
        if preview != next { preview = next }
    }
    func end(at point: CGPoint) {
        drag(to: point)
        guard let session, let preview else { cancel(); return }
        guard state.documentGeneration == session.documentGeneration, state.arrangement == session.layout.arrangement else { cancel(); return }
        if !session.moved && session.operation != .insert {
            cancel()
            if session.clickCount >= 2 { onOpenSource?(session.original.id) }
            else if session.operation == .move { onEditPattern?(session.original.id) }
            return
        }
        switch session.operation {
        case .insert: state.insert(unit: session.unit, pattern: preview.block.pattern, startBeat: preview.block.startBeat, durationBeats: preview.block.durationBeats)
        case .move: state.move(id: session.original.id, startBeat: preview.block.startBeat)
        case .resize: state.resize(id: session.original.id, durationBeats: preview.block.durationBeats)
        }
        cancel()
    }
    func reconcile(_ arrangement: SongArrangement) {
        if hovered != nil { hovered = nil }
        if let session, session.layout.arrangement != arrangement || session.documentGeneration != state.documentGeneration { cancel() }
    }
    func cancel() {
        session = nil
        if preview != nil { preview = nil }
    }
}

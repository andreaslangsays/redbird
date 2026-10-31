import RealtimeSupport

private struct PatternCursor { var id: UInt32 = 0, next = 0, initialized = false, lastStep = 0, previousStep = 0, previousID: UInt32 = 0 }
/// Per-unit launch state. Snapshot edits remain immediate; selection waits for that unit's loop boundary.
final class PatternPlayback {
    private let cursors: UnsafeMutablePointer<PatternCursor>
    init() { cursors = .allocate(capacity: 4); cursors.initialize(repeating: PatternCursor(), count: 4) }
    deinit { cursors.deinitialize(count: 4); cursors.deallocate() }
    func reset() { for unit in 0..<4 { cursors[unit] = PatternCursor() } }
    func position(unit: UInt32, previous: Bool = false) -> UnitPlaybackPosition {
        let c=cursors[Int(unit)]
        return UnitPlaybackPosition(step:previous ? c.previousStep : c.lastStep,pattern:Int(previous ? c.previousID : c.id))
    }
    func beginLoop(unit: UInt32) { cursors[Int(unit)].next = 0 }
    func freePosition(unit: UInt32, beat: Double, stepBeats: Double) {
        cursors[Int(unit)].lastStep = max(0, min(21600, Int(beat / stepBeats)))
    }
    /// Song clips own source selection and phase independently of manual launch.
    func songPosition(unit: UInt32, pattern: UInt32, step: Int) {
        let index = Int(unit)
        cursors[index].previousStep = cursors[index].lastStep
        cursors[index].previousID = cursors[index].id
        cursors[index].id = pattern; cursors[index].lastStep = max(0, step)
        cursors[index].initialized = true
    }
    @inline(__always) func beginStep(rack: UnsafePointer<RTRackSnapshot>, unit: UInt32) -> (pattern: UnsafePointer<RTPattern>, step: Int, id: UInt32) {
        let index = Int(unit)
        cursors[index].previousStep=cursors[index].lastStep;cursors[index].previousID=cursors[index].id
        if !cursors[index].initialized || cursors[index].next == 0 {
            cursors[index].id = rt_selected(rack, unit); cursors[index].initialized = true
        }
        let pattern = rt_pattern(rack, unit, cursors[index].id)!
        let length = max(1, min(64, Int(rt_pattern_length(pattern))))
        let step = cursors[index].next % length
        cursors[index].lastStep=step
        cursors[index].next = (step + 1) % length
        return (pattern, step, cursors[index].id)
    }
}

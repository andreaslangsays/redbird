import AVFoundation
import RedbirdCore
import RealtimeSupport

/// Host-only format normalization. Scratch and DSP remain alive until source-node
/// detachment. The callback gate closes atomically before shutdown can free state.
internal final class AudioBufferAdapter {
    let kernel: RenderKernel
    private let handle: OpaquePointer
    private let maximumFrames: Int
    private let ticksPerSample: Double
    private let left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>
    init(kernel: RenderKernel, maximumFrames: Int) {
        precondition(maximumFrames > 0)
        self.kernel = kernel; self.handle = kernel.mailbox.handle; self.maximumFrames = maximumFrames
        ticksPerSample = HostClock.ticksPerSecond / kernel.preparedSampleRate
        left = .allocate(capacity: maximumFrames); left.initialize(repeating: 0, count: maximumFrames)
        right = .allocate(capacity: maximumFrames); right.initialize(repeating: 0, count: maximumFrames)
        // CoreAudio's Swift overlay lazily prepares generic buffer-list helpers.
        // Warm these on HOST without advancing or consuming any DSP state.
        let warm = AudioBufferList.allocate(maximumBuffers: 2)
        warm[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(maximumFrames * 4), mData: left)
        warm[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(maximumFrames * 4), mData: right)
        render(frameCount: 0, bufferList: warm.unsafeMutablePointer)
        left.update(from: right, count: 0)
        warm.unsafeMutablePointer.deallocate()
    }
    deinit { left.deallocate(); right.deallocate() }
    func close() { rt_callback_close(handle) }
    func waitForCallbacks() {
        // HOST only: bounded render blocks finish without depending on this thread.
        while rt_callback_count(handle) > 0 { Thread.sleep(forTimeInterval: 0.0001) }
    }
    func render(frameCount: Int, bufferList: UnsafeMutablePointer<AudioBufferList>, hostTime: UInt64 = 0) {
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        func clear() {
            for buffer in buffers { if let p = buffer.mData { memset(p, 0, Int(buffer.mDataByteSize)) } }
        }
        guard rt_callback_enter(handle) else { clear(); return }
        defer { rt_callback_leave(handle) }
        guard frameCount > 0, !buffers.isEmpty else { clear(); return }
        let planar = buffers.count >= 2
        for buffer in buffers {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, (!planar || channels == 1), buffer.mData != nil,
                  UInt64(frameCount) <= UInt64(buffer.mDataByteSize) / (UInt64(channels) * 4) else { clear(); return }
        }
        // Clear extra channels and trailing bytes; never assume a layout or capacity.
        clear()
        var offset = 0
        while offset < frameCount {
            let count = min(maximumFrames, frameCount - offset)
            kernel.render(frameCount: count, left: left, right: right, hostTime: hostTime == 0 ? 0 : hostTime &+ UInt64(Double(offset)*ticksPerSample))
            if planar {
                let l = buffers[0].mData!.assumingMemoryBound(to: Float.self)
                let r = buffers[1].mData!.assumingMemoryBound(to: Float.self)
                l.advanced(by: offset).update(from: left, count: count)
                r.advanced(by: offset).update(from: right, count: count)
            } else {
                let p = buffers[0].mData!.assumingMemoryBound(to: Float.self)
                let stride = Int(buffers[0].mNumberChannels)
                for i in 0..<count {
                    if stride == 1 { p[offset + i] = (left[i] + right[i]) * 0.5 }
                    else { p[(offset + i) * stride] = left[i]; p[(offset + i) * stride + 1] = right[i] }
                }
            }
            offset += count
        }
    }
}

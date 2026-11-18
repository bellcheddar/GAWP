// Frame pacing and the never-block invariant (task 2.1).
//
// The acceptance criterion is "render thread never blocks (instrumented
// assertion)", and the word *never* decides the design. The usual triple-buffer
// pattern waits on a semaphore when all buffers are in flight, which is a block
// — brief, but a block, and on a 120 Hz display a single 8 ms stall is a
// dropped frame plus a visible hitch.
//
// So this scheduler does not wait. When no buffer is free it SKIPS the frame
// and says so. Dropping a frame on a variable-refresh display is invisible;
// stalling the thread that feeds the compositor is not. `RENDERER.md`'s
// never-block invariant is therefore enforced structurally rather than
// measured and hoped for, and the instrumentation counts both skips and any
// block that does occur so a regression shows up as a number rather than as a
// feeling that the app got worse.

import Foundation
import Metal

public final class FrameScheduler: @unchecked Sendable {

    /// Three, per `RENDERER.md`: one frame being built on the CPU, one in the
    /// GPU's hands, one being presented. Two would couple the CPU to the
    /// display's refresh; four adds a frame of latency for nothing.
    public static let bufferCount = 3

    private let lock = NSLock()
    private var inFlight = 0
    private(set) public var framesBegun = 0
    private(set) public var framesSkipped = 0
    /// Times the scheduler had to wait. The invariant is that this stays zero.
    private(set) public var blockCount = 0
    /// Longest wait observed, in seconds. Zero while the invariant holds.
    private(set) public var longestBlock: TimeInterval = 0

    public let capacity: Int

    public init(capacity: Int = FrameScheduler.bufferCount) {
        self.capacity = max(1, capacity)
    }

    /// Attempts to start a frame. Returns nil when every buffer is in flight,
    /// which the caller must treat as "skip this frame", not as an error.
    public func beginFrame() -> FrameToken? {
        lock.lock()
        defer { lock.unlock() }
        guard inFlight < capacity else {
            framesSkipped += 1
            return nil
        }
        inFlight += 1
        framesBegun += 1
        return FrameToken(index: (framesBegun - 1) % capacity, scheduler: self)
    }

    /// The blocking variant, provided only so the instrumentation can prove it
    /// is never used on the render path. Any call here is a recorded violation.
    public func beginFrameBlocking(timeout: TimeInterval = 1) -> FrameToken? {
        let start = Date()
        while true {
            if let token = beginFrame() {
                let waited = Date().timeIntervalSince(start)
                if waited > 0 {
                    lock.lock()
                    blockCount += 1
                    longestBlock = max(longestBlock, waited)
                    lock.unlock()
                }
                return token
            }
            let waited = Date().timeIntervalSince(start)
            if waited > timeout {
                // A wait that times out is still a wait. Recording it only on
                // eventual success would hide the worst case entirely — the
                // one where the render thread stalled and then gave up.
                lock.lock()
                blockCount += 1
                longestBlock = max(longestBlock, waited)
                lock.unlock()
                return nil
            }
            // A scheduler hint rather than a sleep, so the wait is as short as
            // possible if this path is ever taken.
            sched_yield()
        }
    }

    fileprivate func complete() {
        lock.lock()
        inFlight = max(0, inFlight - 1)
        lock.unlock()
    }

    public var currentInFlight: Int {
        lock.lock(); defer { lock.unlock() }
        return inFlight
    }

    /// The invariant, as a value the test suite and the app can both assert.
    public var neverBlocked: Bool {
        lock.lock(); defer { lock.unlock() }
        return blockCount == 0
    }

    public var report: String {
        lock.lock(); defer { lock.unlock() }
        return "frames \(framesBegun) begun, \(framesSkipped) skipped, "
             + "\(blockCount) blocks"
             + (blockCount > 0
                ? String(format: " (longest %.2f ms)", longestBlock * 1000)
                : "")
    }

    public func reset() {
        lock.lock()
        inFlight = 0; framesBegun = 0; framesSkipped = 0
        blockCount = 0; longestBlock = 0
        lock.unlock()
    }
}

/// Held for the life of one frame. Completing it releases the buffer slot.
///
/// A class rather than a struct so that a dropped token still releases its
/// slot: forgetting to complete a frame would otherwise leak a buffer and
/// starve the scheduler after `capacity` frames, which presents as the app
/// freezing rather than as a leak.
public final class FrameToken {
    public let index: Int
    private weak var scheduler: FrameScheduler?
    private var completed = false

    init(index: Int, scheduler: FrameScheduler) {
        self.index = index
        self.scheduler = scheduler
    }

    public func complete() {
        guard !completed else { return }
        completed = true
        scheduler?.complete()
    }

    deinit { complete() }
}

/// The three queues `RENDERER.md` task 2.1 calls for, with an event to order
/// work between them.
///
/// Separate queues matter because the three kinds of work have different
/// deadlines: raster must land this frame, a surface rebuild can take several,
/// and a trajectory upload must not delay either. One queue serialises them and
/// makes the slowest item set the frame rate.
public final class RenderQueues: @unchecked Sendable {
    public let device: MTLDevice
    /// Raster and post-process: this frame's deadline.
    public let render: MTLCommandQueue
    /// Surface and volume rebuilds: may span frames.
    public let compute: MTLCommandQueue
    /// Trajectory and texture uploads: must never delay a frame.
    public let transfer: MTLCommandQueue
    /// Orders compute results against the render queue without a CPU wait.
    public let event: MTLSharedEvent
    private var signalValue: UInt64 = 0

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        guard let r = device.makeCommandQueue(),
              let c = device.makeCommandQueue(),
              let t = device.makeCommandQueue() else {
            throw RenderError.noCommandQueue
        }
        render = r; compute = c; transfer = t
        guard let e = device.makeSharedEvent() else {
            throw RenderError.noSharedEvent
        }
        event = e
    }

    /// The next value to signal. Monotonic, so a late producer can never
    /// satisfy an earlier wait.
    public func nextSignal() -> UInt64 {
        signalValue += 1
        return signalValue
    }

    public var lastSignalled: UInt64 { event.signaledValue }

    /// Encodes a GPU-side dependency: `waiter` does not start until `producer`
    /// has signalled. No CPU involvement, so neither thread blocks.
    public func chain(producer: MTLCommandBuffer, waiter: MTLCommandBuffer) {
        let value = nextSignal()
        producer.encodeSignalEvent(event, value: value)
        waiter.encodeWaitForEvent(event, value: value)
    }
}

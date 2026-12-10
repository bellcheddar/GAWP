import Metal

/// **WHAT EACH PASS OF A FRAME COSTS ON THE GPU, measured rather than
/// bisected.**
///
/// Until this existed, a frame's cost was known only as a whole —
/// `cmd.gpuEndTime - cmd.gpuStartTime` — and the way to attribute it was to
/// delete a pass and run again. That answered the press hitch on 6VXX
/// twice, with two different passes, and both answers were 17 ms:
///
///     everything on                      50.1 ms
///     pick-id raster removed             33.4 ms
///     denoiser removed, raster left in   33.6 ms
///
/// **AND ALL THREE OF THOSE WERE ONE RUN EACH, which is worth less than it
/// looks.** The number is quantised to 16.7 ms — one display frame — so a
/// single reading cannot separate 50.1 from 33.4 by anything but which side
/// of a frame boundary the work fell on. Repeated seven times in build 71,
/// the press is 1 to 3 frames with a median of 2 and the pick-id raster is
/// not what decides it: removing the raster made the RELEASE worse, 65.6 ms
/// against 50.0 with it, five runs apart and seven runs each. A pass that
/// costs negative time is a pass that was never the cost.
///
/// Two removals landing on the same number is not two causes either. It is
/// one frame carrying three costs, where taking away any one of them drops
/// it to the next-worst frame — and bisecting cannot tell those apart,
/// because every experiment changes what the frame does. The release hitch then
/// survived three such experiments (80.9 ms without the raster, 82.5 ms
/// without the denoiser, and the full-quality handover ruled out by
/// reading the code) and that is where removal stopped paying.
///
/// So this measures every pass of ONE unmodified frame instead.
///
/// **IT IS OFF UNLESS ASKED FOR.** Counter sampling at stage boundaries is
/// cheap but not free, and a frame budget of 11.7 ms is not the place to
/// spend an unknown. `ImpostorRenderer.passTimingSink` being non-nil is
/// what turns it on, which is the same shape as `gpuTimeSink`.
///
/// **WHAT THE HARDWARE HAS TO OFFER**, checked rather than assumed, because
/// a silent zero would read like a free pass:
///
/// | sampling point | Apple M2 Ultra |
/// |---|---|
/// | `atStageBoundary` | **yes** — what this uses |
/// | `atDispatchBoundary` | no |
/// | `atDrawBoundary` | no |
/// | `atBlitBoundary` | no |
///
/// Draw and dispatch boundaries are not available, so the finest grain
/// obtainable is one span per ENCODER. That is the right grain anyway: the
/// question is which pass owns the hitch, not which dispatch inside it.
public final class PassTimer {
    /// One pass's GPU time, and WHERE IN THE FRAME IT RAN.
    ///
    /// The offset is the part that turned out to matter. The first version
    /// reported durations only, and on 6VXX's release frame nine passes
    /// came to 28.9 ms of a 97.5 ms buffer — which says the frame is
    /// waiting rather than computing, but not where. A duration cannot
    /// distinguish a frame that is slow from a frame that is late.
    public struct Span: Sendable, Equatable {
        public let label: String
        public let ms: Double
        /// Milliseconds from the command buffer's own GPU start.
        public let atMs: Double
        public init(label: String, ms: Double, atMs: Double) {
            self.label = label
            self.ms = ms
            self.atMs = atMs
        }
    }

    /// **THE TIMER THE FRAME BEING ENCODED ATTACHES TO, or nil.**
    ///
    /// A static because the passes of one frame are encoded by five types
    /// that do not otherwise know about each other, and threading an
    /// optional through `trace`, `accumulate`, `resolve`, `denoise` and
    /// four rasterisers would change five public signatures for a
    /// diagnostic.
    ///
    /// **THE RISK A STATIC CARRIES IS THAT A PASS FORGETS TO ATTACH**, and
    /// its cost then vanishes from the report instead of being wrong in a
    /// visible way. That is exactly this project's commonest defect — a
    /// reader wired and a writer not — so the report states the
    /// UNATTRIBUTED REMAINDER against the command buffer's own GPU time.
    /// A pass nobody labelled shows up as a gap rather than as silence.
    /// Blits cannot be timed at all on this hardware (no
    /// `atBlitBoundary`), so they are part of that remainder by
    /// construction.
    nonisolated(unsafe) public static var current: PassTimer?

    private let device: MTLDevice
    private let buffer: MTLCounterSampleBuffer

    /// **HOW MANY PASSES ONE FRAME MAY NAME.** A traced frame encodes
    /// eight or nine: a trace, an accumulate, four wavelet passes, a
    /// resolve, sometimes a fade and an outline. Sixteen leaves room and
    /// costs two timestamps each.
    private static let slotsPerFrame = 16

    /// **AND HOW MANY FRAMES MAY BE IN FLIGHT AT ONCE.** Three is the
    /// usual depth of a Metal pipeline, so four rings of slots means a
    /// completed handler always finds its own timestamps rather than ones a
    /// later frame has written over. This is the defect the first version
    /// shipped with; `Frame` records what it looked like.
    private static let depth = 4

    /// **ONE FRAME'S CLAIM ON THE BUFFER.**
    ///
    /// Handed out by `beginFrame`, closed at commit, and read in the
    /// completed handler. It carries its own labels and its own slot
    /// range, which is the fix for the defect the first version of this
    /// shipped with: `spans()` read the timer's CURRENT labels, and by the
    /// time a frame completed the next one had already called `beginFrame`
    /// and overwritten both them and the slots. The report said 90% of a
    /// 66.7 ms frame was unattributed, with two passes named out of eight
    /// or nine.
    ///
    /// It was caught on the instrument's first run, and only because the
    /// report states the unattributed remainder. Printing those two passes
    /// without that line would have read as an answer: a 5.94 ms trace and
    /// a 0.49 ms accumulate, in a frame that took 66.7 ms.
    public struct Frame: Sendable {
        let base: Int
        var labels: [String]
    }

    /// The frame being encoded, if `beginFrame` has been called.
    private var frame: Frame?

    /// Which ring the next frame takes.
    private var ring = 0

    /// **NIL WHERE THE COUNTER SET IS MISSING, rather than reporting
    /// zeros.** A Mac without timestamp counters, or a future one without
    /// stage-boundary sampling, must make this instrument absent and not
    /// make every pass look free.
    public init?(device: MTLDevice) {
        guard device.supportsCounterSampling(.atStageBoundary),
              let set = (device.counterSets ?? []).first(where: {
                  $0.name == MTLCommonCounterSet.timestamp.rawValue
              })
        else { return nil }
        let d = MTLCounterSampleBufferDescriptor()
        d.counterSet = set
        d.storageMode = .shared
        d.sampleCount = Self.slotsPerFrame * Self.depth * 2
        guard let b = try? device.makeCounterSampleBuffer(descriptor: d) else {
            return nil
        }
        self.device = device
        self.buffer = b
    }

    /// Begin a frame, claiming the next ring of slots.
    public func beginFrame() {
        frame = Frame(base: ring * Self.slotsPerFrame, labels: [])
        ring = (ring + 1) % Self.depth
    }

    /// Close the frame and hand back what it claimed, for a completed
    /// handler to resolve once the GPU has written the timestamps.
    public func closeFrame() -> Frame? {
        defer { frame = nil }
        return frame
    }

    /// Attach a render pass's two timestamps, if there is a slot left.
    ///
    /// **AT THE FRAGMENT BOUNDARY, not the vertex one.** Every pass here is
    /// a full-screen quad or an impostor sheet: the vertex work is three
    /// numbers and the fragment work is the pass.
    public func attach(_ label: String, to pass: MTLRenderPassDescriptor) {
        guard let slot = take(label) else { return }
        let a = pass.sampleBufferAttachments[0]
        a?.sampleBuffer = buffer
        a?.startOfFragmentSampleIndex = slot * 2
        a?.endOfFragmentSampleIndex = slot * 2 + 1
    }

    /// A compute pass descriptor carrying its two timestamps.
    ///
    /// Returned rather than mutated because `makeComputeCommandEncoder()`
    /// with no descriptor is the usual call, so a site that wants timing
    /// has to switch to the descriptor form — a visible change at the call
    /// site rather than a silent no-op.
    public func computePass(_ label: String) -> MTLComputePassDescriptor {
        let d = MTLComputePassDescriptor()
        guard let slot = take(label) else { return d }
        let a = d.sampleBufferAttachments[0]
        a?.sampleBuffer = buffer
        a?.startOfEncoderSampleIndex = slot * 2
        a?.endOfEncoderSampleIndex = slot * 2 + 1
        return d
    }

    /// The slot a new pass writes to, or nil when this frame has used its
    /// share. A frame with more than `slotsPerFrame` passes loses the last
    /// of them to the remainder line rather than overwriting its own
    /// first, and the remainder is where that shows.
    private func take(_ label: String) -> Int? {
        guard var f = frame, f.labels.count < Self.slotsPerFrame else {
            return nil
        }
        let slot = f.base + f.labels.count
        f.labels.append(label)
        frame = f
        return slot
    }

    /// Resolve the frame's spans. Call it from a completed handler: the
    /// timestamps do not exist until the GPU has written them.
    ///
    /// **THE SCALE IS MEASURED, NOT ASSUMED.** GPU ticks are documented as
    /// an unspecified unit. On an M2 Ultra `MTLDevice.sampleTimestamps()`
    /// returns the same value for both clocks, so the scale is 1 and
    /// nanoseconds are what comes out — but reading one correlation pair
    /// costs nothing and a machine where the two differ would otherwise
    /// report a plausible wrong number, which is worse than no instrument.
    public func spans(of frame: Frame,
                      since gpuStart: CFTimeInterval) -> [Span] {
        let labels = frame.labels
        guard !labels.isEmpty else { return [] }
        let first = frame.base * 2
        let range = first..<(first + labels.count * 2)
        guard let data = try? buffer.resolveCounterRange(range) else { return [] }
        let ticks: [MTLTimestamp] = data.withUnsafeBytes {
            Array($0.bindMemory(to: MTLCounterResultTimestamp.self))
        }.map(\.timestamp)
        guard ticks.count >= labels.count * 2 else { return [] }

        let (cpu0, gpu0) = device.sampleTimestamps()
        let (cpu1, gpu1) = device.sampleTimestamps()
        let cpuSpan = Double(cpu1) - Double(cpu0)
        let gpuSpan = Double(gpu1) - Double(gpu0)
        let scale = (gpuSpan > 0 && cpuSpan > 0) ? cpuSpan / gpuSpan : 1.0

        var out: [Span] = []
        for (i, label) in labels.enumerated() {
            let start = ticks[i * 2], end = ticks[i * 2 + 1]
            // **A PASS THAT DID NOT RUN REPORTS NOTHING.** An unwritten
            // slot reads as the error value or as a pair out of order, and
            // either would otherwise print as a huge or negative time.
            guard start != MTLCounterErrorValue, end != MTLCounterErrorValue,
                  end >= start else { continue }
            // Both clocks are the host's: a counter timestamp is
            // nanoseconds of the same timebase `gpuStartTime` reports in
            // seconds. Checked rather than assumed — see the scale above.
            let startMs = Double(start) * scale / 1_000_000
            out.append(Span(label: label,
                            ms: Double(end - start) * scale / 1_000_000,
                            atMs: startMs - gpuStart * 1000))
        }
        return out
    }
}


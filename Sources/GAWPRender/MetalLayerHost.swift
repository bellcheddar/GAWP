// The CAMetalLayer host (task 2.1).
//
// Configuration is the whole content of this file, and two of the settings are
// correctness rather than preference:
//
//  - `colorspace` is pinned to sRGB. `STYLE.md`'s palette is computed in OKLCH
//    and converted to sRGB values; if the layer is left in the display's native
//    space those values are re-interpreted on a wide-gamut screen, every hue
//    shifts, and the equal-perceived-lightness property the palette exists for
//    is silently lost. A figure would then look different on a Studio Display
//    than in the exported PNG.
//  - `maximumDrawableCount` is 3, matching `FrameScheduler`. Leaving it at the
//    default 2 couples the CPU to the display's refresh and reintroduces the
//    stall that the never-block invariant exists to prevent.
//
// The layer is built and configured without a window so that the configuration
// is testable headless. Acquiring a drawable does need a live surface, so that
// path is separated out and reports its absence rather than trapping.

import Foundation
import Metal
import QuartzCore
#if canImport(AppKit)
import AppKit
#endif
#if canImport(SwiftUI)
import SwiftUI
#endif

public final class MetalLayerHost {

    /// **A DOUBLE-TAP ON THE VIEWPORT, in PIXELS.** Concept D's centre of
    /// rotation, which Marc chose on 2026-12-17.
    ///
    /// **ON THE HOST RATHER THAN ON `MetalCanvas`, and that is forced.**
    /// `GAWPApp`'s canvas, its two gestures, its overlays and its `onChange`
    /// handlers are ONE SwiftUI expression, and it is at the type-checker's
    /// limit: a sixth initialiser argument, a `.reportingDoubleClicks(…)`
    /// link in the chain, and a bare method reference each produced *"unable
    /// to type-check this expression in reasonable time"*, reported hundreds
    /// of lines from the change — the failure that call's own `onClick`
    /// comment warns about, and which cost the extraction of `drawFrame` and
    /// `pinchGesture` before this route was taken. The host is a class
    /// already passed in; assigning to it is a statement, not an expression
    /// the chain has to solve.
    ///
    /// **THE HANDLER MUST NOT CAPTURE A STRUCTURE.** See
    /// `InteractionTest.residueOfAtom` and `Engine.lastStructure`: a closure
    /// set in `.onAppear` captures `structure` as it is at launch, which is
    /// before the file has loaded. `GAWPApp` sets this again on every load
    /// AND resolves the structure from the engine, so neither alone has to
    /// be right.
    public var onDoubleClick: ((Int, Int) -> Void)?

    /// **⌥-SCROLL THICKENS THE SLAB**, as a multiplicative factor, the same
    /// shape `onZoom` takes. Concept D gives ⌥ to depth; until
    /// `Camera.slab` existed every depth row was `.planned` and `⌥` showed
    /// its meaning and no gesture.
    ///
    /// On the host for the reason `onDoubleClick` above is: `GAWPApp`'s
    /// canvas expression is at the type-checker's limit and a sixth
    /// argument tips it over.
    public var onSlab: ((Float) -> Void)?

    /// **A TWO-FINGER TWIST ROLLS THE FIGURE**, in radians, positive
    /// counter-clockwise — concept D's `Roll` row, the last gesture in it
    /// that had no hand.
    ///
    /// On the host for the reason `onDoubleClick` and `onSlab` above are:
    /// `GAWPApp`'s canvas expression sits at the type-checker's limit and
    /// another argument tips it over. Measured, not guessed — a control
    /// build with one link removed compiled in 31 s where the chain itself
    /// could not type-check at all.
    public var onRoll: ((Float) -> Void)?

    /// **SPACE STEPS THE VIEW TO THE NEXT RESIDUE** — Marc, 2026-12-23,
    /// the last row of the navigation panel's "move the view" group and the
    /// FIRST keyboard row in `NavigationBindings` ever to leave `.planned`.
    ///
    /// Every keyboard row in that table carries the same reason for being
    /// planned — *"no view is ever first responder; the command field holds
    /// focus"* — and that reason is still true. This row does not overturn
    /// it; it goes around it, the way `LayerBackedView.onModifiers` goes
    /// around the identical problem for `flagsChanged`: a LOCAL event
    /// monitor sees the key before the focused field does.
    ///
    /// **WHICH IS ONLY SAFE BECAUSE OF WHAT SPACE IS WORTH IN AN EMPTY
    /// FIELD.** A monitor that swallowed every space would take the spaces
    /// out of `zoom the view to 20 angstroms` as it was typed, which is a
    /// far worse defect than having no stepper. The monitor takes space
    /// only while the focused text view is EMPTY, where the keystroke would
    /// otherwise insert a leading space — and no sentence in the language
    /// begins with one. The moment a single character is typed, space is
    /// the field's again. See the guard in `viewDidMoveToWindow`.
    public var onNextResidue: (() -> Void)?

    /// **⇧⌥-SCROLL MOVES THE SLAB THROUGH THE MOLECULE**, in notches —
    /// concept D's second depth row, and the last one whose sentence
    /// already existed.
    ///
    /// Signed, not a factor: the slab's POSITION is the camera's target and
    /// a target moves by addition, where a thickness scales. `onSlab` above
    /// takes a factor for the same reason in reverse.
    public var onSlabMove: ((Float) -> Void)?

    public let device: MTLDevice
    public let layer: CAMetalLayer
    public let queues: RenderQueues
    public let scheduler: FrameScheduler

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        self.queues = try RenderQueues(device: device)
        self.scheduler = FrameScheduler()

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = ImpostorRenderer.colourFormat
        // Pinned, not inherited. See the note at the top of this file.
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        // Matches FrameScheduler.bufferCount: one frame on the CPU, one in the
        // GPU's hands, one presenting.
        layer.maximumDrawableCount = FrameScheduler.bufferCount
        // ProMotion: let the display pace presentation rather than spinning.
        layer.displaySyncEnabled = true
        // Readback is needed for `export`, which renders the same scene at
        // figure resolution and must be able to copy the result out.
        layer.framebufferOnly = false
        layer.isOpaque = true
        // The figure owns its background (`STYLE.md` §7), so the layer must not
        // impose one of its own.
        layer.backgroundColor = nil
        self.layer = layer
    }

    /// Resizes the drawable. Takes the backing scale explicitly rather than
    /// reading it from a screen, so a 2× Retina frame and a 1× export use the
    /// same path.
    /// §2's dynamic resolution: 0.7× while dragging, 1.0× when settled.
    ///
    /// It lives on the HOST rather than at the call site because `layout()`
    /// resizes from the view's own bounds and backing scale. A tier scale
    /// applied only where the gesture fires would be undone by the next
    /// layout pass — silently, and only when the window moved or resized
    /// mid-drag, which is the worst kind of intermittent.
    public var resolutionScale: CGFloat = 1 {
        didSet {
            guard resolutionScale != oldValue, lastSize != .zero else { return }
            resize(width: Int(lastSize.width), height: Int(lastSize.height),
                   scale: lastScale)
        }
    }
    private var lastSize: CGSize = .zero
    private var lastScale: CGFloat = 1

    /// **HOW OFTEN THIS IS ASKED, AND HOW OFTEN IT HAD ANYTHING TO DO.**
    ///
    /// `layout()` calls `resize` unconditionally, and AppKit runs
    /// `layout()` for reasons that have nothing to do with size — a window
    /// being moved among them. Counted rather than assumed because the
    /// question "does moving the window disturb the drawable" has been
    /// asked three times from the outside (Marc: *"the structure jiggles
    /// when i move the app window"*) and never once measured.
    /// `--movetest` reads both.
    public private(set) var resizeCalls = 0
    public private(set) var resizeNoChange = 0

    public func resize(width: Int, height: Int, scale: CGFloat = 1) {
        resizeCalls += 1
        let wanted = CGSize(width: max(width, 1), height: max(height, 1))
        if wanted == lastSize, scale == lastScale { resizeNoChange += 1 }
        lastSize = wanted
        lastScale = scale
        let effective = scale * resolutionScale
        layer.drawableSize = CGSize(width: lastSize.width * effective,
                                    height: lastSize.height * effective)
        // `contentsScale` stays at the BACKING scale, not the effective one:
        // the layer still occupies the same points on screen and the smaller
        // drawable is upscaled into it. Scaling contents too would shrink the
        // viewport instead of rendering it coarsely.
        layer.contentsScale = scale
    }

    public var drawableSize: (width: Int, height: Int) {
        (Int(layer.drawableSize.width), Int(layer.drawableSize.height))
    }

    /// **THE VIEW'S SIZE IN POINTS, which a drag does not change.**
    ///
    /// `drawableSize` is pixels, and pixels are the backing scale times
    /// `resolutionScale` — which falls to 0.7 while a figure is being
    /// dragged. Anything laid out in points has to ask here: dividing the
    /// drawable by the backing scale is right at rest and 30% short for as
    /// long as the mouse is down, and that is how the figure's centre came
    /// to move every time it was turned. See `ChromeInsets.apply(to:)`.
    public var pointSize: CGSize { lastSize }

    /// Begins a frame, or returns nil when every buffer is in flight.
    ///
    /// The two failure modes are kept distinct on purpose. No free buffer means
    /// skip this frame, which is normal and invisible. No drawable means there
    /// is no surface to present to — off-screen, minimised, or headless — which
    /// is a different situation and must not be mistaken for load.
    public enum FrameStart {
        case ready(FrameToken, CAMetalDrawable)
        /// All buffers in flight: skip, do not wait.
        case noFreeBuffer
        /// No surface to present to.
        case noDrawable
    }

    /// **HOW LONG `nextDrawable()` MADE THE CALLER WAIT, worst and total.**
    ///
    /// The release hitch has survived six explanations — the site-marker
    /// overlay, `applyCamera`, `writeDragSentence`, the margin panels, the
    /// pick-id raster and a resolution change that turned out not to exist
    /// — and `BENCHMARKS.md`'s own conclusion after the sixth was that the
    /// remaining time is *"something the actor waits for rather than
    /// something it does, and the most likely candidate left is a drawable
    /// the GPU has not finished with"*. Every LABELLED span on the main
    /// actor measures 0.9 ms or less while the actor goes 48 ms without
    /// waking, which is the signature of a block rather than of work.
    ///
    /// `FrameScheduler` is not the thing that would stop it. It counts
    /// GAWP's own frame slots and returns `.noFreeBuffer` rather than
    /// waiting — that is task 2.1's `neverBlocked` invariant and it holds.
    /// CoreAnimation's drawable pool is a SEPARATE pool, two or three deep,
    /// and `nextDrawable()` blocks the calling thread when none of them is
    /// free. Nothing has ever put a clock on that call.
    ///
    /// Measured here rather than in the app because the call is here, and
    /// `GAWPApp` cannot reach into the render module's frame path without
    /// giving the renderer a hook that exists only for a test. Two clock
    /// reads a frame, about 50 ns a second at 120 Hz, is less than the
    /// rounding on everything it is compared against.
    public private(set) var worstDrawableWaitMs: Double = 0
    /// How many acquisitions took longer than half a 60 Hz frame — the
    /// number that says whether the worst reading is a one-off or a habit.
    public private(set) var slowDrawableWaits = 0
    /// Every acquisition, so the worst can be read against a typical one.
    public private(set) var drawableWaitCount = 0
    public private(set) var totalDrawableWaitMs: Double = 0

    public func resetDrawableWaits() {
        worstDrawableWaitMs = 0
        slowDrawableWaits = 0
        drawableWaitCount = 0
        totalDrawableWaitMs = 0
    }

    public func beginFrame() -> FrameStart {
        guard let token = scheduler.beginFrame() else { return .noFreeBuffer }
        let askedAt = CACurrentMediaTime()
        defer {
            let ms = (CACurrentMediaTime() - askedAt) * 1000
            drawableWaitCount += 1
            totalDrawableWaitMs += ms
            if ms > worstDrawableWaitMs { worstDrawableWaitMs = ms }
            if ms > 8.3 { slowDrawableWaits += 1 }
        }
        guard layer.drawableSize.width > 0, layer.drawableSize.height > 0,
              let drawable = layer.nextDrawable() else {
            // Release the slot: a frame that cannot start must not hold a
            // buffer, or the scheduler starves after three attempts.
            token.complete()
            return .noDrawable
        }
        return .ready(token, drawable)
    }

    /// The invariant task 2.1 asserts, as a value the app can check at runtime
    /// and the tests can check in CI.
    public var neverBlocked: Bool { scheduler.neverBlocked }
    public var report: String { scheduler.report }
}

#if canImport(SwiftUI) && canImport(AppKit)

/// SwiftUI wrapper. Deliberately thin: the layer is driven by `MetalLayerHost`
/// and the view's only jobs are to own it and keep its size in step.
public struct MetalCanvas: NSViewRepresentable {
    public final class LayerBackedView: NSView {
        public var host: MetalLayerHost?
        /// THE FRAME DRIVER, which did not exist.
        ///
        /// `MetalCanvas` declared a per-frame draw callback and nothing ever
        /// called it. The viewport had never drawn a single frame: every
        /// structure, colour, cartoon and selection wired into it reached a
        /// closure nobody ran. The earlier claim that "the structure reaches
        /// the viewport" was true only as far as the callback.
        ///
        /// A `CADisplayLink` on the view's own screen, so the cadence follows
        /// the display the window is actually on — ProMotion at 120 Hz,
        /// an external panel at 60.
        public var draw: ((FrameToken, CAMetalDrawable) -> Void)?
        private var link: CADisplayLink?

        /// **WHAT MODIFIERS ARE HELD OVER THE VIEWPORT**, as (shift, option).
        ///
        /// Marc chose legend option 2 on 2026-12-17 — *"The one line on
        /// modifier-hold"* — and the first fact the decision sheet read out
        /// of the source is why this is a monitor rather than an override:
        /// **there is no `keyDown` anywhere in `Sources/` and the viewport is
        /// never first responder**, because the command field holds focus.
        /// `flagsChanged(with:)` goes to the first responder, so overriding
        /// it here would never fire.
        ///
        /// A LOCAL monitor, so it sees only this app's events, and gated on
        /// the pointer being inside these bounds — a hint about turning the
        /// figure is wrong while the hand is in the script column. Leaving
        /// the viewport reports `(false, false)` rather than going silent,
        /// so the line gives its own level back instead of holding a hint
        /// the user can no longer act on.
        public var onModifiers: ((Bool, Bool) -> Void)?
        private var flagsMonitor: Any?

        /// The space-key monitor. Installed and torn down with
        /// `flagsMonitor` rather than on its own schedule: two monitors with
        /// two lifecycles is how one of them outlives its window.
        private var keyMonitor: Any?

            /// Whether any Metal view has ever been placed in a window.
        ///
        /// A GUI session can exist while a process still cannot obtain a
        /// window — a locked screen, a detached session, a remote shell. The
        /// difference matters to a frame check: "no window" means the check
        /// did not run, "no frames" means it ran and the renderer failed, and
        /// a CI failure that is not about the code is how a real one gets
        /// ignored.
        nonisolated(unsafe) public static var everHadWindow = false

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { Self.everHadWindow = true }
            link?.invalidate()
            // Torn down with the display link and for the same reason: a
            // monitor on a view that has left its window reports modifiers
            // over a viewport that is not on screen.
            if let m = flagsMonitor { NSEvent.removeMonitor(m) }
            flagsMonitor = nil
            if let m = keyMonitor { NSEvent.removeMonitor(m) }
            keyMonitor = nil
            guard window != nil else { link = nil; return }
            // **SPACE, AND ONLY INTO AN EMPTY FIELD.** See
            // `MetalLayerHost.onNextResidue` for why this is a monitor and
            // why the empty-field test is the whole of its safety.
            keyMonitor = NSEvent.addLocalMonitorForEvents(
                matching: .keyDown
            ) { [weak self] event in
                guard let self, let w = self.window, event.window === w,
                      event.keyCode == 49
                else { return event }
                // Bare space only. ⌘-space is Spotlight, ⌥-space and
                // ⇧-space belong to whatever else claims them, and a chord
                // this view does not know about is not this view's to eat.
                let held = event.modifierFlags
                    .intersection(.deviceIndependentFlagsMask)
                guard held.isDisjoint(with: [.command, .option,
                                             .control, .shift])
                else { return event }
                // **THE FIELD IS ASKED, NOT A COPY OF IT.** The first
                // responder is read at the moment of the press rather than
                // mirrored into this view, because a mirrored copy is the
                // stale-capture defect `onDoubleClick` documents. A focused
                // button is left alone on purpose: space activates a button
                // in AppKit and breaking that to add a stepper is a bad
                // trade.
                guard let field = w.firstResponder as? NSTextView,
                      field.string.isEmpty
                else { return event }
                self.host?.onNextResidue?()
                // Swallowed. Returning the event would step the view AND
                // put a space in the field, which is the defect this guard
                // exists to prevent.
                return nil
            }
            flagsMonitor = NSEvent.addLocalMonitorForEvents(
                matching: .flagsChanged
            ) { [weak self] event in
                // Returned unchanged, always: a monitor that swallows
                // `flagsChanged` would break ⌘-click's additive select and
                // every menu key equivalent in the app.
                guard let self, let w = self.window, event.window === w else {
                    return event
                }
                let p = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(p) else {
                    self.onModifiers?(false, false)
                    return event
                }
                self.onModifiers?(event.modifierFlags.contains(.shift),
                                  event.modifierFlags.contains(.option))
                return event
            }
            let l = displayLink(target: self, selector: #selector(tick))
            l.add(to: .main, forMode: .common)
            link = l
        }

        @objc private func tick() {
            guard let host, let draw else { return }
            // Through `beginFrame`, not `layer.nextDrawable()` directly, so
            // the triple-buffer scheduler from task 2.1 governs the frame and
            // its `neverBlocked` invariant still means something. A frame that
            // cannot start is SKIPPED, never waited on.
            guard case let .ready(token, drawable) = host.beginFrame() else {
                return
            }
            draw(token, drawable)
            token.complete()
        }

        // No `deinit` invalidation: `CADisplayLink` is not Sendable and a
        // nonisolated deinit cannot touch it under Swift 6 concurrency. The
        // link is invalidated in `viewDidMoveToWindow` when the view leaves
        // its window, which is the moment that actually matters — a display
        // link outliving its view would retain the view and never fire again
        // anyway, since AppKit tears the window down first.
        /// Called with the click in PIXELS, matching the render's coordinate
        /// space rather than SwiftUI points.
        ///
        /// The view is `isFlipped`, so y already runs downward the way a
        /// framebuffer does; only the backing scale has to be applied. Getting
        /// that wrong puts the pick in the wrong place on a Retina display and
        /// nowhere else, which is the kind of thing that survives a demo and
        /// fails in front of someone.
        /// **AND WHETHER ⌘ WAS HELD**, which is what makes a click
        /// additive: Marc, 2026-11-27, *"Command-click should allow
        /// selection and display of multiple residues"*. The flag is read
        /// from the event rather than from `NSEvent.modifierFlags` at the
        /// time the handler runs, because by then the key may be up.
        public var onClick: ((Int, Int, Bool) -> Void)?
        private var pressedAt: CGPoint?
        /// How far the pointer has travelled since `mouseDown`, along its
        /// path rather than from end to end. See `mouseUp`.
        private var travelled: CGFloat = 0
        private var lastDragPoint: CGPoint?

        /// A CLICK IS A PRESS THAT DID NOT TURN INTO A DRAG.
        ///
        /// Firing on `mouseDown` meant **every orbit began by changing the
        /// selection**: SwiftUI's `DragGesture` has a 10-point minimum
        /// distance, so the press lands first and the drag only starts once
        /// the pointer has moved. Rotating the molecule would have lit up
        /// whatever happened to be under the cursor when you grabbed it.
        ///
        /// So the pick waits for `mouseUp` and happens only if the pointer
        /// stayed inside the same threshold the drag uses. Matching the two
        /// numbers is the point: a gesture that is a drag to one half of the
        /// app and a click to the other is the kind of thing that feels
        /// haunted rather than broken.
        private static let dragThreshold: CGFloat = 10

        public override func mouseDown(with event: NSEvent) {
            guard onClick != nil else { super.mouseDown(with: event); return }
            pressedAt = convert(event.locationInWindow, from: nil)
            travelled = 0
            lastDragPoint = pressedAt
        }

        public override func mouseUp(with event: NSEvent) {
            guard let onClick, let down = pressedAt else {
                super.mouseUp(with: event); return
            }
            pressedAt = nil
            let p = convert(event.locationInWindow, from: nil)
            let moved = hypot(p.x - down.x, p.y - down.y)
            // **A LOOP ENDS WHERE IT STARTED, AND IT IS NOT A CLICK.**
            //
            // The straight-line distance between down and up is not enough
            // to tell a press from a gesture: a lasso drawn round something
            // comes back to within a few points of its own start, so this
            // fired `onClick` at the end of every closed loop. Measured in
            // the app on 2026-11-26: a loop round four residues wrote its
            // `select residues …` line and then, in the same mouse-up,
            // `select nothing` — the selection the user had just drawn,
            // cleared by the act of finishing the drawing.
            //
            // The PATH is what distinguishes them. A press that wandered
            // 10 pt has travelled 10 pt; a loop has travelled hundreds.
            guard moved <= Self.dragThreshold,
                  travelled <= Self.dragThreshold else { return }
            let scale = window?.backingScaleFactor ?? 1
            let px = Int((p.x * scale).rounded())
            let py = Int((p.y * scale).rounded())
            // **THE SECOND CLICK RE-CENTRES, and the first one still
            // selects.** Concept D, which Marc chose on 2026-12-17: *Centre
            // of rotation — double-tap a residue*.
            //
            // Reported as well as, not instead of: AppKit sends `mouseUp`
            // with `clickCount == 1` and then again with `clickCount == 2`,
            // so suppressing the select would mean waiting out the
            // double-click interval on EVERY click to find out whether a
            // second one is coming — which makes selecting a residue feel
            // broken on the one gesture users make most. Selecting the thing
            // you then centre on is also what you wanted.
            //
            // A SEPARATE CALLBACK rather than a fourth argument to
            // `onClick`: this file's own comment records that adding one
            // parameter to `onClick` made the whole `MetalCanvas(...)` call
            // unsolvable to the type-checker in reasonable time.
            onClick(px, py, event.modifierFlags.contains(.command))
            if event.clickCount == 2 { host?.onDoubleClick?(px, py) }
        }

        /// **WHERE THE POINTER IS, WHEN IT HAS STOPPED MOVING.**
        ///
        /// Marc's fifth ruling of 2026-11-25 made pointing beat the
        /// selection on the one readout, and the viewport was the one
        /// surface with no pointer at all: hover existed on the sequence
        /// rows and on margin lines, and the molecule — the thing people
        /// spend the day pointing at — had none.
        ///
        /// **A DWELL, NOT EVERY MOVE.** Each report costs a pick, and a
        /// pick reads the frame's ID buffer. Crossing a molecule at speed
        /// would fire one per frame and make the line flicker through
        /// twenty residues nobody was asking about. 150 ms is long enough
        /// that it only fires where someone has stopped and short enough
        /// that it does not feel delayed.
        ///
        /// Nil is reported when the pointer leaves, so the line goes back
        /// to whatever it was showing. That is what makes the ruling safe:
        /// the selection is covered, never cancelled.
        public var onPointerRest: ((Int, Int)?) -> Void = { _ in }
        private var dwell: Timer?
        private var tracking: NSTrackingArea?

        public override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited,
                          .activeInKeyWindow, .inVisibleRect],
                owner: self)
            addTrackingArea(area)
            tracking = area
        }

        public override func mouseMoved(with event: NSEvent) {
            super.mouseMoved(with: event)
            let p = convert(event.locationInWindow, from: nil)
            let scale = window?.backingScaleFactor ?? 1
            dwell?.invalidate()
            dwell = Timer.scheduledTimer(withTimeInterval: 0.15,
                                         repeats: false) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    self.onPointerRest((Int((p.x * scale).rounded()),
                                        Int((p.y * scale).rounded())))
                }
            }
        }

        public override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            dwell?.invalidate()
            dwell = nil
            // The pointer has gone, so the line gives the selection back.
            Task { @MainActor in self.onPointerRest(nil) }
        }

        /// **THE SCROLL WHEEL ZOOMS, which it did not.**
        ///
        /// There was no `scrollWheel` anywhere in `Sources/`: the only way
        /// to change the camera's distance was the trackpad pinch, and a Mac
        /// Studio with a mouse has no pinch. So on the machine this is built
        /// on, the viewport could not be zoomed at all.
        ///
        /// A notch is a few percent, multiplicative like the pinch, so each
        /// one feels the same at every scale. `hasPreciseScrollingDeltas`
        /// separates a trackpad's continuous stream — many small deltas —
        /// from a mouse wheel's discrete notches, which arrive as 1 and
        /// would be a 10× jump on the trackpad's scale.
        public var onZoom: (Float) -> Void = { _ in }

        /// **THE TWIST, which AppKit delivers and SwiftUI does not.**
        ///
        /// `NSEvent.rotation` is in DEGREES and positive counter-clockwise;
        /// `Camera.roll(by:)` takes radians with that same sign, so this
        /// converts and does not negate. A trackpad sends a stream of these
        /// between `.began` and `.ended` and the app writes one sentence
        /// when the hand stops, exactly as a drag does.
        ///
        /// **NO EARLY RETURN WITHOUT `super`**: a twist this view does not
        /// use must keep travelling, or a gesture recogniser further up
        /// stops seeing it.
        public override func rotate(with event: NSEvent) {
            let degrees = Float(event.rotation)
            guard degrees != 0, let roll = host?.onRoll else {
                super.rotate(with: event); return
            }
            roll(degrees * .pi / 180)
        }

        public override func scrollWheel(with event: NSEvent) {
            let delta = Float(event.scrollingDeltaY)
            guard delta != 0 else { super.scrollWheel(with: event); return }
            // **⌥ MAKES THE SAME WHEEL CUT INSTEAD OF ZOOM**, which is
            // concept D's depth column and the clipping Marc asked for.
            //
            // The SAME factor a plain scroll uses, from the same function:
            // a notch that moves the camera 10% closer thins the slab by
            // 10%, so the two gestures feel like one wheel with a modifier
            // rather than two controls with different gearing.
            //
            // **⇧⌥ IS TESTED FIRST, and the order is load-bearing.** ⇧⌥
            // contains ⌥, so asking about ⌥ first would send every
            // slab-MOVE to the slab-THICKEN branch and the move would never
            // arrive. Written 2026-12-17, when the move was built; until
            // that day this comment said the ⇧⌥ rows stayed planned because
            // moving a slab is `pan the view to` and no gesture wrote one.
            //
            // Moving the slab IS panning: the slab is centred on the
            // camera's target, so carrying the target along the view
            // direction carries the slab through the molecule, and
            // `pan the view to x y z` says exactly that. No new state and
            // no new verb — the same shape the twist turned out to have.
            if event.modifierFlags.contains(.shift),
               event.modifierFlags.contains(.option) {
                host?.onSlabMove?(ScrollZoom.steps(
                    deltaY: delta,
                    precise: event.hasPreciseScrollingDeltas))
                return
            }
            if event.modifierFlags.contains(.option) {
                host?.onSlab?(ScrollZoom.factor(
                    deltaY: delta,
                    precise: event.hasPreciseScrollingDeltas))
                return
            }
            // **THE TWO STEPS AND THE SIGN LIVE IN `ScrollZoom`**, which a
            // test can call. Marc's ruling of 2026-12-16 moved the drag
            // and click routing out of their closures for the same
            // reason, and this is the third pointer input: `theWheelZooms`
            // and `--zoomtest` were the only things that ever exercised
            // it, and both went with the locked screen.
            onZoom(ScrollZoom.factor(
                deltaY: delta, precise: event.hasPreciseScrollingDeltas))
        }

        /// A press cancels a pending dwell: a drag is not a question about
        /// what is under the pointer, and reporting one mid-orbit would
        /// name whatever the molecule happened to be showing.
        public override func mouseDragged(with event: NSEvent) {
            super.mouseDragged(with: event)
            dwell?.invalidate()
            dwell = nil
            // The path length, for `mouseUp` above.
            let p = convert(event.locationInWindow, from: nil)
            if let last = lastDragPoint {
                travelled += hypot(p.x - last.x, p.y - last.y)
            }
            lastDragPoint = p
        }

        public override func makeBackingLayer() -> CALayer {
            host?.layer ?? CALayer()
        }
        public override var isFlipped: Bool { true }
        public override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            guard let host, let window else { return }
            host.resize(width: Int(bounds.width), height: Int(bounds.height),
                        scale: window.backingScaleFactor)
        }
        public override func layout() {
            super.layout()
            guard let host else { return }
            let scale = window?.backingScaleFactor ?? 1
            host.resize(width: Int(bounds.width), height: Int(bounds.height),
                        scale: scale)
        }
    }

    public let host: MetalLayerHost
    /// Called once per frame with the drawable to render into.
    public let draw: (FrameToken, CAMetalDrawable) -> Void
    /// Called when the viewport is clicked, in PIXELS.
    ///
    /// Optional with a default so every existing call site keeps working and
    /// a canvas that does not want clicks does not have to say so.
    public let onClick: ((Int, Int, Bool) -> Void)?
    /// Where the pointer came to rest, or nil when it left. See
    /// `LayerBackedView.onPointerRest` for the dwell and why there is one.
    public var onPointerRest: ((Int, Int)?) -> Void = { _ in }
    /// A scroll notch, as a multiplicative zoom factor. See
    /// `LayerBackedView.scrollWheel`.
    public var onZoom: (Float) -> Void = { _ in }
    /// Which modifiers are held over the viewport, as (shift, option). See
    /// `LayerBackedView.onModifiers` for why it is a monitor.
    public var onModifiers: (Bool, Bool) -> Void = { _, _ in }

    public init(host: MetalLayerHost,
                draw: @escaping (FrameToken, CAMetalDrawable) -> Void,
                onClick: ((Int, Int, Bool) -> Void)? = nil,
                onPointerRest: @escaping ((Int, Int)?) -> Void = { _ in },
                onZoom: @escaping (Float) -> Void = { _ in },
                onModifiers: @escaping (Bool, Bool) -> Void = { _, _ in }) {
        self.host = host
        self.draw = draw
        self.onClick = onClick
        self.onPointerRest = onPointerRest
        self.onZoom = onZoom
        self.onModifiers = onModifiers
    }

    public func makeNSView(context: Context) -> LayerBackedView {
        let view = LayerBackedView()
        view.host = host
        view.draw = draw
        view.onClick = onClick
        view.onPointerRest = onPointerRest
        view.onZoom = onZoom
        view.onModifiers = onModifiers
        view.wantsLayer = true
        return view
    }

    public func updateNSView(_ view: LayerBackedView, context: Context) {
        view.host = host
        // The closure captures the current camera and geometry, so a stale one
        // would freeze the viewport on the first frame's state.
        view.draw = draw
        // The click handler captures the current structure and script, so it
        // has to be refreshed for the same reason `draw` does — a stale one
        // would select against the structure that was loaded first.
        view.onClick = onClick
        // Same reason again: it captures the structure it names.
        view.onPointerRest = onPointerRest
        view.onZoom = onZoom
        // **AND THIS ONE.** It captures the device the hint is worded for and
        // the state it sets; a stale copy would write into a view that is no
        // longer the one on screen. `onZoom` above is the precedent and
        // `onClick`'s comment is the reason — refreshing four of five is how
        // the fifth goes quiet after the first reload.
        view.onModifiers = onModifiers
    }
}

#endif

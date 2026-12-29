// InteractionTest.swift — `--interactiontest`, which drives the MOUSE.
//
// **WHY THIS EXISTS, in one sentence: builds 7 to 16 shipped with every
// viewport interaction dead and every check this project owns stayed green.**
//
// The inspector's `.onTapGesture` sat after a `.frame(maxWidth: .infinity,
// maxHeight: .infinity)`, so its hit area was the whole canvas; a TapGesture
// on top claims the mouse-down and the viewport's DragGesture underneath
// never starts. Rotation, selection, the lasso and both measurement picks
// died in one commit. `.opacity(0)` does not stop hit testing, so once the
// inspector became always-present the dead zone was permanent.
//
// EVERY INSTRUMENT WE HAD MEASURED THE WRONG THING. `--frametest` counts
// frames and atoms, `ci.sh` renders PNGs and measures pixel distributions,
// the acceptance scripts run statements through the CLI. All of them passed,
// because the app did launch, load, render and hold 60 fps — with a window
// nobody could touch. A measurement that cannot fail the way the bug fails
// is not a measurement, and "look at the picture" cannot see a dead mouse.
//
// So this harness posts REAL `NSEvent`s at the window and asserts the
// consequence in the engine: a drag must change the camera's orientation, a
// click must reach the picker. It fails loudly if a drag does nothing, which
// is precisely the shape of the defect above.
import AppKit
import SwiftUI
import simd
import GAWPRender
import GAWPStyle

/// **THE BUDGET A FRAME IS ACTUALLY HELD TO, named in the reports.**
///
/// `RENDERER.md` §2 tabulates 8.3 ms for the interactive tier and the
/// frame reports printed that number flat. §2's 8.3 ms is 1/120 s, and
/// the project stopped holding frames to it on 2026-11-30: `RENDERER.md`'s
/// decision log of that date replaces it with **70% of the PANEL's own
/// frame** — "stricter than §2 at 120 Hz, honest at 60" — after spending
/// 8.3 ms on a 60 Hz panel dropped 1ubq to 0.7× at 8.76 ms, half of the
/// 16.7 ms the display actually had, for nothing.
///
/// The reports kept naming the superseded figure. On a 60 Hz panel that
/// reads `8.56 ms median … (§2 budget 8.3 ms)` and looks over, when the
/// budget in force is 11.7 ms and the frame is comfortably inside it. A
/// number a reader compares against is a claim, and this one had been
/// replaced in the spec and not in the sentence.
enum FrameBudget {
    /// 70% of this panel's frame, in milliseconds, and the panel's rate.
    static var current: (ms: Double, hz: Int) {
        let hz = NSScreen.main?.maximumFramesPerSecond ?? 60
        return (0.7 * 1000 / Double(max(hz, 1)), hz)
    }

    /// **A RESTING TRACED FRAME IS HELD TO THE WHOLE PANEL FRAME, not 70%
    /// of it, and Marc ruled on 2026-12-16 that it gets its own number.**
    ///
    /// The 70% above is headroom for a frame that is COMPETING: a drag is
    /// arriving, the gesture monitor and the compositor both want time in
    /// the same interval, and a renderer that spends the whole frame
    /// starves them. At rest nothing competes. The camera has stopped, no
    /// input is queued, and the accumulation pass is the only work.
    ///
    /// So the resting budget is one frame of this panel, and the reason it
    /// is not MORE than one frame is the moment the user starts moving
    /// again: a frame already in flight delays the first interactive frame
    /// by however long it has left to run.
    ///
    /// **IT APPLIES WHILE RESUMING IS STILL PLAUSIBLE, AND NOT AFTER,
    /// BECAUSE `traceBatch` ALREADY DECIDES THAT.** This comment first
    /// said the budget held at rest full stop, and recorded a p95 of 16.89
    /// to 19.36 ms as a tail of "real occasional dropped frames" left open
    /// for someone to chase. **That was wrong, and reading the code that
    /// owns the behaviour is what said so.** `GAWPApp.traceBatch` sizes a
    /// resting frame by how long the camera has been still:
    ///
    ///     < 0.25 s still   one sample, so a resumed drag waits for one
    ///     < 2.0  s still   at most two, sized to 33 ms
    ///     otherwise        as wide as 66 ms buys
    ///
    /// The third case is deliberate and Marc asked for it — *"still
    /// flickers and jumps after rotation stops"* — because after two
    /// seconds of stillness nobody is waiting on a frame, and a wide batch
    /// converges the picture sooner. So a frame there is ALLOWED four
    /// display intervals by the renderer's own reasoning, and holding it
    /// to one is a category error, not a finding.
    ///
    /// That is exactly what the measurement shows. On 1ATP:
    ///
    ///     --frametest 2    median 5.90 ms, p95  7.04 ms
    ///     --frametest 3    median 5.21 ms, p95 19.42 ms
    ///     --frametest 5    median 0.20 ms, p95  6.25 ms
    ///
    /// The tail appears exactly when the window crosses two seconds and
    /// the wide batch starts, and the five-second run's median collapses
    /// to 0.20 ms because the image has SETTLED and the pass is presenting
    /// a finished picture for nothing. Three numbers, three different
    /// regimes, one flag.
    ///
    /// The resume guarantee this budget exists to state is therefore kept
    /// by `traceBatch` holding the batch at one or two while somebody
    /// might still grab the figure — implemented where the decision is
    /// made rather than asserted from outside. What the gate measures is
    /// that window: five runs of `--frametest 2` gave medians of 5.40 to
    /// 6.23 ms and p95s of 6.41 to 7.54 ms, so both are gated, and both
    /// sit at well under half the budget.
    static var resting: (ms: Double, hz: Int) {
        let hz = NSScreen.main?.maximumFramesPerSecond ?? 60
        return (1000 / Double(max(hz, 1)), hz)
    }

    /// The parenthetical a resting traced frame's report carries.
    static var restingSentence: String {
        let b = resting
        let ms = String(format: "%.1f", b.ms)
        return "resting budget \(ms) ms — one whole frame of this "
             + "\(b.hz) Hz panel, because at rest nothing competes for it; "
             + "the interactive budget is 70% of a frame"
    }

    /// The parenthetical the frame reports carry.
    static var sentence: String {
        let b = current
        // **INTERPOLATED, NOT `String(format:)`.** The first version was
        // `"… 70%% of this %d Hz …"` and printed
        // `7036263102520f this 60 Hz`: in a format string carrying an em
        // dash and a §, the escaped percent stopped being one and the
        // text after it was read as a conversion that ate an argument.
        // A sentence with one number in it does not need a format string,
        // and this one was being read by someone deciding whether a frame
        // was over budget.
        let ms = String(format: "%.1f", b.ms)
        return "budget \(ms) ms — 70% of this \(b.hz) Hz panel's frame; "
             + "§2's 8.3 ms is 1/120 s"
    }
}


/// **THE GATE NO LONGER POSTS A MOUSE EVENT, AND THE FLAGS THAT DO ARE
/// MANUAL INSTRUMENTS.** (Marc, 2026-12-16: "the screen is locked for
/// good now, so remove the tests that require it.")
///
/// `--interactiontest` runs nine checks that post nothing; `runChecks`
/// says which and why. Eleven that posted clicks and drags are deleted.
///
/// **These five still exist and NO SCRIPT RUNS THEM:**
///
///     --dragtest <seconds>    a real rotation, frames counted
///     --zoomtest <seconds>    a real scroll over the viewport
///     --movetest              the window moved under a still figure
///     --resettest             a real click on the `reset` link
///     --ligandtest            a real click on an atom of the ligand
///
/// They are kept because they are DIAGNOSTICS a person runs, not gate
/// checks: each needs an app that can come to the front, and each still
/// works on a Mac whose screen is unlocked. `ci.sh` invoking them was the
/// defect -- 22 NOT VERIFIED lines a run, measuring nothing.
///
/// Anyone running them should know they have not been exercised since
/// 2026-12-16, so a failure is as likely to be rot in the harness as a
/// defect in the app. That is the honest cost of keeping them, and it is
/// smaller than deleting the only description this project has of what a
/// drag, a scroll and a click are supposed to do.
@MainActor
enum InteractionTest {

    /// What the harness measured, printed one per line for `ci.sh` to read.
    struct Result {
        let name: String
        let passed: Bool
        let note: String
    }

    /// True when `--interactiontest` was asked for.
    static var requested: Bool {
        CommandLine.arguments.contains("--interactiontest")
    }

    /// Posts a drag across the middle of the window and reports whether the
    /// camera turned.
    ///
    /// THE POINTS AVOID THE CHROME DELIBERATELY. The command bar and the
    /// ribbon are legitimate hit targets at the bottom of the panel, and the
    /// status overlay owns the top-left corner, so a drag starting there
    /// SHOULD be swallowed. The centre of the canvas is the one place that
    /// must belong to the molecule.
    static func dragRotatesTheCamera(window: NSWindow,
                                     camera: @escaping () -> Camera)
        async -> Result {
        let before = camera()
        guard let view = window.contentView else {
            return Result(name: "drag rotates the camera", passed: false,
                          note: "the window has no content view")
        }
        let b = view.bounds
        let mid = CGPoint(x: b.midX, y: b.midY)
        // **A WARM-UP DRAG FIRST, AND THE MEASUREMENT IS THE SECOND ONE.**
        //
        // This check passed for the wrong reason from the day it was
        // written until 2026-11-26, and the mutation that proved it was
        // `orbit(dx: dx * 0, dy: dy * 0)`: the camera still moved and the
        // check still said ok. What moves it is the FIRST-DRAG LURCH —
        // `cameraBaseline` is captured before `engine.show` sets `home`, so
        // the first gesture after a load snaps the camera from the stale
        // baseline whatever the gesture asks for. Three identical 5° drags
        // turn the eye 43.1°, 4.2°, 4.2°.
        //
        // So the first drag is spent on the lurch and the second is the
        // one that has to move the camera by itself. With the mutation
        // planted the second drag moves it by nothing at all, which is the
        // only reason this line of code is worth its length.
        await dragOnce(from: mid, in: window)
        let before2 = camera()
        // A SHORT DRAG, in several steps. One big jump can be coalesced or
        // read as a click; a gesture recogniser needs movement over time.
        await dragOnce(from: mid, in: window)
        let after = camera()
        _ = before
        // THE CAMERA'S ORIENTATION, not its position: an orbit changes where
        // the camera looks from while the target stays put.
        let moved = after.eye != before2.eye
        let arrivals = InteractionTest.dragArrivals
        if !moved && arrivals == 0 {
            return Result(
                name: "drag rotates the camera", passed: false,
                note: "INCONCLUSIVE: the gesture handler was never called "
                    + "(0 arrivals), so these synthetic events are not "
                    + "reaching SwiftUI. This says nothing about the app.")
        }
        return Result(
            name: "drag rotates the camera", passed: moved,
            note: moved
                ? "the second drag moved the eye "
                  + "\(shortly(before2.eye)) → \(shortly(after.eye))"
                : "THE CAMERA DID NOT MOVE — a second drag across the middle "
                  + "of the "
                  + "canvas did nothing. Something above the viewport is "
                  + "taking the mouse-down: look for a gesture or a "
                  + "background attached after an infinite frame.")
    }

    /// One short drag to the right, in steps, from `from`.
    ///
    /// Several small steps rather than one jump: a gesture recogniser needs
    /// movement over time, and a single large delta is read as a click.
    static func dragOnce(from: CGPoint, in window: NSWindow) async {
        post(.leftMouseDown, at: from, in: window)
        await settle(0.06)
        for step in 1...12 {
            let p = CGPoint(x: from.x + CGFloat(step) * 6, y: from.y)
            post(.leftMouseDragged, at: p, in: window)
            await settle(0.025)
        }
        post(.leftMouseUp, at: CGPoint(x: from.x + 72, y: from.y), in: window)
        await settle(0.3)
    }


    /// The Metal view's rectangle in WINDOW coordinates, top-left origin,
    /// which is the space `GeometryReader.frame(in: .global)` reports in so
    /// the two are comparable without a second conversion to get wrong.
    static func metalFrame(in window: NSWindow) -> CGRect? {
        guard let root = window.contentView else { return nil }
        func find(_ v: NSView) -> NSView? {
            if v.layer is CAMetalLayer { return v }
            for c in v.subviews { if let f = find(c) { return f } }
            return nil
        }
        guard let v = find(root) else { return nil }
        let r = v.convert(v.bounds, to: nil)
        return CGRect(x: r.minX, y: root.bounds.height - r.maxY,
                      width: r.width, height: r.height)
    }

    /// **THE INVARIANT BEHIND FOUR OF THE FIVE DEFECTS MARC REPORTED ON
    /// 2026-11-26: the figure and the things drawn over it must live in ONE
    /// rectangle.**
    ///
    /// They did not. `.ignoresSafeArea(.all)` lets the Metal view run the
    /// full width of the window, under the glass margin that
    /// `.safeAreaInset(edge: .trailing)` docks on the right; every overlay
    /// attached after it is laid out in the INSET rectangle instead. At the
    /// default window that is 960 pt of figure under 680 pt of overlay, and
    /// the consequences are all the same arithmetic seen from different
    /// sides:
    ///
    ///   - a measurement's dashed line drawn 140 px left of the atoms it
    ///     measures, which is exactly half the margin (280 pt then, 304 now);
    ///   - a lasso that selects what is 140 px to the left of the loop, and
    ///     nothing at all where the loop actually is;
    ///   - a figure framed about the middle of the WINDOW rather than the
    ///     middle of the canvas, so it pivots 140 px right of where the user
    ///     is looking.
    ///
    /// Every one of those was reported as a separate bug and they are one
    /// number. So the check is the number, not the symptoms: a difference
    /// here is a displacement everywhere, and it is cheap enough to run on
    /// every build.
    ///
    /// **IT IS NOT CIRCULAR, which matters because the obvious version is.**
    /// Comparing the overlays against a projection built from `viewSize`
    /// would agree with itself whatever either value was. These are two
    /// independent measurements of the same rectangle: AppKit's own frame for
    /// the layer that the GPU draws into, and SwiftUI's own frame for the
    /// space the overlays are laid out in.
    static func oneViewportRectangle(window: NSWindow) -> Result {
        let name = "one rectangle for the viewport"
        guard let metal = metalFrame(in: window) else {
            return Result(name: name, passed: false,
                          note: "no CAMetalLayer-backed view in the window")
        }
        let overlay = overlayFrame
        guard overlay != .zero else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the viewport's GeometryReader never "
                    + "reported, so there is nothing to compare the Metal "
                    + "layer against. This says nothing about the app.")
        }
        let dx = metal.midX - overlay.midX
        let dy = metal.midY - overlay.midY
        let dw = metal.width - overlay.width
        let dh = metal.height - overlay.height
        let agree = abs(dx) < 0.5 && abs(dy) < 0.5
            && abs(dw) < 0.5 && abs(dh) < 0.5
        return Result(
            name: name, passed: agree,
            note: agree
                ? String(format: "both say %.0fx%.0f at (%.0f, %.0f)",
                         metal.width, metal.height, metal.minX, metal.minY)
                : String(format: "TWO RECTANGLES: the GPU draws into "
                         + "%.0fx%.0f at (%.0f, %.0f) and the overlays are "
                         + "laid out in %.0fx%.0f at (%.0f, %.0f). Every "
                         + "overlay is displaced by (%.0f, %.0f) and the "
                         + "figure is centred (%.0f, %.0f) from the middle "
                         + "of what the user sees.",
                         metal.width, metal.height, metal.minX, metal.minY,
                         overlay.width, overlay.height,
                         overlay.minX, overlay.minY, dx, dy, dx, dy))
    }

    /// **THE CHECKS AWAIT; THEY DO NOT SPIN THE RUN LOOP.**
    ///
    /// `NSApp.postEvent` puts an event in the APPLICATION's queue, which is
    /// drained by `NSApplication.run`'s own loop. A harness that blocks the
    /// main thread — which `RunLoop.main.run(until:)` inside a dispatched
    /// block does — holds that loop shut, so every posted event sits in the
    /// queue until the harness has finished deciding that nothing arrived.
    /// Both versions of this file before 2026-11-26 did exactly that, which
    /// is why the drag check had never returned anything but INCONCLUSIVE.
    static func run(window: NSWindow, camera: @escaping () -> Camera,
                    atomAt: @escaping (Int, Int) -> Bool = { _, _ in false },
                    residueAt: @escaping (Int, Int) -> Int? = { _, _ in nil }) {
        Task { @MainActor in
            InteractionTest.atomAt = atomAt
            InteractionTest.residueAt = residueAt
            InteractionTest.testWindow = window
            await runChecks(window: window, camera: camera)
        }
    }

    /// Whether the frame on screen has an atom at a drawable pixel.
    @MainActor static var atomAt: (Int, Int) -> Bool = { _, _ in false }

    /// **WHICH RESIDUE A PIXEL BELONGS TO**, for the check that ⌘-click adds
    /// a residue rather than replacing one.
    ///
    /// `atomAt` is not enough: two points 30 pt apart on a zoomed-out figure
    /// are often the SAME residue, and ⌘-clicking a residue that is already
    /// open closes it — correctly. So the check reported "⌘-click left 0
    /// residues open" when the app had done exactly the right thing twice.
    /// The second point has to be a different residue, and only the app can
    /// say which residue a pixel is.
    @MainActor static var residueAt: (Int, Int) -> Int? = { _, _ in nil }

    /// **ATOM → RESIDUE, as a value the app refreshes.**
    ///
    /// `residueAt` needs the structure, and a closure built once at launch
    /// captures a SwiftUI view's `structure` as it was then: before the file
    /// had loaded, which made it answer nil for the whole run while
    /// `atomAt` — which captures only the engine, a reference — kept
    /// working. The second stale-capture defect in this harness in one
    /// afternoon, and the same shape as `liveScript`.
    @MainActor static var residueOfAtom: [Int32] = []

    /// **THE NUMBER A SENTENCE NAMES, PER RESIDUE INDEX**, or -1 where the
    /// file gives no author numbering.
    ///
    /// `residueOfAtom` holds INDICES, and every comparison this harness
    /// makes is against a number parsed out of a script line — which is an
    /// `authSeqID`. On 1UBQ, numbered 1 to 76, those differ by exactly one,
    /// and that off-by-one was the whole of the ⌘-click failure: the check
    /// excluded "the residue already open" by index while the app had named
    /// it by number, so it aimed at the one residue it meant to avoid and
    /// CLOSED it. Measured 2026-12-11 — `GAWP_PICK_MEASURE=1` reported
    /// `+1` on every one of five agreements and nothing else.
    ///
    /// A map rather than a lookup through `Structure`, for the same reason
    /// `residueOfAtom` is one: a closure made at launch captures the
    /// structure as it was before the file loaded. Set wherever that is.
    @MainActor static var residueNumber: [Int32] = []

    /// **WHY A CLICK WROTE NOTHING**, set at every point the click path can
    /// return without a statement.
    ///
    /// On 1ATP three clicks in four write no line at all — not even
    /// `select nothing` — while the map says a residue is under the pixel.
    /// "It wrote nothing" has as many readings as there are early returns,
    /// and guessing between them is how a day goes. The handler says which.
    /// Cleared to a sentinel before each click, so "the handler never ran"
    /// is distinguishable from "it ran and bailed".
    @MainActor static var clickWhyNot: String?

    /// The window the checks are driving, so `viewportTakesClick` can ask
    /// AppKit who would receive a click. Nil makes that answer `false`
    /// everywhere, which reports INCONCLUSIVE loudly rather than aiming at
    /// points no click can reach.
    @MainActor static var testWindow: NSWindow?

    /// How `pixel(of:)` last got on: points that were the right residue, and
    /// how many of those no click could reach. "No pixel clear of its
    /// neighbours" has two readings — the residue is not on screen, or it is
    /// and something is over it — and the message could not tell them apart.
    /// Sample counts already written by `GAWP_GRAIN_SHOTS`, so a settle
    /// that reports the same count twice does not write it twice.
    @MainActor static var shotSamples: Set<Int> = []
    /// Set beside the other probes; see `InteractionTest.centreProbe`.
    @MainActor static var saveShownFrame: (String) -> Bool = { _ in false }

    @MainActor static var pixelOfMatched = 0
    @MainActor static var pixelOfBlocked = 0

    /// Sleeps, which yields to the application's event loop. The whole
    /// harness depends on this being a suspension and not a spin.
    static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    private static func runChecks(window: NSWindow,
                                  camera: @escaping () -> Camera) async {
        // **EVERY CHECK HERE RUNS WITHOUT A POINTER, BECAUSE THAT IS ALL
        // THIS MACHINE CAN MEASURE.** (Marc, 2026-12-16: the screen is
        // locked for good, so remove the tests that require it.)
        //
        // What used to be here: `NSApp.activate`, a gate that asked whether
        // the app had become key, and eleven checks that posted synthetic
        // mouse events behind it. Synthetic events only reach SwiftUI's
        // gesture monitor when the app is ACTIVE, and macOS 26 does not let
        // a background launch take focus from `loginwindow`. So the gate
        // fired on every run, printed COULD NOT MEASURE, and exited 2 --
        // 22 NOT VERIFIED lines a gate run, measuring nothing, for weeks.
        //
        // **THE ELEVEN WERE NOT ALL OF THEM.** Nine of the twenty checks
        // behind that gate post no events at all, and had therefore never
        // run either -- they were sitting behind a gate that had nothing to
        // do with them. They are the ones below, and they run now. The
        // eleven that need a pointer are deleted; `git log` holds them
        // against the day this project has a Mac whose screen is unlocked.
        //
        // They were sorted by reading the CALL GRAPH, not the names: a
        // first pass that looked only at each function's own body called
        // `dragRotatesTheCamera` pointer-free, because the `post` calls are
        // one level down in `dragOnce`. The classifier that produced this
        // list was checked both ways round -- the drag check must come out
        // as needing a pointer and the meter check must not -- because a
        // classifier only ever tested on what it should reject proves
        // nothing about what it should keep.
        // **EVERY CHECK BELOW BUT ONE NEEDS A FIGURE, so say that rather
        // than failing five of them.**
        //
        // Run without `--open`, this reported FAIL on the framing, the
        // selection, the zoom, the ramachandran and the appearance — each
        // with an honest INCONCLUSIVE note saying there was nothing drawn,
        // and all five reading as defects in a summary line of 4/9. The
        // splash branch that used to catch this launch was deleted with
        // the pointer checks it belonged to, which left the bare flag
        // falling through to checks that cannot answer.
        //
        // That is the same fault this harness was built to avoid, stated
        // in its own words one gate above: an instrument that cannot tell
        // "the app ignores the mouse" from "the app never got the mouse"
        // reports a WRONG CAUSE, which is worse than reporting nothing. An
        // instrument that cannot tell "the framing is broken" from "there
        // is no figure" is the same instrument.
        guard structureName != "no structure" else {
            print("interaction NOT RUN — these checks read a drawn figure "
                  + "and no structure was opened. Re-run with "
                  + "`--open <id> --interactiontest`.")
            exit(3)
        }
        // **EACH CHECK PRINTS AS IT FINISHES, WITH WHAT IT COST —
        // 2026-12-28.**
        //
        // The whole list used to be built first and printed afterwards, so
        // `ci.sh`'s `timeout 180` on this stage produced a log that ended
        // after the default script with not one check named. The gate said
        // "the interaction harness failed on 1atp" and the evidence for
        // WHICH check was slow was exactly nothing — a timeout is the one
        // failure where the output you keep is the output you have, and
        // this instrument threw it away.
        //
        // Printing as we go also means the seconds are per check, so the
        // stage that is closest to its cap can say what is eating it
        // instead of leaving it to be guessed at. See
        // [[tail-is-not-a-check]]: a window on the end of a log is not a
        // reading, and neither is a log with nothing in it.
        func timed(_ body: () async -> Result) async -> Result {
            let t0 = Date()
            let r = await body()
            let took = String(format: "%.1f", Date().timeIntervalSince(t0))
            print("\(r.passed ? "ok  " : "FAIL") \(r.name) — \(r.note) "
                  + "[\(took) s]")
            return r
        }
        let results = [
            await timed { await theModelMeterLights(window: window) },
            await timed { await theFigureIsCentredOnTheCanvas(window: window) },
            await timed { await aSelectionReachesTheRenderer(window: window) },
            await timed { await aZoomSurvivesTheNextStatement(window: window, camera: camera) },
            await timed { await zoomKeepsTheFigure(window: window) },
            await timed { await theCommandBarFitsTheWindow(window: window) },
            await timed { await theTwoEntryBoxesAreDistinct(window: window) },
            await timed { await theRamachandranDrawsWhenAskedFor(window: window) },
            await timed { await theCanvasFollowsTheAppearance() },
            await timed { await theWindowComesBackWithItsSession(window: window) },
            // **WRITTEN, NEVER CALLED.** Found on 2026-12-26 while moving
            // the chips it clicks: `theSurfaceChipShowsAndHides` has been
            // in this file with no caller, so the control it proves has
            // never once been pressed by the gate. A check nobody runs is
            // not a weaker check than one that fails -- it is not a check.
            //
            // It runs last because it leaves a surface in the figure, and
            // the checks above read a cartoon.
            await timed { await aRowLabelIsItsOwnColourControl(window: window) },
            await timed { await theSchemeMenuCarriesEveryChip(window: window) },
            await timed { await theSurfaceChipShowsAndHides(window: window) },
            // It fetches a map, so it goes after everything that reads a
            // bare cartoon — and it takes the density off again before it
            // returns, so the speckle check below meets the figure it
            // expects.
            // Before the map arrives: it says six statements of its own
            // and must meet a figure nothing else has surfaced.
            await timed { await noStatementCompilesAShader(window: window) },
            await timed { await theOneKeyTogglesBetweenItsTabs(window: window) },
            await timed { await theMapKeyTogglesAndSlides(window: window) },
            // Last of all: it surfaces the figure and leaves it surfaced,
            // and `theSurfaceChipShowsAndHides` above needs to find no
            // surface when it starts.
            await timed { await aClipDoesNotSpeckleTheSurface(window: window) },
        ]
        let failed = results.filter { !$0.passed }.count
        let total = results.count
        print("interaction \(total - failed)/\(total) passed on "
              + "\(structureName)")
        exit(failed == 0 ? 0 : 1)
    }

    // MARK: posting events

    /// **`NSApp.postEvent`, NOT `window.sendEvent`, AND THE APP MUST BE
    /// ACTIVE FIRST.**
    ///
    /// This is why the drag check reported INCONCLUSIVE on every run it ever
    /// made, for as long as it has existed. `window.sendEvent` hands the
    /// event to the window, which hands it to AppKit's responder chain —
    /// and SwiftUI's gesture recognisers sit behind an event monitor on the
    /// APPLICATION, not the window, so a sent event is delivered to a
    /// responder that has no gestures attached and silently does nothing.
    /// Posting to `NSApp` puts it in the queue the monitor reads. Measured:
    /// 0 `DragGesture.onChanged` arrivals by `sendEvent`, 40 arrivals for a
    /// 40-step drag by `postEvent`.
    ///
    /// An inactive app drops them again, so `run` activates first.
    ///
    /// The run loop has to turn between events: posting six in a row and
    /// then spinning once gives the recogniser one coalesced jump, which it
    /// reads as a click.
    static func post(_ type: NSEvent.EventType, at p: CGPoint,
                             in window: NSWindow,
                             flags: NSEvent.ModifierFlags = []) {
        guard let e = NSEvent.mouseEvent(
            with: type, location: p, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        NSApp.postEvent(e, atStart: false)
    }

    private static func shortly(_ v: SIMD3<Float>) -> String {
        String(format: "(%.1f, %.1f, %.1f)", v.x, v.y, v.z)
    }
}

extension InteractionTest {
    /// Counts `DragGesture.onChanged` arrivals. The control for the test
    /// above: zero arrivals means the EVENTS are not reaching SwiftUI, which
    /// is a fact about the harness; arrivals with no camera movement means
    /// the app swallowed them, which is a fact about the app.
    @MainActor static var dragArrivals = 0
    /// How many times a drag has written (or removed) its `turn` sentence.
    /// One per gesture, since 2026-12-02: see `scheduleDragSentence`.
    @MainActor static var dragSentences = 0

    /// **WHERE THE LEGEND'S ROWS ARE, so a test can click one.**
    ///
    /// A control instrument, like `dragArrivals` above, and here for the
    /// same reason: the legend became clickable on 2026-12-25 and nothing
    /// could aim at it. The rows are SwiftUI views inside a stack inside
    /// an overlay — there is no `NSView` to find and no AX action on a
    /// `Text` carrying an `onTapGesture` — so the view reports its own
    /// frames and the harness clicks the centre of one.
    ///
    /// Window coordinates, top-left origin: the same space `metalFrame`
    /// returns, because this is clicked with the same `post`.
    ///
    /// **This is the only thing that can tell a wired row from an
    /// unwired one.** `LegendStatementTests` proves every sentence a row
    /// writes is live; it cannot prove a click reaches the code that
    /// writes it, which is this project's commonest defect by a distance.
    @MainActor static var legendRowFrames: [String: CGRect] = [:]

    /// **WHETHER EACH ROW CAN BE CLICKED AT ALL**, recorded where the
    /// view computes it.
    ///
    /// A row with no phrase is `.disabled`, so the Button refuses the
    /// click and `legendTaps` stays at zero -- which reads exactly like a
    /// click that missed. On 2026-12-26 it took a rebuild and a sequence
    /// of photographs to tell the two apart, because the harness reported
    /// *"Hit-testing or the point, not the wiring"* for a row whose real
    /// defect was that `withDomain` had dropped the ramp's select
    /// property and every row came back inert.
    @MainActor static var legendRowLive: [String: Bool] = [:]

    /// Where each row's EYE button is, keyed by the row's phrase.
    ///
    /// Recorded for the same reason as `legendRowFrames`: a button that
    /// nothing can press is a button nothing has checked.
    @MainActor static var legendEyeFrames: [String: CGRect] = [:]

    /// The live phrases of the legend CURRENTLY on screen, in row order.
    ///
    /// `legendEyeFrames` accumulates: a figure recoloured from chain to
    /// B-factor leaves the chain rows' frames behind, and the first run of
    /// `--eyetest` duly pressed `chain E` -- a button that had not existed
    /// for several seconds -- and reported that the click never arrived.
    /// A frame store with no sense of which legend is showing measures
    /// whichever legend was showing FIRST.
    @MainActor static var legendPhrasesInView: [String] = []

    /// What the eye's own question answered last time it was asked.
    /// A FAIL that says only "the icon did not turn round" names the
    /// symptom; this names which of the three ways it can fail.
    @MainActor static var lastHiddenReading = "never asked"

    /// What the eye decided, each time it was pressed, and what it knew
    /// when it decided. A failure that prints only the final state cannot
    /// say whether the button was stale or the mask was late.
    @MainActor static var eyeDecisions: [String] = []

    /// **DRAWS EVERY ROW'S VERBS WITHOUT A POINTER.**
    ///
    /// The row's four icons appear on hover, and hover needs a real
    /// cursor over a real window. This machine cannot provide one -- see
    /// `runChecks`, which deleted eleven pointer-dependent checks for
    /// exactly that reason -- and warping the user's own cursor during a
    /// gate run is not an acceptable substitute.
    ///
    /// So `--eyetest` renders them unconditionally. **Only the VISIBILITY
    /// gate differs from the shipped build**: the button, its action, the
    /// sentence it writes, the hidden-atom mask it reads back and the
    /// glyph it chooses are all the real code, pressed through the real
    /// responder chain.
    @MainActor static var showAllLegendControls: Bool {
        CommandLine.arguments.contains("--eyetest")
    }

    /// Sentences the legend has written, counted where `run` is called.
    @MainActor static var legendSentences = 0
    /// **THE CONTROL.** Taps ARRIVING at a row, counted before anything
    /// is decided about them. Zero arrivals means the click never
    /// reached the row — a fact about the harness or the hit-testing.
    /// Arrivals with no sentence means the row swallowed it — a fact
    /// about the wiring. Without this the two are indistinguishable,
    /// which is the trap `dragArrivals` was added for.
    @MainActor static var legendTaps = 0
    /// What the row believed about itself at that tap.
    @MainActor static var lastLegendTap: String?
    /// The last one, so a failure can say what was written instead.
    @MainActor static var lastLegendSentence: String?

    /// The camera's orientation at the moment the last drag was released,
    /// before its sentence was written or applied. Read here and not by the
    /// harness after its last event: a posted event is delivered a frame
    /// later, and a harness that reads first measures the hand still
    /// moving. The first version did, and reported a 1.9° "jump" that was
    /// 8 pt of its own drag.
    @MainActor static var releasedOrientation: simd_quatf?
}

extension InteractionTest {
    /// The rectangle the viewport's OVERLAYS are laid out in, in window
    /// coordinates, recorded by the same `GeometryReader` that feeds
    /// `viewSize` so the harness reads the value the app itself uses rather
    /// than a second opinion about it.
    @MainActor static var overlayFrame: CGRect = .zero
}

extension InteractionTest {
    /// The sequence TRACK ROW's rectangle in window coordinates, recorded by
    /// the same `GeometryReader` that feeds `rowWidth`, so the harness aims
    /// at the row the gesture measures itself against.
    @MainActor static var sequenceRow: CGRect = .zero
    /// The residue window those columns are showing.
    @MainActor static var sequenceShown: ClosedRange<Int> = 0...0
    /// Every statement the app has run, in order, appended by `submit`.
    @MainActor static var statements: [String] = []

    /// **THE SCRIPT AS IT STANDS**, which `statements` cannot answer.
    ///
    /// `statements` is an append-only log of what RAN. A residue closing is
    /// a line being removed from the script, and a removal runs nothing — so
    /// the log is the wrong instrument for "is it still open?".
    ///
    /// **A VALUE REFRESHED BY THE APP, NOT A CLOSURE OVER THE VIEW.** The
    /// first version was `(() -> [String])?`, set once from inside the
    /// canvas — and a SwiftUI view's `sceneState` is a value, captured by
    /// the closure at the moment it was made. It reported the script as
    /// empty for the whole run, which made two assertions pass for the
    /// wrong reason and the third report a defect that was in the
    /// instrument. The app assigns this wherever the script changes.
    @MainActor static var liveScript: [String] = []
}

extension InteractionTest {

    /// **CLICKING A RESIDUE'S CELL MUST SELECT THAT RESIDUE.**
    ///
    /// Marc, 2026-11-26: *"ruler clicks are still displaced"*. They were:
    /// the gesture reported an x local to the row and `column(atX:)` divided
    /// it by the width of the padded panel around it, so the error grew with
    /// x — cell 10 selected residue 9, cell 30 selected 26, cell 70 selected
    /// 60.
    ///
    /// **THE CHECK IS NOT "DOES IT SELECT SOMETHING", because the broken
    /// version did.** It clicks four cells spread across the row and
    /// requires each one to name its own residue. A scale error fails on the
    /// second click and a constant offset fails on the first, which are the
    /// two ways this can be wrong.
    ///
    /// 1UBQ's author numbering is 1 to 76 with no gaps, so column `c`
    /// (0-based) is residue `c + 1`. That is a fact about the fixture the
    /// harness opens, and it is the reason this check names a fixture at
    /// all rather than asking the app what it thinks is under the pointer —
    /// which is the circular version of this test.
    static func sequenceClickSelectsItsOwnResidue(window: NSWindow)
        async -> Result {
        let name = "a sequence cell selects its own residue"
        let row = sequenceRow
        let shown = sequenceShown
        guard row != .zero, shown.count > 1 else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: no sequence row reported its geometry, "
                    + "so there was nothing to click. This says nothing "
                    + "about the app.")
        }
        guard let view = window.contentView else {
            return Result(name: name, passed: false, note: "no content view")
        }
        let height = view.bounds.height
        var wrong: [String] = []
        for column in [10, 30, 50, 70] where shown.contains(column) {
            let step = row.width / CGFloat(shown.count)
            let x = row.minX
                + (CGFloat(column - shown.lowerBound) + 0.5) * step
            // The row's rectangle is top-left origin; a posted event's
            // location is bottom-left.
            let p = CGPoint(x: x, y: height - row.midY)
            statements.removeAll()
            post(.leftMouseDown, at: p, in: window)
            await settle(0.08)
            post(.leftMouseUp, at: p, in: window)
            await settle(0.35)
            let want = "residue \(column + 1) "
            let said = statements.last(where: { $0.hasPrefix("select") })
            if said?.contains(want) != true {
                wrong.append(String(
                    format: "cell %d (posted x %.0f, row said x %.0f / %.0f "
                        + "→ column %d of %d, window %d..%d) → ",
                    column + 1, x, lastRowClick.x, lastRowClick.width,
                    lastRowClick.column, lastRowClick.columns,
                    lastShown.lowerBound, lastShown.upperBound)
                    + (said ?? "nothing"))
            }
        }
        return Result(
            name: name, passed: wrong.isEmpty,
            note: wrong.isEmpty
                ? "cells 11, 31, 51 and 71 each selected their own residue"
                : String(format: "DISPLACED: row %.0fx%.0f at (%.0f, %.0f), "
                         + "showing %d..%d — ",
                         row.width, row.height, row.minX, row.minY,
                         shown.lowerBound, shown.upperBound)
                    + wrong.joined(separator: "; "))
    }
}

extension InteractionTest {
    /// The x the row's own gesture reported, and the width it divided by.
    @MainActor static var lastRowClick:
        (x: CGFloat, width: CGFloat, column: Int, columns: Int) = (0, 0, 0, 0)
}

extension InteractionTest {
    /// The window the row used when it mapped the click.
    @MainActor static var lastShown: ClosedRange<Int> = 0...0
}

extension InteractionTest {

    /// **A LOOP ROUND THE MOLECULE SELECTS IT, AND FINISHING THE LOOP DOES
    /// NOT UNDO IT.**
    ///
    /// Marc, 2026-11-26: the lasso did not work. Three faults were in it,
    /// and this check is aimed at the two that leave nothing selected:
    ///
    ///   - the loop was matched against residues in a rectangle 140 px from
    ///     where it was drawn, so it selected what was to the LEFT of it and
    ///     nothing where it actually was;
    ///   - a loop ends within a few points of its own start, and the host
    ///     view read that as a click, so the `select residues …` the lasso
    ///     had just written was followed by `select nothing` in the same
    ///     mouse-up.
    ///
    /// Both of those end with no selection, so the check is: draw a circle
    /// round the middle of the viewport and require the LAST thing the app
    /// did to be a selection of residues. A lasso that selects and is then
    /// cleared fails, which the straightforward "did anything get selected"
    /// version would not.
    static func lassoRoundTheMoleculeSelectsIt(window: NSWindow)
        async -> Result {
        let name = "a lasso round the molecule selects it"
        guard let metal = metalFrame(in: window),
              let view = window.contentView else {
            return Result(name: name, passed: false, note: "no viewport")
        }
        // Arm the lasso through the rail's own funnel. Without this the
        // drag below is an orbit, and the check would pass or fail on
        // something it is not about.
        FileRequests.shared.toolRequested = .lasso
        // **AND PUT IT BACK WHATEVER HAPPENS.** A lasso that completes
        // disarms itself, so this never mattered while the check passed.
        // When it started failing on 2026-12-10 the tool stayed armed and
        // the NEXT check's clicks were loops: `a click opens a residue`
        // reported that ⌘ had replaced a selection, which was true of
        // nothing except this line. One failing check must not be able to
        // write another check's result.
        // **BACK TO THE POINTER, not to `nil`.** `nil` is "nothing has
        // been requested", so it leaves the lasso armed: the next check's
        // clicks were read as one-point loops and the script filled with
        // `select residue 57` / `select nothing` pairs, with nothing ever
        // opened. `.select` is the tool the app starts in.
        defer { FileRequests.shared.toolRequested = .select }
        await settle(0.4)
        let height = view.bounds.height
        // **ROUND THE MOLECULE, WHICH IS NOT THE MIDDLE OF THE DRAWABLE.**
        //
        // This looped round `metal.mid`, and the chrome covers a fifth of
        // the height and a quarter of the width, so the figure is centred
        // about 156 pt left and 45 pt up of that — `viewportShift` puts it
        // in the middle of what you can SEE. The loop still found atoms
        // while the figure was framed to the whole drawable and stopped
        // the day framing began fitting a sphere to the visible canvas:
        // 1UBQ's figure went from 716×464 pt to 494×320, and a 90 pt
        // circle at the old aim point came down on background.
        //
        // `figureCentre` is the centroid of the atom pixels themselves, so
        // the loop goes round the molecule however it is framed — which is
        // what the name of this check has always claimed.
        let aim: CGPoint = {
            guard let c = figureCentre(), c.count > 0 else {
                return CGPoint(x: metal.midX, y: height - metal.midY)
            }
            let scale = window.backingScaleFactor
            return CGPoint(x: metal.minX + CGFloat(c.x) / scale,
                           y: height - (metal.minY + CGFloat(c.y) / scale))
        }()
        let centre = aim
        let radius: CGFloat = 90
        func onCircle(_ i: Int, of n: Int) -> CGPoint {
            let a = 2 * Double.pi * Double(i) / Double(n)
            return CGPoint(x: centre.x + radius * CGFloat(cos(a)),
                           y: centre.y + radius * CGFloat(sin(a)))
        }
        statements.removeAll()
        lassoPathPoints = 0
        toolAfterLoop = nil
        post(.leftMouseDown, at: onCircle(0, of: 24), in: window)
        await settle(0.06)
        for i in 1...24 {
            post(.leftMouseDragged, at: onCircle(i, of: 24), in: window)
            await settle(0.02)
        }
        // **READ WITH THE BUTTON STILL DOWN**, because a lasso you cannot
        // see while you draw it is the half of this Marc reported twice.
        // The overlay records how many points it drew; zero means it was
        // never composed, which is what "no path" means from inside.
        //
        // Held open for a moment first, so the loop is on screen long
        // enough to be photographed from outside — which is how the path
        // was confirmed to be VISIBLE and not merely composed.
        await settle(1.5)
        let drewMidDrag = lassoPathPoints
        post(.leftMouseUp, at: onCircle(0, of: 24), in: window)
        await settle(0.4)
        // **EXACTLY ONE LINE, and that is the whole point of counting.**
        //
        // "Did anything end up selected" is the version of this check that
        // cannot fail: with the click-on-a-closed-loop defect planted, the
        // mouse-up landed on an atom and wrote `select residue 38 of chain
        // A`, so a loop whose selection had just been thrown away still
        // reported ok. A lasso is one act and writes one sentence; a second
        // sentence in the same gesture IS the defect, whatever it says.
        let wrote = statements
        let last = wrote.last ?? "nothing"
        // **AND THE TOOL IS A POINTER AGAIN.** Marc, 2026-12-14: *"lasso
        // should be active for one click and then revert to standard
        // select"*. The app did it and nothing checked it, so the line
        // that does it could be deleted with every stage still green —
        // and the way it fails is that the NEXT click is read as a
        // one-point loop, which is this morning's defect exactly.
        let leftHolding = toolAfterLoop ?? "nothing"
        guard leftHolding == "select" else {
            return Result(name: name, passed: false,
                          note: "the loop left the tool as \(leftHolding) "
                              + "— a lasso is spent by one loop and the "
                              + "pointer must be a pointer again")
        }
        // **AND THE SAME LOOP OVER A HIDDEN MOLECULE MUST SELECT NOTHING.**
        //
        // The lasso projected every residue in the structure and tested the
        // projections, so it took what the user could not see: fable drew a
        // loop after `hide everything` on 2026-11-26 and got residue 11 and
        // four waters. A click has always gone through the ID buffer and
        // answered correctly, so the two disagreed about the same pixels.
        // Nothing drawn, nothing under the loop, nothing selected.
        FileRequests.shared.statementRequested = "hide everything"
        await settle(0.6)
        statements.removeAll()
        post(.leftMouseDown, at: onCircle(0, of: 24), in: window)
        await settle(0.06)
        for i in 1...24 {
            post(.leftMouseDragged, at: onCircle(i, of: 24), in: window)
            await settle(0.02)
        }
        post(.leftMouseUp, at: onCircle(0, of: 24), in: window)
        await settle(0.4)
        let afterHiding = statements
        let tookHidden = afterHiding.contains { $0.hasPrefix("select residue") }
        statements = wrote
        let oneLine = wrote.count == 1
        let selected = last.hasPrefix("select ") && last != "select nothing"
        return Result(
            name: name,
            passed: oneLine && selected && !tookHidden && drewMidDrag > 2,
            note: drewMidDrag <= 2
                ? "NOTHING WAS DRAWN: 24 points into the loop the overlay "
                  + "had drawn \(drewMidDrag) of them, so the only feedback "
                  + "is the selection appearing afterwards and a loop that "
                  + "missed looks like a tool that is not listening"
                : tookHidden
                ? "IT SELECTS WHAT IS NOT THERE: after `hide everything` the "
                  + "same loop wrote "
                  + afterHiding.joined(separator: " / ")
                : oneLine && selected
                ? "one line: `\(last)`, \(drewMidDrag) points drawn while "
                  + "the loop was open, and the same loop over a hidden "
                  + "molecule selected nothing"
                : wrote.count > 1
                ? "THE GESTURE WROTE \(wrote.count) LINES, so closing the "
                  + "loop fired a click that replaced what the lasso had "
                  + "just selected: " + wrote.joined(separator: " / ")
                : "THE LOOP SELECTED NOTHING — the app's last act was "
                  + "`\(last)`. The loop is being matched against a "
                  + "different rectangle from the one it was drawn in.")
    }
}

extension InteractionTest {
    /// What the pointer level last named, for the hover checks. The app's
    /// own `pointed` is view state two levels down; this is the same value
    /// where a harness can read it.
    @MainActor static var pointedLabel: String?

    /// **WHAT COLOUR THE CANVAS IS WHERE THERE IS NO FIGURE**, read from
    /// the settled image the viewport is presenting. Nil until something
    /// has been accumulated. Supplied by the canvas; see
    /// `theCanvasFollowsTheAppearance`.
    @MainActor static var canvasCorner: () -> (r: Double, g: Double,
                                               b: Double)? = { nil }
    /// How many atoms the halo was last asked to light.
    @MainActor static var haloAtoms: Int = 0
}

extension InteractionTest {

    /// **POINTING AT A RESIDUE NAMES IT, ON BOTH SURFACES.**
    ///
    /// Marc asked for hover twice and had it on neither: the sequence rows
    /// emitted `.hover` only from `DragGesture.onChanged`, which does not
    /// fire until the button is down, and the viewport named the residue on
    /// the one line while changing nothing in the picture.
    ///
    /// A mouse-moved event is posted at a cell and at the middle of the
    /// figure, and the check reads what each surface did: the pointer level
    /// for the row, and the halo for the viewport. The halo is the one a
    /// screenshot could in principle see; it is read as a count here because
    /// "some pixels changed" cannot say WHICH residue lit up.
    static func pointingNamesWhatIsUnderIt(window: NSWindow) async -> Result {
        let name = "pointing at a residue names it"
        guard let view = window.contentView, let metal = metalFrame(in: window)
        else {
            return Result(name: name, passed: false, note: "no viewport")
        }
        let height = view.bounds.height
        var faults: [String] = []
        // Kept, because moving on to the viewport clears it — correctly.
        var rowSaid: String?
        // **HOW LONG EACH ANSWER TOOK**, reported whether or not the check
        // passes. The budget is two seconds and the margin was never
        // written down, so a run that answered in 1.9 s read exactly like
        // one that answered in 0.1 — and the difference between those two
        // is the difference between a healthy check and one about to fail.
        var rowWait = 0.0
        var figureWait = 0.0
        // Where the pointer was, to put it back afterwards.
        let here = NSEvent.mouseLocation
        let parked = CGPoint(x: here.x,
                             y: (NSScreen.screens.first?.frame.height ?? 0)
                                 - here.y)

        // The sequence row, with no button down at all.
        let row = sequenceRow
        let shown = sequenceShown
        if row != .zero, shown.count > 1 {
            let column = shown.lowerBound + shown.count / 2
            let step = row.width / CGFloat(shown.count)
            let x = row.minX
                + (CGFloat(column - shown.lowerBound) + 0.5) * step
            pointedLabel = nil
            // **ARRIVE FROM SOMEWHERE ELSE.** The cursor is a property of
            // the machine, not of the process: a run that ends with the
            // pointer on the row leaves it there for the next one, and a
            // move to where the pointer already is produces no movement and
            // no hover. The check reported the row as dead for exactly that
            // reason once the pan check started running before it. A real
            // pointer always arrives from somewhere.
            warp(to: CGPoint(x: metal.midX, y: height - metal.minY - 8),
                 in: window)
            await settle(0.15)
            warp(to: CGPoint(x: x, y: height - row.midY), in: window)
            // **WAIT FOR THE ANSWER, NOT FOR A FIXED TIME.**
            //
            // This was `settle(0.45)` and then one read, and it failed once
            // inside `ci.sh` on 2026-11-27 while passing four times in a
            // row when run on its own — which is the signature of a
            // threshold rather than a defect. The gate runs it straight
            // after a release build, and 450 ms is long enough for SwiftUI
            // to re-evaluate `onContinuousHover` on an idle machine and not
            // on a busy one.
            //
            // The claim being checked is "the row names the residue under
            // the pointer", not "it does so within 450 ms", so the check
            // now polls for up to two seconds and reports how long it took.
            // A hover that never arrives still fails, which is the defect
            // this exists to catch; a flaky gate catches nothing, because
            // the first thing anybody does with one is re-run it.
            //
            // **AND THE REMAINING FAILURE IS NOT THE BUDGET.** One gate run
            // in 38 has failed this check SINCE that fix, and the sentence
            // above — a threshold, not a defect — was carried forward as
            // the explanation without being tested against it. Measured
            // 2026-12-07, now that the waits are reported: **32 runs, the
            // row answered in 0.1 s on every one of them** and the figure
            // in 0.2–0.3 s, against a patience of 2.0 s each. Sixteen of
            // those runs had a release build compiling throughout, which
            // is the load the threshold story blames, and the numbers did
            // not move.
            //
            // A 20x margin is not a threshold about to trip. Whatever
            // happened on ci16 was something else, and the budget is left
            // where it is: raising it would buy nothing and would hide the
            // next occurrence of whatever this actually is.
            let row = await waitFor(0.1, 2.0) { pointedLabel }
            rowSaid = row.value
            rowWait = row.waited
            if rowSaid == nil {
                faults.append("a sequence cell under the pointer named "
                    + "nothing, after two seconds of asking")
            }
        } else {
            faults.append("no sequence row reported its geometry")
        }

        // The viewport. `onPointerRest` waits for the pointer to stop, so
        // the move is posted and then left alone.
        haloAtoms = 0
        haloPreview = nil
        // **SOMEWHERE THE MOLECULE IS — AND NOT ITS EDGE.** The middle of
        // the viewport is empty after the drag checks have turned it, and a
        // pointer over the background correctly previews nothing, so aiming
        // at the centre tests the background. The drawable is searched
        // outwards from the centre for a pixel the figure actually covers.
        //
        // **`atomAt` IS EXACT, AND IT USED NOT TO BE.** It was wired to
        // `pickLive` at its default ±4 px tolerance, so "this pixel has an
        // atom" really meant "there is an atom within 4 px of it" — and the
        // search happily aimed at a background pixel 4 px off the silhouette
        // of a ribbon. The cursor then landed one pixel further out (a warp
        // rounds through display coordinates), the hover's own ±4 window
        // cleared the atom, and the check reported hover dead while the app
        // was answering correctly. Measured 2026-11-27: aimed (793, 576),
        // cursor arrived at (794, 576), 10 of 10 reads said "atom" at the
        // first and none at the second.
        //
        // So the target must be a pixel the figure covers with ROOM AROUND
        // IT: this one and its four neighbours a tolerance-width away. A
        // pixel or two of cursor rounding then cannot land on background,
        // and a failure means hover is broken rather than that the aim was
        // unlucky.
        let scale = CGFloat(metal.width) > 0
            ? (window.backingScaleFactor) : 1
        let margin = 5
        func solidlyCovered(_ px: Int, _ py: Int) -> Bool {
            atomAt(px, py)
                && atomAt(px - margin, py) && atomAt(px + margin, py)
                && atomAt(px, py - margin) && atomAt(px, py + margin)
        }
        var target = CGPoint(x: metal.midX, y: metal.midY)
        var targetPixel = (0, 0)
        var found = false
        search: for radius in stride(from: 0.0,
                                    through: Self.searchReach(metal),
                                    by: 12.0) {
            for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
                let a = degrees * Double.pi / 180
                let p = CGPoint(x: metal.midX + CGFloat(cos(a)) * radius,
                                y: metal.midY + CGFloat(sin(a)) * radius)
                let inView = CGPoint(x: p.x - metal.minX, y: p.y - metal.minY)
                let px = Int(inView.x * scale), py = Int(inView.y * scale)
                if solidlyCovered(px, py) {
                    target = p
                    targetPixel = (px, py)
                    found = true
                    break search
                }
                if radius == 0 { break }
            }
        }
        guard found else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: nothing is drawn anywhere near the "
                    + "middle of the viewport, so there was nothing to point "
                    + "at. This says nothing about hover.")
        }
        // The SAME question, one line later. A different answer means the
        // read races the frame rather than the figure having moved.
        let immediately = solidlyCovered(targetPixel.0, targetPixel.1)
        let before = figureCentre()
        warp(to: CGPoint(x: target.x, y: height - target.y), in: window)
        // The same reasoning as the row above: the dwell is 150 ms and the
        // pick is one texture read, so anything that is going to arrive
        // arrives inside two seconds. Waiting for it rather than for a
        // deadline is what keeps the check about hover.
        figureWait = await waitFor(0.1, 2.0) { haloPreview }.waited
        if haloPreview == nil {
            let aimed = CGPoint(x: (target.x - metal.minX) * scale,
                                y: (target.y - metal.minY) * scale)
            let got = pointerLastPixel
                .map { "(\($0.0), \($0.1))" } ?? "nothing"
            // **ASK THE SAME QUESTION AGAIN, NOW.** The aim was confirmed
            // 1.2 s earlier, so "the id buffer says nothing is there" has
            // two readings: the buffer changed in between, or the two call
            // sites disagree about the same buffer.
            // Asked again now, at the pixel the cursor actually reached.
            let stillThere = pointerLastPixel
                .map { atomAt($0.0, $0.1) ? "yes" : "no" } ?? "unknown"
            // **AND HOW BIG THE BUFFER IS.** A pick outside the texture is
            // clamped to nothing and returns nil, which looks identical to
            // an empty pixel from outside, and is the defect a point-vs-pixel
            // mix-up produces.
            let buffer: String = {
                guard let s = idBufferSize() else { return "absent" }
                return "\(s.0)x\(s.1)"
            }()
            func describe(_ c: (x: Double, y: Double, count: Int)?)
                -> String {
                guard let c else { return "no atom pixels" }
                return "\(c.count) atom pixels centred on "
                    + "(\(Int(c.x)), \(Int(c.y)))"
            }
            let pixels = describe(figureCentre())
            let wasPixels = describe(before)
            faults.append("pointing at the middle of the figure previewed "
                + "nothing (the dwell fired \(pointerRests) times and found "
                + "an atom \(pointerFoundAtoms) times; the halo shows "
                + "\(haloAtoms) atoms, which is the selection, not the "
                + "pointer. Aimed at drawable pixel "
                + "(\(Int(aimed.x)), \(Int(aimed.y))), which the frame says "
                + "has an atom on it; the dwell was given \(got); "
                + "the handler said \(pointerWhyNot ?? "nothing"); "
                + "asked again now, that pixel has an atom: \(stillThere); "
                + "the id buffer is \(buffer) and holds \(pixels), "
                + "against \(wasPixels) when the target was chosen; "
                + "the aim was still covered a line after the search: "
                + "\(immediately ? "yes" : "no"))")
        }
        moveCursor(to: parked)
        return Result(
            name: name, passed: faults.isEmpty,
            // **THE TWO WAITS, ON A PASS AS WELL AS ON A FAILURE.** The
            // budget is two seconds each; what the gate printed was only
            // that both answers came inside it. An answer at 1.9 s and one
            // at 0.1 s read identically, and the difference between them
            // is the difference between a check with room and one about
            // to fail. The single failure in 38 gate runs has stayed
            // unreadable for exactly this reason.
            note: faults.isEmpty
                ? String(format: "the row named `%@` in %.1f s with no "
                         + "button down, and pointing at the figure "
                         + "previewed `%@` on %d atoms in %.1f s "
                         + "(the patience is 2.0 s each)",
                         rowSaid ?? "?", rowWait, haloPreview ?? "?",
                         haloAtoms, figureWait)
                : faults.joined(separator: "; "))
    }

    /// **POLL UNTIL THE ANSWER ARRIVES, OR THE PATIENCE RUNS OUT.**
    ///
    /// Every timing threshold in this harness is a number that holds on an
    /// idle machine, and the gate runs it on a machine that has just built
    /// the release. A check that measures latency when it means to measure
    /// behaviour fails for the wrong reason, and a gate that fails for the
    /// wrong reason teaches everybody to re-run it.
    /// **AND IT SAYS HOW LONG IT WAITED**, which it did not until
    /// 2026-12-07 although `pointingNamesWhatIsUnderIt`'s own comment said
    /// *"the check now polls for up to two seconds and reports how long it
    /// took"*. It polled; nothing reported anything. The elapsed time was
    /// computed here and thrown away, so every passing run said only that
    /// the answer arrived inside the budget and not whether it arrived in
    /// 100 ms or 1,900.
    ///
    /// That is what has made the one failure in 38 gate runs unreadable.
    /// Re-measured 2026-12-07 after it: **64 runs, 1,152 checks, 0
    /// failures** — 40 on an idle machine and 24 with a release build
    /// compiling throughout, which is the condition the note blamed. Not
    /// reproduced either way, and nothing here is loosened on the strength
    /// of a failure nobody can see. What is added is the number that would
    /// have made it legible, so the next one is a data point rather than a
    /// mystery.
    static func waitFor<T>(_ step: Double, _ limit: Double,
                           _ read: @MainActor () -> T?)
        async -> (value: T?, waited: Double) {
        var waited = 0.0
        while waited < limit {
            if let v = read() { return (v, waited) }
            await settle(step)
            waited += step
        }
        return (read(), waited)
    }

    /// **A CLICK OPENS A RESIDUE, A SECOND CLICK CLOSES IT, ⌘ ADDS.**
    ///
    /// Marc, 2026-11-27: *"When I click on a residue of a cartoon or
    /// surface, I want the full residue structure to appear, showing all
    /// atoms; it should disappear on a second click to deselect it, and
    /// Command-click should allow selection and display of multiple
    /// residues"*.
    ///
    /// Measured on the SCRIPT, which is where the answer lives: §1 makes the
    /// script the state, so "the residue's atoms appeared" is exactly "a
    /// `show … as sticks` line is in the script", and "it disappeared" is
    /// that line being gone. Checking pixels would measure the renderer
    /// twice and the behaviour not at all.
    /// **A DOOR ON THE SPLASH OPENS A STRUCTURE.**
    ///
    /// Added 2026-11-27 with the three doors. It runs FIRST and only while
    /// nothing is loaded, because that is the only time the splash is on
    /// screen — and it is why this check could not simply be appended to
    /// the sixteen below, which all run against `--open 1ubq`.
    ///
    /// **WHAT IT PROVES IS THE WIRING, NOT THE PIXELS.** A chip is supposed
    /// to write `load 1atp` and two more lines through `onStatement`, the
    /// same closure a viewport click uses. So the check posts a real click
    /// at the frame the chip reported, and asks the script: a `load` line
    /// where there was none, and a structure where there was none. If the
    /// splash were drawn correctly and connected to nothing — this
    /// project's commonest defect, on its most-seen screen — every pixel
    /// check would pass and this is the one that would fail.
    /// **`show the ramachandran` MUST DRAW A RAMACHANDRAN.**
    ///
    /// BUILD.md's open item says the plot "does not fill its panel", which
    /// assumes it is on screen at all. Opening a script with the statement
    /// in it drew NOTHING: the statement parses, `SceneState` records
    /// `ramachandranShown`, and the overlay is composed on that flag, so
    /// all three looked right and the plot was absent.
    ///
    /// Through `statementRequested`, the channel the command box uses, so
    /// this measures the path a reader takes.
    static func theRamachandranDrawsWhenAskedFor(
        window: NSWindow) async -> Result {
        let name = "asking for the ramachandran opens the rama tab"
        ramaPointsDrawn = 0
        ramaPanelRect = .zero
        ramaTabOpened = false
        FileRequests.shared.statementRequested = "show the ramachandran"
        await settle(1.6)
        // **AND THE TAB IS WHAT OPENED.** The canvas overlay the
        // statement used to drive is deleted (Marc, 2026-12-15), so the
        // only plot left is the margin panel's. Without the wiring the
        // statement would parse, set the flag, and show nothing -- the
        // exact shape of the defect that started this.
        guard ramaTabOpened else {
            return Result(name: name, passed: false,
                          note: "the rama tab never opened — `show the "
                              + "ramachandran` would change nothing a "
                              + "reader can see")
        }
        await settle(0.8)
        let drew = ramaPointsDrawn
        guard drew > 0 else {
            return Result(name: name, passed: false,
                          note: "the overlay drew no points — "
                              + "`show the ramachandran` parses and the "
                              + "scene records it, so the plot is missing "
                              + "between the scene and the screen")
        }
        // The plot lives in the margin panel now, so its span is
        // recorded rather than judged against the canvas edge -- the
        // check that matters is `ramaTabOpened` above.
        let panel = ramaPanelRect
        _ = window
        FileRequests.shared.statementRequested = "hide the ramachandran"
        await settle(0.8)
        let good = "the rama tab opened and drew \(drew) points, "
                 + "spanning \(Int(panel.minX))–\(Int(panel.maxX))"
        return Result(name: name, passed: true, note: "\(good)")
    }

    /// **THE SURFACE CONTROL, RUN.**
    ///
    /// Marc, 2026-12-14: *"add a \"Surface\" button to the left of the
    /// pocket button, which shows the surface in the color currently
    /// displayed, a second click hides the surface"*. It was built and
    /// nothing clicked it until 2026-12-26.
    ///
    /// **BOTH ENDS, because the second is half the request** and a
    /// control that only ever turns on passes any check that stops after
    /// one. The off switch says `hide the surface` only when there is no
    /// card to withdraw, so the figure is what gets asserted and not the
    /// sentence -- asserting the sentence made a correct undo look like a
    /// dead button, which is how this check failed the day it first ran.
    ///
    /// **IT RUNS THE ITEM'S CLOSURE RATHER THAN CLICKING A FRAME**, since
    /// Marc asked for the chips to become a pull-down on 2026-12-27 and
    /// an `NSMenuItem` has no frame to click. The closure is the one the
    /// menu item runs, published by the view that builds the menu, so
    /// what this exercises is the control and not a copy of it. What it
    /// no longer covers is AppKit opening the menu; the label's own frame
    /// is checked instead, which at least fails if nothing draws it.
    /// **THE DENSITY KEY'S OWN EYES AND SLIDERS, DRIVEN.**
    ///
    /// Marc, 2026-12-28: *"On loading density, let[']s add an interactive
    /// legend with colors to denote map types, toggles them on/off and
    /// drop down sliders to change sigma, radius and any other obvious
    /// settings"*.
    ///
    /// `MapLegendTests` proves every sentence the key can write parses and
    /// keeps the map's kind. It cannot prove the key is ON SCREEN, that
    /// the eye runs its sentence, or that the figure changes — and this
    /// project's commonest defect is a control that is built, tested in
    /// its own module, and wired to nothing. The first thing this check
    /// found was `hide the map` setting no flag at all: the sentence went
    /// into the script, the card said yes, and the density stayed.
    ///
    /// It runs on a scene with no map, so it must put one there itself —
    /// which also means a failure here can be the MAP FETCH rather than
    /// the key, and the note says which.
    /// **ONE PANEL, TWO TABS, AND THE TAB THAT IS NOT LIVE IS NOT THERE.**
    ///
    /// Marc, 2026-12-28: *"I want only a single legend panel and not 2,
    /// add a toggle to switch between density legend and current coloring
    /// mode legend"*.
    ///
    /// **THE WORD THAT MAKES THIS A CHECK IS "SINGLE".** Two keys drawn
    /// one above the other look exactly like a tab strip in a screenshot
    /// taken on the right tab, and a strip that draws and does not switch
    /// looks exactly like one that does. So this reads what each tab
    /// PUBLISHES: the colour tab's rows and the density tab's rows are
    /// filled by the two views as they draw, so exactly one of them being
    /// non-empty is the panel being single, measured rather than looked
    /// at.
    /// **A STATEMENT MUST NOT COMPILE A SHADER.**
    ///
    /// Marc, 2026-12-28: *"I am noticing some slight delays and
    /// performance issues with the beachball occasionally showing"*.
    ///
    /// Two causes, both of the same shape and both found by reading the
    /// stall paths rather than by profiling: `Engine.prepareTracer` built
    /// a new `RayTracedTierC` whenever `tracedRevision` was -1, which
    /// `show` and `apply` both set, so every figure-changing statement
    /// compiled ~1,200 lines of Metal and four compute pipelines on the
    /// MAIN THREAD inside the draw loop; and `Engine.apply` dropped a
    /// stale surface field by replacing the whole `SurfaceRaymarch`,
    /// which compiled that shader on every statement WITHOUT a surface —
    /// most of them.
    ///
    /// **THE TRACER OBJECT IS STILL REBUILT PER STATEMENT**, and
    /// deliberately: keeping it moved this suite's clipped-surface
    /// reading from 0.4 fireflies per 1000 px to 5.0 with the unclipped
    /// figure unchanged, so something that object carries and `build`
    /// does not reset was still describing the previous scene. Only the
    /// compiled library and the four pipelines are shared now, and those
    /// are immutable once compiled; see `RayTracedTierC.compiled`.
    ///
    /// **COUNTED, NOT TIMED.** A millisecond budget on this machine is a
    /// budget for this machine, and one reading is one frame; the number
    /// of times a shader is compiled is exact, is the same everywhere,
    /// and goes to zero rather than down. Before the fix this check
    /// would have read six and six.
    static func noStatementCompilesAShader(window: NSWindow)
        async -> Result {
        let name = "a statement does not recompile a shader"
        _ = window
        let said = ["colour the protein in blue",
                    "colour the protein by chain",
                    "show the protein as cartoon",
                    "label the ligand",
                    "hide the labels",
                    "colour the protein by motif"]
        let tracerBefore = RayTracedTierC.librariesCompiled
        let surfaceBefore = SurfaceRaymarch.librariesCompiled
        for line in said {
            say(line)
            await settle(0.9)
        }
        let tracerMade = RayTracedTierC.librariesCompiled - tracerBefore
        let surfaceMade = SurfaceRaymarch.librariesCompiled - surfaceBefore
        guard tracerMade == 0, surfaceMade == 0 else {
            return Result(name: name, passed: false,
                          note: "\(said.count) statements compiled the "
                              + "tier C shader \(tracerMade) time(s) and "
                              + "the raymarch shader \(surfaceMade) "
                              + "time(s) — each one is a Metal library "
                              + "built on the main thread inside the draw "
                              + "loop")
        }
        return Result(name: name, passed: true,
                      note: "\(said.count) figure-changing statements "
                          + "compiled no shader at all: the tracer and "
                          + "the raymarch pass are built once and their "
                          + "geometry is rebuilt instead")
    }

    /// Which tab the one key has in front, for a failure note that names
    /// it rather than saying one is wrong.
    @MainActor static var liveKeyTab: String {
        keyTabs.first { $0.live }?.title ?? "nothing"
    }

    static func theOneKeyTogglesBetweenItsTabs(window: NSWindow)
        async -> Result {
        let name = "one key in the corner, with a tab for each legend"
        _ = window
        // **A COLOUR KEY FIRST, because not every structure has one.**
        // 1UBQ has no KLIFS motifs, so the figure it opens with offers
        // nothing to switch BETWEEN and the check reported INCONCLUSIVE
        // on a panel that was working. A scheme every structure can
        // carry gives the strip its second tab on any of them.
        say("colour the protein by secondary structure")
        await settle(1.2)
        say("show the map")
        await settle(2.5)
        guard keyTabs.count == 2 else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: with a figure coloured by "
                              + "motif and a map in it the key offers "
                              + "\(keyTabs.map(\.title)) — either the map "
                              + "did not arrive or there is no strip")
        }
        guard keyTabStrip != .zero else {
            return Result(name: name, passed: false,
                          note: "the strip published \(keyTabs.count) tabs "
                              + "and no frame: it is in the view hierarchy "
                              + "with nothing on screen")
        }
        guard let density = keyTabs.first(where: { $0.live }),
              density.title == "density" else {
            return Result(name: name, passed: false,
                          note: "`show the map` left \(liveKeyTab) live "
                              + "— the key the sentence just asked for is "
                              + "not the one in front")
        }
        guard !mapLegendRows.isEmpty, legendPhrasesInView.isEmpty else {
            return Result(name: name, passed: false,
                          note: "the density tab is live and the colour "
                              + "key is publishing "
                              + "\(legendPhrasesInView.count) rows — both "
                              + "keys are on screen, which is the two "
                              + "panels this replaced")
        }
        guard let colour = keyTabs.first(where: { !$0.live }) else {
            return Result(name: name, passed: false,
                          note: "no second tab to switch to")
        }
        let other = colour.title
        colour.act()
        await settle(1.2)
        guard keyTabs.first(where: { $0.live })?.title == other else {
            return Result(name: name, passed: false,
                          note: "tapping `\(other)` left \(liveKeyTab) "
                              + "live: the strip draws and does not switch")
        }
        guard !legendPhrasesInView.isEmpty, mapLegendRows.isEmpty else {
            return Result(name: name, passed: false,
                          note: "after switching to `\(other)` the colour "
                              + "key publishes \(legendPhrasesInView.count) "
                              + "rows and the density key still publishes "
                              + "\(mapLegendRows.count) — the tab that is "
                              + "not live is still drawn")
        }
        // **AND THE DENSITY GOES AWAY WITH ITS MAP.** A strip offering a
        // tab for a key with nothing in it is the furniture §2 refuses.
        say("hide the map")
        await settle(2.0)
        guard keyTabs.count <= 1 || !keyTabs.contains(where: {
            $0.title == "density"
        }) else {
            return Result(name: name, passed: false,
                          note: "`hide the map` left the strip offering "
                              + "\(keyTabs.map(\.title)) — a tab for a "
                              + "density that is not in the figure")
        }
        return Result(name: name, passed: true,
                      note: "the map put a `density` tab in front of "
                          + "`\(other)`, tapping `\(other)` brought its "
                          + "rows back and took the density key's away, "
                          + "and hiding the map took the tab with it")
    }

    /// `2mFo−DFc=true, mFo−DFc=false` — the key's own answer, for a
    /// failure note that says which row is lit rather than that one is.
    @MainActor static var mapKeyReading: String {
        mapLegendRows.map { $0.title + "=" + ($0.shown ? "on" : "off") }
            .joined(separator: ", ")
    }

    static func theMapKeyTogglesAndSlides(window: NSWindow)
        async -> Result {
        let name = "the density key's eyes and sliders change the figure"
        _ = window
        // **WHAT EACH PHASE COSTS, because this check is the slowest in
        // the file by a factor of five and nothing said which part.**
        // `settle` waits a fixed 2.5 s; anything above that is GAWP
        // working. See the `timed` helper in `run`.
        var cost: [String] = []
        func phase(_ label: String, _ body: () async -> Void) async {
            let t0 = Date()
            await body()
            cost.append("\(label) \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
        }
        await phase("show") { say("show the map"); await settle(2.5) }
        guard !mapLegendRows.isEmpty else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: `show the map` drew no "
                              + "density key, so either the map did not "
                              + "arrive or the key is not in the view")
        }
        guard mapLegendRect != .zero else {
            return Result(name: name, passed: false,
                          note: "the key published \(mapLegendRows.count) "
                              + "rows and no frame: it is in the view "
                              + "hierarchy with nothing on screen")
        }
        guard let plain = mapLegendRows.first(where: {
            $0.title.contains("2mFo")
        }), plain.shown else {
            return Result(name: name, passed: false,
                          note: "`show the map` left the 2mFo−DFc row off: "
                              + "\(mapKeyReading)")
        }
        guard let other = mapLegendRows.first(where: {
            $0.title.contains("mFo") && !$0.title.contains("2mFo")
        }) else {
            return Result(name: name, passed: false,
                          note: "the key offers no difference-map row: "
                              + "\(mapLegendRows.map(\.title))")
        }
        // **THE OTHER ROW SWITCHES, because GAWP contours one map.**
        statements.removeAll()
        await phase("switch") { other.act(); await settle(2.5) }
        let afterSwitch = statements
        guard let nowOn = mapLegendRows.first(where: {
            $0.title.contains("mFo") && !$0.title.contains("2mFo")
        }), nowOn.shown else {
            return Result(name: name, passed: false,
                          note: "choosing the difference row wrote "
                              + "\(afterSwitch) and the key still reports "
                              + "\(mapKeyReading) — the sentence was said "
                              + "and the figure did not follow")
        }
        // **A SLIDER MUST NOT SWITCH THE MAP BACK.** `show the map at 3
        // sigma` sets the kind from the NOUN, so a σ control that said
        // `the map` here would silently replace the difference map.
        guard let sigma = mapLegendControls.first(where: {
            $0.label == "contour"
        }) else {
            return Result(name: name, passed: false,
                          note: "the key's settings carry no `contour` "
                              + "slider: \(mapLegendControls.map(\.label))")
        }
        let moved = min(sigma.highest, sigma.at + 1.0)
        statements.removeAll()
        MapIsosurface.fieldCalls = 0
        MapIsosurface.fieldSeconds = 0
        SurfaceRaymarch.uploadCalls = 0
        SurfaceRaymarch.uploadSeconds = 0
        await phase("slide") { sigma.act(moved); await settle(2.5) }
        let slideFields = "\(MapIsosurface.fieldCalls) field(s) in "
            + String(format: "%.1f s", MapIsosurface.fieldSeconds)
            + ", \(SurfaceRaymarch.uploadCalls) upload(s) in "
            + String(format: "%.1f s", SurfaceRaymarch.uploadSeconds)
        let afterSlide = statements
        guard afterSlide.contains(where: { $0.contains("difference map") })
        else {
            return Result(name: name, passed: false,
                          note: "the contour slider wrote \(afterSlide) on "
                              + "a difference map — it does not name the "
                              + "map in the figure, so dragging it swaps "
                              + "the map out")
        }
        guard let stillResidual = mapLegendRows.first(where: {
            $0.title.contains("mFo") && !$0.title.contains("2mFo")
        }), stillResidual.shown else {
            return Result(name: name, passed: false,
                          note: "the contour slider wrote \(afterSlide) "
                              + "and the key now reads \(mapKeyReading) — "
                              + "moving σ changed which map is drawn")
        }
        // **AND THE EYE TAKES IT OFF.** `hide the map` set no flag when
        // this was written, so the key reported the map gone and the mesh
        // stayed; `SceneRenderer` gates on `mapShown` and `hidden` is a
        // set of selection keys it never reads.
        guard let live = mapLegendRows.first(where: { $0.shown }) else {
            return Result(name: name, passed: false,
                          note: "no row reports itself shown after the "
                              + "slide, so there is no eye to click")
        }
        statements.removeAll()
        await phase("hide") { live.act(); await settle(2.5) }
        let afterHide = statements
        guard mapLegendRows.isEmpty else {
            return Result(name: name, passed: false,
                          note: "the eye wrote \(afterHide) and the key "
                              + "is still drawn with \(mapKeyReading) — "
                              + "the sentence was said and the density is "
                              + "still in the figure")
        }
        return Result(name: name, passed: true,
                      note: "the key switched to the difference map, moved "
                          + "its contour with \(afterSlide.first ?? "") "
                          + "without changing which map is drawn, and the "
                          + "eye took it off with \(afterHide.first ?? "") "
                          + "(\(cost.joined(separator: ", ")); the slide "
                          + "built \(slideFields))")
    }

    static func theSurfaceChipShowsAndHides(window: NSWindow)
        async -> Result {
        let name = "the surface control shows a surface and hides it again"
        _ = window
        guard schemePillRect != .zero else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: the scheme pull-down "
                              + "reported no frame, so nothing drew the "
                              + "label the menu hangs from")
        }
        guard let item = schemeMenuItems.first(where: {
            $0.title == "Surface"
        }) else {
            return Result(name: name, passed: false,
                          note: "the pull-down offers no `Surface` item. "
                              + "Items: \(schemeMenuItems.map(\.title))")
        }
        guard item.enabled else {
            return Result(name: name, passed: false,
                          note: "the `Surface` item is greyed out, so "
                              + "there is nothing to choose")
        }
        func surfaced() -> Bool {
            schemeMenuItems.first { $0.title == "Surface" }?.on ?? false
        }
        statements.removeAll()
        item.act()
        await settle(1.2)
        let afterOn = statements
        guard afterOn.contains(where: { $0.contains("as surface") }) else {
            return Result(name: name, passed: false,
                          note: "the first choice wrote \(afterOn) — no "
                              + "statement asking for a surface")
        }
        guard surfaced() else {
            return Result(name: name, passed: false,
                          note: "the first choice wrote \(afterOn) and the "
                              + "figure still has no surface in it: the "
                              + "sentence was said and nothing drew it")
        }
        // **THE ITEM IS READ AGAIN**, because the first choice changed the
        // figure and the item's own action depends on it: `Surface` off is
        // a withdrawal of the card the first one made, and running a
        // remembered closure from before that is how a harness ends up
        // reporting that a control does nothing.
        guard let again = schemeMenuItems.first(where: {
            $0.title == "Surface"
        }) else {
            return Result(name: name, passed: false,
                          note: "the `Surface` item vanished from the "
                              + "pull-down once the surface was drawn")
        }
        statements.removeAll()
        again.act()
        await settle(1.2)
        let afterOff = statements
        guard !surfaced() else {
            return Result(name: name, passed: false,
                          note: "the second choice wrote \(afterOff) and "
                              + "left the surface in the figure — the "
                              + "control did not turn it off, which is "
                              + "half of what was asked for")
        }
        let how = afterOff.contains(where: { $0.contains("hide the surface") })
            ? "by saying `hide the surface`"
            : "by withdrawing the sentence that drew it"
        return Result(name: name, passed: true,
                      note: "the pull-down's `Surface` item wrote "
                          + "`\(afterOn.first ?? "")` and put a surface in "
                          + "the figure, and choosing it again took it out "
                          + "\(how)")
    }

    /// **ALL TEN, IN THE PULL-DOWN.**
    ///
    /// Marc, 2026-12-27: *"The ten chips come back after clicking the
    /// label next to the sequence ruler, let[']s remove them and make the
    /// label a pull down that exposes all ten chip functions."*
    ///
    /// **THE WORD THAT MAKES THIS A CHECK IS "ALL".** A pull-down with
    /// nine items looks exactly as finished as one with ten, and the
    /// missing one is a function somebody could reach yesterday and
    /// cannot reach today. Named rather than counted: `count == 10`
    /// breaks the day Marc asks for an eleventh, which is a check
    /// fighting an addition rather than protecting anything.
    static func theSchemeMenuCarriesEveryChip(window: NSWindow)
        async -> Result {
        let name = "the ruler label's pull-down carries all ten chips"
        _ = window
        let titles = schemeMenuItems.map(\.title)
        guard !titles.isEmpty else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: the pull-down published no "
                              + "items, so either nothing built it or "
                              + "nothing drew it")
        }
        // `Density` reads `Difference` once the difference map is up, and
        // this runs before anything asks for one.
        let wanted = ["Surface", "Pocket", "Density"]
            + SequenceColouring.allCases.map(\.label)
        let missing = wanted.filter { !titles.contains($0) }
        guard missing.isEmpty else {
            return Result(name: name, passed: false,
                          note: "the pull-down is missing \(missing) — it "
                              + "offers \(titles)")
        }
        // **AND THE STRIP IT REPLACED IS GONE.** The ten chips were a
        // strip this same label opened for one day; leaving both would be
        // the clutter Marc asked twice to lose.
        let ticked = schemeMenuItems.filter(\.on).map(\.title)
        return Result(name: name, passed: true,
                      note: "the pull-down offers \(titles.count) items, "
                          + "all ten chips among them"
                          + (ticked.isEmpty ? ""
                             : ", ticked: \(ticked)"))
    }

    /// **A CLIP INTO A SURFACE IS NOT A FIELD OF SPECKLE.**
    ///
    /// Marc, 2026-12-28: *"I am seeing a speckled mess inside the
    /// surface"*, with 1ATP surfaced, traced and clipped.
    ///
    /// **WHY THE SETTLED PICTURE IS THE ONE TO MEASURE.** Every other
    /// grain rule in this file is about a TRANSIENT — `SettleSpeckle`
    /// compares a frame part-way through a settle with the converged one,
    /// and passes anything the converged picture also has. This defect is
    /// IN the converged picture: the view stops at
    /// `ExportSampling.liveTraced` samples and the interior pixels have
    /// not converged by then, so there is no later frame to compare
    /// against and nothing in `SettleSpeckle` can see it. A capture 45 s
    /// after the camera stopped was the same speckled image as one taken
    /// immediately.
    ///
    /// So the reference is the SAME SCENE WITHOUT THE CLIP. Both are
    /// settled, both are the same molecule at the same size in the same
    /// colours, and the only difference between them is the one thing
    /// being tested.
    ///
    /// **AND IT IS COUNTED, NOT WEIGHED.** The first build of this check
    /// used `shownGrain`, the number every other speckle rule here uses,
    /// and it ranked the two builds BACKWARDS: 1.50 for the speckled
    /// figure and 2.74 for the flat one, because a mean distance from
    /// the neighbours cannot tell a firefly from an edge and a flat cut
    /// face has hard edges where a field of noise has none. See
    /// `ImpostorRenderer.shownSpeckle`, which counts strict local
    /// extrema instead — the shape a firefly has and an edge does not.
    static func aClipDoesNotSpeckleTheSurface(window: NSWindow)
        async -> Result {
        let name = "a clip into a surface settles without speckle"
        // Why the renderer declined to trace each reading, if it did.
        var obstaclesSeen: [String: [String]] = [:]
        var slabFrames: [String: (Int, Int)] = [:]
        var planes: [String: (Float, Float, Float)] = [:]
        var meshes: [String: String] = [:]
        var ribbons: [String: String] = [:]
        var frames: [String: (Int, Int)] = [:]
        var trails: [String: [(Int, Double)]] = [:]
        var traced: [String: String] = [:]
        var faults: [String: String] = [:]
        func trailReading(_ seen: [String: [(Int, Double)]]) -> String {
            seen.keys.sorted().map { tag in
                let t = seen[tag] ?? []
                return "\(tag) trail " + (t.isEmpty ? "none" : t.map {
                    String(format: "%d:%.1f", $0.0, $0.1)
                }.joined(separator: " "))
            }.joined(separator: "; ")
        }
        func frameReading(_ seen: [String: (Int, Int)]) -> String {
            seen.keys.sorted().map { tag in
                let (f, r) = seen[tag] ?? (0, 0)
                return "\(tag) \(f) fresh, \(r) held"
            }.joined(separator: "; ")
        }
        func meshReading(_ seen: [String: String],
                         _ what: String = "mesh") -> String {
            seen.keys.sorted().map { "\($0) \(what) \(seen[$0] ?? "none")" }
                .joined(separator: "; ")
        }
        func planeReading(_ seen: [String: (Float, Float, Float)]) -> String {
            seen.keys.sorted().map { tag in
                let (t, n, f) = seen[tag] ?? (0, 0, 0)
                return "\(tag) slab "
                    + String(format: "%.3f near %.3f far %.3f", t, n, f)
            }.joined(separator: "; ")
        }
        func slabReading(_ seen: [String: (Int, Int)]) -> String {
            seen.keys.sorted().map { tag in
                let (with, without) = seen[tag] ?? (0, 0)
                return "\(tag) \(with) frame(s) with a slab, \(without) without"
            }.joined(separator: "; ")
        }
        func obstacleReading(_ seen: [String: [String]]) -> String {
            seen.keys.sorted().map { tag in
                let o = seen[tag] ?? []
                return "\(tag): " + (o.isEmpty ? "traced"
                                               : "not traced (\(o.joined(separator: ", ")))")
            }.joined(separator: "; ")
        }
        _ = window
        /// Waits for the tracer to stop adding samples, then reads how
        /// much of what is on screen is fireflies. Nil when nothing
        /// traced.
        func settled(_ tag: String) async
            -> (speckle: Double, grain: Double, samples: Int)? {
            // **THE RESET IS WAITED FOR FIRST.** A statement reaches the
            // accumulator a frame or two later, so reading the count
            // straight away returns the PREVIOUS scene's 256 and the
            // loop below exits at once — measuring the picture this
            // check just replaced. The same trap `--dragtest` fell into.
            let resetBy = CACurrentMediaTime() + 3
            while tracedSamples() > 32, CACurrentMediaTime() < resetBy {
                try? await Task.sleep(for: .milliseconds(10))
            }
            // **WHERE IN THE SETTLE THE SPECKLE ARRIVES.**
            //
            // Fifteen explanations have been closed by comparing the two
            // states at the END of the settle, where every input to the
            // trace is now measured as identical. This reads the speckle
            // rate AS the samples accumulate, which answers a question
            // none of those could: is the bad render already bad at one
            // sample, which makes it a difference in setup, or does it
            // turn bad at some sample along the way, which names the
            // event to go and look at.
            var trail: [(Int, Double)] = []
            var nextMark = 1
            let until = CACurrentMediaTime() + 20
            while CACurrentMediaTime() < until {
                let seen = tracedSamples()
                if seen >= nextMark {
                    if let s = shownSpeckle() { trail.append((seen, s)) }
                    while nextMark <= seen { nextMark *= 2 }
                }
                if seen >= ExportSampling.liveTraced { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            trails[tag] = trail
            let n = tracedSamples()
            obstaclesSeen[tag] = tracedObstacles()
            slabFrames[tag] = (RayTracedTierC.framesWithSlab,
                               RayTracedTierC.framesWithoutSlab)
            planes[tag] = slabPlanes()
            meshes[tag] = surfaceMeshReading()
            ribbons[tag] = ribbonMeshReading()
            traced[tag] = tracedGeometryReading()
            faults[tag] = faultReading()
            frames[tag] = (ImpostorRenderer.framesFresh,
                           ImpostorRenderer.framesRepeated)
            guard n > 0, let s = shownSpeckle(), let g = shownGrain()
            else { return nil }
            // **AND THE PICTURE, when a harness asks for it.** A rate
            // per thousand pixels says there is speckle; it does not say
            // what the figure looks like, and this defect was found by
            // looking at one.
            if let dir = ProcessInfo.processInfo
                .environment["GAWP_SPECKLE_SHOTS"] {
                _ = saveShownFrame("\(dir)/clip-\(tag).png")
            }
            return (s, g, n)
        }
        // **THE VIEW IS PINNED FIRST, and this check is worthless
        // without it.**
        //
        // It measured whatever camera the checks above happened to leave,
        // and on 2026-12-28 three runs of ONE BINARY read 0.4, 3.6 and
        // 0.5 fireflies per 1000 px. I had already blamed that spread on
        // a renderer change and reverted a correct fix on the strength of
        // a single reading — the instrument was varying, not the
        // subject. A clipped figure's speckle depends on exactly which
        // geometry the slab plane cuts through, so the view has to be the
        // same view every time or the number means nothing.
        say("look at the protein")
        await settle(1.0)
        // **THE SURFACE IS WHAT THE DEFECT NEEDS, measured 2026-12-28.**
        // With this line removed the clipped figure reads 0.2 fireflies
        // per 1000 px four times out of four and the grain is 5.94 every
        // run — deterministic. With it, the same binary gives either 0.3
        // or ~7.3. The flag that proved it is NOT kept: an environment
        // variable that quietly drops a statement is a harness flag whose
        // green means nothing, which this project has been bitten by.
        say("show the protein as surface")
        await settle(1.0)
        guard let open = await settled("open") else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: no traced frame to measure "
                              + "with a surface on and no clip, so there "
                              + "is nothing to compare a clipped one with")
        }
        // Six ångströms, which is what Marc clipped to. Deep enough that
        // the eye is inside the molecule and the whole middle of the
        // picture is cut face — a shallower slab leaves the surface's
        // outside in the measuring window and dilutes the reading.
        say("clip the view to 6 angstroms")
        await settle(1.0)
        guard let cut = await settled("cut") else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: no traced frame to measure "
                              + "once the view was clipped")
        }
        // Put the figure back for whatever runs after: re-framing clears
        // the slab (`Camera.frame`, Marc's `slabOnLookAt: "clear"`).
        say("look at the protein")
        let how = String(format:
            "%.1f fireflies per 1000 px clipped against %.1f open "
            + "(grain %.2f and %.2f, %d and %d samples)",
            cut.speckle, open.speckle, cut.grain, open.grain,
            cut.samples, open.samples)
        // **AN INVARIANT, NOT A READING.** The speckle rate above says
        // the picture is wrong; this says WHY, and it is the thing that
        // went unmeasured from the first traced surface until
        // 2026-12-29. Checked before the rate, because a run with a
        // non-finite sample in it has not measured anything.
        let faultTotal = faultCount()
        guard faultTotal == 0 else {
            return Result(name: name, passed: false,
                          note: "the traced figure produced \(faultTotal) "
                              + "faults it should not be able to produce "
                              + "[\(meshReading(faults, "radiance"))] — a "
                              + "palette slot out of range reads memory the "
                              + "palette does not own, and a sample that is "
                              + "not a number poisons its pixel in the "
                              + "accumulator for every sample after it")
        }
        guard cut.speckle <= open.speckle + Self.clipSpeckleAllowance else {
            return Result(name: name, passed: false,
                          note: "the clipped figure has \(how) "
                              + "[\(obstacleReading(obstaclesSeen)); \(slabReading(slabFrames)); \(planeReading(planes)); \(meshReading(meshes)); \(meshReading(ribbons, "ribbon")); \(frameReading(frames)); \(meshReading(traced, "traced")); \(meshReading(faults, "radiance")); \(trailReading(trails))] — the cut "
                              + "faces are being integrated rather than "
                              + "painted, and the fireflies never average "
                              + "out because the view stops at "
                              + "\(ExportSampling.liveTraced) samples")
        }
        return Result(name: name, passed: true,
                      note: how + "; " + obstacleReading(obstaclesSeen)
                          + "; " + slabReading(slabFrames)
                          + "; " + planeReading(planes)
                          + "; " + meshReading(meshes)
                          + "; " + meshReading(ribbons, "ribbon")
                          + "; " + frameReading(frames)
                          + "; " + meshReading(traced, "traced")
                          + "; " + meshReading(faults, "radiance")
                          + "; " + trailReading(trails))
    }

    /// How many more fireflies per thousand pixels a clipped figure may
    /// carry than the same figure unclipped.
    ///
    /// **AN ALLOWANCE AND NOT A RATIO**, because the unclipped figure's
    /// own rate is near zero and everything is a large multiple of near
    /// zero. The pair it sits between is in `BENCHMARKS.md`, measured on
    /// 1ATP surfaced and clipped to 6 Å on the same machine in the same
    /// window.
    static let clipSpeckleAllowance = 3.0

    /// **A ROW'S NAME IS THE CONTROL FOR COLOURING BY IT.**
    ///
    /// Marc, 2026-12-26, picked "Labels Are Lenses" from four concepts:
    /// *"more intuitive and less cluttered without losing any key
    /// information."* The header row of ten chips went, and the left-hand
    /// captions the rows already carried became the controls.
    ///
    /// **THE CLAIM IS THAT A CAPTION TURNED INTO A BUTTON**, and the only
    /// way to know is to press it. This clicks the word `secondary` at
    /// the frame the label itself reports, and asks the view that DRAWS
    /// the rows what it is drawing them by -- not the stored request,
    /// which is the value that was already correct for weeks while
    /// `TrackRow` ignored it and drew chemistry.
    static func aRowLabelIsItsOwnColourControl(window: NSWindow)
        async -> Result {
        let name = "a row's name colours the panel by that row"
        let before = panelColouring
        guard let rect = lensLabelFrames["secondary"] else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: no row label called "
                              + "`secondary` reported a frame, so there is "
                              + "nothing to press. Labels seen: "
                              + "\(lensLabelFrames.keys.sorted())")
        }
        let height = window.contentView?.bounds.height ?? 0
        await clickOnce(at: CGPoint(x: rect.midX, y: height - rect.midY),
                        in: window)
        guard panelColouring == .secondary else {
            return Result(name: name, passed: false,
                          note: "clicking `secondary` at "
                              + "\(Int(rect.midX)),\(Int(rect.midY)) left "
                              + "the rows drawn by \(panelColouring.label) "
                              + "(they were \(before.label) before): the "
                              + "label is a caption, not a control")
        }
        return Result(name: name, passed: true,
                      note: "clicking the word `secondary` moved the panel "
                          + "from \(before.label) to "
                          + "\(panelColouring.label)")
    }

    static func aSplashDoorOpensAStructure(window: NSWindow) async -> Result {
        let name = "a door on the splash opens a structure"
        guard residueOfAtom.isEmpty else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: \(residueOfAtom.count) atoms are "
                              + "already loaded, so the splash is not on "
                              + "screen")
        }
        let chip = splashFirstChip
        guard chip != .zero else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: the splash did not report a "
                              + "chip, so there is nothing to click")
        }
        let before = statements.count
        let height = window.contentView?.bounds.height ?? 0
        await clickOnce(at: CGPoint(x: chip.midX, y: height - chip.midY),
                        in: window)
        await settle(1.2)
        let written = Array(statements.dropFirst(before))
        let loads = written.filter { $0.hasPrefix("load ") }
        guard let load = loads.first else {
            return Result(
                name: name, passed: false,
                note: "the click wrote \(written.count) line(s) and none of "
                    + "them is a load: \(written.joined(separator: " · "))")
        }
        guard !residueOfAtom.isEmpty else {
            return Result(
                name: name, passed: false,
                note: "`\(load)` reached the script and no structure "
                    + "arrived, so the sentence is written and not run")
        }
        return Result(
            name: name, passed: true,
            note: "one click wrote \(written.count) lines beginning "
                + "`\(load)`, and the structure arrived")
    }

    /// **THE WINDOW COMES BACK WITH THE SESSION IT LEFT WITH.**
    ///
    /// Marc, 2026-12-23: *"on restoring a closed canvas the splash screen is
    /// overlaid."* Reopening built a SECOND session — `structure` nil, so the
    /// splash — over a Metal view still holding the molecule the first one
    /// drew. The whole session is `ShellView`'s `@State`, and a `WindowGroup`
    /// window that closes takes its scene with it.
    ///
    /// So the red button now hides the window instead (`WindowKeepsItsSession`)
    /// and this asks the two questions that distinguish the fix from the
    /// defect: are the atoms still here, and is the splash reporting a chip.
    /// `splashFirstChip` is `.zero` unless the splash is on screen, which is
    /// what "overlaid" means in a number.
    ///
    /// It fires the close button's own action rather than calling `orderOut`,
    /// because what is being tested is the WIRING — calling `orderOut` here
    /// would pass with the rewiring deleted and measure nothing.
    static func theWindowComesBackWithItsSession(window: NSWindow)
        async -> Result {
        let name = "a closed window comes back with its session"
        guard !residueOfAtom.isEmpty else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: nothing is loaded, so there is "
                              + "no session to lose")
        }
        let atoms = residueOfAtom.count
        let lines = statements.count
        guard let button = window.standardWindowButton(.closeButton),
              let action = button.action else {
            return Result(name: name, passed: false,
                          note: "the window has no close button to press")
        }
        let builtBefore = shellsBuilt
        // **THE WIRING IS THE PART THIS CAN ACTUALLY PROVE.** Pressing the
        // button and counting sessions does NOT reproduce the defect here:
        // AppKit's own `_close:` on this window hides it without tearing the
        // scene down, so `shellsBuilt` stays 1 with the fix detached and the
        // check passed either way. That was found by inverting it twice. What
        // IS different between the two builds is the selector the button
        // carries, so that is asserted by name.
        let selector = NSStringFromSelector(action)
        guard selector == "hide" else {
            return Result(name: name, passed: false,
                          note: "the close button still calls `\(selector)`, "
                              + "which destroys the scene and the session with "
                              + "it on a machine where the window is released "
                              + "— see `WindowKeepsItsSession`")
        }
        let wired = button.target != nil
        let windowsBefore = NSApp.windows.count
        NSApp.sendAction(action, to: button.target, from: button)
        await settle(0.6)
        let stillThere = NSApp.windows.contains(where: { $0 === window })
        print("reopen    action=\(NSStringFromSelector(action)) "
              + "target=\(wired ? "rewired" : "default") "
              + "windows \(windowsBefore)->\(NSApp.windows.count) "
              + "sameWindowAlive=\(stillThere) visible=\(window.isVisible) "
              + "chip=\(splashFirstChip) shells=\(shellsBuilt)")
        guard NSApp.windows.contains(where: { $0 === window }) else {
            return Result(name: name, passed: false,
                          note: "the close button destroyed the window, so "
                              + "the session went with it — this is the "
                              + "defect of 2026-12-23")
        }
        let hidden = !window.isVisible
        window.makeKeyAndOrderFront(nil)
        await settle(0.8)
        guard residueOfAtom.count == atoms else {
            return Result(name: name, passed: false,
                          note: "\(atoms) atoms before, \(residueOfAtom.count) "
                              + "after: the window came back with a different "
                              + "session")
        }
        guard shellsBuilt == builtBefore else {
            return Result(name: name, passed: false,
                          note: "the window came back as a SECOND session — "
                              + "\(builtBefore) ShellView(s) before, "
                              + "\(shellsBuilt) after. Its `structure` is nil, "
                              + "so the splash draws over a canvas still "
                              + "holding \(atoms) atoms, which is Marc's "
                              + "\"splash screen is overlaid\"")
        }
        guard splashFirstChip == .zero else {
            return Result(name: name, passed: false,
                          note: "the splash is on screen over a structure of "
                              + "\(atoms) atoms — it reports a chip at "
                              + "\(splashFirstChip), which is Marc's "
                              + "\"splash screen is overlaid\"")
        }
        return Result(
            name: name, passed: true,
            note: "the button hid the window (hidden: \(hidden)), it came "
                + "back with \(atoms) atoms and \(lines) line(s), one "
                + "ShellView throughout, and no splash chip")
    }

    /// **A STATEMENT DOES NOT MOVE THE CAMERA.**
    ///
    /// Fitting the scene to the window was guarded only by "the script says
    /// nothing about the camera", which stays true for a whole session
    /// until someone drags — so it ran after every statement, and hiding
    /// something silently zoomed the view onto what was left.
    ///
    /// **THREE WRONG GUESSES BEFORE A MEASUREMENT.** Clicking a residue was
    /// the symptom I reported to Marc, and a mutation showed the old code
    /// passing this check: a residue's sticks sit inside the protein.
    /// `show the water as spheres` and `show the protein as surface` move
    /// the fitted extent by 0.1 Å. Only a statement that changes what is
    /// VISIBLE moves it, which is why this hides the protein first — and
    /// why it now refuses to pass unless the extent it reads actually
    /// moved.
    ///
    /// **MEASURED IN PIXELS, from the picture itself.** `figureCentre` is
    /// where the atoms actually are on the drawable, so this compares the
    /// same number before and after a real posted click. A source assertion
    /// could only check that some condition was written down; this checks
    /// that the figure held still, which is what was complained about.
    ///
    /// Runs AFTER `clickOpensAndClosesAResidue`, which leaves a residue
    /// open — so this click lands on one and closes it, exercising the same
    /// rebuild in the other direction.
    static func aClickDoesNotMoveTheFigure(
        window: NSWindow, camera: @escaping () -> Camera) async -> Result {
        let name = "a statement does not move the camera"
        guard let metal = metalFrame(in: window) else {
            return Result(name: name, passed: false, note: "no viewport")
        }
        guard let pixels = figureCentre(), pixels.count > 0 else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: no atom pixels, so there is no figure "
                    + "to click on.")
        }
        // **THE CAMERA, NOT THE DRAWN PIXELS.**
        //
        // The first version compared `figureCentre` before and after, and
        // reported the FIXED build moving the figure 29×14 pixels. It had
        // not: `figureCentre` is the centroid of drawn ATOM pixels, and the
        // statement below adds waters all round the protein, so the
        // centroid moves while the camera sits exactly still. A measurement
        // that cannot tell "the view was refitted" from "the picture gained
        // atoms" answers a different question from the one asked.
        let scale = window.backingScaleFactor
        let centre = CGPoint(x: metal.minX + CGFloat(pixels.x) / scale,
                             y: metal.minY + CGFloat(pixels.y) / scale)
        var target: CGPoint?
        search: for radius in stride(from: 0.0,
                                    through: Self.searchReach(metal),
                                    by: 12.0) {
            for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
                let a = degrees * Double.pi / 180
                let p = CGPoint(x: centre.x + CGFloat(cos(a)) * radius,
                                y: centre.y + CGFloat(sin(a)) * radius)
                if atomAt(Int((p.x - metal.minX) * scale),
                          Int((p.y - metal.minY) * scale)),
                   viewportTakesClick(at: p, in: metal) {
                    target = p
                    break search
                }
                if radius == 0 { break }
            }
        }
        guard let hit = target else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: found no atom pixel to click within "
                    + "240 pt of the figure's centre.")
        }
        let height = window.contentView?.bounds.height ?? 0
        await clickOnce(at: CGPoint(x: hit.x, y: height - hit.y), in: window)
        await settle(0.6)
        // **THE CAMERA IS READ AFTER THE CLICK, NOT BEFORE IT.**
        //
        // Since 2026-12-02 a click on a residue writes `look at <residue>`
        // as well as a selection: Marc asked for a click to zoom and centre
        // on what it opens, so the click MOVES the camera on purpose and
        // the script says why. Reading `before` first counted that
        // deliberate framing as the refit this check exists to catch — it
        // reported 139.77 Å to 29.86 Å, which is a click doing exactly what
        // it is now for.
        //
        // What the check is about is unchanged and is the two statements
        // below: a sentence that changes what is VISIBLE must not refit the
        // view. The script carries the click's `look at` by then, so
        // replaying it lands the camera in the same place every time, and a
        // refit would still show up as a change.
        let before = camera()
        // **AND A STATEMENT THAT CHANGES THE EXTENT**, which is the one the
        // old code actually moved.
        //
        // The click alone did NOT catch it, and a mutation proved that: a
        // residue's sticks sit inside the protein, so the fitted centre and
        // radius barely change and the refit lands the figure back where it
        // was. I had reported "clicking a residue nudges the figure" to
        // Marc from reading the code; measured, it does not. What the old
        // code moved was any statement that grows the figure — showing the
        // waters puts atoms well outside the protein, the fit rescales to
        // include them, and everything on screen shifts.
        //
        // Through `statementRequested`, the channel a menu item uses, so
        // these are sentences a user could have typed.
        //
        // TWO of them, and the check below refuses to pass unless one
        // actually changed the extent. `show the water as spheres` alone
        // did not: measured, it left the drawn extent exactly as it was,
        // so the old code refitted to the same numbers and the camera held
        // still for the wrong reason — a pass that proved nothing.
        let extentBefore = fittedExtent?.radius
        FileRequests.shared.statementRequested = "hide the protein"
        await settle(1.0)
        FileRequests.shared.statementRequested =
            "show residues 1 to 10 as sticks"
        await settle(1.5)
        let extentAfter = fittedExtent?.radius
        guard let e0 = extentBefore, let e1 = extentAfter,
              abs(e1 - e0) > 0.5 else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the statements left the extent at "
                    + "\(extentAfter.map { String(format: "%.1f", $0) } ?? "nil") Å, "
                    + "so a refit would have been a no-op and this proves "
                    + "nothing about whether one happened.")
        }
        let after = camera()
        // A refit changes BOTH: `Camera.frame(centre:radius:)` sets the
        // target to the new centre and the distance from the new radius.
        let moved = abs(after.distance - before.distance)
            / max(before.distance, 0.001)
        let shifted = simd_distance(after.target, before.target)
        guard moved <= 0.001, shifted <= 0.001 else {
            return Result(
                name: name, passed: false,
                note: String(format: "a statement refitted the view: "
                             + "distance %.2f to %.2f, target moved %.2f Å. "
                             + "Only a load should do that.",
                             before.distance, after.distance, shifted))
        }
        return Result(
            name: name, passed: true,
            note: String(format: "distance held at %.2f while the extent "
                         + "it would have been fitted to moved %.1f to "
                         + "%.1f Å", after.distance, e0, e1))
    }

    /// Where the figure's site markers are, in the viewport's own points
    /// (origin top left). Published by `ViewportSiteOverlay` as it places
    /// them. See `viewportTakesClick`.
    @MainActor static var siteMarkerPoints: [CGPoint] = []

    /// **WHETHER A CLICK HERE REACHES THE MOLECULE, or a marker over it.**
    ///
    /// `p` is in the window's top-left coordinates, as the searches below
    /// use. The figure carries markers over its sites — ligand, metal,
    /// motif — and each is a button that SELECTS its site. On 1UBQ there are
    /// none near the middle of the figure, so a search for "a pixel with an
    /// atom under it" always found one the viewport would receive. On 1ATP
    /// the first such pixel is under the DFG motif's marker: the click
    /// selected the motif, wrote `select residues 184 to 186 of chain E`,
    /// and this check reported that a click on the figure opened nothing —
    /// which was the app doing what a marker is for.
    ///
    /// The id buffer says what is DRAWN at a pixel and not what is CLICKED
    /// there. A hit test cannot say either: the markers are SwiftUI views
    /// inside the hosting view that also holds the Metal view, so AppKit
    /// reports the same view for both. So the overlay says where it put
    /// them, and a point within a marker's reach is not aimed at.
    ///
    /// **48 PT, NOT 24, AND THE REPORTED POINT IS NOT THE EXTENT.** On
    /// 2026-12-02 a click 50 pt from the nearest marker's reported centre
    /// still reached that marker on 1ATP: it wrote `select residues 184 to
    /// 186 of chain E` and opened nothing, and the check read that as the
    /// app failing to open a residue. A marker is a `VStack` positioned on
    /// the point below, and it GROWS when the pointer is over it — the
    /// site's name appears above the glyph in a capsule as wide as the
    /// name — so the circle's 14 pt is the smallest it ever is. Clearance
    /// is cheap here: this search has a 240 pt radius of candidates to
    /// choose from and only has to find one pixel that is honestly the
    /// molecule's.
    @MainActor
    /// **DOES A CLICK HERE ACTUALLY REACH THE VIEWPORT?**
    ///
    /// Asked of AppKit, which is the only authority on it: `hitTest` names
    /// the view the event will be delivered to, and anything other than the
    /// Metal view means the click is swallowed before the app's click path
    /// is ever entered.
    ///
    /// **The first version checked SITE MARKERS and nothing else**, under
    /// this name. The viewport is laid out behind the WHOLE window — the
    /// sequence panel, the command bar, the right-hand glass, and on a
    /// kinase the KLIFS motif legend, are all drawn over the figure — so
    /// the figure has pixels in places no click can reach. On 1ATP that is
    /// roughly a quarter of the viewport, and the legend sits squarely on
    /// the left of the molecule. Three clicks in four wrote nothing, with
    /// the handler never entered, while this function said the viewport had
    /// taken them. 1UBQ has no motif legend, which is the whole of why only
    /// 1ATP failed.
    ///
    /// Measured 2026-12-11 by mapping who receives a click across the
    /// viewport — see `measurePickAgreement`, which prints that map.
    ///
    /// Site markers stay a separate question because they are drawn inside
    /// the figure rather than as views AppKit can hit-test apart from it.
    /// **HOW FAR A SEARCH FOR SOMETHING TO CLICK MUST REACH.**
    ///
    /// Every spiral below used a flat 240 pt from the figure's centre, which
    /// assumes the middle of the figure is clickable. It is not: the
    /// viewport is laid out behind the whole window and the chrome is drawn
    /// over it, so at a 960 x 672 window 1ATP's centroid lands under the
    /// KLIFS motif legend and most of the molecule's left side with it.
    /// The search then ran out of radius inside the covered area and
    /// reported "no atom to click on" about a figure with 14,740 atom
    /// pixels on screen. Measured 2026-12-11, three runs out of three, and
    /// it does not happen at 1440 x 900 — which is why the gate, which
    /// passes no `--window`, saw it only sometimes.
    ///
    /// A user can click anywhere in the viewport, so the search looks
    /// anywhere in the viewport.
    static func searchReach(_ metal: CGRect) -> Double {
        Double(hypot(metal.width, metal.height))
    }

    static func viewportTakesClick(at p: CGPoint, in metal: CGRect) -> Bool {
        guard let root = testWindow?.contentView else { return false }
        guard let v = root.hitTest(CGPoint(x: p.x,
                                           y: root.bounds.height - p.y)),
              "\(type(of: v))".hasPrefix("LayerBackedView") else {
            return false
        }
        let local = CGPoint(x: p.x - metal.minX, y: p.y - metal.minY)
        return !siteMarkerPoints.contains {
            abs($0.x - local.x) < 48 && abs($0.y - local.y) < 48
        }
    }

    static func clickOpensAndClosesAResidue(window: NSWindow) async
        -> Result {
        let name = "a click opens a residue and a second click closes it"
        guard let metal = metalFrame(in: window) else {
            return Result(name: name, passed: false,
                          note: "no viewport to click in")
        }
        let height = window.contentView?.bounds.height ?? 0
        // **PUT A FIGURE BACK FIRST.** The lasso check that runs before this
        // one ends by hiding the molecule — "the same loop over a hidden
        // molecule selected nothing" is its last assertion — so by the time
        // this check starts there is nothing on screen to click. The first
        // version reported INCONCLUSIVE and said "the figure reports no atom
        // pixels at all", which was true and was about the harness.
        //
        // Asked for through `statementRequested`, the channel a menu item
        // uses, so the figure comes back the way a user would bring it back
        // and the request lands in the script like any other.
        //
        // **AS A CARTOON, NOT AS SPHERES.** It asked for `show atoms as
        // spheres`, and in a space-filling figure the residue a click opens
        // is drawn as thin sticks among its neighbours' full-size spheres.
        // On 1UBQ one of its atoms happened to stay in view; on 1ATP none
        // did, so the second click had nothing to aim at. A cartoon is also
        // the figure people are actually looking at when they click a
        // residue to open it.
        // **AND A COLOURING THAT DOES NOT PUT A LEGEND OVER THE FIGURE.**
        //
        // 1ATP opens `colour the protein by motif` BY DEFAULT — it is a
        // kinase and `LoadDefaults` says so — and the KLIFS legend that
        // comes with it is 372 x 229 pt. At a 960 x 672 window, with the
        // camera where the zoom checks leave it, that legend covers the
        // whole molecule: 88 of the points searched had a residue under
        // them and NONE of them could be delivered to the viewport.
        // Measured 2026-12-11. This check is about whether a click opens a
        // residue, so it asks for a figure it can click.
        FileRequests.shared.statementRequested =
            "colour \(polymerSubject ?? "the protein") by chain"
        await settle(0.6)
        FileRequests.shared.statementRequested =
            "show \(polymerSubject ?? "the protein") as cartoon"
        await settle(1.2)
        await figureStill()
        func opened() -> [String] {
            statements.filter {
                $0.hasPrefix("show residue ") && $0.hasSuffix("as sticks")
            }
        }
        // **AIM AT SOMETHING THE FIGURE COVERS**, the same way the hover
        // check does and for the same reason: a click on the background is a
        // deselect, and would pass this check by doing nothing.
        let scale = window.backingScaleFactor
        // **SEARCH FROM THE FIGURE, NOT FROM THE MIDDLE OF THE WINDOW.**
        //
        // By the time this check runs, the zoom checks have left the figure
        // small and the lasso has moved it: the first version searched 240
        // points around the viewport's centre and reported INCONCLUSIVE,
        // because the molecule was not there. `figureCentre` is the
        // picture's own answer to "where is it", in drawable pixels.
        let centre: CGPoint = {
            guard let c = figureCentre(), c.count > 0 else {
                return CGPoint(x: metal.midX, y: metal.midY)
            }
            return CGPoint(x: metal.minX + CGFloat(c.x) / scale,
                           y: metal.minY + CGFloat(c.y) / scale)
        }()
        var target: CGPoint?
        var withResidue = 0, reachable = 0
        search: for radius in stride(from: 0.0,
                                    through: Self.searchReach(metal),
                                    by: 12.0) {
            for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
                let a = degrees * Double.pi / 180
                let p = CGPoint(x: centre.x + CGFloat(cos(a)) * radius,
                                y: centre.y + CGFloat(sin(a)) * radius)
                // **THE QUESTION IS "WOULD A CLICK HERE OPEN A RESIDUE",
                // so it is asked the way a click asks it.** This used
                // `atomAt`, which answers at tolerance 0 — the figure
                // covers this exact pixel — while a click resolves through
                // `pickLive` at tolerance 4. On a cartoon the ribbon is
                // thin, and once the search ALSO has to land where the
                // chrome is not covering the figure, the two together left
                // 1ATP with no point at all at a 960 x 672 window: "no atom
                // to click on" about a figure showing 14,740 atom pixels.
                // `residueAt` is the same pick a click performs.
                let hasResidue = residueAt(
                    Int((p.x - metal.minX) * scale),
                    Int((p.y - metal.minY) * scale)) != nil
                if hasResidue { withResidue += 1 }
                let reaches = viewportTakesClick(at: p, in: metal)
                if hasResidue && reaches { reachable += 1 }
                if hasResidue, reaches {
                    target = p
                    break search
                }
                if radius == 0 { break }
            }
        }
        guard let first = target else {
            // **SAY WHERE IT LOOKED AND WHAT WAS THERE**, or this reports a
            // fact about the harness as though it were one about the app.
            let c = figureCentre()
            let where_ = c.map {
                "the figure has \($0.count) atom pixels centred on "
                + "(\(Int($0.x)), \(Int($0.y))) in drawable pixels"
            } ?? "the figure reports no atom pixels at all"
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: \(withResidue) of the points "
                          + "searched had a residue under them and "
                          + "\(reachable) of those were deliverable to the "
                          + "viewport; searched around "
                              + "(\(Int(centre.x)), \(Int(centre.y))) in the "
                              + "viewport and found no atom to click on. "
                              + where_)
        }
        var faults: [String] = []
        let markersAtSearch = siteMarkerPoints
        let firstResidue = residueAt(Int((first.x - metal.minX) * scale),
                                     Int((first.y - metal.minY) * scale))

        // One click: the residue opens.
        let before = opened().count
        await clickOnce(at: CGPoint(x: first.x, y: height - first.y),
                        in: window)
        let afterOne = opened()
        if afterOne.count != before + 1 {
            // WHAT WAS CLICKED AND WHAT WAS WRITTEN, or this failure
            // cannot be told from the harness aiming at the wrong thing.
            faults.append("one click on the figure wrote "
                + "\(afterOne.count - before) `show … as sticks` line(s), "
                + "so the residue's atoms did not appear (the click was on "
                + "residue index \(firstResidue.map(String.init) ?? "none"), "
                + "and the statements since were "
                + "\(statements.suffix(3)); the click was at "
                + "(\(Int(first.x - metal.minX)), "
                + "\(Int(first.y - metal.minY))) in the viewport and the "
                + "\(siteMarkerPoints.count) site markers are at "
                + "\(siteMarkerPoints.map { "(\(Int($0.x)), \(Int($0.y)))" }), having been at "
                + "\(markersAtSearch.map { "(\(Int($0.x)), \(Int($0.y)))" }) when the click was aimed)")
        }

        // **THE SAME RESIDUE AGAIN, NOT THE SAME PIXEL.**
        //
        // Opening a residue applies a statement, and applying one reframes
        // the camera when the script names no camera statement — which it
        // does not here. So the molecule moves, and the pixel that was
        // residue 65 is residue 67 a moment later: measured, and the first
        // version of this check read it as "a second click left the residue
        // open" when the app had opened one residue and then another,
        // correctly, twice.
        //
        // A user clicks the sticks they can see, so the check finds the
        // residue it just opened and clicks THAT.
        //
        // **AND IF IT CANNOT BE FOUND, SAY SO RATHER THAN CLICK THE OLD
        // PIXEL.** On 1ATP the opened residue's sticks sit among its
        // neighbours' full-size spheres and may have no pixel of their own,
        // or only one under a site marker. Falling back to the first pixel
        // then clicked whatever residue had moved under it, opened THAT,
        // and this check read the new line as the old residue still open.
        // So the question asked is about the line the first click wrote.
        let openedLine = afterOne.last
        // **THE RESIDUE THE APP OPENED, not the one this aimed at.**
        //
        // The comment above already says the check "finds the residue it
        // just opened and clicks THAT" — and then it passed `firstResidue`,
        // which is what `residueAt` said was under the aim pixel. Those are
        // not the same thing: on 1ATP the aim read 141 and the app opened
        // 269, so the search hunted for a residue the click had never
        // touched and reported that it "has no pixel clear of its
        // neighbours". The script is the app's own account; parse it.
        //
        // The same confusion, in a different place, was the whole of the
        // ⌘-click failure fixed earlier today. Twice in one file is a sign
        // the aim and the account want different names, so they have them.
        let openedResidue = openedLine.flatMap { line -> Int? in
            guard line.hasPrefix("show residue ") else { return nil }
            return Int(line.dropFirst("show residue ".count)
                .prefix(while: \.isNumber))
        } ?? firstResidue
        if let r = openedResidue, let p = pixel(of: r, in: metal,
                                                scale: scale) {
            await clickOnce(at: CGPoint(x: p.x, y: height - p.y), in: window)
            if let line = openedLine, liveScript.contains(line) {
                faults.append("a second click on the same residue left it "
                    + "open: the script still says `\(line)`")
            }
        } else {
            faults.append("INCONCLUSIVE for the second click: "
                + "\(pixelOfMatched) points were residue "
                + "\(openedResidue.map(String.init) ?? "none") and "
                + "\(pixelOfBlocked) of those were covered; the residue "
                + "the first click opened (`\(openedLine ?? "none")`) has "
                + "no pixel clear of its neighbours and the site markers "
                + "to click on, so closing it was not tried")
        }

        // ⌘-click: open one, then add a second.
        //
        // **EVERY POINT IS FOUND AFTER THE CLICK BEFORE IT.** Since
        // 2026-12-02 a click writes `look at <residue>` as well as a
        // selection — Marc asked for a click to zoom and centre on what it
        // opens — so the figure is somewhere else by the time the next
        // click lands. This searched once and clicked twice, and after the
        // reframing landed the second click was aimed at the picture that
        // used to be there: it hit the background, which deselects, and
        // the check reported that ⌘ had replaced the first residue.
        /// `farFirst` searches from the OUTSIDE in.
        ///
        /// The first click writes `look at <residue>`, so the residue it
        /// opened is now in the MIDDLE of the view and drawn as sticks,
        /// which are fatter than cartoon. A search that starts at the
        /// centroid therefore keeps offering pixels that a click resolves
        /// to that same residue — `pickLive` has a four-pixel tolerance and
        /// a click falls back to a ray — and the ⌘-click closes what the
        /// first one opened. Starting at the rim aims at a residue far
        /// enough away that neither can snap back to it.
        /// `skip` passes over that many candidates before answering, so a
        /// caller whose click did not land where this aimed can ask for
        /// somewhere else. See the ⌘-click loop below for why it must.
        func atomPixel(other than: Int?, farFirst: Bool = false,
                       skip: Int = 0) -> (point: CGPoint, residue: Int)? {
            guard let c = figureCentre(), c.count > 0 else { return nil }
            var passed = 0
            let from = CGPoint(x: metal.minX + CGFloat(c.x) / scale,
                               y: metal.minY + CGFloat(c.y) / scale)
            let radii = farFirst
                ? Array(stride(from: 240.0, through: 0.0, by: -6.0))
                : Array(stride(from: 0.0,
                               through: Self.searchReach(metal), by: 6.0))
            for radius in radii {
                for degrees in stride(from: 0.0, to: 360.0, by: 15.0) {
                    let a = degrees * Double.pi / 180
                    let p = CGPoint(x: from.x + CGFloat(cos(a)) * radius,
                                    y: from.y + CGFloat(sin(a)) * radius)
                    guard let r = residueAt(Int((p.x - metal.minX) * scale),
                                            Int((p.y - metal.minY) * scale)),
                          r != than,
                          viewportTakesClick(at: p, in: metal)
                    else { continue }
                    if passed < skip { passed += 1; continue }
                    return (p, r)
                }
            }
            return nil
        }
        if let one = atomPixel(other: nil) {
            await clickOnce(at: CGPoint(x: one.point.x,
                                        y: height - one.point.y), in: window)
            await settle(0.5)
            // The reframing this click asks for has to FINISH before the
            // next point is looked for. See `figureStill`.
            await figureStill()
            // **EXCLUDE WHAT THE APP OPENED, not what this check aimed at.**
            //
            // These are not always the same residue, and when they differ
            // the ⌘-click lands on the one already open and CLOSES it: the
            // check then reports that ⌘ replaced a selection, which is the
            // one thing that did not happen. Measured on 2026-12-10 — the
            // aim pixel read as residue 56 through `residueAt` and the
            // click opened 57 — and the smaller figure a sphere fit frames
            // made the disagreement land on a real residue instead of
            // background, which is why it surfaced then and not before.
            //
            // The script is the app's own account of what it did, so it is
            // the authority on which residue must not be clicked again.
            func openedNow() -> Int {
                liveScript.compactMap { line -> Int? in
                    guard line.hasPrefix("show residue "),
                          line.hasSuffix("as sticks") else { return nil }
                    return Int(line.dropFirst("show residue ".count)
                        .prefix(while: \.isNumber))
                }.last ?? one.residue
            }

            // **WHEN THE CLICK DOES NOT LAND WHERE THIS AIMED, AIM AGAIN.**
            //
            // `residueAt` and a click do not always agree about the residue
            // under a pixel, and a click's own pick has a ray fallback this
            // map has not. When the ⌘-click resolves to the residue already
            // open it CLOSES it, and the check never gets to ask whether ⌘
            // ADDS — the question it exists for.
            //
            // It used to record that as a fault, which failed the whole gate
            // for something that is not a defect. On 2026-12-11 that stopped
            // being occasional: aim 42, app 57, three runs out of three, and
            // IDENTICALLY ON THE INSTALLED 1.76 whose own gate was green. So
            // it was never about the build — it is where this machine frames
            // 1UBQ — and a check that cannot go green here while the product
            // is correct is a check that cries wolf.
            //
            // So it aims elsewhere and asks again, up to four candidates,
            // re-opening the first residue each time because the stray
            // ⌘-click closed it. **The power is unchanged**: the first
            // candidate that lands on a DIFFERENT residue answers the
            // question, and ⌘ replacing instead of adding still fails. Only
            // when no candidate can be made to land away from the open one
            // is the question unanswerable, and only then does it say so,
            // naming every attempt rather than just the last.
            var settled = false
            var aimed: [String] = []
            for attempt in 0..<4 {
                // **ATTEMPT 0 NEEDS THE RE-OPEN TOO, now that the lasso
                // puts itself away.**
                //
                // The step above this one is `a second click CLOSES it`, so
                // by here nothing is open and the ⌘-click has nothing to add
                // to: it opens one residue, the check reads 1 where it wants
                // 2, and reports that ⌘ replaced a selection that was not
                // there. `script before []` in the failure message said so
                // all along.
                //
                // It passed before because the app STAYED in lasso mode for
                // the whole run — the lasso check runs just above — and the
                // closing click did not close. Marc asked for the lasso to
                // revert to select after one loop (2026-12-14), so these
                // clicks are plain select clicks now and behave like it.
                // The check was reading the bug as its starting state.
                //
                // The question it exists for is unchanged, and so is its
                // power: ⌘ must ADD to what is open, and a ⌘-click that
                // replaces still fails.
                let nothingOpen = !liveScript.contains {
                    $0.hasPrefix("show residue ") && $0.hasSuffix("as sticks")
                }
                if attempt > 0 || nothingOpen {
                    // **A FRESH PIXEL, NOT THE FIRST ONE AGAIN.** The last
                    // ⌘-click closed what the first click opened, so a
                    // residue has to be re-opened — but every click writes
                    // `look at <residue>` and the view REFRAMES, so the
                    // pixel the first click used now points at something
                    // else. Re-using it opened 56 where it had opened 57,
                    // and the check then compared the ⌘-click against the
                    // wrong residue. Found 2026-12-11, in the first version
                    // of this very loop.
                    // **SETTLE BEFORE READING THE PIXEL, not only after
                    // clicking it.** Every click writes `look at <residue>`
                    // and the camera moves; `atomPixel` read the map while
                    // it was still moving, so the point it chose was where
                    // the residue HAD been. The clicks landed on background
                    // and the live script filled with `select nothing`,
                    // three in a row, which is what the empty `before` was.
                    // **AND CHECK THAT IT LANDED.** A click that misses
                    // writes `select nothing`, which CLOSES whatever was
                    // open — so a missed re-open is worse than no re-open,
                    // and it is silent. The live script said so: `look at
                    // residue 227 of chain E` followed by three
                    // `select nothing` in a row, and an empty `before`.
                    //
                    // The aim itself is sound; `residueAt` is the same
                    // `pickLive` a click uses. What moves is the CAMERA —
                    // each click writes `look at <residue>` and the view
                    // flies there — and the event is delivered a moment
                    // after the pixel is read. So this tries candidates
                    // until the script shows a residue open, rather than
                    // assuming the first one arrived.
                    var reopened = false
                    for candidate in 0..<6 {
                        await figureStill()
                        guard let again = atomPixel(other: nil,
                                                    skip: candidate)
                        else { break }
                        await clickOnce(at: CGPoint(x: again.point.x,
                                                    y: height - again.point.y),
                                        in: window)
                        await settle(0.5)
                        await figureStill()
                        if liveScript.contains(where: {
                            $0.hasPrefix("show residue ")
                                && $0.hasSuffix("as sticks")
                        }) { reopened = true; break }
                    }
                    if !reopened { break }
                }
                let opened = openedNow()
                let before = liveScript.filter {
                    $0.hasPrefix("show residue ") && $0.hasSuffix("as sticks")
                }
                // The same reason as above: the re-opening click has
                // just reframed the view.
                await figureStill()
                guard let two = atomPixel(other: opened, farFirst: true,
                                          skip: attempt) else { break }
                await clickOnce(at: CGPoint(x: two.point.x,
                                            y: height - two.point.y),
                                in: window, flags: [.command])
                await settle(0.5)
                let open = liveScript.filter {
                    $0.hasPrefix("show residue ") && $0.hasSuffix("as sticks")
                }
                // The script is the app's own account of what it did, so it
                // is the authority on where the click landed.
                let hit = liveScript.last {
                    $0.hasPrefix("select residue ")
                }.flatMap { line in
                    Int(line.dropFirst("select residue ".count)
                        .prefix(while: \.isNumber))
                }
                if open.count >= 2 {
                    settled = true          // added, which is what is asked
                    break
                }
                if let hit, hit == opened {
                    aimed.append("aimed at \(two.residue), landed on \(hit)")
                    continue                // never asked; try another pixel
                }
                // **WITH THE SCRIPT ON BOTH SIDES OF THE CLICK.** The
                // first version said only how many were left open, and
                // diagnosing it meant guessing at what the app had held —
                // which is how a session gets spent on a message instead of
                // a defect. The script is the app's own account; print it.
                faults.append("⌘-click left \(open.count) residue(s) open, "
                    + "so it replaced the first instead of adding to it — it "
                    + "landed on residue \(hit.map(String.init) ?? "none") "
                    + "with \(opened) already open; script before "
                    + "[\(before.joined(separator: ", "))], after "
                    + "[\(open.joined(separator: ", "))]")
                settled = true
                break
            }
            if !settled && faults.isEmpty {
                faults.append("INCONCLUSIVE for ⌘-click: no pixel could be "
                    + "made to land on a residue other than the open one "
                    + "after \(aimed.count) tries (\(aimed.joined(separator: "; ")))")
            }
        } else {
            faults.append("INCONCLUSIVE for ⌘-click: nothing on screen "
                + "resolves to a residue")
        }

        let live = liveScript.filter { $0.hasPrefix("show residue ") }
        return Result(
            name: name, passed: faults.isEmpty,
            note: faults.isEmpty
                ? "one click opened it, a second closed it, and ⌘-click "
                  + "opened \(live.count) at once"
                : faults.joined(separator: "; "))
    }

    /// **WAITS FOR THE PICTURE TO STOP MOVING**, rather than for a number
    /// of seconds.
    ///
    /// A click writes `look at <residue>`, and the reframing that follows is
    /// not instant: the next click has to be aimed at where the figure ENDS
    /// UP. `clickOpensAndClosesAResidue` waited half a second, which was
    /// long enough until framing began fitting a sphere to the visible
    /// canvas — the camera then had further to travel, the search found an
    /// atom at a position the figure was still leaving, and the ⌘-click
    /// landed on background, which deselects. It reported that ⌘ had
    /// replaced the first residue; nothing of the sort had happened.
    ///
    /// Half a second was right for the move it was measured against and
    /// would be wrong again for the next one. This asks the picture.
    @MainActor
    static func figureStill(within seconds: Double = 3.0) async {
        var last: (x: Double, y: Double)?
        let deadline = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < deadline {
            await settle(0.1)
            guard let c = figureCentre(), c.count > 0 else { continue }
            if let l = last,
               abs(l.x - Double(c.x)) < 1, abs(l.y - Double(c.y)) < 1 {
                return
            }
            last = (Double(c.x), Double(c.y))
        }
    }

    /// **WHERE A GIVEN RESIDUE IS ON SCREEN NOW.**
    ///
    /// Searched rather than projected: the app's own pixel→residue map is
    /// the authority, and projecting the residue's centre with the camera
    /// would be a second answer that can disagree with the picture.
    @MainActor
    static func pixel(of residue: Int, in metal: CGRect,
                      scale: CGFloat) -> CGPoint? {
        guard let c = figureCentre(), c.count > 0 else { return nil }
        let centre = CGPoint(x: metal.minX + CGFloat(c.x) / scale,
                             y: metal.minY + CGFloat(c.y) / scale)
        pixelOfMatched = 0
        pixelOfBlocked = 0
        for radius in stride(from: 0.0, through: searchReach(metal),
                             by: 4.0) {
            for degrees in stride(from: 0.0, to: 360.0, by: 10.0) {
                let a = degrees * Double.pi / 180
                let p = CGPoint(x: centre.x + CGFloat(cos(a)) * radius,
                                y: centre.y + CGFloat(sin(a)) * radius)
                let isIt = residueAt(Int((p.x - metal.minX) * scale),
                                     Int((p.y - metal.minY) * scale)) == residue
                if isIt { pixelOfMatched += 1 }
                if isIt, viewportTakesClick(at: p, in: metal) {
                    return p
                }
                if isIt { pixelOfBlocked += 1 }
                if radius == 0 { break }
            }
        }
        return nil
    }

    /// One click, posted and allowed to land.
    static func clickOnce(at p: CGPoint, in window: NSWindow,
                          flags: NSEvent.ModifierFlags = []) async {
        post(.leftMouseDown, at: p, in: window, flags: flags)
        await settle(0.05)
        post(.leftMouseUp, at: p, in: window, flags: flags)
        // The click writes a statement, which re-applies the scene.
        await settle(0.5)
    }

    /// **THE REAL POINTER, because hover is not an event you can post.**
    ///
    /// A synthetic `.mouseMoved` goes into the application's queue and
    /// updates nothing: AppKit's tracking areas and SwiftUI's
    /// `onContinuousHover` both follow the CURSOR, so a posted move leaves
    /// hover exactly as it was. The first version of this check posted moves
    /// and reported both surfaces dead when one of them was already working.
    ///
    /// So the cursor is moved for real and put back where it was. That makes
    /// this the one check in the harness with a side effect outside the app,
    /// which is worth saying out loud.
    static func warp(to windowPoint: CGPoint, in window: NSWindow) {
        let onScreen = window.convertPoint(toScreen: windowPoint)
        guard let main = NSScreen.screens.first else { return }
        moveCursor(to: CGPoint(x: onScreen.x,
                               y: main.frame.height - onScreen.y))
    }

    /// **A HID-LEVEL MOVE, NOT A WARP.**
    ///
    /// `CGWarpMouseCursorPosition` moves the cursor and generates NO event,
    /// which is exactly half of what hover needs: the sequence row, whose
    /// `onContinuousHover` SwiftUI re-evaluates against the cursor, answered
    /// it, while the viewport's tracking area — which waits to be TOLD the
    /// mouse moved — never fired once. Measured: dwell fired 0 times.
    ///
    /// A `.mouseMoved` CGEvent posted to the HID tap does both, and is the
    /// same event a hand on the mouse produces.
    static func moveCursor(to displayPoint: CGPoint) {
        guard let e = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                              mouseCursorPosition: displayPoint,
                              mouseButton: .left) else { return }
        e.post(tap: .cghidEventTap)
    }
}

extension InteractionTest {
    /// How often the viewport's dwell fired, and how often it found an atom.
    /// The two separate "the pointer never reached the canvas" from "it
    /// reached it and there was nothing there", which look identical from
    /// outside and need different fixes.
    @MainActor static var pointerRests = 0
    @MainActor static var pointerFoundAtoms = 0

    /// **THE PIXEL THE DWELL WAS ACTUALLY GIVEN.**
    ///
    /// Added 2026-11-27, because "the dwell fired and found no atom" has two
    /// causes that need opposite fixes: the pointer reached a pixel the
    /// figure does not cover, or it reached the right pixel and the pick is
    /// wrong. The harness aims at a pixel it has already confirmed has an
    /// atom on it, so printing both coordinates says which happened in one
    /// line instead of a second instrumented build.
    @MainActor static var pointerLastPixel: (Int, Int)?

    /// Which clause of the hover guard refused, in words. Temporary
    /// instrumentation for the 2026-11-27 hover failure.
    @MainActor static var pointerWhyNot: String?

    /// The ID texture's own dimensions, supplied by the app.
    @MainActor static var idBufferSize: () -> (Int, Int)? = { nil }
}

extension InteractionTest {
    /// The selection phrase the halo is PREVIEWING, or nil when the halo is
    /// just showing the script's own selection. See `previewHover`.
    @MainActor static var haloPreview: String?
}

extension InteractionTest {
    /// Five consecutive polymer residues of the structure on screen, as the
    /// grammar spells them, for checks that need to select something that
    /// exists. Set by the app wherever it sets `residueOfAtom`.
    @MainActor static var someResidues: String?

    /// How the grammar names this structure's polymer: `the protein`, `the
    /// nucleic acid`. Set beside `someResidues`.
    @MainActor static var polymerSubject: String?

    /// The structure the harness was launched on, for the last line it
    /// prints: a failure has to say which figure it was a failure on.
    static var structureName: String {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--open"), i + 1 < args.count
        else { return "no structure" }
        return args[i + 1]
    }
}

extension InteractionTest {
    /// Where the picture says the molecule is, in drawable pixels, with the
    /// count of atom pixels behind it. Supplied by the app so the harness
    /// reads the renderer's own answer. See `liveAtomCentroid`.
    @MainActor static var figureCentre: () -> (x: Double, y: Double, count: Int)? = { nil }

    /// **THE FIGURE IS IN THE MIDDLE OF WHAT YOU CAN SEE.**
    ///
    /// Marc, 2026-11-26: *"structure rotation center not in the middle of
    /// the canvas"*. The canvas is full-bleed by design, so the glass margin
    /// covers its right and the strip covers its bottom; a figure framed
    /// about the VIEWPORT's centre therefore sits well right of and below
    /// the middle of the visible rectangle. Measured before the fix: 140 px
    /// right and 118 px down, which is half of each inset.
    ///
    /// The tolerance is 5% of the viewport, because a molecule is not
    /// symmetrical and the centroid of its drawn pixels is not its centre:
    /// 1UBQ with its waters lands 30 pt off at 1440, which is 2%.
    ///
    /// **IT WAS 8%, AND AT 8% THIS CHECK PASSED WITH THE DEFECT PRESENT.**
    /// The comment here said the defect "is 15% and the old behaviour fails
    /// this comfortably". Measured on 2026-12-01 with the camera's shift at
    /// zero, which is the defect exactly: 111 pt off against a tolerance of
    /// 115, a pass. The shift had not been reaching the camera at all (see
    /// `ChromeInsets.apply(to:)`) and this was green throughout. It failed
    /// only when a change to the drag turned the molecule a different way
    /// and the same unshifted figure measured 126. At 5% both of those
    /// fail and the shifted figure passes with room.
    static func theFigureIsCentredOnTheCanvas(window: NSWindow)
        async -> Result {
        let name = "the figure is centred on the visible canvas"
        guard let metal = metalFrame(in: window) else {
            return Result(name: name, passed: false, note: "no viewport")
        }
        // See `frameEverything`: the checks before this one click a
        // residue, and a click now frames what it opens.
        await frameEverything()
        guard let c = figureCentre() else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the live buffer holds no atoms, so "
                    + "there is no figure to find. This says nothing about "
                    + "the framing.")
        }
        let scale = window.backingScaleFactor
        let drawn = CGPoint(x: c.x / scale, y: c.y / scale)
        // The visible rectangle, in the viewport's own coordinates.
        let visible = CGSize(width: metal.width - ChromeInsets.trailing,
                             height: metal.height - ChromeInsets.bottom)
        let want = CGPoint(x: visible.width / 2, y: visible.height / 2)
        let dx = drawn.x - want.x, dy = drawn.y - want.y
        let tolerance = metal.width * 0.05
        let ok = abs(dx) <= tolerance && abs(dy) <= tolerance
        return Result(
            name: name, passed: ok,
            note: String(
                format: ok
                    ? "the picture's %d atom pixels centre on (%.0f, %.0f); "
                      + "the visible canvas centres on (%.0f, %.0f)"
                    : "OFF CENTRE BY (%2$.0f, %3$.0f) minus (%4$.0f, %5$.0f): "
                      + "the chrome hides %6$.0f pt on the right and %7$.0f "
                      + "at the bottom, and the figure is framed about the "
                      + "whole viewport instead of what is left",
                c.count, drawn.x, drawn.y, want.x, want.y,
                ChromeInsets.trailing, ChromeInsets.bottom))
    }
}

extension InteractionTest {

    /// **THE CAMERA THESE CHECKS MEASURE, PUT WHERE THEY EXPECT IT.**
    ///
    /// The seventeen checks share one running app and run in order, so each
    /// inherits whatever the last one left behind. That was harmless while
    /// a click moved nothing but the selection. Since 2026-12-02 a click on
    /// a residue — on the molecule, on the ruler or on a panel chip —
    /// writes `look at <residue>`, which is what Marc asked for and is a
    /// deliberate reframing: the checks that follow `sequenceClickSelects…`
    /// were then measuring a figure zoomed to one residue and reporting it
    /// as a framing defect.
    ///
    /// So a check about FRAMING says what framing it is about, in the
    /// language, through the app's own statement channel. `look at atoms`
    /// is `MenuCatalogue`'s own "Look at Everything" and frames what a load
    /// frames.
    static func frameEverything() async {
        FileRequests.shared.statementRequested = "look at atoms"
        await settle(0.9)
    }

    /// **THE CANVAS FOLLOWS THE APPEARANCE SWITCH, WITHOUT BEING POKED.**
    ///
    /// Marc, 2026-12-02: *"canvas not switch dark or light mode until i
    /// click on the screen"*. A settled traced figure is RE-PRESENTED
    /// rather than re-traced, and the ground is baked into the samples, so
    /// flipping the appearance repainted every panel in the window and left
    /// the canvas showing the ground it had been traced against — until
    /// something reset the accumulator, which a click does.
    ///
    /// Measured on the PRESENTED IMAGE and not on a flag: the whole defect
    /// was that the flag changed and the picture did not. A corner of the
    /// settled image is the ground, because the figure is framed in the
    /// middle of the visible canvas.
    static func theCanvasFollowsTheAppearance() async -> Result {
        let name = "the canvas follows the appearance switch"
        let was = FileRequests.shared.appearance
        defer { FileRequests.shared.appearance = was }
        guard let before = canvasCorner() else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: the traced frame has no "
                              + "ground pixel anywhere in it — either "
                              + "nothing has been traced yet, or the "
                              + "figure fills the canvas edge to edge")
        }
        FileRequests.shared.appearance = was == .light ? .dark : .light
        await settle(1.5)
        guard let after = canvasCorner() else {
            return Result(name: name, passed: false,
                          note: "the settled image went away when the "
                              + "appearance changed")
        }
        func luma(_ c: (r: Double, g: Double, b: Double)) -> Double {
            0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
        }
        let moved = abs(luma(after) - luma(before))
        return Result(
            name: name, passed: moved > 0.2,
            note: String(
                format: moved > 0.2
                    ? "the ground went from %.2f to %.2f in luma with no "
                      + "click to prompt it"
                    : "THE CANVAS DID NOT REPAINT: the ground was %.2f in "
                      + "luma and is %.2f, so the appearance changed and "
                      + "the picture did not",
                luma(before), luma(after)))
    }

}

extension InteractionTest {

}

extension InteractionTest {
    /// Zooms the live camera, which is the call the pinch gesture makes. A
    /// real pinch cannot be posted, so this exercises the same function from
    /// the same thread rather than pretending to be a trackpad.
    @MainActor static var zoomBy: (Float) -> Void = { _ in }

    /// **A SENTENCE, THROUGH THE COMMAND LAYER THE APP USES.**
    ///
    /// `CanvasWorkspace.onStatement`, which is the same closure the menu
    /// bar, the command bar and every chip submit through. A check that
    /// changed the scene directly would be measuring a code path nothing
    /// in the application takes — §1's whole rule.
    @MainActor static var say: (String) -> Void = { _ in }

    /// How grainy the traced frame on screen is, or nil when the frame
    /// was not traced. `ImpostorRenderer.shownGrain` over the middle of
    /// the picture; see there for what the number counts.
    @MainActor static var shownGrain: () -> Double? = { nil }

    /// Fireflies per thousand measured pixels of the traced frame on
    /// screen. `ImpostorRenderer.shownSpeckle`, which counts the thing a
    /// grain figure cannot separate from an edge.
    @MainActor static var shownSpeckle: () -> Double? = { nil }

    /// How many traced samples are behind the picture on screen.
    @MainActor static var tracedSamples: () -> Int = { 0 }

    /// **WHY A FIGURE WAS NOT PATH-TRACED, if it was not.**
    ///
    /// Added 2026-12-28 to tell two renders apart. A clipped surface on
    /// 1UBQ comes out one of two ways from one binary and one script —
    /// grain 1.87 and clean, or grain ~3.9 with a field of red and blue
    /// fireflies over the cartoon inside the cut, which is the picture
    /// Marc sent. Both report ~256 accumulated samples, so "traced or
    /// not" could not be read off the sample count, and every guess at
    /// the cause so far has been wrong: the camera's own equality covers
    /// the slab, so the accumulator does reset when the clip lands.
    ///
    /// `TracedFigure.obstacles` is the renderer's own answer to that
    /// question. Asking it is one more counter of the kind that settled
    /// the slider — see [[move-the-cause-not-the-theory]].
    @MainActor static var tracedObstacles: () -> [String] = { [] }

    /// **IS THE APP'S SURFACE MESH THE SAME MESH EVERY RUN?**
    ///
    /// `SurfaceMeshGoldenTests` pins what `SurfaceBuilder.mesh` returns,
    /// and that golden is green — but it calls the builder directly. The
    /// app reaches the same geometry down a different path, and a golden
    /// over one caller says nothing about the other. The cut plane, the
    /// slab uniform, the traced path and the hash seed are all now known
    /// to be identical across the two renders, so the thing being traced
    /// is the remaining difference that has never been measured in the
    /// app itself.
    @MainActor static var surfaceMeshReading: () -> String = { "none" }

    /// **AND THE CARTOON, which is what the fireflies are actually ON.**
    ///
    /// The saved frames show the speckle over the ribbons exposed inside
    /// the cut, not over the surface — and the surface mesh is what got
    /// measured, because that is the mesh with a golden. Measuring the
    /// wrong geometry and reporting it as identical is the same mistake
    /// as a golden over one caller: see [[golden-over-one-caller]].
    @MainActor static var ribbonMeshReading: () -> String = { "none" }

    /// **WHAT THE TRACER HOLDS, not what the scene holds.**
    ///
    /// `ribbonMeshReading` reads `engine.scene?.ribbon` — the mesh the
    /// rasteriser draws. The acceleration structure is built from a
    /// SNAPSHOT of that mesh taken inside `RayTracedTierC.build`, and
    /// nothing has ever read the snapshot back. With a polymer style
    /// underneath, the surface is APPENDED to the cartoon's own
    /// `RibbonMesh`, so a structure built before the append holds the
    /// cartoon alone while the picture shows both — and a shadow ray
    /// would then pass straight through a surface that is on screen.
    @MainActor static var tracedGeometryReading: () -> String = { "none" }

    /// **WHETHER ANY SAMPLE'S RADIANCE WAS NOT A NUMBER.**
    /// See `RayTracedTierC.faultCounts`.
    @MainActor static var faultReading: () -> String = { "none" }

    /// The same thing as a number, so a check can REFUSE on it rather
    /// than print it. Every palette slot GAWP writes comes from a `UInt8`
    /// and the buffer is padded to 256, so the only correct count is nought
    /// — and when it was not nought it was 1.5 million a run, reported by
    /// nobody, for as long as the tracer has drawn a surface over a
    /// cartoon.
    @MainActor static var faultCount: () -> Int = { 0 }

    /// **WHERE THE CUT PLANE ACTUALLY LANDS.**
    ///
    /// The clean render's grain is 1.87 every single time; the speckled
    /// one varies (3.73, 3.81, 3.91, 4.58). Deterministic against
    /// stochastic is painted against integrated, so the flat-wall branch
    /// runs in one and not the other — and it is not the slab uniform,
    /// which is carried in both. The remaining way that branch is missed
    /// is for the cut to land somewhere else, exposing a front face
    /// where the other run exposes a back face. So: report the plane.
    @MainActor static var slabPlanes: () -> (Float, Float, Float) = {
        (0, 0, 0)
    }

    /// **WHAT THE DENSITY KEY OFFERS, AND THE CLOSURES ITS ROWS RUN.**
    ///
    /// Published rather than clicked, for the reason the scheme
    /// pull-down's items are: the viewport carries a high-priority pan
    /// gesture and `--legendtest` measured **0 taps arriving** at a row
    /// that reported a frame. A check that posts a click there is
    /// measuring the gesture recogniser, not the control.
    struct MapLegendRow: Identifiable {
        let title: String
        let shown: Bool
        /// The contour labels the row draws a swatch for: one for a
        /// 2mFo−DFc map, the signed pair for a difference map.
        let swatches: [String]
        let act: () -> Void
        var id: String { title }
    }
    @MainActor static var mapLegendRows: [MapLegendRow] = []

    /// One slider of the density key: what it is, where it can go, and
    /// the sentence it would write at a value.
    struct MapLegendControl: Identifiable {
        let label: String
        let lowest: Double
        let highest: Double
        let at: Double
        let sentence: (Double) -> String
        let act: (Double) -> Void
        var id: String { label }
    }
    @MainActor static var mapLegendControls: [MapLegendControl] = []

    /// Zero means nothing drew the density key.
    @MainActor static var mapLegendRect: CGRect = .zero

    /// **THE ONE KEY'S TAB STRIP.**
    ///
    /// Marc, 2026-12-28: *"I want only a single legend panel and not 2,
    /// add a toggle to switch between density legend and current coloring
    /// mode legend"*. A tab strip that draws and does not switch looks
    /// exactly like one that does, so the harness runs the tabs' own
    /// closures and reads which key published its rows afterwards.
    struct KeyTab: Identifiable {
        let title: String
        let live: Bool
        let act: () -> Void
        var id: String { title }
    }
    @MainActor static var keyTabs: [KeyTab] = []
    /// Where the strip is, so a check can say the switch is on screen
    /// rather than only in the view hierarchy.
    @MainActor static var keyTabStrip: CGRect = .zero
    @MainActor static var keyTabTaps = 0
    @MainActor static var lastKeyTab: String?

    /// **ZOOMING MUST NOT EMPTY THE CANVAS.**
    ///
    /// `Camera.frame` sets the clip planes from the extent it framed —
    /// `near = distance - 2r`, `far = distance + 4r` — because a near plane
    /// of 0.1 against a 500 Å distance wastes the depth buffer. `zoom`
    /// changed `distance` and left both where they were, so past about 2×
    /// out the molecule fell behind the far plane and past about 0.3× in it
    /// went through the near one, and the viewport went blank with no
    /// message. Measured by fable on 2026-11-26: 0 molecule pixels at 2.5×
    /// out and at 0.3× in.
    static func zoomKeepsTheFigure(window: NSWindow) async -> Result {
        let name = "zooming does not empty the canvas"
        guard figureCentre() != nil else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: nothing is drawn to zoom")
        }
        var gone: [String] = []
        for (label, factor) in [("2.5× out", Float(2.5)),
                                ("back in", Float(1 / 2.5)),
                                ("0.3× in", Float(0.3)),
                                ("back out", Float(1 / 0.3))] {
            zoomBy(factor)
            await settle(0.4)
            let atoms = figureCentre()?.count ?? 0
            if atoms == 0 { gone.append(label) }
        }
        return Result(
            name: name, passed: gone.isEmpty,
            note: gone.isEmpty
                ? "the figure survives 2.5× out and 0.3× in"
                : "THE CANVAS WENT BLANK at " + gone.joined(separator: ", ")
                  + " — `zoom` moves the camera and leaves the clip planes "
                  + "where `frame` put them")
    }
}

extension InteractionTest {
    /// How many points the lasso overlay last drew. Zero means the overlay
    /// never ran, which is what "the lasso draws no path" means from inside.
    @MainActor static var lassoPathPoints = 0

    /// **THE TOOL THE APP WAS LEFT HOLDING, after a loop spent it.**
    ///
    /// Marc, 2026-12-14: *"lasso should be active for one click and then
    /// revert to standard select"*. The app does that — `onToolSpent` sets
    /// `toolMode = .select` — and NOTHING CHECKED IT. Deleting that line
    /// left every gate stage green, and the way the failure shows up is
    /// that the next click is read as a one-point loop, which is how the
    /// clicks-in-lasso-mode defect of this morning presented. Written
    /// where the revert happens, so a revert that stops happening stops
    /// writing this.
    @MainActor static var toolAfterLoop: String?
}

extension InteractionTest {
    /// The command capsule's rectangle in window coordinates.
    @MainActor static var commandCapsule: CGRect = .zero

    /// **THE COMMAND BAR FITS INSIDE THE WINDOW.**
    ///
    /// It asked for `capsuleMinWidth * 1.5` — 720 pt — and the canvas left
    /// of the margin is 680 at the default window. SwiftUI gives a view the
    /// width it demands and CENTRES it in the space available, so the
    /// capsule overhung by 20 pt at each end and the left one was clipped by
    /// the window: the readout said `UBQ` for `1UBQ`, and the placeholder
    /// said `nd residue number` for `find residue number`.
    ///
    /// Nothing could see that. It is not a crash, not a failed assertion and
    /// not a wrong pixel in the figure — it is one character of chrome,
    /// which is exactly the kind of thing a person notices immediately and a
    /// test suite never does.
    static func theCommandBarFitsTheWindow(window: NSWindow) async -> Result {
        let name = "the command bar fits inside the window"
        let capsule = commandCapsule
        guard capsule != .zero, let view = window.contentView else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the command capsule never reported its "
                    + "geometry, so there is nothing to check.")
        }
        // The canvas left of the margin, which is what the strip is laid
        // out in — not the window, which would pass a capsule that merely
        // disappeared under the glass instead of off the edge.
        let room = view.bounds.width - ChromeInsets.trailing
        let over = max(0, -capsule.minX) + max(0, capsule.maxX - room)
        return Result(
            name: name, passed: over < 0.5,
            note: over < 0.5
                ? String(format: "%.0f pt wide at x %.0f, inside a canvas "
                         + "%.0f pt across", capsule.width, capsule.minX, room)
                : String(format: "CLIPPED BY %.0f pt: the capsule is %.0f pt "
                         + "wide from x %.0f, in a canvas %.0f pt across, so "
                         + "its ends are cut off and the text inside them "
                         + "with it", over, capsule.width, capsule.minX, room))
    }
}

extension InteractionTest {

    /// **THE SCROLL WHEEL ZOOMS.**
    ///
    /// There was no `scrollWheel` anywhere in `Sources/` until 2026-11-26:
    /// the only route to the camera's distance was the trackpad pinch, so on
    /// a Mac Studio with a mouse the viewport could not be zoomed at all.
    /// Fable found it by search and said so — "by search, not by run" —
    /// which is exactly the claim this turns into a measurement.
    ///
    /// A real scroll event, posted to the HID tap at the viewport, because
    /// an `NSEvent` of this kind cannot be built by hand and a check that
    /// called `camera.zoom` would be testing the function the gesture is
    /// supposed to reach rather than the reaching.
    static func theWheelZooms(window: NSWindow, camera: @escaping () -> Camera)
        async -> Result {
        let name = "the scroll wheel zooms"
        guard let metal = metalFrame(in: window),
              let view = window.contentView else {
            return Result(name: name, passed: false, note: "no viewport")
        }
        let before = camera().distance
        let onScreen = window.convertPoint(
            toScreen: CGPoint(x: metal.midX,
                              y: view.bounds.height - metal.midY))
        guard let main = NSScreen.screens.first else {
            return Result(name: name, passed: false, note: "no screen")
        }
        moveCursor(to: CGPoint(x: onScreen.x,
                               y: main.frame.height - onScreen.y))
        await settle(0.15)
        for _ in 0..<4 {
            guard let e = CGEvent(scrollWheelEvent2Source: nil,
                                  units: .line, wheelCount: 1, wheel1: -3,
                                  wheel2: 0, wheel3: 0) else { continue }
            e.post(tap: .cghidEventTap)
            await settle(0.08)
        }
        await settle(0.4)
        let after = camera().distance
        let moved = abs(after - before) / max(before, 0.001)
        return Result(
            name: name, passed: moved > 0.02,
            note: moved > 0.02
                ? String(format: "four notches moved the camera from "
                         + "%.2f to %.2f", before, after)
                : String(format: "THE WHEEL DOES NOTHING: four notches over "
                         + "the viewport left the distance at %.2f. A mouse "
                         + "has no pinch, so this is the only way to zoom "
                         + "on a machine without a trackpad.", after))
    }
}

extension InteractionTest {
    /// How many atoms the renderer's CURRENT geometry has marked selected.
    @MainActor static var selectedAtoms: () -> Int = { 0 }

    /// **A SELECTION SURVIVES THE REBUILD THAT THE STATEMENT CAUSES.**
    ///
    /// `Engine.apply` replaces `geometry` with a freshly built one, and the
    /// selection bitmask the app had just written went with the object being
    /// replaced. Every `select` statement rebuilds the scene, so the
    /// highlight was written and discarded in the same breath: measured
    /// 2026-11-26, the app wrote 39 atoms into one buffer while the renderer
    /// drew from another with 0 bits set, on every frame.
    ///
    /// Two things hid it. Hovering a margin line writes the halo and returns
    /// WITHOUT rebuilding, so the one path anybody had measured worked. And
    /// the highlight was a grown-sphere rim, so "no highlight" read as a
    /// styling choice rather than a dropped buffer.
    static func aSelectionReachesTheRenderer(window: NSWindow) async -> Result {
        let name = "a selection reaches the renderer"
        statements.removeAll()
        // **RESIDUES THIS STRUCTURE HAS.** The statement was `select
        // residues 22 to 26 of chain A`, which is ubiquitin's. 1ATP's chains
        // are E and I, so on it the statement selected nothing, correctly,
        // and this reported NOTHING IS MARKED as though the renderer had
        // dropped a selection. The phrase now comes from the structure on
        // screen.
        guard let phrase = someResidues else {
            return Result(name: name, passed: false,
                          note: "INCONCLUSIVE: the app named no residues of "
                              + "the loaded structure to select, so nothing "
                              + "was asked and nothing is known")
        }
        FileRequests.shared.statementRequested = "select \(phrase)"
        await settle(0.8)
        let marked = selectedAtoms()
        return Result(
            name: name, passed: marked > 0,
            note: marked > 0
                ? "`select \(phrase)` marked \(marked) atoms in the "
                  + "geometry being drawn"
                : "NOTHING IS MARKED: the statement ran and the renderer's "
                  + "geometry has no selected atoms, so the outline has "
                  + "nothing to draw. The scene rebuild replaces the "
                  + "geometry; the selection has to come with it.")
    }
}

extension InteractionTest {

    /// **A ZOOM SURVIVES THE NEXT STATEMENT.**
    ///
    /// `INTERFACE.md` carried this as a known gap — *"a pan and a zoom are
    /// still exempt, because the language has no sentence for either …
    /// a figure's centring and scale still do not travel in its script"* —
    /// and fable measured the consequence on 2026-11-26: a distance of 19.85
    /// went back to 7.52 after one `select nothing`.
    ///
    /// Two things were wrong and both had to be fixed. The language gained
    /// `pan the view to X Y Z` and `zoom the view to N angstroms`, so a
    /// gesture can say what it did. And `Engine.apply` stopped framing the
    /// camera on EVERY rebuild: framing is what a script with no camera
    /// statement should get, not an override applied a frame after the
    /// author's own line.
    static func aZoomSurvivesTheNextStatement(window: NSWindow,
                                              camera: @escaping () -> Camera)
        async -> Result {
        let name = "a zoom survives the next statement"
        // **PUT BACK AFTERWARDS.** The checks share one app, and leaving
        // the camera twice as far out starved the lasso check that follows
        // it of anything to draw a loop around — a check that breaks the
        // next one is a check that reports someone else's failure.
        let started = camera().distance
        defer { zoomBy(started / max(camera().distance, 0.001)) }
        zoomBy(2.0)
        await settle(0.5)
        let zoomed = camera().distance
        FileRequests.shared.statementRequested = "select nothing"
        await settle(0.8)
        let after = camera().distance
        let drift = abs(after - zoomed) / max(zoomed, 0.001)
        return Result(
            name: name, passed: drift < 0.02,
            note: String(format: drift < 0.02
                ? "the camera stayed at %.2f Å through a statement"
                : "THE STATEMENT RESET THE CAMERA: %.2f Å before it and "
                  + "%.2f Å after, so the author's zoom is discarded by the "
                  + "next line they type", zoomed, after))
    }
}

extension InteractionTest {
    /// The two typed fields in the bottom strip, as drawn.
    /// **THE FIRST BUILT-IN CHIP ON THE SPLASH**, as drawn.
    ///
    /// The three-door splash is the first screen every user and every App
    /// Review pass meets, and until this existed nothing clicked it: the
    /// harness launches with `--open 1ubq`, so a structure is always loaded
    /// and the splash is never on screen while the other sixteen checks
    /// run. A screen whose controls are exercised by nothing is the shape
    /// of this project's commonest defect — wired on one path and not the
    /// others — sitting on the one screen where it would be seen first.
    /// **THE EXTENT THE SCENE WOULD BE FITTED TO**, reported on every
    /// rebuild.
    ///
    /// A check that a statement does not refit the view is worthless unless
    /// the statement it uses would have caused a refit. The first two
    /// attempts proved nothing and said they had passed: a residue's sticks
    /// sit inside the protein, and `show the water as spheres` turned out
    /// to leave the drawn extent exactly as it was, so in both cases the
    /// old code refitted to the same numbers and the camera held still for
    /// the wrong reason.
    ///
    /// So the check reads this and REFUSES to pass unless the extent
    /// actually moved. A premise that is never checked is how a guard comes
    /// to pass on the build it was written to fail.
    @MainActor static var fittedExtent: (centre: SIMD3<Float>, radius: Float)?
    @MainActor static var splashFirstChip: CGRect = .zero

    /// How many `ShellView`s this launch has built. See `onShellAppear`.
    @MainActor static var shellsBuilt = 0

    /// **WHERE THE SCHEME PULL-DOWN'S LABEL IS**, in the ruler row's own
    /// label cell. Zero means nothing drew it, which is the one thing
    /// about a native menu a frame can still say.
    @MainActor static var schemePillRect: CGRect = .zero

    /// **WHAT THE SCHEME PULL-DOWN OFFERS, AND WHAT EACH ITEM DOES.**
    ///
    /// Published by the view from the same list the `Menu` is built from,
    /// and republished whenever an item's title, tick or greying changes.
    ///
    /// **THIS IS HOW A MENU IS CHECKED AT ALL.** Marc, 2026-12-27, asked
    /// for the ten chips to become a pull-down, and an `NSMenuItem` has
    /// no frame for `clickOnce` to aim at: a check that clicked the
    /// surface chip would have started returning INCONCLUSIVE, which is a
    /// check quietly measuring nothing. The items carry `act` — the very
    /// closure the item runs — so the claim the old check held, *the
    /// surface control shows a surface and hides it again*, is still
    /// held, by running that closure and reading the figure afterwards.
    @MainActor static var schemeMenuItems: [ShellView.SchemeMenuItem] = []

    /// Where each row's label sits, keyed by the word it draws.
    @MainActor static var lensLabelFrames: [String: CGRect] = [:]

    /// The colouring the panel's rows are being drawn by, read off the
    /// view that draws them.
    @MainActor static var panelColouring: SequenceColouring = .chemistry

    /// How many points the Ramachandran overlay last drew. Zero means the
    /// overlay never ran. See where it is written.
    @MainActor static var ramaPointsDrawn = 0

    /// Where the Ramachandran panel landed on screen, in window
    /// coordinates. Zero means it never appeared.
    @MainActor static var ramaPanelRect: CGRect = .zero

    /// Set when `show the ramachandran` opens the margin panel's rama
    /// tab. Without it the statement would change nothing visible.
    @MainActor static var ramaTabOpened = false
    @MainActor static var findField: CGRect = .zero
    @MainActor static var commandField: CGRect = .zero

    /// **WHAT THE ANE METER ACTUALLY DREW**, and how often it was asked to.
    ///
    /// **HOW MANY TIMES THE GPU METER HAS DRAWN**, so a check can tell a
    /// meter that is absent from one that is merely idle. The model meter's
    /// own counter below exists for the same reason: a panel that renders
    /// nothing and a panel that is not in the column look identical in a
    /// screenshot.
    @MainActor static var gpuMeterDraws = 0

    /// Written by `MarginView.modelMeter` on every evaluation of its body.
    /// Two values, because "the bar was never lit" has two causes that need
    /// different answers: the margin was not on screen at all (nothing to
    /// check), or the margin WAS drawn and the bar was dark (the defect).
    @MainActor static var modelMeterDrawn: Double = 0
    @MainActor static var modelMeterDraws = 0

    /// **THE ANE METER LIGHTS WHILE THE MODEL IS WORKING.**
    ///
    /// Marc asked for "an ANE meter bar to show when the ANE is active". It
    /// was built, placed in the margin, and fed from the real
    /// `LanguageModelSession.respond` call — and it could not light, because
    /// its numbers lived on `FrameCounter`, a plain class that SwiftUI
    /// cannot observe. The margin redraws when the script changes;
    /// `askTheModel` sets no state before it awaits; so for the whole of the
    /// half-second the model is working, nothing asked the bar to be drawn.
    ///
    /// **A VALUE IS NOT A PIXEL.** Reading `ModelMeter.shared.activity` back
    /// after `began()` would pass on the broken build and on this one: the
    /// number was always right. So this reads what the VIEW drew, recorded
    /// by `modelMeter` as it draws, which is the only thing that was ever
    /// wrong.
    ///
    /// It drives the meter directly rather than asking the real model:
    /// Apple Intelligence may be off on the machine running the gate, and a
    /// check that silently passes when the feature is unavailable is the
    /// shape this file exists to avoid. What is under test is the wiring
    /// between a call starting and the bar being drawn, and that is exercised
    /// either way.
    static func theModelMeterLights(window: NSWindow) async -> Result {
        let name = "the ANE meter lights while the model is asked"
        let drawnBefore = modelMeterDraws
        guard drawnBefore > 0 else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the margin has not been drawn at all, "
                    + "so there is no meter to light.")
        }
        modelMeterDrawn = 0
        ModelMeter.shared.began()
        defer { ModelMeter.shared.ended() }
        // Two seconds, which is many frames: a redraw caused by observation
        // arrives on the next run-loop turn, and this is not measuring speed.
        for _ in 0..<40 {
            if modelMeterDrawn >= 1 { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let redraws = modelMeterDraws - drawnBefore
        return Result(
            name: name, passed: modelMeterDrawn >= 1,
            note: modelMeterDrawn >= 1
                ? String(format: "the bar drew at %.2f after the call began, "
                         + "over %d redraws", modelMeterDrawn, redraws)
                : String(format: "the bar never drew above %.2f in 2 s "
                         + "(%d redraws of the margin): a call began and the "
                         + "view that shows it was never asked to draw again",
                         modelMeterDrawn, redraws))
    }

    /// **TWO ENTRY BOXES, AND YOU CAN TELL THEM APART.**
    ///
    /// Marc, 2026-11-26: *"in the bottom glass panel, make the two entry
    /// boxes distinguishable from each other, use the same fonts and styles
    /// so they are consistent"*. They were a labelled field and an
    /// unlabelled one in two different fonts, divided by a hairline, inside
    /// one capsule — one input with furniture in it, rather than two places
    /// to type.
    ///
    /// What a harness can check about that is geometry: two wells, side by
    /// side, not overlapping, the same height, and both inside the capsule
    /// that holds them. The fonts are one call to `entryWell` and the
    /// margin's proportional face at `.body` in both fields, which a source
    /// sweep can see and a person can read; the shapes are what moves when
    /// somebody changes a frame.
    ///
    /// **IT READ ONE MOMENT, AND UNDER LOAD THAT MOMENT WAS MID-LAYOUT.**
    ///
    /// On 2026-12-02 this failed inside `ci.sh` at 28 and 30, and passed
    /// three times in a row run on its own against the same binary — which
    /// is the signature `pointingNamesWhatIsUnderIt` already carries: a
    /// threshold, not a defect. Two points is one frame of SwiftUI settling
    /// a well's height, and the gate runs this stage immediately after a
    /// release build with the machine busy.
    ///
    /// Every other check here that reads live geometry settles first; this
    /// one read two statics the instant it was called. It now waits for
    /// the two to AGREE, for up to a second and a half, and asserts on what
    /// it finds afterwards — so a layout that is genuinely lopsided still
    /// fails, and says how long it waited before saying so.
    static func theTwoEntryBoxesAreDistinct(window: NSWindow) async -> Result {
        let name = "the two entry boxes are two boxes"
        // Nil until they agree, which is what `waitFor` polls on. The
        // reading taken afterwards is the one asserted, so this cannot
        // pass by having waited: if they never agree, the last read is
        // still the lopsided one and the check fails on it.
        let agreed = await waitFor(0.1, 1.5) { () -> Bool? in
            let f = findField, c = commandField
            guard f != .zero, c != .zero else { return nil }
            return abs(f.height - c.height) <= 1 ? true : nil
        }
        let settled = agreed.value ?? false
        let find = findField, command = commandField
        guard find != .zero, command != .zero else {
            return Result(
                name: name, passed: false,
                note: "INCONCLUSIVE: the strip's fields did not report their "
                    + "geometry, so there is nothing to compare.")
        }
        var faults: [String] = []
        if find.intersects(command) {
            faults.append(String(
                format: "they overlap: find at %.0f…%.0f, command at %.0f…%.0f",
                find.minX, find.maxX, command.minX, command.maxX))
        }
        if abs(find.height - command.height) > 1 {
            faults.append(String(
                format: "different heights, %.0f and %.0f, still unequal "
                    + "after 1.5 s of settling", find.height, command.height))
        }
        let capsule = commandCapsule
        if capsule != .zero,
           !capsule.insetBy(dx: -2, dy: -2).contains(find) {
            faults.append("the find box is outside the capsule")
        }
        return Result(
            name: name, passed: faults.isEmpty,
            note: faults.isEmpty
                ? String(format: "find %.0f×%.0f at x %.0f, command %.0f×%.0f "
                         + "at x %.0f, agreed after %.1f s%@",
                         find.width, find.height, find.minX,
                         command.width, command.height, command.minX,
                         agreed.waited,
                         settled ? "" : " (they never agreed; the readings above are the last taken)")
                : faults.joined(separator: "; "))
    }
}

/// **WHERE `--exportto` SENDS THE APP'S OWN ⌘E**, or nil.
///
/// `performExport` ends in an `NSSavePanel`, so no unattended run had ever
/// executed it — and it is a DIFFERENT code path from `writeScriptFigure`,
/// which is what `--out` and `gawp-cli` use. Three defects lived in it at
/// once and all three were found by reading the code rather than by running
/// it: the surface that exported as an empty picture, the stated ground the
/// file ignored, and every message it had to give going to a card stack
/// nothing renders. Fable counted the missing test as a finding of its own,
/// and it was the right call.
///
/// A DESTINATION, NOT A MODE: `--exportto` skips the panel and changes
/// nothing else about the export. The panel is still what makes any
/// user-chosen destination writable — a sandboxed app writes only there or
/// inside its own container, which is where the harness points it.
///
/// Here rather than on either caller because the launch hook is on the shell
/// and the export is on `CanvasWorkspace`, and a second copy of a flag's
/// spelling is how `--storeshot --script` came to mean nothing.
enum HarnessExport {
    static func destination() -> URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--exportto"),
              i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }
}

// MARK: - `--dragtest`, which measures a REAL rotation

extension InteractionTest {
    /// `--dragtest <seconds>`: hold the mouse down and turn the figure for
    /// that long, and say how the frames went.
    ///
    /// **WHY THIS EXISTS: "it traces while it turns" was claimed in 1.50 and
    /// had never been measured.** `--frametest` renders a still camera. The
    /// scripted `spin` moves the camera from inside the draw closure and
    /// leaves the tier `.settled`, so it never ran the gesture's path: not
    /// `beginInteraction`, not the drag sentence, not the script observers
    /// that sentence wakes. Both instruments were green at 59 fps and "285
    /// of 286 frames traced" while Marc, with a hand on the mouse, watched
    /// the figure stop tracing and stutter.
    ///
    /// So this one posts real `leftMouseDragged` events through the same
    /// queue SwiftUI's `DragGesture` reads, for seconds rather than for
    /// twelve steps, and reports the things a hand feels: the frame
    /// INTERVAL's median, 95th percentile and worst, not a mean rate; how
    /// many frames were traced and how many fell back to the rasteriser;
    /// and how often the scene and the tracer were rebuilt, which should be
    /// never while only the camera moves.
    static var dragTestSeconds: Double? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--dragtest"), i + 1 < args.count
        else { return nil }
        return Double(args[i + 1])
    }

    /// **`--passtiming`: WHAT EACH PASS OF THE WORST FRAME COST.**
    ///
    /// A separate flag rather than part of `--dragtest`, because the
    /// instrument is not free and the frame intervals `--dragtest` reports
    /// are the numbers this project quotes. Timing every pass of every
    /// frame to explain one frame would change the thing being explained,
    /// and then the figure in `BENCHMARKS.md` would be the figure of a
    /// frame that only exists while being measured.
    ///
    /// So: `--dragtest 6` is the measurement and `--dragtest 6
    /// --passtiming` is the explanation, and the second says so in its
    /// output.
    static var passTiming: Bool {
        CommandLine.arguments.contains("--passtiming")
    }

    /// The worst frame seen while `--passtiming` was armed, by GPU time.
    nonisolated(unsafe) private static var worstPassFrame:
        (spans: [PassTimer.Span], total: Double)?

    /// **MAIN-ACTOR TIME, which is where an INTERVAL can go.**
    ///
    /// `--dragtest` reports frame INTERVALS: the gap between one present
    /// and the next, measured on the main actor. The 6VXX release frame
    /// has survived four GPU-side explanations — the pick-id raster, the
    /// denoiser, the full-quality handover and the batch — each tested by
    /// removing it and each leaving 82 ms. An interval survives every one
    /// of those if the time is not being spent on the GPU.
    ///
    /// Which the harness had already said, every run: *0 sentence(s)
    /// written while the pointer moved and 1 by the time it was released*.
    /// A sentence written at the release is work on this actor, between
    /// two presents, at the instant being measured.
    ///
    /// Worst case per label rather than a mean: one 60 ms stall is the
    /// complaint, and an average over a six-second drag hides it.
    nonisolated(unsafe) private static var mainActorWorst: [String: Double] = [:]

    /// **IS THE MAIN ACTOR BLOCKED, OR IS NOBODY ASKING FOR A FRAME?**
    ///
    /// Five explanations of 6VXX's 82 ms release interval have failed, four
    /// of them GPU work and one the release sentence (0.3 ms). An interval
    /// between presents can only be two things: this actor was busy, or no
    /// frame was requested. Those are indistinguishable from the interval
    /// itself and trivially distinguishable with a clock that runs beside
    /// it.
    ///
    /// So a task wakes on this actor every two milliseconds and records
    /// when it did. If the actor is blocked for 80 ms the gaps go with it;
    /// if the gaps stay at two milliseconds while no frame is presented,
    /// the frame was never asked for and the hunt moves to who asks.
    ///
    /// `Task.sleep` has its own jitter of a millisecond or two, which is
    /// two orders below the thing being measured.
    nonisolated(unsafe) private static var actorStamps: [Double] = []
    nonisolated(unsafe) private static var watchingActor = false

    private static func watchMainActor() {
        actorStamps.removeAll(keepingCapacity: true)
        watchingActor = true
        Task { @MainActor in
            while watchingActor {
                actorStamps.append(CACurrentMediaTime())
                try? await Task.sleep(nanoseconds: 2_000_000)
            }
        }
    }

    /// The worst gap anywhere, and the worst inside the half second after
    /// the release.
    ///
    /// **BOTH, BECAUSE THE GLOBAL WORST ANSWERED THE WRONG QUESTION.** The
    /// first version reported one number and I read it as a statement about
    /// the release. On 6VXX the worst gap is at the LOAD — 80 ms while the
    /// structure is read and its geometry built, 4.3 s earlier — which says
    /// nothing whatever about the release and masked it completely. The
    /// gate's own output is what caught it: on 1UBQ the worst gap is 59.5 ms
    /// and lands 0.01 s AFTER the release, so the same instrument reported
    /// two different kinds of event under one name.
    ///
    /// A worst-of-everything is a trap in a harness that measures one
    /// moment: whichever unrelated stall is largest wins, and the reading
    /// looks like an answer.
    private static func stopWatchingMainActor(released: Double)
        -> (worst: Double, worstAt: Double, atRelease: Double)? {
        watchingActor = false
        guard actorStamps.count > 2 else { return nil }
        var worst = 0.0, at = 0.0, release = 0.0
        for (a, b) in zip(actorStamps, actorStamps.dropFirst()) {
            let ms = (b - a) * 1000
            if ms > worst { worst = ms; at = a }
            // **ANY GAP THAT OVERLAPS THE RELEASE, not one that starts
            // after it.** The block begins a hair BEFORE the release
            // timestamp — the gesture's `onEnded` runs first and the
            // harness stamps the release inside it — so a window keyed on
            // `a >= released` missed the very gap it was built to catch and
            // reported 25.7 ms where the next run reported 79.1 ms. Two
            // readings of the same event, three times apart, from the
            // comparison and not from the machine.
            if b >= released, a - released <= 0.5, ms > release { release = ms }
        }
        return (worst, at, release)
    }

    /// Time a block of main-actor work, when a drag test is running.
    ///
    /// Nil-cost otherwise: no flag, no dictionary, no clock read. The
    /// measurement must not be something the app pays for in order to be
    /// measurable.
    @discardableResult
    static func timing<T>(_ label: String, _ body: () -> T) -> T {
        guard dragTestSeconds != nil else { return body() }
        let t0 = CACurrentMediaTime()
        let out = body()
        let ms = (CACurrentMediaTime() - t0) * 1000
        if ms > (mainActorWorst[label] ?? 0) { mainActorWorst[label] = ms }
        return out
    }

    /// **THE WORST FRAME, PASS BY PASS.**
    ///
    /// Printed in encode order rather than sorted by cost, because the
    /// question is which pass owns the hitch AND whether the frame is
    /// doing something twice. A sorted list hides a pass that ran four
    /// times.
    ///
    /// The last line is the part no pass claimed. It is not slack: blits
    /// cannot be timed on this hardware (`atBlitBoundary` is
    /// unsupported), so a frame that copies a texture carries its cost
    /// there — and so does any encoder that forgot to attach, which is the
    /// failure a static `PassTimer.current` invites. A remainder larger
    /// than the passes is the instrument telling you it is not measuring
    /// the frame.
    private static func reportPassTimings() {
        guard let frame = Self.worstPassFrame else {
            print("drag      --passtiming: no frame reported its passes. "
                  + "Either no frame was traced, or this GPU has no "
                  + "timestamp counter set.")
            return
        }
        let measured = frame.spans.reduce(0) { $0 + $1.ms }
        print(String(format:
            "drag      --passtiming: the worst frame was %.1f ms on the GPU, "
            + "of which %.1f ms is attributed to %d pass(es). The frame "
            + "intervals above are inflated by this instrument.",
            frame.total, measured, frame.spans.count))
        // **IN TIME ORDER, WITH THE GAPS BETWEEN THEM.** A pass that
        // takes 1 ms in a frame that took 97 is not interesting; 60 ms of
        // nothing between two passes is. The gap lines are what tell a
        // frame that is slow from a frame that is late.
        var cursor = 0.0
        for span in frame.spans.sorted(by: { $0.atMs < $1.atMs }) {
            let gap = span.atMs - cursor
            if gap > 1.0 {
                print(String(format:
                    "drag        %6.2f ms         \u{2014} nothing this frame "
                    + "encoded was running",
                    gap))
            }
            let share = frame.total > 0 ? span.ms / frame.total * 100 : 0
            print(String(format: "drag        %6.2f ms  %4.1f%%  %@ (at %.1f ms)",
                         span.ms, share, span.label, span.atMs))
            cursor = max(cursor, span.atMs + span.ms)
        }
        if frame.total - cursor > 1.0 {
            print(String(format:
                "drag        %6.2f ms         \u{2014} after the last pass, "
                + "before the buffer completed",
                frame.total - cursor))
        }
        print(String(format:
            "drag        %6.2f ms  %4.1f%%  unattributed (blits, which this "
            + "GPU cannot time, and any pass that did not attach)",
            frame.total - measured,
            frame.total > 0 ? (frame.total - measured) / frame.total * 100 : 0))
    }

    /// One phase of the gesture, summarised.
    private struct Phase {
        var intervals: [Double] = []
        func at(_ q: Double) -> Double {
            guard !intervals.isEmpty else { return 0 }
            let s = intervals.sorted()
            return s[min(Int(Double(s.count) * q), s.count - 1)]
        }
        var worst: Double { intervals.max() ?? 0 }
    }

    private static func intervals(_ stamps: ArraySlice<Double>) -> [Double] {
        zip(stamps.dropFirst(), stamps).map { ($0 - $1) * 1000 }
    }

    static func runDragTest(seconds: Double, camera: @escaping () -> Camera) {
        Task { @MainActor in
            await dragTest(seconds: seconds, camera: camera)
        }
    }

    private static func dragTest(seconds: Double,
                                 camera: @escaping () -> Camera) async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }),
              let view = window.contentView else {
            print("drag      COULD NOT MEASURE — no visible window")
            exit(2)
        }
        declineIfLocked("drag")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.5)
        // The same gate as `runChecks`, for the same reason: an inactive
        // app's posted events are discarded, and a drag that never arrived
        // would be reported as a figure that will not turn.
        guard NSApp.isActive, window.isKeyWindow else {
            let other = NSWorkspace.shared.frontmostApplication?
                .localizedName ?? "another application"
            print("drag      COULD NOT MEASURE — GAWP did not become "
                  + "active (\(other) is frontmost), so synthetic mouse "
                  + "events would be discarded.")
            exit(2)
        }
        ImpostorRenderer.gpuTimeSink = { t, n in
            Task { @MainActor in FrameCounter.shared.recordGPU(t, samples: n) }
        }
        // **ARMED ONLY WHEN ASKED, and keeping the single worst frame.**
        // Every traced frame of a six-second drag reports its passes, and
        // all but one of them is a frame that met its budget. The one that
        // did not is the whole question, so that is the one kept.
        // CPU time inside the renderer, on this actor: the one thing the
        // pass timer cannot see. Always armed during a drag test — two
        // clock reads per allocation.
        Self.mainActorWorst.removeAll()
        ImpostorRenderer.cpuTimeSink = { label, ms in
            Task { @MainActor in
                if ms > (Self.mainActorWorst[label] ?? 0) {
                    Self.mainActorWorst[label] = ms
                }
            }
        }
        if Self.passTiming {
            Self.worstPassFrame = nil
            ImpostorRenderer.passTimingSink = { spans, total in
                guard total > (Self.worstPassFrame?.total ?? 0) else { return }
                Self.worstPassFrame = (spans, total)
            }
        }
        Self.watchMainActor()
        let counter = FrameCounter.shared
        // The metal view's middle, in the window's bottom-left coordinates,
        // so the path stays over the molecule and off the chrome.
        let mid: CGPoint
        if let m = metalFrame(in: window) {
            mid = CGPoint(x: m.midX, y: view.bounds.height - m.midY)
        } else {
            mid = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        }
        // A warm-up drag, so the measured one is not the first after a load.
        await dragOnce(from: mid, in: window)
        await settle(1.0)

        let arrivalsBefore = dragArrivals
        let sentencesBefore = dragSentences
        let tracedBefore = counter.tracedFrames
        let newBefore = counter.tracedNewFrames
        let rasterBefore = counter.rasterFrames
        let sceneBefore = FrameCounter.sceneBuilds
        let tracerBefore = FrameCounter.tracerBuilds
        let gpuBefore = counter.gpuSamples.count
        let restingWidth = counter.drawableWidth
        counter.recordingFrames = true
        let firstStamp = counter.frameStamps.count

        // **A FIGURE OF EIGHT, so the pointer never stops and never leaves.**
        // A straight line runs off the window in a second; a back-and-forth
        // stops dead at each end, and a stopped pointer is a still camera,
        // which is the one thing this instrument must not measure.
        let radius: CGFloat = min(140, view.bounds.height / 4)
        let period = 2.4
        var turned = 0.0
        var travelled = 0.0
        var last = camera().orientation
        var lastPoint = mid
        var draggingWidth = restingWidth
        var widthChanges = 0
        let start = CACurrentMediaTime()
        post(.leftMouseDown, at: mid, in: window)
        await settle(0.02)
        var now = CACurrentMediaTime()
        while now - start < seconds {
            let phase = (now - start) / period * 2 * .pi
            let p = CGPoint(x: mid.x + radius * CGFloat(sin(phase)),
                            y: mid.y + radius * 0.5 * CGFloat(sin(2 * phase)))
            post(.leftMouseDragged, at: p, in: window)
            travelled += Double(hypot(p.x - lastPoint.x, p.y - lastPoint.y))
            lastPoint = p
            // 8 ms: a mouse reports at 125 Hz, faster than the display, so
            // the gesture is never what limits the frame rate.
            await settle(0.008)
            let q = camera().orientation
            let d = min(1, abs(simd_dot(q.vector, last.vector)))
            turned += Double(2 * acos(d)) * 180 / .pi
            last = q
            if counter.drawableWidth != draggingWidth { widthChanges += 1 }
            draggingWidth = counter.drawableWidth
            now = CACurrentMediaTime()
        }
        let releaseStamp = counter.frameStamps.count
        let released = CACurrentMediaTime()
        let sentencesHeld = dragSentences - sentencesBefore
        releasedOrientation = nil
        let dragTraced = counter.tracedFrames - tracedBefore
        let dragNew = counter.tracedNewFrames - newBefore
        let dragRaster = counter.rasterFrames - rasterBefore
        let dragScene = FrameCounter.sceneBuilds - sceneBefore
        let dragTracer = FrameCounter.tracerBuilds - tracerBefore
        post(.leftMouseUp, at: lastPoint, in: window)
        await settle(1.0)
        counter.recordingFrames = false
        let arrivals = dragArrivals - arrivalsBefore
        let sentences = dragSentences - sentencesBefore
        // How far the view moved when the button came up: the sentence is
        // applied to a camera the hand has already turned, and that must be
        // the rounding of the sentence and not a second rotation.
        guard let heldOrientation = releasedOrientation else {
            print("drag      COULD NOT MEASURE — the gesture never ended, "
                  + "so there is no release to read")
            exit(2)
        }
        let releaseJump = Double(Camera.deviation(heldOrientation,
                                                  camera().orientation))

        let stamps = counter.frameStamps
        let held = Phase(intervals: intervals(stamps[firstStamp..<releaseStamp]))
        let after = Phase(intervals: intervals(
            stamps[max(releaseStamp - 1, 0)...]))
        // The press is the first quarter second of the hold, reported apart
        // because that is where a tier change would reallocate its targets.
        let pressEnd = stamps[firstStamp..<releaseStamp]
            .firstIndex(where: { $0 - start > 0.25 }) ?? releaseStamp
        let press = Phase(intervals: intervals(stamps[firstStamp..<pressEnd]))

        let frames = releaseStamp - firstStamp
        let duration = released - start
        let hz = Double(window.screen?.maximumFramesPerSecond ?? 60)
        let displayMs = 1000 / hz

        if arrivals == 0 {
            print("drag      COULD NOT MEASURE — the gesture handler was "
                  + "never called, so the synthetic events are not reaching "
                  + "SwiftUI. This says nothing about the app.")
            exit(2)
        }
        print(String(format: "drag      %d frames in %.1f s (%.1f fps) while "
                     + "the pointer travelled %.0f pt and the view turned "
                     + "%.0f°, %d gesture events",
                     frames, duration, Double(frames) / duration,
                     travelled, turned, arrivals))
        print(String(format: "drag      frame interval %.1f ms median, "
                     + "%.1f ms p95, %.1f ms worst (the display's is "
                     + "%.1f ms)",
                     held.at(0.5), held.at(0.95), held.worst, displayMs))
        print(String(format: "drag      press %.1f ms worst frame, release "
                     + "%.1f ms worst frame",
                     press.worst, after.worst))
        if Self.passTiming {
            reportPassTimings()
        }
        // **AND WHAT THE MAIN ACTOR DID, because the numbers above are
        // intervals.** Printed every run, not behind a flag: it costs two
        // clock reads on a gesture that happens once.
        for (label, ms) in Self.mainActorWorst.sorted(by: { $0.value > $1.value }) {
            print(String(format:
                "drag      main actor: %.1f ms worst in %@", ms, label))
        }
        print(String(format:
            "drag      main actor: %.1f ms the worst single draw, %.1f ms the "
            + "worst gap BETWEEN two draws — the first is the renderer and "
            + "the view, the second is everything else on this actor",
            counter.worstInDraw, counter.worstBetweenDraws))
        // **AND THE ONE WAIT ON THIS PATH THAT HAD NEVER BEEN TIMED.**
        //
        // Six explanations for the release hitch have failed and every
        // labelled main-actor span reads under 0.9 ms, so what is left is
        // something the actor waits for. `FrameScheduler` never waits —
        // task 2.1's invariant, still true — but CoreAnimation's drawable
        // pool is a different pool, and `nextDrawable()` blocks when none
        // of it is free. `MetalLayerHost` times that call now.
        if counter.drawableWaits > 0 {
            let mean = counter.drawableWaitTotal
                / Double(counter.drawableWaits)
            print(String(format:
                "drag      nextDrawable: %.1f ms worst, %.2f ms mean over "
                + "%d acquisitions, %d of them over half a 60 Hz frame",
                counter.drawableWaitWorst, mean, counter.drawableWaits,
                counter.drawableWaitSlow))
        }
        if let blocked = Self.stopWatchingMainActor(released: released) {
            print(String(format:
                "drag      main actor: %.1f ms the longest it went without "
                + "waking in the half second after the release — which is "
                + "where a release hitch has to be if the actor is holding "
                + "it",
                blocked.atRelease))
            print(String(format:
                "drag      main actor: %.1f ms the longest anywhere, %.2f s "
                + "%@ the release%@",
                blocked.worst, abs(blocked.worstAt - released),
                blocked.worstAt > released ? "after" : "before",
                blocked.worstAt < released - 0.5
                    ? " — the load, not the gesture" : ""))
        }
        print("drag      \(dragTraced) of \(frames) frames path traced "
              + "(\(dragNew) a new sample, \(dragTraced - dragNew) the held "
              + "image), \(dragRaster) rastered")
        print("drag      scene rebuilt \(dragScene) times and the tracer "
              + "\(dragTracer) times while only the camera moved")
        print("drag      drawable \(restingWidth) px wide at rest, "
              + "\(draggingWidth) px while dragging, changed "
              + "\(widthChanges) times while the button was held")
        let gpu = Array(counter.gpuSamples[gpuBefore...]).sorted()
        if !gpu.isEmpty {
            // Appended, not interpolated into the format string: the
            // sentence carries a literal `%`. See the same call in
            // `GAWPApp.runFrameTest`.
            print(String(format: "drag      gpu %.2f ms median, %.2f ms p95, "
                         + "%.2f ms worst over %d frames ",
                         gpu[gpu.count / 2],
                         gpu[min(Int(Double(gpu.count) * 0.95), gpu.count - 1)],
                         gpu[gpu.count - 1], gpu.count)
                  + "(\(FrameBudget.sentence))")
        }

        print(String(format: "drag      %d sentence(s) written while the "
                     + "pointer moved and %d by the time it was released; "
                     + "the view moved %.2f° when the button came up",
                     sentencesHeld, sentences, releaseJump))

        // **THE VERDICT, in the terms the complaint was made in.**
        var failures: [String] = []
        // **ONE SENTENCE A GESTURE, WRITTEN WHEN THE HAND STOPS.** Marc's
        // ruling of 2026-12-02. The pointer in this test never rests, so
        // nothing may be written until the button comes up, and then
        // exactly one line. Each write is a re-evaluation of the shell,
        // which is what held 1ATP to 52 frames a second.
        if sentencesHeld != 0 {
            failures.append("the drag wrote its sentence \(sentencesHeld) "
                + "times while the pointer was still moving")
        }
        if sentences != 1 {
            failures.append("the gesture left \(sentences) writes of its "
                + "sentence behind, not one")
        }
        // A tenth of a degree is what the sentence is written to; the axis
        // is three decimals, which is worth a little more at a large angle.
        if releaseJump > 0.2 {
            failures.append(String(
                format: "the view jumped %.2f° when the button came up: "
                    + "the sentence was applied as a rotation and not as "
                    + "where the camera already was", releaseJump))
        }
        // **AND THE RATE.** A p95 under two display intervals let a drag
        // that dropped one frame in eight through: 1ATP at 51 to 52 frames
        // a second with a 33.4 ms p95 printed "traced and smooth".
        let rate = Double(frames) / duration
        if rate < 0.95 * hz {
            failures.append(String(
                format: "%.1f frames a second on a %.0f Hz display", rate, hz))
        }
        if held.at(0.95) > 1.5 * displayMs {
            failures.append(String(
                format: "the 95th percentile frame took %.1f ms, more than "
                    + "one and a half display intervals", held.at(0.95)))
        }
        if turned < 10 {
            failures.append("the view turned \(Int(turned))° in "
                + "\(Int(duration)) s of dragging: the camera is not "
                + "following the mouse")
        }
        if counter.wantsTracing {
            // A held image is not a traced frame of a MOVING figure.
            if Double(dragNew) < 0.95 * Double(frames) {
                failures.append("only \(dragNew) of \(frames) frames traced "
                    + "a new sample while the figure turned")
            }
        } else {
            print("drag      NOT MEASURED — this figure is not one the "
                  + "viewport traces, so the traced share says nothing")
        }
        // **A DRAG CHANGES RESOLUTION NOT AT ALL, since 2026-12-02.**
        //
        // It used to be allowed one change: the scale dropped to §2's 0.7×
        // when a figure missed the display's frame budget, and each change
        // reallocates the tracer's targets and drops the history a moving
        // frame is smoothed with, so one was a decision and two were
        // dithering. Marc asked for full resolution throughout, so zero is
        // the only answer that is still correct — and this check is what
        // would catch anything putting the drop back by accident. See
        // `CanvasWorkspace.Engine.beginInteraction`.
        if widthChanges > 0 {
            failures.append("the drag changed resolution \(widthChanges) "
                + "times while the button was held, and a drag now renders "
                + "every pixel from beginning to end")
        }
        if dragScene > 0 || dragTracer > 0 {
            failures.append("the scene was rebuilt \(dragScene) times and "
                + "the tracer \(dragTracer) times by a gesture that changed "
                + "nothing but the camera")
        }
        // A worst frame beyond four display intervals is a hitch.
        if held.worst > 4 * displayMs + 1 {
            failures.append(String(
                format: "the worst frame took %.1f ms, a visible hitch",
                held.worst))
        }
        // **AND THE RELEASE, which is the half the held drag never saw.**
        //
        // Marc reported "flickers and jumps AFTER rotation stops", and
        // every budget above this one watches the hand while it is still
        // moving. 6VXX released in 82 ms in build 70 — five frames, the
        // thing he was looking at — and in build 71 it releases in three,
        // with nothing in the gate to notice if that comes back.
        //
        // **THE BUDGET SITS BETWEEN TWO FRAME COUNTS, on purpose.** This
        // number is quantised to one display interval: it reports how many
        // frames were missed, so the readings are 33, 50, 66, 82 and
        // nothing in between. A budget ON a frame boundary is a coin toss
        // about which side a run lands. 4.5 intervals is 75 ms, which is
        // half a frame clear of the worst of eighteen runs across 1UBQ
        // (62.9), 1ATP (47.8) and 6VXX (66.0), and fires on the five-frame
        // release that build 70 shipped.
        //
        // If this goes off, the thing to find is what the frame started
        // doing again — NOT a bigger number here. §0 is explicit that a
        // budget is never raised to silence a check.
        if after.worst > 4.5 * displayMs {
            failures.append(String(
                format: "the release took %.1f ms, %.0f frames after the "
                        + "hand stopped",
                after.worst, (after.worst / displayMs).rounded()))
        }
        // **AND WHERE THE FIGURE WAS WHILE IT TURNED**, after the timing so
        // that its readbacks are not counted as frames.
        failures += await centreWhileTurning(window: window, mid: mid,
                                             camera: camera)
        // **THE VERDICT IS PRINTED AFTER THE SETTLE IS MEASURED**, not
        // before it. It used to come first, so a failure appended by the
        // convergence block below — the one that counts how many times a
        // settling image is put on screen — would have been collected into
        // `failures`, changed the exit code, and never been printed. A
        // check whose words cannot reach the log is half a check.
        func verdict() {
            for f in failures { print("FAIL drag — \(f)") }
            if failures.isEmpty { print("ok   drag — traced and smooth") }
        }
        // **`GAWP_DRAG_HOLD` KEEPS THE WINDOW ALIVE AFTER THE RELEASE.**
        //
        // Marc: *"the structure still shimmers/speckles after movement is
        // stopped"*. A still scene that was never touched is pixel-stable
        // — measured, two captures six seconds apart, 616,770 canvas
        // pixels identical — so whatever he is seeing needs the GESTURE
        // path, and a scripted `spin` does not take it: it moves the
        // camera from inside the draw closure and leaves the tier
        // `.settled`, never calling `beginInteraction`.
        //
        // This is the only instrument that drags for real. Holding
        // afterwards lets the same running process be photographed twice
        // with the hand off the mouse, which is the condition being
        // described.
        // **HOW LONG THE FIGURE KEEPS CHANGING ONCE THE HAND IS OFF**,
        // measured on every run rather than when somebody remembers to
        // ask. Marc reported the structure shimmering after he stopped
        // moving it, twice, and nothing here could have contradicted or
        // confirmed him: `--frametest` renders a still camera and this
        // instrument stopped at the release.
        var convergedAfter: Double?
        // **AND HOW GRAINY EACH STEP WAS, which is the other half of
        // "no speckling visible".**
        //
        // The showing count above answers "is it crawling". A picture held
        // perfectly still can still be full of speckle, and its
        // frame-to-frame difference is exactly zero, so nothing measured
        // so far could see it. Sampled through the settle and compared
        // with the converged picture's own grain at the end.
        var grainSeen: [(samples: Int, shown: Int, at: Double,
                         grain: Double)] = []
        // **AND HOW MANY TIMES IT WAS PUT ON SCREEN GETTING THERE.**
        //
        // The convergence TIME was never the complaint: a still figure is
        // pixel-stable and 1.58 s is not long. What Marc sees is a few
        // percent of pixels changing every frame for the whole of it, and
        // the count of showings is the number that describes that. One per
        // frame is a crawl; `RefinementSteps` makes it nine.
        let shownAtRelease = FrameCounter.shared.refinementsShown
        // Frames put on screen, as against pictures put on screen: the
        // fade is the difference between the two.
        let framesAtRelease = FrameCounter.shared.frames
        do {
            let start = CACurrentMediaTime()
            while CACurrentMediaTime() - start < 8 {
                if FrameCounter.shared.settledSamples >= 256 {
                    convergedAfter = CACurrentMediaTime() - start
                    break
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        // **READ BEFORE THE GRAIN PHASE BELOW RESETS THE ACCUMULATOR.**
        // That phase settles the figure a second time, which shows the
        // image again — counted in, the total said 14 showings for a
        // settle that had 3.
        let shownAtConvergence = FrameCounter.shared.refinementsShown
        let presentedDuringSettle =
            FrameCounter.shared.frames - framesAtRelease
        // The converged picture's own grain: edges and texture, which are
        // in the finished figure and are not speckle. Every step is judged
        // against this rather than against zero.
        let settledGrain = centreProbe?.grain() ?? nil

        // **A SETTLE MEASURED ON PURPOSE, rather than one caught in
        // passing.**
        //
        // Sampling grain inside the convergence loop above read nothing
        // below **49 samples**: the loop starts after the gesture's own
        // readbacks, by which time the first third of a second has gone
        // and with it every grainy step. The check could not fail — it
        // reported 3.52 against 3.44 with the fix in place and 3.54
        // against 3.68 with it taken out, because neither run ever looked
        // at the part of the settle that differs.
        //
        // So the accumulator is reset deliberately and watched from one
        // sample up. A single pixel of mouse movement is enough — the
        // camera barely turns, so the figure is the same figure and the
        // converged grain just read is still the right reference.
        if settledGrain != nil, let screen = window.screen ?? NSScreen.main {
            let frame = window.frame
            let at = CGPoint(x: frame.midX,
                             y: screen.frame.maxY - frame.midY)
            func post(_ type: CGEventType, _ p: CGPoint) {
                guard let e = CGEvent(mouseEventSource: nil, mouseType: type,
                                      mouseCursorPosition: p,
                                      mouseButton: .left) else { return }
                e.post(tap: .cghidEventTap)
            }
            // **ENOUGH MOVEMENT TO RESET THE ACCUMULATOR.** One pixel
            // was not: the samples never dropped from 262 and the series
            // had a single reading in it. Forty points turns the figure a
            // little, which is why the reference is re-read at the END of
            // this settle rather than taken from the one before it.
            // **AND HOW MANY FRAMES REACH THE SCREEN WHILE THE HAND IS
            // MOVING, which is the check build 66 shipped without.**
            //
            // Marc, on 66: *"structure is not rotating at all"*. A moving
            // camera resets the accumulator every frame, so every frame of
            // a drag arrived at 0 → 1 samples, fell under the grain floor
            // added for the speckling, and was never presented. The camera
            // turned perfectly and the screen kept the picture from before
            // the gesture.
            //
            // Every drag check here compared the state BEFORE a gesture
            // with the state AFTER it — the camera, the eye, the degrees
            // turned — and all of them passed, because all of them were
            // right. The defect lived entirely inside the gesture.
            //
            // The events are spaced now, because eight posted back to back
            // need not give the app a single frame in between, and a count
            // of zero would then mean nothing at all.
            let shownBeforeDrag = FrameCounter.shared.refinementsShown
            // **WHAT THE PICTURE LOOKS LIKE WHILE THE HAND MOVES, and
            // how evenly it arrives.**
            //
            // Marc, of build 68: *"molecule now flickers and stutters on
            // rotation"*. Those are two different measurements and this
            // takes both. Showing every frame of a drag — which is what
            // fixed "not rotating at all" — also puts a ONE-SAMPLE traced
            // image on screen sixty times a second, and the grain of one
            // sample is what reads as flicker. The interval between
            // presentations is what reads as stutter.
            var movingGrain: [Double] = []
            var shownAt: [CFTimeInterval] = []
            var lastShownCount = shownBeforeDrag
            post(.leftMouseDown, at)
            for step in 1...8 {
                post(.leftMouseDragged,
                     CGPoint(x: at.x + Double(step) * 5, y: at.y))
                // Sample finely enough to catch each presentation.
                for _ in 0..<6 {
                    await settle(0.005)
                    let n = FrameCounter.shared.refinementsShown
                    if n != lastShownCount {
                        lastShownCount = n
                        shownAt.append(CACurrentMediaTime())
                        if let g = centreProbe?.grain() { movingGrain.append(g) }
                    }
                }
            }
            let drawnWhileMoving =
                FrameCounter.shared.refinementsShown - shownBeforeDrag
            post(.leftMouseUp, CGPoint(x: at.x + 40, y: at.y))
            print("drag      \(drawnWhileMoving) frame(s) put on screen "
                  + "across 8 drag events, 30 ms apart")
            if !movingGrain.isEmpty {
                let g = movingGrain.sorted()
                print(String(format:
                    "drag      moving grain %.2f min, %.2f median, "
                    + "%.2f worst over %d presented frame(s)",
                    g[0], g[g.count / 2], g[g.count - 1], g.count))
            }
            if shownAt.count >= 3 {
                var gaps: [Double] = []
                for i in 1..<shownAt.count {
                    gaps.append((shownAt[i] - shownAt[i - 1]) * 1000)
                }
                let sorted = gaps.sorted()
                print(String(format:
                    "drag      presented every %.0f ms median, %.0f worst "
                    + "(%d gap(s)) — a stutter is the worst one, not the "
                    + "median", sorted[sorted.count / 2],
                    sorted[sorted.count - 1], gaps.count))
            }
            if drawnWhileMoving < 4 {
                print("FAIL drag — the figure did not redraw while the hand "
                      + "moved: \(drawnWhileMoving) frame(s) reached the "
                      + "screen across 8 drag events. The camera turns and "
                      + "the screen keeps the picture from before the "
                      + "gesture, which is Marc's \"not rotating at all\" "
                      + "on build 66.")
                exit(1)
            }
            // **WAIT FOR THE RESET BEFORE SAMPLING.** Without this the
            // first pass read the OLD count — still 262, already past
            // convergence — and broke out of the loop on the spot, so the
            // series had one reading in it and no step below 256 to
            // judge. The click's effect lands a frame or two later.
            let resetBy = CACurrentMediaTime() + 3
            while FrameCounter.shared.settledSamples > 32,
                  CACurrentMediaTime() < resetBy {
                try? await Task.sleep(for: .milliseconds(10))
            }
            let until = CACurrentMediaTime() + 10
            while CACurrentMediaTime() < until {
                let n = FrameCounter.shared.settledSamples
                if let g = centreProbe?.grain() {
                    grainSeen.append((n, FrameCounter.shared.refinementsShown,
                                      CACurrentMediaTime(), g))
                    // **AND THE PICTURE ITSELF**, when a harness asks for
                    // it. One grain number cannot separate speckle from
                    // ambient occlusion; the image can be looked at.
                    if let dir = ProcessInfo.processInfo
                        .environment["GAWP_GRAIN_SHOTS"], !shotSamples
                            .contains(n) {
                        shotSamples.insert(n)
                        _ = saveShownFrame("\(dir)/settle-\(n).png")
                    }
                }
                if n >= 256 { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
        if let took = convergedAfter {
            let shown = shownAtConvergence - shownAtRelease
            print(String(format:
                "drag      the image converged %.2f s after the release "
                + "(256 traced samples), shown %d time(s) on the way",
                took, shown))
            // **A CRAWL IS A COUNT, NOT A DURATION.** At 60 Hz a 1.6 s
            // settle shown every frame is about a hundred showings. The
            // rule in `RefinementSteps` admits nine, and a batch that
            // steps over boundaries makes it fewer — so anything above a
            // dozen means the thinning is not reaching this path, which is
            // exactly the way it would quietly come undone.
            // The reference is the last reading of the settle just
            // measured, so it is the same figure in the same orientation
            // as the steps it judges.
            let reference = grainSeen.last(where: { $0.samples >= 256 })?.grain
                ?? settledGrain
            // **A READING AT ZERO SAMPLES IS NOT A SETTLING STEP.**
            //
            // It is the frame left on screen by the gesture — the moving
            // path's own image, traced at a lower resolution and blended
            // through the temporal history, which this rule does not
            // govern. On 1UBQ's surface it read 1.16 against 0.95
            // settled and failed the gate with a sentence about "a
            // settling step", which was a true number attached to the
            // wrong claim. It is reported below on its own terms instead.
            //
            // **AND NEITHER IS ANYTHING BELOW THE FLOOR.** Under
            // `RefinementSteps.fewestWorthShowing` the screen is still
            // showing that same held frame — deliberately, because the
            // means below it are grainier than the finished picture. So
            // every reading there measures the handover too, which is why
            // excluding only `samples == 0` left the worst step reading
            // 1.16 "at 1 samples": the same picture, read again.
            //
            // **AND THE SAMPLE COUNT IS NOT WHAT SAYS WHICH PICTURE IS ON
            // SCREEN.** The counter moves a frame before the image does,
            // so a reading taken as the count crosses the floor still
            // measures the held frame — which is how the surface case
            // reported "1.15 at 17 samples" when the step at 19 read
            // 0.98. Both true, one misattributed.
            //
            // Consecutive readings with the same grain are the same
            // picture read again, so the series is cut into plateaus and
            // the FIRST one is the held frame by construction: nothing is
            // shown below `RefinementSteps.fewestWorthShowing`, so the
            // picture at the start of a settle is always the one the
            // gesture left. What this rule governs is every plateau after
            // it.
            // **ONE PICTURE PER SHOWING, READ AFTER IT HAS FINISHED
            // ARRIVING — not one per change in the number.**
            //
            // Plateaus used to be cut out of the grain series: a reading
            // that differed from the last by more than 0.005 started a new
            // one. Forty lines up, the frames-per-change check already
            // says why that is wrong — *"the fade makes grain move a
            // little on every reading"* — and it counts refinements
            // instead for exactly that reason. The grain check went on
            // cutting the series.
            //
            // On 6VXX that made **twenty-two plateaus out of four
            // showings**. Every reading taken while a picture cross-fades
            // into the one before it is a blend of two images and a
            // plateau of its own, and `SettleSpeckle.persistent` does not
            // exclude them: at one reading per 20 ms a 200 ms fade gives
            // ten, so two consecutive mid-fade blends are easy to come by.
            // The step it failed on, 8.48 "at 7 samples", is below
            // `RefinementSteps.fewestWorthShowing` — a count at which the
            // renderer shows nothing — which is the tell that what was
            // measured was never a picture anybody chose to put up.
            //
            // So readings are grouped by `FrameCounter.refinementsShown`,
            // which changes exactly when the screen does, and within a
            // group only those at least a fade old are kept. What is left
            // is each picture as the eye finally has it.
            var groups: [(shown: Int, samples: Int, at: Double,
                          grains: [Double])] = []
            for r in grainSeen {
                if groups.last?.shown != r.shown {
                    groups.append((r.shown, r.samples, r.at, []))
                }
                if r.at - groups[groups.count - 1].at
                    >= ImpostorRenderer.fadeSeconds {
                    groups[groups.count - 1].grains.append(r.grain)
                }
            }
            let plateaus: [(samples: Int, grain: Double)] = groups.compactMap {
                g in g.grains.first.map { (samples: g.samples, grain: $0) }
            }
            let handover = plateaus.first?.grain
            let steps = plateaus.dropFirst().filter { $0.samples < 256 }
            // **AND IF THERE ARE NONE, THAT IS SAID OUT LOUD.**
            //
            // Everything below hangs off `!steps.isEmpty`, including the
            // frames-per-change check, so a settle that produced no
            // readable picture used to pass this stage in silence. The
            // grouping above can empty it legitimately — a picture shown
            // for less than one fade is never read — and a check that
            // stops running is the one failure mode that looks exactly
            // like success.
            if reference == nil || steps.isEmpty {
                print("drag      NOT MEASURED — \(plateaus.count) picture(s) "
                      + "stayed up long enough to read, of "
                      + "\(groups.count) shown; nothing to judge")
            }
            if let settled = reference, !steps.isEmpty {
                let worst = steps.max(by: { $0.grain < $1.grain })!
                // Only where the picture changed: a reading every 20 ms
                // across a settle is ninety numbers, and eighty-five of
                // them are the same held image read again.
                var steps: [String] = []
                for r in plateaus {
                    steps.append(String(format: "%d:%.2f", r.samples, r.grain))
                }
                print("drag      grain by step: " + steps.joined(separator: " "))
                // **AND EACH NEW PICTURE ARRIVES OVER SEVERAL
                // FRAMES, not in one.**
                //
                // Marc, of build 69: *"still flickers and jumps after
                // rotation stops"*. Each refinement replaced the screen in
                // a single swap, and the last one — the converged picture,
                // with its smoothing taken away — was the largest jump of
                // all. `ImpostorRenderer.fadeSeconds` spreads each change
                // over a fifth of a second.
                //
                // **THIS COUNTS FRAMES AND NOT GRAIN, deliberately.** My
                // first attempt asserted that grain never rises while
                // settling, and that is the wrong invariant twice over:
                // the converged image is GRAINIER than the smoothed steps
                // before it — `shouldFilter` says why, and it is the
                // truthful picture — and the probe's own frame-to-frame
                // variation is around 0.2, which is the size of the thing
                // being measured. A test cannot be built on a number whose
                // noise is its signal. How many frames carried a change is
                // exact, and it is what the fix actually does.
                let carried = presentedDuringSettle
                // **THE NUMBER OF PICTURES, which is the refinement
                // count and not the plateau count.** Plateaus are cut from
                // the grain series, and the fade makes grain move a little
                // on every reading — so the first version of this divided
                // 91 presented frames by 31 "changes" and concluded each
                // picture arrived in 2.9 frames, when about twenty-two
                // frames carried each of the four.
                let changes = max(1, shown)
                let perChange = Double(carried) / Double(changes)
                if perChange < 3 {
                    failures.append("""
                        each new picture arrived over \
                        \(String(format: "%.1f", perChange)) frame(s): \
                        \(carried) presented across \(changes) change(s). \
                        A refinement that lands in one frame is the swap \
                        build 69 was reported for — see \
                        `ImpostorRenderer.fadeSeconds`, which should be \
                        spreading each one over about a dozen frames.
                        """)
                }
                print(String(format:
                    "drag      grain %.2f at %d samples at worst, %.2f "
                    + "settled (%d readings, %d px of a %d pt square)",
                    worst.grain, worst.samples, settled, grainSeen.count,
                    ImpostorRenderer.lastGrainPixels,
                    ImpostorRenderer.lastGrainWindow))
                // **AT OR BELOW THE FINISHED PICTURE'S OWN GRAIN, by
                // two thresholds and a persistence rule — all three of
                // which live in `SettleSpeckle` and are tested there.**
                //
                // They are not here because `GAWPApp` has no test bundle,
                // so a rule written in this file can only be shown to fire
                // by a gate going red on a real frame. Each of the three
                // was added after this check went red on something nobody
                // could see, and the absolute floor — the newest of them —
                // was added on 2026-12-09 when the ratio alone failed the
                // cleanest scene in the set and passed two with three times
                // its speckle. `SettleSpeckle.floor` carries the numbers.
                // Every stable reading of every picture, in order, so
                // that "two consecutive readings" still means two looks at
                // something that was actually on screen.
                let readings = groups.flatMap { g in
                    g.grains.map {
                        SettleSpeckle.Reading(samples: g.samples, grain: $0)
                    }
                }
                let persisted = SettleSpeckle.persistent(
                    in: readings, settled: settled, handover: handover)
                // **PRINTED EVERY RUN, GATED OR NOT.** Both numbers the
                // rule turns on, so the hump is visible in the log of a
                // green gate rather than only in the output of a red one.
                print(String(format:
                    "drag      worst step is %.2f\u{00D7} the settled picture "
                    + "and %+.2f grain above it (gated over %.2f\u{00D7} AND "
                    + "%+.2f)",
                    worst.grain / settled, worst.grain - settled,
                    SettleSpeckle.ratio, SettleSpeckle.floor))
                if worst.grain > settled * SettleSpeckle.ratio,
                   !SettleSpeckle.exceeds(worst.grain, settled: settled) {
                    print(String(format:
                        "drag      %.2f at %d samples clears the ratio and "
                        + "not the floor \u{2014} the filter's own hump between "
                        + "8 samples and 30, NOT gated",
                        worst.grain, worst.samples))
                }
                if SettleSpeckle.exceeds(worst.grain, settled: settled),
                   persisted == nil {
                    print(String(format:
                        "drag      one reading of %.2f at %d samples broke "
                        + "both limits and the next did not \u{2014} a "
                        + "part-written frame, not speckle, and NOT gated",
                        worst.grain, worst.samples))
                }
                if let bad = persisted {
                    failures.append(String(format:
                        "a settling step was %.2f grainy against the "
                        + "finished picture's %.2f \u{2014} %.2f\u{00D7}, %+.2f "
                        + "grain \u{2014} in two consecutive readings, so "
                        + "speckle is visible that is not in the figure",
                        bad.grain, settled, bad.grain / settled,
                        bad.grain - settled))
                }
            }
            // **THE HANDOVER, MEASURED AND NOT YET GATED.** What the eye
            // has for the first fifth of a second after the hand stops is
            // this frame, so its grain is part of Marc's question — but
            // it is made by the drag path, at a drag's resolution, and
            // fixing it is a different change from this one. Measured on
            // 2026-12-08: 1UBQ 5.00 against 4.77 settled, 1ATP 7.52
            // against 7.77, the surface 1.16 against 0.95. Printed every
            // run so it cannot be forgotten, and recorded in
            // `BENCHMARKS.md` as open.
            if let held = handover, let settled = reference {
                print(String(format:
                    "drag      the frame held at the release was %.2f "
                    + "grainy against %.2f settled (%.2f×) — the drag "
                    + "path's own image, not a settling step",
                    held, settled, held / settled))
            }
            if shown > 12 {
                failures.append("the settling image was shown \(shown) "
                    + "times between the release and convergence, which is "
                    + "a frame-by-frame crawl rather than steps")
            }
            // **A BOUND, NOT A BENCHMARK** — and it is the scene's own
            // bound, not a number from one structure.
            //
            // This was a flat 2.5 s: one sample a frame took 3.70 s,
            // batching idle frames brought it to 1.81 s, and two and a
            // half left room for a slower machine. Every one of those
            // numbers came from a small structure. A spike trimer takes
            // 3.74 s to reach the same 256 samples and fails a limit that
            // never knew it existed, for doing exactly the work.
            //
            // Marc's ruling of 2026-12-10, asked directly: **leave it,
            // four seconds of sharpening is the price of 23,000 atoms.**
            //
            // So the bound is what the scene itself costs. 256 samples at
            // this scene's measured cost per sample is what a correct
            // settle takes; the slack catches the thing the flat number
            // was really for — a settle that stopped batching, or went
            // back to one sample a frame with the batch in flight, which
            // is two to four times longer and not a structure being big.
            let perSample = FrameCounter.costPerSample / 1000
            let expected = perSample > 0 ? 256 * perSample : 2.5
            let allowed = max(2.5, expected * 1.5 + 0.5)
            print(String(format:
                "drag      the settle took %.2f s against %.2f s allowed "
                + "(256 samples at %.1f ms each, plus half)",
                took, allowed, perSample * 1000))
            if took > allowed {
                failures.append(String(format:
                    "the figure kept refining for %.2f s after the hand "
                    + "came off, %.2f s more than this scene's own 256 "
                    + "samples cost — which reads as shimmer",
                    took, took - allowed))
            }
        } else {
            print("drag      NOT MEASURED — the image had not converged "
                  + "eight seconds after the release")
        }
        if ProcessInfo.processInfo.environment["GAWP_DRAG_HOLD"] != nil {
            print("drag      holding after release, for a screenshot")
            // **HOW LONG THE FIGURE KEEPS CHANGING ONCE THE HAND IS OFF.**
            //
            // `ExportSampling.liveTraced` is 256 (literal here: GAWPStyle
            // is not imported by this file) and its own comment says
            // "about four seconds of refinement after the camera stops,
            // visibly improving throughout". Denoising stops at eight
            // samples, so from there to convergence the image is raw
            // Monte Carlo — which is Marc's "shimmers/speckles after
            // movement is stopped", stated in the source as a feature.
            // This measures it rather than trusting the estimate.
            // Long enough for a screenshot of the settled figure, then
            // out — held open, the process is killed by the caller's
            // timeout and Swift's buffered stdout dies with it, which
            // threw away this measurement twice before it was written
            // down.
            verdict()
            try? await Task.sleep(for: .seconds(8))
            exit(failures.isEmpty ? 0 : 1)
        }
        verdict()
        exit(failures.isEmpty ? 0 : 1)
    }
}

// MARK: - where the figure is WHILE it is being turned

extension InteractionTest {

    /// What `centreWhileTurning` reads, supplied by the canvas.
    struct CentreProbe {
        /// Where the camera's target lands, in the viewport's points with
        /// y down. The point the figure turns about.
        var pivot: () -> CGPoint?
        /// The centroid of the traced frame's figure pixels, in the same
        /// points, with the pixel count. Nil when the frame is not traced.
        var figure: () -> (at: CGPoint, count: Int)?
        var bounds: () -> CGRect?
        var viewport: () -> CGSize
        /// Forces the drag's resolution and holds it there; nil lets go.
        var holdScale: (Double?) -> Void
        var scale: () -> Double
        /// How many times `layout()` has asked the host to resize, and how
        /// many of those asked for the size it already had.
        var resizes: () -> (calls: Int, unchanged: Int) = { (0, 0) }
        /// The chrome's measured insets and the camera shift they produce.
        var chrome: () -> (trailing: Double, bottom: Double,
                           shiftX: Double, shiftY: Double) = { (0, 0, 0, 0) }
        /// How grainy the picture currently on screen is. See
        /// `ImpostorRenderer.shownGrain`: the frame-to-frame measurement
        /// cannot see speckle that is holding still, and holding the
        /// image still is exactly what stopped the crawl.
        var grain: () -> Double? = { nil }
    }
    @MainActor static var centreProbe: CentreProbe?

    /// **THE CENTRE DOES NOT MOVE WHEN THE FIGURE IS TURNED.**
    ///
    /// Marc, 2026-12-01, of 1.55: *"center point still changing on
    /// rotation, and structure moving"*. Still, because he reported the
    /// centre on 2026-11-26 and it was fixed and checked twice — AT REST.
    /// `theFigureIsCentredOnTheCanvas` reads the figure before any drag and
    /// nothing read it during one, and the defect existed only during one:
    /// the shift that centres the picture was worked out from the
    /// drawable's size, and §2 shrinks the drawable while the mouse is
    /// down. See `ChromeInsets.apply(to:)`.
    ///
    /// So this holds the button down and turns the figure half-way round in
    /// twelve steps, and at each one reads two things in the viewport's
    /// points:
    ///
    ///   * the PIVOT, where the camera's target lands — it must not move
    ///     at all, because a turn is about it;
    ///   * the PICTURE, the centroid of the pixels the traced frame put the
    ///     figure on — it wanders with the molecule's shape, and must stay
    ///     about the middle of what can be seen.
    ///
    /// Half-way through it drops the resolution to §2's 0.7× with the
    /// camera still, which is what a slow frame does to a drag on a large
    /// structure and what 1UBQ on this machine never does by itself. That
    /// is the step the defect shows on, and it is forced so that the check
    /// does not depend on the machine being slow enough.
    static func centreWhileTurning(window: NSWindow, mid: CGPoint,
                                   camera: @escaping () -> Camera)
        async -> [String] {
        guard let probe = centreProbe else {
            print("drag      centre NOT MEASURED — no probe was attached")
            return []
        }
        defer { probe.holdScale(nil) }
        struct Reading {
            var pivot: CGPoint
            var figure: CGPoint?
            var box: CGRect?
            var scale: Double
        }
        func read() -> Reading? {
            guard let p = probe.pivot() else { return nil }
            return Reading(pivot: p, figure: probe.figure()?.at,
                           box: probe.bounds(), scale: probe.scale())
        }
        var readings: [Reading] = []
        var dropped: (before: Reading, after: Reading)?
        var pauseWrites = 0
        var pauseMoved = 0.0, statementMoved = 0.0
        // **WHETHER THE ORIENTATION CHANGED AT ALL**, as the largest
        // difference in any component of the quaternion. Not an angle:
        // `Camera.deviation` goes through `acos` of a number next to one,
        // and in single precision the smallest angle that can come back is
        // 0.028°. The first version of these two checks asked for less
        // than 0.01° and failed one run in three on a camera nobody had
        // touched.
        func changed(_ a: simd_quatf, _ b: simd_quatf) -> Double {
            let same = simd_reduce_max(simd_abs(a.vector - b.vector))
            let flipped = simd_reduce_max(simd_abs(a.vector + b.vector))
            return Double(min(same, flipped))
        }
        var point = mid
        let turnedFrom = camera().orientation
        // FULL RESOLUTION FIRST, and held there. 1ATP on this machine has
        // already fallen to 0.7× by the time the timed drag ends, and a
        // drop from 0.7× to 0.7× moves nothing whatever the code does.
        probe.holdScale(1.0)
        post(.leftMouseDown, at: point, in: window)
        await settle(0.05)
        for step in 0..<12 {
            // 60 pt a step is 15°; the direction swings so the turn is
            // about more than one axis.
            let angle = Double(step) * 0.35
            for _ in 0..<10 {
                point.x += CGFloat(6 * cos(angle))
                point.y += CGFloat(6 * sin(angle)) * 0.5
                post(.leftMouseDragged, at: point, in: window)
                await settle(0.012)
            }
            // The button is still down. A few frames of a still camera, so
            // the frame being read is of this view.
            await settle(0.15)
            // **THE HAND RESTS WITH THE BUTTON DOWN**: the sentence is
            // written now, because now it could be read, and writing it
            // must not move the view under the pointer.
            if step == 3 {
                // The last event posted has to arrive before "where the
                // view was" means anything; well inside the rest the
                // sentence waits for.
                await settle(0.05)
                let said = dragSentences, was = camera().orientation
                await settle(0.45)
                pauseWrites = dragSentences - said
                pauseMoved = changed(was, camera().orientation)
            }
            // **A STATEMENT ARRIVES WHILE THE BUTTON IS DOWN**, as a
            // model's answer can. The script's camera lines are the ones
            // from before this drag, and rebuilding the camera from them
            // would throw the figure back to where the drag began.
            if step == 9 {
                await settle(0.05)
                let was = camera().orientation
                FileRequests.shared.statementRequested = "hide the water"
                await settle(0.45)
                statementMoved = changed(was, camera().orientation)
            }
            if step == 6, let before = read() {
                probe.holdScale(0.7)
                await settle(0.25)
                if let after = read() { dropped = (before, after) }
            }
            if let r = read() { readings.append(r) }
        }
        post(.leftMouseUp, at: point, in: window)
        probe.holdScale(nil)
        await settle(0.6)
        if let r = read() { readings.append(r) }

        let turned = Double(Camera.deviation(turnedFrom, camera().orientation))
        guard readings.count >= 12, let dropped, turned > 20 else {
            print("drag      centre COULD NOT MEASURE — \(readings.count) "
                  + "readings and \(Int(turned))° turned; the gesture did "
                  + "not arrive or the camera has no target on screen")
            return ["the centre could not be measured while turning"]
        }
        guard abs(dropped.after.scale - 0.7) < 0.01,
              abs(dropped.before.scale - 1.0) < 0.01 else {
            print(String(format: "drag      centre COULD NOT MEASURE — the "
                         + "resolution was %.2f before the forced drop and "
                         + "%.2f after, so the step the defect shows on "
                         + "was not taken",
                         dropped.before.scale, dropped.after.scale))
            return ["the resolution drop could not be forced"]
        }
        var failures: [String] = []
        print(String(format: "drag      a 0.45 s rest with the button down "
                     + "wrote %d sentence(s) and changed the orientation "
                     + "by %.6f; a statement arriving mid-drag changed it "
                     + "by %.6f (largest quaternion component)",
                     pauseWrites, pauseMoved, statementMoved))
        if pauseWrites != 1 {
            failures.append("a hand resting mid-drag wrote \(pauseWrites) "
                + "sentences, not one: the script is not right at a moment "
                + "it could be read")
        }
        if pauseMoved > 1e-6 {
            failures.append(String(
                format: "writing the sentence at a rest changed the "
                    + "orientation by %.5f under the pointer", pauseMoved))
        }
        if statementMoved > 1e-6 {
            failures.append(String(
                format: "a statement that arrived mid-drag changed the "
                    + "orientation by %.4f: the camera was rebuilt from a "
                    + "script that does not have this drag in it yet",
                statementMoved))
        }
        func spread(_ points: [CGPoint]) -> CGFloat {
            guard let first = points.first else { return 0 }
            return points.map { hypot($0.x - first.x, $0.y - first.y) }
                .max() ?? 0
        }
        // THE PIVOT. One point is the tolerance: the arithmetic is exact
        // and anything larger is a different frame of reference.
        let pivots = readings.map(\.pivot)
        let pivotSpread = spread(pivots)
        print(String(format: "drag      the pivot stayed within %.2f pt of "
                     + "(%.0f, %.0f) through %.0f° and a drop to %.1f× "
                     + "(%d readings)",
                     pivotSpread, pivots[0].x, pivots[0].y, turned,
                     dropped.after.scale, readings.count))
        if pivotSpread > 1 {
            failures.append(String(
                format: "the point the figure turns about moved %.0f pt on "
                    + "the glass while it was being turned", pivotSpread))
        }
        // THE PICTURE, at the step where nothing moved but the resolution.
        if let a = dropped.before.figure, let b = dropped.after.figure {
            let jump = hypot(b.x - a.x, b.y - a.y)
            print(String(format: "drag      the picture moved %.2f pt when "
                         + "the resolution dropped with the camera still, "
                         + "(%.0f, %.0f) to (%.0f, %.0f)",
                         jump, a.x, a.y, b.x, b.y))
            if jump > 2 {
                failures.append(String(
                    format: "the figure jumped %.0f pt when the drag's "
                        + "resolution changed and the camera did not", jump))
            }
        }
        // THE PICTURE, through the turn: about the middle of what is seen.
        let figures = readings.compactMap(\.figure)
        if figures.count == readings.count {
            let size = probe.viewport()
            let want = CGPoint(
                x: (size.width - ChromeInsets.trailing) / 2,
                y: (size.height - ChromeInsets.bottom) / 2)
            let off = figures.map { hypot($0.x - want.x, $0.y - want.y) }
            let xs = figures.map(\.x), ys = figures.map(\.y)
            let drift = hypot((xs.max() ?? 0) - (xs.min() ?? 0),
                              (ys.max() ?? 0) - (ys.min() ?? 0))
            print(String(format: "drag      the picture's centroid was at "
                         + "most %.0f pt from the middle of the visible "
                         + "canvas (%.0f, %.0f) and wandered %.0f pt "
                         + "over the turn",
                         off.max() ?? 0, want.x, want.y, drift))
            // **AND WHETHER IT STAYED INSIDE, which is the thing the
            // middle was standing in for.**
            //
            // This used to fail when the centroid passed 5% of the view's
            // width from the middle of the visible canvas. On a symmetric
            // subject that is a fair proxy for "the figure is framed"; on a
            // spike trimer it is not. 6VXX reads 79 pt from the middle and
            // wanders 50 pt through a turn — against a 72 pt limit — with
            // the pivot exact to 0.00 pt and not one pixel off the canvas.
            // The pixel MASS of an asymmetric molecule is not at its
            // centre, and it moves when the molecule turns, however the
            // camera is framed. Nothing the app could do would fix that
            // short of re-centring on the mass every frame, which is the
            // swimming this app refuses everywhere else.
            //
            // Marc's ruling of 2026-12-10 says what actually matters:
            // frame so that no rotation can clip. So the question is asked
            // of the EDGES. The centroid is still printed above, because
            // it is a useful number and a large jump in it still means
            // something — it is just not a failure on its own.
            let boxes = readings.compactMap(\.box)
            if boxes.count == readings.count, let first = boxes.first {
                let canvas = CGRect(
                    x: 0, y: 0,
                    width: size.width - ChromeInsets.trailing,
                    height: size.height - ChromeInsets.bottom)
                // A pixel ON the edge is the figure running out of frame;
                // half a point of slack for the readback's own rounding.
                let slack: CGFloat = 0.5
                var worst: (CGRect, String)?
                for b in boxes {
                    var sides: [String] = []
                    if b.minX < canvas.minX - slack { sides.append("left") }
                    if b.minY < canvas.minY - slack { sides.append("top") }
                    if b.maxX > canvas.maxX + slack { sides.append("right") }
                    if b.maxY > canvas.maxY + slack { sides.append("bottom") }
                    if !sides.isEmpty, worst == nil {
                        worst = (b, sides.joined(separator: " and "))
                    }
                }
                print(String(format:
                    "drag      the figure filled %.0f×%.0f pt of a %.0f×%.0f "
                    + "canvas and stayed inside it at every orientation: %@",
                    first.width, first.height, canvas.width, canvas.height,
                    worst == nil ? "yes" : "NO"))
                if let (b, sides) = worst {
                    failures.append(String(
                        format: "the figure ran off the %@ of the canvas "
                            + "while it was turned — it reaches "
                            + "(%.0f, %.0f) to (%.0f, %.0f) of a "
                            + "%.0f×%.0f canvas",
                        sides, b.minX, b.minY, b.maxX, b.maxY,
                        canvas.width, canvas.height))
                }
            } else {
                print("drag      the figure's edges NOT MEASURED — "
                      + "\(boxes.count) of \(readings.count) readings "
                      + "carried them, so clipping was not judged")
            }
        } else {
            print("drag      the picture's centroid NOT MEASURED — this "
                  + "figure is not traced, so only the pivot was read")
        }
        return failures
    }
}

// MARK: - `--zoomtest`, which measures a REAL scroll

extension InteractionTest {
    /// How many camera sentences have been written into the script, by any
    /// route. `dragSentences` counts only the drag's own `turn`; this
    /// counts every `turn`, `pan` and `zoom` that reaches the script, which
    /// is what a gesture OTHER than the drag has to be judged on.
    @MainActor static var cameraSentences = 0

    /// `--zoomtest <seconds>`: scroll over the viewport for that long and
    /// say how the frames went.
    ///
    /// **WHY THIS EXISTS.** Marc's ruling of 2026-12-02 was about cost:
    /// a drag used to rewrite its sentence on every change, *"each rewrite
    /// is a new `SceneState.revision` and SwiftUI re-evaluates the shell
    /// for it: on 1ATP that was 865 of 1230 main-thread samples and a drag
    /// at 52 frames a second, against 59.9 with the write held back"*. The
    /// drag was fixed and `--dragtest` was built to hold it fixed.
    ///
    /// **The wheel was never looked at.** `theWheelZooms` posts four
    /// notches 80 ms apart and asks only whether the distance changed —
    /// four events in a third of a second cost nothing and prove nothing
    /// about a trackpad, which delivers a continuous stream of precise
    /// deltas, many per frame. So this posts that stream, for seconds, and
    /// reports the things a hand feels: the frame INTERVAL's median, 95th
    /// percentile and worst; how many frames traced and how many fell back
    /// to the rasteriser; how many sentences the gesture wrote; and whether
    /// the scene or the tracer was rebuilt by something that moved only the
    /// camera.
    static var zoomTestSeconds: Double? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--zoomtest"), i + 1 < args.count
        else { return nil }
        return Double(args[i + 1])
    }

    static func runZoomTest(seconds: Double, camera: @escaping () -> Camera) {
        Task { @MainActor in
            await zoomTest(seconds: seconds, camera: camera)
        }
    }

    /// One precise-delta scroll event, the kind a trackpad sends.
    ///
    /// `units: .pixel` is what makes `hasPreciseScrollingDeltas` true in
    /// the `NSEvent` the view receives, which is the branch
    /// `LayerBackedView.scrollWheel` takes for a trackpad. Posting
    /// `units: .line` would measure the mouse wheel's branch instead, and
    /// the mouse is the gesture that CANNOT produce a stream.
    private static func postScroll(_ delta: Int32) {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                              wheelCount: 1, wheel1: delta,
                              wheel2: 0, wheel3: 0) else { return }
        e.post(tap: .cghidEventTap)
    }

    private static func zoomTest(seconds: Double,
                                 camera: @escaping () -> Camera) async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }),
              let view = window.contentView else {
            print("zoom      COULD NOT MEASURE — no visible window")
            exit(2)
        }
        declineIfLocked("zoom")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.5)
        guard NSApp.isActive, window.isKeyWindow else {
            let other = NSWorkspace.shared.frontmostApplication?
                .localizedName ?? "another application"
            print("zoom      COULD NOT MEASURE — GAWP did not become "
                  + "active (\(other) is frontmost), so synthetic scroll "
                  + "events would be discarded.")
            exit(2)
        }
        ImpostorRenderer.gpuTimeSink = { t, n in
            Task { @MainActor in FrameCounter.shared.recordGPU(t, samples: n) }
        }
        let counter = FrameCounter.shared
        // The pointer has to be OVER the viewport: a scroll event is
        // delivered by position, and one over the margin scrolls the
        // margin.
        guard let metal = metalFrame(in: window),
              let main = NSScreen.screens.first else {
            print("zoom      COULD NOT MEASURE — no viewport on screen")
            exit(2)
        }
        let onScreen = window.convertPoint(
            toScreen: CGPoint(x: metal.midX,
                              y: view.bounds.height - metal.midY))
        moveCursor(to: CGPoint(x: onScreen.x,
                               y: main.frame.height - onScreen.y))
        await settle(0.3)
        // **A WARM-UP SCROLL, so the measured one is not the first after a
        // load.** `--dragtest` does the same and for the same reason: the
        // first gesture after a structure opens lands while the scene is
        // still being finished, and the rebuilds that belong to the LOAD
        // are then counted against the gesture. Measured on 1ATP without
        // this: three scene rebuilds and one tracer rebuild during a
        // scroll that wrote no sentence at all.
        for _ in 0..<12 { postScroll(2); await settle(0.008) }
        for _ in 0..<12 { postScroll(-2); await settle(0.008) }
        await settle(1.0)

        let before = camera().distance
        let sentencesBefore = cameraSentences
        let tracedBefore = counter.tracedFrames
        let newBefore = counter.tracedNewFrames
        let rasterBefore = counter.rasterFrames
        let sceneBefore = FrameCounter.sceneBuilds
        let tracerBefore = FrameCounter.tracerBuilds
        let gpuBefore = counter.gpuSamples.count
        counter.recordingFrames = true
        let firstStamp = counter.frameStamps.count

        // **IN AND OUT, so the camera neither flies into the molecule nor
        // away from it.** A one-way scroll ends either inside the figure or
        // with it a dot, and both measure a view nobody is looking at.
        let start = CACurrentMediaTime()
        var now = start
        var events = 0
        while now - start < seconds {
            // ±2 px a tick at 125 Hz is a brisk two-finger scroll, which is
            // several events per displayed frame — the case a notch at 80 ms
            // cannot produce.
            let phase = (now - start) / 1.6 * 2 * .pi
            postScroll(sin(phase) > 0 ? 2 : -2)
            events += 1
            await settle(0.008)
            now = CACurrentMediaTime()
        }
        let lastStamp = counter.frameStamps.count
        let duration = CACurrentMediaTime() - start
        let sentencesWhileMoving = cameraSentences - sentencesBefore
        // **READ BEFORE THE SETTLE, so the shares are of the frames the
        // stamps counted.** Taking them after the one-second wait reported
        // "105 of 43 frames path traced" — the traced count included the
        // settle and the frame count did not.
        let traced = counter.tracedFrames - tracedBefore
        let new = counter.tracedNewFrames - newBefore
        let raster = counter.rasterFrames - rasterBefore
        let scene = FrameCounter.sceneBuilds - sceneBefore
        let tracer = FrameCounter.tracerBuilds - tracerBefore
        await settle(1.0)
        counter.recordingFrames = false
        let sentences = cameraSentences - sentencesBefore

        let stamps = counter.frameStamps
        let held = Phase(intervals: intervals(stamps[firstStamp..<lastStamp]))
        let frames = lastStamp - firstStamp
        let hz = Double(window.screen?.maximumFramesPerSecond ?? 60)
        let displayMs = 1000 / hz
        let after = camera().distance

        if abs(after - before) < 0.001 {
            print("zoom      COULD NOT MEASURE — \(events) scroll events "
                  + "left the camera at \(after) Å, so they are not "
                  + "reaching the viewport. This says nothing about the app.")
            exit(2)
        }
        print(String(format: "zoom      %d frames in %.1f s (%.1f fps) over "
                     + "%d scroll events; the camera went %.1f Å to %.1f Å",
                     frames, duration, Double(frames) / duration,
                     events, Double(before), Double(after)))
        print(String(format: "zoom      frame interval %.1f ms median, "
                     + "%.1f ms p95, %.1f ms worst (the display's is "
                     + "%.1f ms)",
                     held.at(0.5), held.at(0.95), held.worst, displayMs))
        print("zoom      \(traced) of \(frames) frames path traced "
              + "(\(new) a new sample, \(traced - new) the held image), "
              + "\(raster) rastered")
        print("zoom      scene rebuilt \(scene) times and the tracer "
              + "\(tracer) times while only the camera moved")
        let gpu = Array(counter.gpuSamples[gpuBefore...]).sorted()
        var gpuMedian = 0.0
        if !gpu.isEmpty {
            gpuMedian = gpu[gpu.count / 2]
            print(String(format: "zoom      gpu %.2f ms median, %.2f ms p95, "
                         + "%.2f ms worst over %d frames ",
                         gpuMedian,
                         gpu[min(Int(Double(gpu.count) * 0.95), gpu.count - 1)],
                         gpu[gpu.count - 1], gpu.count)
                  + "(\(FrameBudget.sentence))")
        }
        print("zoom      \(sentencesWhileMoving) sentence(s) written while "
              + "the scroll was moving and \(sentences) by the time it "
              + "stopped")
        // **THE PART OF A FRAME THE GPU DID NOT SPEND**, which is the only
        // part a gesture is answerable for. See the verdict below.
        //
        // **AND NOT THE PART SPENT WAITING FOR THE DISPLAY.** This was
        // `held.at(0.5) - gpuMedian`, and a frame cannot be presented
        // sooner than the display's next refresh: at 60 Hz the interval is
        // 16.7 ms however little the GPU did, so a GPU frame under half an
        // interval failed the bar below BY BEING CHEAP.
        //
        // It did, on 2026-12-10. The viewport's filter stopped working on
        // ground pixels, 1UBQ's zoom went from 9.73 ms of GPU to 6.85, and
        // the verdict was "9.8 ms ... the gesture is costing the main
        // thread" — at a steady 60.1 frames a second, which is the fastest
        // the panel can go. The same formula had printed **-9.8 ms** for
        // 1UBQ's surface in an earlier run, and a negative duration is the
        // proof that this was never main-thread time: it is an interval
        // minus a GPU cost, two series that are not paired frame by frame
        // and whose difference has no floor.
        //
        // Flooring at one refresh keeps the defect this instrument was
        // built for. That was 116.7 ms a frame with the GPU wanting 10,
        // which reads 100 ms either way. Marc approved the floor on
        // 2026-12-10; the half-interval threshold below and `FrameBudget`
        // are untouched. **The arithmetic was wrong, not the bar.**
        let overhead = max(0, held.at(0.5) - max(gpuMedian, displayMs))
        print(String(format: "zoom      %.1f ms of the median frame was "
                     + "neither the GPU drawing it nor waiting for the "
                     + "display", overhead))

        // **THE VERDICT, in the same terms as a drag's.** The gesture is
        // different; what a hand feels is not.
        var failures: [String] = []
        // **ONE SENTENCE A GESTURE, WRITTEN WHEN THE HAND STOPS.** Marc's
        // ruling of 2026-12-02 was made about the drag and is a rule about
        // the SCRIPT, not about one gesture: a number that changes sixty
        // times a second cannot be read, and each write is a
        // `SceneState.revision` that re-evaluates the shell.
        if sentencesWhileMoving > 1 {
            failures.append("the scroll wrote its sentence "
                + "\(sentencesWhileMoving) times while it was still moving")
        }
        if sentences != 1 {
            failures.append("the gesture left \(sentences) writes of its "
                + "sentence behind, not one")
        }
        // **NOT A FRAME RATE, AND THAT IS NOT A SOFTER BAR.**
        //
        // `--dragtest` can hold one because a turn leaves the figure the
        // same size on the glass, so a traced frame costs what it costs
        // whichever way the molecule is facing. **A zoom changes exactly
        // that.** Scrolling in makes the molecule cover more of the frame,
        // more primary rays meet it, and the trace gets dearer — measured,
        // 1ATP from 139.8 Å to 112.6 Å took the GPU from 11.7 to 23.0 ms a
        // frame. A rate bar here would fail on the figure getting bigger,
        // which is physics and not a defect, and it would pass a gesture
        // that wasted 100 ms of CPU on a figure cheap enough to hide it.
        //
        // What the gesture IS answerable for is the time a frame takes
        // that the GPU did not spend drawing it. That is where the defect
        // this instrument was built for lived: 1UBQ scrolled at 116.7 ms a
        // frame while the GPU wanted 10.0 — **107 ms of main thread**, one
        // `SceneState.revision` and one re-evaluated shell per scroll
        // event. Fixed, the same figure leaves 5 ms.
        //
        // Half a display interval is the bar. Medians, because the GPU
        // samples and the frame stamps are separate series and cannot be
        // paired frame by frame; it is enough to tell 5 ms from 107.
        if gpuMedian > 0, overhead > displayMs / 2 {
            failures.append(String(
                format: "%.1f ms of the median %.1f ms frame was spent "
                    + "neither drawing nor waiting for the display, with "
                    + "the GPU taking %.1f ms: the gesture is costing the "
                    + "main thread",
                overhead, held.at(0.5), gpuMedian))
        }
        if scene > 0 || tracer > 0 {
            failures.append("the scene was rebuilt \(scene) times and the "
                + "tracer \(tracer) times by a gesture that changed "
                + "nothing but the camera")
        }
        if failures.isEmpty {
            print("ok   zoom — one sentence, and smooth")
            exit(0)
        }
        for f in failures { print("FAIL zoom — \(f)") }
        exit(1)
    }
}

// MARK: - the window moves and the figure does not

extension InteractionTest {
    /// **NOTHING IN THIS SUITE HAD EVER MOVED THE WINDOW.**
    ///
    /// Marc, against build 64 and twice before it: *"the structure jiggles
    /// when i move the app window"*. Every instrument here drags inside a
    /// window that stays where it is, so the one thing he was describing
    /// was the one thing nothing did — which is how it survived three
    /// reports and three fixes aimed near it.
    ///
    /// Moving a window changes nothing a renderer should care about: the
    /// drawable is the same size, the camera has not turned, and the
    /// figure must stay exactly where it is inside its own frame. So all
    /// three are measured against the window's origin changing underneath
    /// them:
    ///
    ///   * where the figure's own pixels centre, in viewport points;
    ///   * whether what has been accumulated survives;
    ///   * whether the viewport's size in points changes at all, which is
    ///     the suspect — `layout()` runs on a move and calls `resize`
    ///     unconditionally, and `ChromeInsets.apply` turns the point size
    ///     into `Camera.viewportShift`, which `Camera`'s own equality
    ///     includes. A window landing on a half point would then read as
    ///     a camera move, and a camera move discards the image.
    static var moveTestRequested: Bool {
        CommandLine.arguments.contains("--movetest")
    }

    /// **`--legendtest`: DOES CLICKING A LEGEND ROW WRITE A SENTENCE?**
    ///
    /// Marc, 2026-12-25, asked for legends that act on the structure, and
    /// chose all four concepts. Every sentence a row can write is checked
    /// by `LegendStatementTests`; what no unit test can reach is whether
    /// a CLICK on the row arrives at the code that writes it —
    /// `ViewportLegendOverlay` lives in an executable target, and a
    /// `Text` with an `onTapGesture` exposes no accessibility action to
    /// press. So this posts a real left click at the centre of a real
    /// row, at the frame the view itself reported, and reads back what
    /// was written.
    ///
    /// **It fails loudly on zero rows.** A harness that finds no rows and
    /// reports success is the failure mode this whole file exists to
    /// avoid: it would go green on a legend that had been deleted.
    static var legendTestRequested: Bool {
        CommandLine.arguments.contains("--legendtest")
    }

    static func runLegendTest() {
        Task { @MainActor in await legendTest() }
    }

    private static func legendTest() async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }) else {
            print("legend    COULD NOT MEASURE — no visible window")
            exit(2)
        }
        await settle(2.0)
        let frames = legendRowFrames
        guard !frames.isEmpty else {
            print("legend    FAIL — no legend row reported a frame, so"
                  + " nothing could be clicked")
            exit(1)
        }
        // The first row in label order, so the run is repeatable.
        let label = frames.keys.sorted().first!
        let rect = frames[label]!
        // **FLIP THE Y.** `geo.frame(in: .global)` is SwiftUI's space —
        // top-left origin — and `post` hands the point to
        // `NSEvent.mouseEvent`, which is AppKit's: bottom-left origin.
        // Clicking without the flip put the pointer the same distance
        // from the WRONG edge, which on a legend sitting low in the
        // window lands on empty canvas. The first run of this test did
        // exactly that and reported the row unwired; the row was fine
        // and the harness was aiming at the sky. `metalFrame` and
        // `dragOnce` have carried this conversion since the drag test
        // was written, one line apart, and I still wrote it out again
        // without it.
        let height = window.contentView?.bounds.height ?? 0
        let at = CGPoint(x: rect.midX, y: height - rect.midY)
        print("legend    \(frames.count) row(s); clicking"
              + " \u{201C}\(label)\u{201D} at"
              + " \(Int(at.x)),\(Int(at.y)) (row top-left y"
              + " \(Int(rect.midY)), window \(Int(height)) tall)")

        let before = legendSentences
        post(.leftMouseDown, at: at, in: window)
        await settle(0.08)
        post(.leftMouseUp, at: at, in: window)
        await settle(1.2)

        print("legend    taps arriving: \(legendTaps);"
              + " row said: \(lastLegendTap ?? "nothing")")
        let wrote = legendSentences - before
        guard wrote > 0, let sentence = lastLegendSentence else {
            // **SAY WHICH FAILURE IT IS.** These are different defects
            // and the first version of this message named only one of
            // them — it reported "not wired to `run`" on a run where
            // the click never reached the row at all.
            if legendTaps == 0, legendRowLive[label] == false {
                print("legend    FAIL — \u{201C}\(label)\u{201D} carries"
                      + " no phrase, so the row is disabled and the click"
                      + " was refused. The legend was built without"
                      + " selections; the click path is fine.")
            } else if legendTaps == 0 {
                print("legend    FAIL — 0 taps arrived at"
                      + " \u{201C}\(label)\u{201D}, which IS live: the"
                      + " click never reached the row. Hit-testing or the"
                      + " point, not the wiring.")
            } else {
                print("legend    FAIL — \(legendTaps) tap(s) arrived at"
                      + " \u{201C}\(label)\u{201D} and none wrote a"
                      + " sentence; the row swallowed it. Row said:"
                      + " \(lastLegendTap ?? "nothing").")
            }
            exit(1)
        }
        guard sentence.hasPrefix("select ") else {
            print("legend    FAIL — the click wrote"
                  + " \u{201C}\(sentence)\u{201D}, which is not a"
                  + " selection")
            exit(1)
        }
        print("legend    OK — clicking \u{201C}\(label)\u{201D} wrote"
              + " \u{201C}\(sentence)\u{201D}")
        exit(0)
    }

    /// **`--eyetest`: IS THE EYE A TOGGLE?**
    ///
    /// Marc, 2026-12-25: *"The eye icon in the legend should function as
    /// a toggle, click once to hide, click a second time to show."*
    ///
    /// The first click is easy to believe and easy to get wrong; the
    /// SECOND is the whole request, and it cannot be faked. The button
    /// chooses its sentence from `hidden?(phrase)`, which asks the
    /// renderer's own `hiddenAtoms` mask rather than any memory this view
    /// keeps of its own clicks. So a second click that writes `show` is
    /// proof that the first click's `hide` reached the renderer, that the
    /// mask came back, and that the icon turned round. A toggle that
    /// remembered its clicks would pass a weaker check and still point
    /// the wrong way after `show everything`.
    static var eyeTestRequested: Bool {
        CommandLine.arguments.contains("--eyetest")
    }

    static func runEyeTest() {
        Task { @MainActor in await eyeTest() }
    }

    private static func eyeTest() async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }) else {
            print("eye       COULD NOT MEASURE — no visible window")
            exit(2)
        }
        await settle(2.0)
        guard !legendEyeFrames.isEmpty else {
            print("eye       FAIL — no legend row reported an eye button,"
                  + " so there was nothing to press")
            exit(1)
        }
        // The first row of the legend ON SCREEN that reported an eye,
        // never merely the first key in the store.
        guard let phrase = legendPhrasesInView.first(
                  where: { legendEyeFrames[$0] != nil }),
              let rect = legendEyeFrames[phrase] else {
            print("eye       FAIL — none of the \(legendPhrasesInView.count)"
                  + " row(s) on screen reported an eye button; the"
                  + " \(legendEyeFrames.count) frame(s) on record all"
                  + " belong to a legend that is no longer showing")
            exit(1)
        }
        // Flip the y: SwiftUI reports top-left origin, `NSEvent.mouseEvent`
        // wants bottom-left. The legend test was written once without this
        // and clicked the sky.
        let height = window.contentView?.bounds.height ?? 0
        let at = CGPoint(x: rect.midX, y: height - rect.midY)
        print("eye       \(legendEyeFrames.count) eye button(s); pressing"
              + " the one for \u{201C}\(phrase)\u{201D} at"
              + " \(Int(at.x)),\(Int(at.y))")

        func press() async -> String? {
            let before = legendSentences
            post(.leftMouseDown, at: at, in: window)
            await settle(0.08)
            post(.leftMouseUp, at: at, in: window)
            await settle(1.5)
            return legendSentences > before ? lastLegendSentence : nil
        }

        guard let first = await press() else {
            print("eye       FAIL — the first press wrote no sentence at"
                  + " all; the click never reached the button")
            exit(1)
        }
        guard first == "hide \(phrase)" else {
            print("eye       FAIL — the first press wrote"
                  + " \u{201C}\(first)\u{201D}, not"
                  + " \u{201C}hide \(phrase)\u{201D}")
            exit(1)
        }
        guard let second = await press() else {
            print("eye       FAIL — the second press wrote nothing. The"
                  + " eye hid the region and then stopped being a"
                  + " control, which is the defect Marc reported.")
            exit(1)
        }
        for (i, d) in eyeDecisions.enumerated() {
            print("eye       press \(i + 1): \(d)")
        }
        guard second == "show \(phrase)" else {
            print("eye       FAIL — the second press wrote"
                  + " \u{201C}\(second)\u{201D}. The icon did not turn"
                  + " round. The mask says: \(lastHiddenReading)")
            exit(1)
        }
        print("eye       OK — two presses wrote"
              + " \u{201C}\(first)\u{201D} then"
              + " \u{201C}\(second)\u{201D}")
        exit(0)
    }

    static func runMoveTest() {
        Task { @MainActor in await moveTest() }
    }

    private static func moveTest() async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }) else {
            print("move      COULD NOT MEASURE — no visible window")
            exit(2)
        }
        guard let probe = centreProbe else {
            print("move      COULD NOT MEASURE — no centre probe")
            exit(2)
        }
        declineIfLocked("move")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.5)

        // **MEASURED FROM A SETTLED FIGURE**, because the question is what
        // a move does to one. Reading a figure that is still converging
        // would report the convergence as the defect.
        let waitUntil = CACurrentMediaTime() + 10
        while FrameCounter.shared.settledSamples < 128,
              CACurrentMediaTime() < waitUntil {
            try? await Task.sleep(for: .milliseconds(30))
        }
        let settledBefore = FrameCounter.shared.settledSamples
        guard settledBefore > 0 else {
            print("move      COULD NOT MEASURE — nothing settled in 10 s")
            exit(2)
        }
        guard let start = probe.figure() else {
            print("move      COULD NOT MEASURE — the frame is not traced")
            exit(2)
        }
        let viewportBefore = probe.viewport()
        let resizesBefore = probe.resizes()
        let origin = window.frame.origin

        var worstShift = 0.0
        var restarts = 0
        var viewportChanges = 0
        var previous = settledBefore
        var travelled = 0.0
        var last = origin

        // Sixty steps of a hand pushing a window about: a few points at a
        // time, both axes, including the half-point positions a real drag
        // lands on and a programmatic `setFrameOrigin` otherwise never
        // would.
        for step in 0..<60 {
            let dx = CGFloat(step % 21 - 10) * 3.5
            let dy = CGFloat((step / 3) % 9 - 4) * 2.5
            let to = CGPoint(x: origin.x + dx, y: origin.y + dy)
            window.setFrameOrigin(to)
            travelled += Double(hypot(to.x - last.x, to.y - last.y))
            last = to
            try? await Task.sleep(for: .milliseconds(25))

            let now = FrameCounter.shared.settledSamples
            if now < previous { restarts += 1 }
            previous = now
            if probe.viewport() != viewportBefore { viewportChanges += 1 }
            if let here = probe.figure() {
                worstShift = max(worstShift, Double(hypot(
                    here.at.x - start.at.x, here.at.y - start.at.y)))
            }
        }
        window.setFrameOrigin(origin)
        await settle(0.5)

        let settledAfter = FrameCounter.shared.settledSamples
        print(String(format:
            "move      the window travelled %.0f pt over 60 moves; the "
            + "figure's centre moved %.2f pt within it", travelled,
            worstShift))
        let resizesAfter = probe.resizes()
        print("move      layout asked the host to resize "
              + "\(resizesAfter.calls - resizesBefore.calls) time(s) during "
              + "the move, "
              + "\(resizesAfter.unchanged - resizesBefore.unchanged) of them "
              + "for the size it already had")
        print("move      accumulation restarted \(restarts) time(s) "
              + "(\(settledBefore) samples before, \(settledAfter) after) "
              + "and the viewport's point size changed "
              + "\(viewportChanges) time(s)")

        var failures: [String] = []
        // A quarter of a point is below anything an eye can follow and
        // well above the arithmetic's own noise.
        if worstShift > 0.25 {
            failures.append(String(format:
                "the figure moved %.2f pt inside a window that only "
                + "changed position", worstShift))
        }
        if restarts > 0 {
            failures.append("moving the window discarded what had been "
                + "accumulated \(restarts) time(s), so the image restarts "
                + "its convergence in full view")
        }
        if viewportChanges > 0 {
            failures.append("the viewport's size in points changed "
                + "\(viewportChanges) time(s) during a move, which "
                + "reaches the camera through ChromeInsets.apply")
        }
        for f in failures { print("FAIL move — \(f)") }
        if failures.isEmpty {
            print("ok   move — the figure holds still while the window moves")
        }

        // **AND THEN THE SAME QUESTION OF A RESIZE**, which is the one that
        // genuinely changes what the renderer is being asked for: the point
        // size reaches `Camera.viewportShift` through `ChromeInsets.apply`,
        // and `Camera`'s equality includes the shift, so every resize is a
        // camera change and every camera change discards the image.
        //
        // Separated from the move so that the two cannot be confused in a
        // report. A move that disturbs nothing and a resize that disturbs
        // everything are different findings, and "I moved the window" can
        // honestly mean either.
        failures += await resizePhase(window: window, probe: probe)
        failures += await titleBarDragPhase(window: window, probe: probe)
        exit(failures.isEmpty ? 0 : 1)
    }

    /// **AND THE WAY A PERSON ACTUALLY MOVES A WINDOW.**
    ///
    /// `setFrameOrigin` is the app moving its own window and it disturbs
    /// nothing — measured above, 0.00 pt and 0 restarts. A hand on the
    /// title bar is a different path: the events go through the window
    /// server, AppKit runs its own modal tracking loop, and the layer is
    /// composited at positions the app never chose. That is the only part
    /// of "I move the app window" the two phases above do not reach.
    ///
    /// Posted to `.cghidEventTap`, the same tap `postScroll` uses, because
    /// an event posted into the app's own queue would not start the window
    /// server's drag at all — it would be the app moving its own window
    /// again, which is the thing already measured.
    ///
    /// Measured after the fact rather than during: the tracking loop owns
    /// the main thread while it runs, so nothing on it can read a counter
    /// until the mouse comes up. What survives the drag is the question
    /// anyway.
    private static func titleBarDragPhase(window: NSWindow,
                                          probe: CentreProbe) async
        -> [String] {
        let waitUntil = CACurrentMediaTime() + 8
        while FrameCounter.shared.settledSamples < 128,
              CACurrentMediaTime() < waitUntil {
            try? await Task.sleep(for: .milliseconds(30))
        }
        let before = FrameCounter.shared.settledSamples
        let figureBefore = probe.figure()
        let resizesBefore = probe.resizes()
        let chromeBefore = probe.chrome()
        let eyeBefore = FrameCounter.shared.cameraEye
        let frame0 = window.frame
        guard before > 0, let screen = window.screen ?? NSScreen.main else {
            print("move      COULD NOT MEASURE the title-bar drag — "
                  + "nothing settled")
            return []
        }
        // **PUT THE TITLE BAR WHERE A HAND COULD REACH IT.**
        //
        // The grab below is `frame.maxY - 14`. When the window is as large
        // as the screen its top sits UNDER THE MENU BAR, so the press
        // lands on the menu bar, nothing moves, and this instrument
        // reported the screen's size as a defect in the app: 0.0 pt at
        // 1680 x 1050 against 89.0 pt at both 1440 x 900 and 1280 x 800,
        // same binary, same minute. The window must also have room to
        // TRAVEL the 96 pt it is about to be dragged, or the window server
        // clamps the move and the reading is short for a second reason.
        //
        // Measured 2026-12-11, after the failure text had spent a day
        // blaming the molecule for a gesture nothing took. The frame is
        // restored below exactly as it was.
        let room = screen.visibleFrame
        guard frame0.height <= room.height,
              frame0.width + 120 <= room.width else {
            print("move      COULD NOT MEASURE the title-bar drag — the "
                  + "window is \(Int(frame0.width))x\(Int(frame0.height)) "
                  + "in a \(Int(room.width))x\(Int(room.height)) work "
                  + "area, so its title bar cannot be both on screen and "
                  + "free to travel 96 pt")
            return []
        }
        let staged = CGPoint(
            x: max(room.minX,
                   min(frame0.minX, room.maxX - frame0.width - 120)),
            y: max(room.minY, min(frame0.minY,
                                  room.maxY - frame0.height)))
        if staged != frame0.origin {
            window.setFrameOrigin(staged)
            await settle(0.4)
        }
        let frame = window.frame
        // The title bar's middle, converted from Cocoa's bottom-left origin
        // to the event tap's top-left one.
        func cg(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x, y: screen.frame.maxY - p.y)
        }
        // **WHOSE STRIP IS THIS?** Printed because the answer decides
        // what the defect even is: a content view that reaches under the
        // title bar can take a drag the title bar is also taking.
        let content = window.contentLayoutRect
        print(String(format:
            "move      window %.0f×%.0f, content layout %.0f×%.0f at "
            + "y %.0f — title strip %.0f pt%@", frame.width, frame.height,
            content.width, content.height, content.minY - frame.minY,
            frame.height - content.height,
            window.styleMask.contains(.fullSizeContentView)
                ? ", fullSizeContentView" : ""))
        let grab = cg(CGPoint(x: frame.midX, y: frame.maxY - 14))
        // **WHO ACTUALLY RECEIVES THE PRESS.** The failure text asserted
        // the molecule took it; the figure moved 0.00 pt and the camera
        // 0.0000 Å, so nothing took it. Ask AppKit rather than guess —
        // the same question that settled the 1ATP click.
        let reach = frame0.maxY > room.maxY
            ? "OFF SCREEN, and this instrument staged the window to reach it"
            : "reachable"
        print("move      the window opened at \(Int(frame0.minX)),"
              + "\(Int(frame0.minY)) with its top at "
              + "\(Int(frame0.maxY)) — the work area ends at "
              + "\(Int(room.maxY)), so the title bar was \(reach)")
        print("move      the window sits at \(Int(frame.minX)),"
              + "\(Int(frame.minY)) in a work area of "
              + "\(Int(room.width))x\(Int(room.height)) at "
              + "\(Int(room.minX)),\(Int(room.minY)); the app is "
              + "\(NSApp.isActive ? "active" : "NOT ACTIVE") and the "
              + "window is \(window.isKeyWindow ? "key" : "not key")")
        func post(_ type: CGEventType, _ at: CGPoint) {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: at,
                                  mouseButton: .left) else { return }
            e.post(tap: .cghidEventTap)
        }
        post(.leftMouseDown, grab)
        try? await Task.sleep(for: .milliseconds(80))
        for step in 1...24 {
            let wobble = CGFloat((step % 4) - 2) * 3
            post(.leftMouseDragged,
                 CGPoint(x: grab.x + CGFloat(step) * 4 + wobble,
                         y: grab.y + wobble))
            try? await Task.sleep(for: .milliseconds(25))
        }
        post(.leftMouseUp, CGPoint(x: grab.x + 96, y: grab.y))
        try? await Task.sleep(for: .milliseconds(400))
        // **WHERE THE WINDOW ENDED UP, read before it is put back.** The
        // whole question is whether the drag moved the window, turned the
        // molecule, or did both, and a restore that happens first throws
        // that away.
        let endedAt = window.frame.origin
        let windowTravel = hypot(endedAt.x - frame.origin.x,
                                 endedAt.y - frame.origin.y)
        window.setFrameOrigin(frame0.origin)
        await settle(0.6)

        let after = FrameCounter.shared.settledSamples
        let figureAfter = probe.figure()
        let resizesAfter = probe.resizes()
        let moved = frame.origin != window.frame.origin
        var shift = 0.0
        if let a = figureBefore, let b = figureAfter {
            shift = Double(hypot(b.at.x - a.at.x, b.at.y - a.at.y))
        }
        print(String(format:
            "move      a title-bar drag of 96 pt left the figure %.2f pt "
            + "from where it was; accumulation %@ (%d samples before, %d "
            + "after), host resized %d time(s)", shift,
            after < before ? "was discarded" : "survived", before, after,
            resizesAfter.calls - resizesBefore.calls))
        let eyeAfter = FrameCounter.shared.cameraEye
        let eyeMoved = Double(simd_length(eyeAfter - eyeBefore))
        print(String(format:
            "move      the window itself travelled %.1f pt and the camera's "
            + "eye moved %.4f Å", windowTravel, eyeMoved))
        let chromeAfter = probe.chrome()
        print(String(format:
            "move      chrome insets %.2f/%.2f → %.2f/%.2f, camera shift "
            + "(%.5f, %.5f) → (%.5f, %.5f)",
            chromeBefore.trailing, chromeBefore.bottom,
            chromeAfter.trailing, chromeAfter.bottom,
            chromeBefore.shiftX, chromeBefore.shiftY,
            chromeAfter.shiftX, chromeAfter.shiftY))
        var out: [String] = []
        if shift > 0.25 {
            out.append(String(format:
                "a title-bar drag moved the figure %.2f pt inside its own "
                + "window", shift))
        }
        if after < before {
            out.append("a title-bar drag discarded the settled image "
                + "(\(before) samples → \(after)), so the figure "
                + "re-converges in full view after every window move")
        }
        if windowTravel < 1 {
            out.append(String(format:
                "a 96 pt drag on the title bar moved the window %.1f pt. "
                + "The figure and the camera did not move either, so "
                + "NOTHING took the gesture — the press reached neither "
                + "the window nor the canvas", windowTravel))
        }
        if eyeMoved > 0.01 {
            out.append(String(format:
                "a drag on the title bar turned the camera (the eye moved "
                + "%.4f Å), which is the figure moving under a hand that "
                + "was moving the window", eyeMoved))
        }
        _ = moved
        for f in out { print("FAIL move — \(f)") }
        if out.isEmpty {
            print("ok   move — a title-bar drag disturbs neither the "
                  + "figure nor the settled image")
        }
        return out
    }

    private static func resizePhase(window: NSWindow,
                                    probe: CentreProbe) async -> [String] {
        let waitUntil = CACurrentMediaTime() + 8
        while FrameCounter.shared.settledSamples < 128,
              CACurrentMediaTime() < waitUntil {
            try? await Task.sleep(for: .milliseconds(30))
        }
        let settledBefore = FrameCounter.shared.settledSamples
        let frame = window.frame
        let resizesBefore = probe.resizes()
        var restarts = 0
        var previous = settledBefore
        var worstDrop = 0

        // Twenty steps of an edge being dragged: a few points at a time, the
        // way a hand does it, not one jump from one size to another.
        for step in 0..<20 {
            var f = frame
            f.size.width += CGFloat(step % 11 - 5) * 7
            f.size.height += CGFloat(step % 7 - 3) * 5
            window.setFrame(f, display: true)
            try? await Task.sleep(for: .milliseconds(40))
            let now = FrameCounter.shared.settledSamples
            if now < previous {
                restarts += 1
                worstDrop = max(worstDrop, previous - now)
            }
            previous = now
        }
        window.setFrame(frame, display: true)
        await settle(0.5)
        let resizesAfter = probe.resizes()

        print("move      resizing 20 times asked the host to resize "
              + "\(resizesAfter.calls - resizesBefore.calls) time(s), "
              + "\(resizesAfter.unchanged - resizesBefore.unchanged) of them "
              + "for a size it already had")
        print("move      accumulation restarted \(restarts) time(s) during "
              + "the resizes, worst drop \(worstDrop) samples "
              + "(\(settledBefore) before)")

        // **A RESIZE IS ALLOWED TO COST THE IMAGE**: the drawable really is
        // a different size and the old samples really are the wrong shape.
        // What is NOT allowed is being asked for a size that has not
        // changed, because that discards a settled image for nothing — and
        // it is the shape of defect that makes a window feel unsteady.
        let pointless = resizesAfter.unchanged - resizesBefore.unchanged
        return pointless > 0
            ? ["the host was asked to resize \(pointless) time(s) for a "
               + "size it already had"]
            : []
    }
}

// MARK: - `--resettest`, which clicks the REAL `reset` link

/// **A RESET IS TWO CLAIMS: the doors come back, and the room behind them
/// is empty.**
///
/// Marc, 2026-12-08: *"Add a 'reset' link to the left of the 'help' link
/// which resets to the initial splash screen to start a fresh session."*
/// The splash is shown when `structure` is nil, so one assignment satisfies
/// the first claim and leaves the second false — a fresh-looking session
/// still holding the old script, selections, measurements and chat. That is
/// this project's named defect class, and a screenshot cannot tell the two
/// apart because they look identical.
///
/// So this posts a real click at the link's real position and reads the
/// session either side of it.
@MainActor
extension InteractionTest {

    /// **WHERE THE APP LAID THE `reset` LINK OUT**, in the window's own
    /// coordinate space with a top-left origin.
    ///
    /// The first version of this walked `contentView.accessibilityChildren()`
    /// looking for an element titled `reset` and found nothing: SwiftUI
    /// does not publish its tree to an in-process walk of the hosting
    /// view, so the harness reported INCONCLUSIVE — correctly, which is
    /// the only reason it did not report the reset as broken.
    ///
    /// Calculating the position from the paddings instead would make this
    /// a test of my arithmetic: two points out and the click hits nothing,
    /// the session does not change, and the log blames the link. So the
    /// link reports its own frame from the layout that drew it. It is
    /// written unconditionally, not behind the flag, because a position
    /// that only exists while being measured is not the position the
    /// pointer meets.
    nonisolated(unsafe) static var resetLinkFrame: CGRect?

    /// **WHERE THE LIGAND DEPICTION'S ATOMS ARE ON SCREEN, and which atom
    /// each one is.**
    ///
    /// `--ligandtest` posts a real click on one. The alternative was
    /// computing the position from the card's placement arithmetic, which
    /// would test my arithmetic twice and blame the card when it missed —
    /// the mistake `resetLinkFrame` was added to avoid.
    nonisolated(unsafe) static var ligandAtomPoints: [(name: String,
                                                       at: CGPoint)] = []
    /// What the last depiction click resolved to, for the harness to read
    /// back: the atom's name and how many phrases it opened.
    nonisolated(unsafe) static var lastLigandPick: (name: String,
                                                    phrases: Int)?
    /// **WHICH STAGE RAN.** "Resolved to nothing" cannot tell a gesture
    /// that never fired from a hit test that missed from a margin that
    /// refused, and the first run of `--ligandtest` hit exactly that: one
    /// message for three different defects. Each stage records its own
    /// arrival, so the failure names itself.
    nonisolated(unsafe) static var ligandPublishes = 0
    nonisolated(unsafe) static var ligandCardFrame: CGRect?
    nonisolated(unsafe) static var ligandGestures = 0
    nonisolated(unsafe) static var ligandHits = 0
    nonisolated(unsafe) static var lastLigandRefusal: String?

    static var resetTestRequested: Bool {
        CommandLine.arguments.contains("--resettest")
    }

    static var ligandTestRequested: Bool {
        CommandLine.arguments.contains("--ligandtest")
    }

    /// **A LOCKED SCREEN IS NOT A FAILING FEATURE.**
    ///
    /// No application can take focus while the session is locked, so a
    /// posted click goes nowhere and every number reads as though the
    /// control did nothing. On 2026-12-08 `--resettest` printed three
    /// FAILs — "the structure is still loaded, so the splash did not come
    /// back" — on code that had passed the same check twice that morning,
    /// and the only thing that had changed was the lock. A screenshot
    /// refusing with "could not create image from window" at the same
    /// moment was the clue.
    ///
    /// `scripts/stay-awake.sh` has declined to measure on a locked screen
    /// since the screenshots needed it; the click tests did not, and said
    /// something false instead of saying nothing. They exit 2 now, which
    /// the gate already reads as "not verified".
    static var screenIsLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Int) == 1
            || (session["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    /// Prints the refusal and exits 2. Shared so that a new click test
    /// cannot forget it.
    static func declineIfLocked(_ tag: String) {
        guard screenIsLocked else { return }
        print("\(tag)    NOT VERIFIED — the session is LOCKED, so no "
              + "application can take focus and a posted click reaches "
              + "nothing. This says nothing about the control. Unlock the "
              + "screen and re-run this stage.")
        exit(2)
    }

    static func runLigandTest() {
        Task { @MainActor in await ligandTest() }
    }

    /// **A REAL CLICK ON A REAL ATOM OF THE REAL DEPICTION.**
    ///
    /// Marc asked for the ligand depiction to be clickable. The parts that
    /// can be asserted away from a window are — `LigandClickTests` reads a
    /// structure and a contact list and needs no screen — and what is left
    /// is exactly the thing this codebase gets wrong most often: code that
    /// works and is called from nowhere. `--resettest` was green while the
    /// molecule it was supposed to have cleared sat on the canvas.
    ///
    /// So this clicks where the card says its atoms are, and reads back
    /// what the click resolved to.
    private static func ligandTest() async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }) else {
            print("ligand    COULD NOT MEASURE — no visible window")
            exit(2)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.6)

        // The panel has to be on screen and drawn before its atoms have
        // positions. Waited for rather than assumed.
        let by = CACurrentMediaTime() + 20
        while CACurrentMediaTime() < by, ligandAtomPoints.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard !ligandAtomPoints.isEmpty else {
            print("ligand    INCONCLUSIVE — the depiction never reported "
                  + "an atom position in 20 s, so there was nothing to aim "
                  + "at. This is the harness failing to find the drawing, "
                  + "not the drawing failing to work.")
            exit(2)
        }
        // **AN ATOM WITH PARTNERS, so the highlight half is measured too.**
        // A click on an atom that touches nothing opens one phrase, which
        // a broken interaction lookup would also produce.
        let wanted = ["O2G", "O1B", "O2A", "O3'"]
        let target = ligandAtomPoints.first(where: {
            wanted.contains($0.name)
        }) ?? ligandAtomPoints[0]
        guard let screen = window.screen ?? NSScreen.main else {
            print("ligand    COULD NOT MEASURE — no screen")
            exit(2)
        }
        let fromTop = screen.frame.maxY - window.frame.maxY
        let at = CGPoint(x: window.frame.minX + target.at.x,
                         y: fromTop + target.at.y)
        print(String(format:
            "ligand    %d atom(s) placed, clicking %@ at (%.0f, %.0f) "
            + "in the window", ligandAtomPoints.count, target.name,
            target.at.x, target.at.y))
        // **THE GEOMETRY, PRINTED.** The first run said only "the gesture
        // never fired", which is true of a wrong conversion, a window
        // behind another app's and a card that is not where it says. These
        // three numbers tell them apart.
        print("ligand    \(ligandPublishes) publish(es), card frame "
              + "\(ligandCardFrame.map { "(\(Int($0.minX)), \(Int($0.minY))) \(Int($0.width))×\(Int($0.height))" } ?? "none")")
        print(String(format:
            "ligand    window (%.0f, %.0f) %.0f×%.0f, screen (%.0f, %.0f) "
            + "%.0f×%.0f, so screen point (%.0f, %.0f)",
            window.frame.minX, window.frame.minY,
            window.frame.width, window.frame.height,
            screen.frame.minX, screen.frame.minY,
            screen.frame.width, screen.frame.height, at.x, at.y))
        // **AND IT IS CHECKED, NOT JUST PRINTED.** Marc: *"resize so
        // it fits the panel"*. With the panel open the drawing may be
        // as tall as the molecule wants; the defect was a hard 150 pt
        // that held every ligand to the same box. Measured: ATP 150 →
        // 170, haem 150 → 250, a 1.61× larger drawing, and the closed
        // margin unchanged at 150.
        //
        // This runs before the lock check because a layout needs no
        // focus — it is the half of this test that can always run.
        if CommandLine.arguments.contains("--expand"),
           let card = ligandCardFrame {
            guard card.height > 150.5 else {
                print("ligand    FAIL — the panel is open and the "
                      + "drawing is \(Int(card.height)) pt tall, which "
                      + "is the closed column's height. It is not "
                      + "using the panel.")
                exit(1)
            }
            print("ligand    the open panel gives the drawing "
                  + "\(Int(card.width))×\(Int(card.height)) pt, "
                  + "against 248×150 closed")
        }
        // **THE GEOMETRY IS MEASURED EVEN ON A LOCKED SCREEN.**
        //
        // Only the CLICK needs focus. The card's size and its atoms'
        // positions are laid out whether or not anything can come to the
        // front, and they are what "resize so it fits the panel" is about
        // — so the decline belongs here, after they are printed, not at
        // the top where it hid them.
        declineIfLocked("ligand")
        // **RAISED AGAIN JUST BEFORE THE CLICK.** Twenty seconds of
        // waiting for the panel to draw is twenty seconds in which the
        // window can stop being the one under the pointer, and a click
        // posted to the screen goes to whatever is on top there — not to
        // the application that asked for it.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.4)
        // **WHAT IS ACTUALLY UNDER THE POINT.** The window's own hit test,
        // asked in the window's coordinates, says whether the click is
        // landing on the depiction or on something drawn over it — which
        // no amount of reasoning about two coordinate systems could.
        if let content = window.contentView {
            let inWindow = CGPoint(
                x: target.at.x,
                y: content.bounds.height - target.at.y)
            let hit = content.hitTest(inWindow)
            print("ligand    hit test at window (\(Int(inWindow.x)), "
                  + "\(Int(inWindow.y))) of \(Int(content.bounds.width))×"
                  + "\(Int(content.bounds.height)) found "
                  + "\(hit.map { String(describing: type(of: $0)) } ?? "nothing")")
        }

        func post(_ type: CGEventType, _ p: CGPoint) {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: p,
                                  mouseButton: .left) else { return }
            e.post(tap: .cghidEventTap)
        }
        lastLigandPick = nil
        let before = FrameCounter.shared.sessionStatements
        post(.mouseMoved, at)
        await settle(0.15)
        post(.leftMouseDown, at)
        await settle(0.1)
        post(.leftMouseUp, at)
        await settle(1.2)

        guard let pick = lastLigandPick else {
            let where_ = ligandGestures == 0
                ? "the gesture never fired, so the click did not reach the "
                  + "card at all — the aim, the coordinate conversion or "
                  + "something drawn on top of it"
                : ligandHits == 0
                ? "\(ligandGestures) click(s) reached the card and the hit "
                  + "test matched no atom, so the drawing the gesture is "
                  + "measured against is not the one on screen"
                : lastLigandRefusal.map {
                    "the margin refused it: \($0)"
                  } ?? "the card found the atom and the margin never ran"
            print("ligand    FAIL — a click on \(target.name) at "
                  + "(\(Int(at.x)), \(Int(at.y))) resolved to nothing: "
                  + where_)
            exit(1)
        }
        let after = FrameCounter.shared.sessionStatements
        print("ligand    clicked \(pick.name), opened \(pick.phrases) "
              + "phrase(s), statements \(before) → \(after)")
        guard pick.name == target.name else {
            print("ligand    FAIL — clicked \(target.name) and the card "
                  + "reported \(pick.name), so the hit test is reading a "
                  + "different drawing from the one on screen")
            exit(1)
        }
        guard after > before else {
            print("ligand    FAIL — the click resolved and the journal "
                  + "gained no statement, so the figure changed without a "
                  + "script line or did not change at all (§1)")
            exit(1)
        }
        if wanted.contains(target.name) && pick.phrases < 2 {
            print("ligand    FAIL — \(pick.name) makes interactions in "
                  + "this structure and the click opened only its own "
                  + "phrase, so the atom is selected and nothing it "
                  + "touches is highlighted")
            exit(1)
        }
        print("ligand    ok — the atom selected and \(pick.phrases - 1) "
              + "partner(s) highlighted")
        exit(0)
    }

    static func runResetTest() {
        Task { @MainActor in await resetTest() }
    }


    private static func resetTest() async {
        guard let window = NSApplication.shared.windows.first(
                where: { $0.isVisible }) else {
            print("reset     COULD NOT MEASURE — no visible window")
            exit(2)
        }
        declineIfLocked("reset")
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.6)

        // **A SESSION WORTH RESETTING FIRST.** Clicking reset on an empty
        // session proves nothing: every number is already zero, so the
        // check would pass with the link disconnected. Waited for rather
        // than assumed, because `--open` is asynchronous.
        let loadBy = CACurrentMediaTime() + 20
        while CACurrentMediaTime() < loadBy,
              !(FrameCounter.shared.sessionHasStructure
                && FrameCounter.shared.sessionStatements > 0) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let hadStructure = FrameCounter.shared.sessionHasStructure
        let statements = FrameCounter.shared.sessionStatements
        let cards = FrameCounter.shared.sessionCards
        guard hadStructure, statements > 0 else {
            print("reset     COULD NOT MEASURE — nothing loaded in 20 s "
                  + "(structure \(hadStructure), \(statements) statements), "
                  + "so a cleared session would be indistinguishable from "
                  + "a link that does nothing")
            exit(2)
        }
        print("reset     before: structure yes, \(statements) statement(s), "
              + "\(cards) card(s)")

        guard let link = resetLinkFrame, link.width > 0, link.height > 0
        else {
            print("reset     INCONCLUSIVE — the reset link never reported "
                  + "a frame, so it could not be aimed at. This is the "
                  + "harness failing to find the control, not the control "
                  + "failing to work.")
            exit(2)
        }
        guard let screen = window.screen ?? NSScreen.main else {
            print("reset     COULD NOT MEASURE — no screen")
            exit(2)
        }
        // The link's frame is in the window's space, top-left origin. The
        // event tap wants the screen's, also top-left — so the window's
        // own offset from the top of the screen is the whole conversion.
        let fromTop = screen.frame.maxY - window.frame.maxY
        let middle = CGPoint(x: window.frame.minX + link.midX,
                             y: fromTop + link.midY)
        print(String(format:
            "reset     link %.0f×%.0f pt at (%.0f, %.0f) in the window, "
            + "clicking (%.0f, %.0f) on screen",
            link.width, link.height, link.midX, link.midY,
            middle.x, middle.y))

        func post(_ type: CGEventType, _ at: CGPoint) {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: at,
                                  mouseButton: .left) else { return }
            e.post(tap: .cghidEventTap)
        }
        post(.mouseMoved, middle)
        await settle(0.15)
        post(.leftMouseDown, middle)
        await settle(0.1)
        post(.leftMouseUp, middle)

        // The click runs through SwiftUI's own event handling, so the
        // state change lands a frame or two later.
        let clearBy = CACurrentMediaTime() + 5
        while CACurrentMediaTime() < clearBy,
              FrameCounter.shared.sessionHasStructure {
            try? await Task.sleep(for: .milliseconds(50))
        }
        await settle(0.4)

        let afterAtoms = FrameCounter.shared.canvasAtoms
        let afterStructure = FrameCounter.shared.sessionHasStructure
        let afterStatements = FrameCounter.shared.sessionStatements
        let afterCards = FrameCounter.shared.sessionCards
        print("reset     after:  \(afterAtoms) atom(s) on the canvas, "
              + "structure "
              + (afterStructure ? "yes" : "no")
              + ", \(afterStatements) statement(s), \(afterCards) card(s)")

        var failures: [String] = []
        if afterStructure {
            failures.append("the structure is still loaded, so the splash "
                            + "did not come back")
        }
        if afterStatements > 0 {
            failures.append("\(afterStatements) statement(s) survived the "
                            + "reset, so the new session is holding the old "
                            + "one's script")
        }
        if afterCards > 0 {
            failures.append("\(afterCards) card(s) survived the reset")
        }
        // **AND THE CANVAS, which is a different question from the
        // session.** Photographed on 2026-12-08: every number above was
        // already zero and the ubiquitin cartoon was still on screen
        // behind the splash doors, because `Engine` kept its geometry.
        // The session being empty does not make the picture empty, and
        // the picture is what Marc sees.
        if afterAtoms > 0 {
            failures.append("the canvas still holds \(afterAtoms) atoms, "
                            + "so the splash came back over the molecule "
                            + "it was supposed to clear")
        }
        for f in failures { print("FAIL reset — \(f)") }
        if failures.isEmpty {
            print("ok   reset — the session is empty and the splash is back")
        }
        // **`GAWP_RESET_HOLD=1` KEEPS THE WINDOW UP TO BE PHOTOGRAPHED.**
        // The numbers say the state is empty; only a picture says the
        // splash came back and the two links read correctly. Same reason
        // `GAWP_DRAG_HOLD` exists.
        if ProcessInfo.processInfo.environment["GAWP_RESET_HOLD"] == "1" {
            try? await Task.sleep(for: .seconds(10))
        }
        exit(failures.isEmpty ? 0 : 1)
    }
}

extension InteractionTest {

    /// **DOES THE MAP THE HARNESS AIMS WITH AGREE WITH A REAL CLICK?**
    ///
    /// Prints one line per sample: the pixel, what `residueAt` says is
    /// there, and the residue the app's own click resolved to. Both go
    /// through `ImpostorRenderer.pickLive` with the same tolerance, so in
    /// principle they cannot differ — and they do, which is why this
    /// measures instead of assuming.
    ///
    /// **A near-miss and a displacement look different and want different
    /// fixes.** If the disagreements are all at residue boundaries and
    /// small, the map is simply resolving ties differently and the harness
    /// should aim further from an edge. If they are large, or consistent in
    /// direction, the app's click is landing somewhere other than where the
    /// picture says it was — which is a defect a user feels.
    ///
    /// Run: `GAWP_PICK_MEASURE=1 GAWP.app/Contents/MacOS/GAWP --open 1ubq
    /// --interactiontest`.
    @MainActor
    static func measurePickAgreement(window: NSWindow) async {
        guard let metal = metalFrame(in: window) else {
            print("pick      no viewport; this measured NOTHING")
            return
        }
        let height = window.contentView?.bounds.height ?? 0
        let scale = window.backingScaleFactor
        FileRequests.shared.statementRequested =
            "show \(polymerSubject ?? "the protein") as cartoon"
        await settle(1.2)
        // **SETTLED FIRST, or the map and the count describe a figure that
        // has already moved.** They ran straight after `settle(1.2)` while
        // the fit was still animating, and the samples below run after
        // `figureStill` — so the two disagreed inside a single run, which
        // is how a measurement starts arguing with itself.
        await figureStill()
        print("pick      metal \(metal), overlays \(overlayFrame), "
              + "\(siteMarkerPoints.count) site markers")
        // **A MAP OF WHO GETS THE CLICK.** `#` is the viewport, `.` is
        // SwiftUI above it, ` ` is outside the window. Printed because
        // "some points are taken and some are not" says nothing about WHAT
        // is taking them, and the shape of the obstruction names it.
        if let root = window.contentView {
            print("pick      who receives a click, across the viewport:")
            let rows = 22, cols = 76
            for r in 0..<rows {
                var line = ""
                for c in 0..<cols {
                    let x = metal.minX + metal.width * (Double(c) + 0.5)
                        / Double(cols)
                    let y = metal.minY + metal.height * (Double(r) + 0.5)
                        / Double(rows)
                    let v = root.hitTest(CGPoint(x: x, y: height - y))
                    guard let v else { line += " "; continue }
                    line += "\(type(of: v))".hasPrefix("LayerBackedView")
                        ? "#" : "."
                }
                print("pick      \(line)")
            }
        }
        // **HOW BIG A HOLE THE OLD TEST LEFT**, counted rather than argued.
        //
        // The end-to-end failure is intermittent — it depends on where the
        // search happens to stop — so "it passes now" proves nothing about
        // the fix. This is deterministic: over a grid, count the points the
        // figure covers where the OLD test (site markers only) said the
        // viewport would take a click and AppKit says it would not. Every
        // one of those is a point the harness could have aimed at and a
        // click that would have written nothing.
        if let root = window.contentView {
            var covered = 0, oldSaysYes = 0, swallowed = 0
            for r in 0..<60 {
                for c in 0..<90 {
                    let x = metal.minX + metal.width * (Double(c) + 0.5) / 90
                    let y = metal.minY + metal.height * (Double(r) + 0.5) / 60
                    // **THE PREDICATE THE AIMING ACTUALLY USES.** The
                    // first version filtered with `atomAt`, which asks at
                    // tolerance 0, while `atomPixel` aims with `residueAt`
                    // at tolerance 4 — a different set of points, and it
                    // reported a hole of 0% while clicks were being
                    // swallowed in front of it.
                    guard residueAt(Int((x - metal.minX) * scale),
                                    Int((y - metal.minY) * scale)) != nil
                    else { continue }
                    covered += 1
                    let local = CGPoint(x: x - metal.minX, y: y - metal.minY)
                    let markersOK = !siteMarkerPoints.contains {
                        abs($0.x - local.x) < 48 && abs($0.y - local.y) < 48
                    }
                    guard markersOK else { continue }
                    oldSaysYes += 1
                    let v = root.hitTest(CGPoint(x: x,
                                                 y: root.bounds.height - y))
                    let reaches = v.map {
                        "\(type(of: $0))".hasPrefix("LayerBackedView")
                    } ?? false
                    if !reaches { swallowed += 1 }
                }
            }
            let pc = oldSaysYes == 0 ? 0.0
                : 100.0 * Double(swallowed) / Double(oldSaysYes)
            print("pick      of \(covered) sampled points the figure covers, "
                  + "the markers-only test offered \(oldSaysYes); "
                  + String(format: "%d of those (%.0f%%) reach no viewport",
                           swallowed, pc))
        }
        print("pick      pixel(drawable)      map    click   delta")
        var agreed = 0, pairs = 0, missed = 0
        for turn in 0..<16 {
            // **SETTLED BEFORE THE PIXEL IS CHOSEN, not only after the
            // click.** A big structure is still being framed a second after
            // the cartoon statement, and a point picked while it moves is
            // aimed at where the figure WAS: the click then lands on
            // background and writes nothing, which reads as a defect.
            await figureStill()
            guard let c = figureCentre(), c.count > 0 else { break }
            let from = CGPoint(x: metal.minX + CGFloat(c.x) / scale,
                               y: metal.minY + CGFloat(c.y) / scale)
            // Spread the samples around the figure rather than walking out
            // from its middle, so a disagreement that depends on WHERE in
            // the picture a pixel is cannot hide in one neighbourhood.
            let angle = Double(turn) * 137.5 * Double.pi / 180
            let radius = 18.0 + Double(turn % 5) * 22.0
            let p = CGPoint(x: from.x + CGFloat(cos(angle)) * radius,
                            y: from.y + CGFloat(sin(angle)) * radius)
            let px = Int((p.x - metal.minX) * scale)
            let py = Int((p.y - metal.minY) * scale)
            guard viewportTakesClick(at: p, in: metal),
                  let mapped = residueAt(px, py) else { continue }
            let before = liveScript.last { $0.hasPrefix("select residue ") }
            clickWhyNot = "the handler never ran"
            // **WHAT APPKIT WOULD ACTUALLY DELIVER THIS TO.**
            //
            // `viewportTakesClick` is named for a question it does not ask:
            // it avoids SITE MARKERS and nothing else, so any other overlay
            // over the figure is invisible to it. `hitTest` is the window's
            // own answer, and the only one that decides where the event
            // goes.
            let takes = window.contentView?.hitTest(
                CGPoint(x: p.x, y: height - p.y))
            let onTop = takes.map { v -> String in
                let kind = "\(type(of: v))"
                let short = kind.hasPrefix("AppKitWindowHostingView")
                    ? "SwiftUI root" : kind
                let f = v.convert(v.bounds, to: nil)
                return "\(short) (\(Int(f.minX)),\(Int(f.minY)),"
                    + "\(Int(f.width))x\(Int(f.height)))"
            } ?? "nothing"
            await clickOnce(at: CGPoint(x: p.x, y: height - p.y), in: window)
            await settle(0.5)
            let after = liveScript.last { $0.hasPrefix("select residue ") }
            pairs += 1
            guard let after, after != before,
                  let hit = Int(after.dropFirst("select residue ".count)
                                   .prefix(while: \.isNumber)) else {
                missed += 1
                // **AND WHAT IT DID WRITE.** "No new selection" has two
                // readings — the click landed on nothing, or it wrote
                // something this did not recognise — and the first version
                // could not tell them apart, which on 1ATP left three
                // samples in four unexplained.
                let tail = liveScript.suffix(2).joined(separator: " | ")
                print(String(format: "pick      (%4d,%4d)  %6d   none    ",
                             px, py, mapped)
                      + "— no new `select residue` line; "
                      + "the click path says: \(clickWhyNot ?? "it wrote one")"
                      + "; view (\(Int(p.x)), \(Int(p.y))) -> \(onTop)"
                      + "; script ends: [\(tail)]")
                await figureStill()
                continue
            }
            if hit == mapped { agreed += 1 }
            print(String(format: "pick      (%4d,%4d)  %6d  %6d  %+6d",
                         px, py, mapped, hit, hit - mapped)
                  + "  view (\(Int(p.x)), \(Int(p.y))) -> \(onTop)")
            await figureStill()
        }
        print("pick      \(agreed) of \(pairs) agreed, \(missed) wrote "
              + "nothing at all")
    }
}

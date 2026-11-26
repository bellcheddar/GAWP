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
import GAWPRender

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

    /// Asserts the centre of the canvas hit-tests to the Metal view rather
    /// than to a piece of chrome lying over it.
    ///
    /// This is the cheaper, more direct form of the test above: it asks
    /// AppKit which view would receive the click, so the answer names the
    /// culprit instead of only reporting that nothing happened.
    static func centreBelongsToTheViewport(window: NSWindow) -> Result {
        guard let root = window.contentView else {
            return Result(name: "the canvas centre takes the click",
                          passed: false, note: "no content view")
        }
        let mid = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
        guard let hit = root.hitTest(mid) else {
            return Result(name: "the canvas centre takes the click",
                          passed: false, note: "nothing hit-tested at all")
        }
        // The Metal view is an NSView hosting a CAMetalLayer. Chrome is
        // SwiftUI's own hosting views, which do not carry one.
        let isMetal = hit.layer is CAMetalLayer
            || hit.subviews.contains { $0.layer is CAMetalLayer }
            || String(describing: type(of: hit)).contains("Metal")
        return Result(
            name: "the canvas centre takes the click", passed: isMetal,
            note: isMetal
                ? "the viewport receives it (\(type(of: hit)))"
                : "A PIECE OF CHROME IS OVER THE MOLECULE: the click at the "
                  + "centre of the canvas lands on \(type(of: hit)), not the "
                  + "Metal view.")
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
    ///     measures, which is exactly half the 280 pt margin;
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
    static func run(window: NSWindow, camera: @escaping () -> Camera) {
        Task { @MainActor in
            await runChecks(window: window, camera: camera)
        }
    }

    /// Sleeps, which yields to the application's event loop. The whole
    /// harness depends on this being a suspension and not a spin.
    static func settle(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    private static func runChecks(window: NSWindow,
                                  camera: @escaping () -> Camera) async {
        // **ACTIVE AND KEY FIRST.** An inactive application's event queue is
        // not read by SwiftUI's monitor, so every posted event is discarded
        // and every check below reports that the app ignored a mouse it
        // never saw. See `post`.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        await settle(0.3)
        var results = [oneViewportRectangle(window: window)]
        results.append(centreBelongsToTheViewport(window: window))
        results.append(await dragRotatesTheCamera(window: window,
                                                  camera: camera))
        results.append(await sequenceClickSelectsItsOwnResidue(window: window))
        results.append(await lassoRoundTheMoleculeSelectsIt(window: window))
        for r in results {
            print("\(r.passed ? "ok  " : "FAIL") \(r.name) — \(r.note)")
        }
        let failed = results.filter { !$0.passed }.count
        print("interaction \(results.count - failed)/\(results.count) passed")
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
    private static func post(_ type: NSEvent.EventType, at p: CGPoint,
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
        await settle(0.4)
        let height = view.bounds.height
        let centre = CGPoint(x: metal.midX, y: height - metal.midY)
        let radius: CGFloat = 90
        func onCircle(_ i: Int, of n: Int) -> CGPoint {
            let a = 2 * Double.pi * Double(i) / Double(n)
            return CGPoint(x: centre.x + radius * CGFloat(cos(a)),
                           y: centre.y + radius * CGFloat(sin(a)))
        }
        statements.removeAll()
        post(.leftMouseDown, at: onCircle(0, of: 24), in: window)
        await settle(0.06)
        for i in 1...24 {
            post(.leftMouseDragged, at: onCircle(i, of: 24), in: window)
            await settle(0.02)
        }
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
            name: name, passed: oneLine && selected && !tookHidden,
            note: tookHidden
                ? "IT SELECTS WHAT IS NOT THERE: after `hide everything` the "
                  + "same loop wrote "
                  + afterHiding.joined(separator: " / ")
                : oneLine && selected
                ? "one line: `\(last)`, and the same loop over a hidden "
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

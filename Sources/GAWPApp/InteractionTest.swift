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
                                     camera: @escaping () -> Camera) -> Result {
        let before = camera()
        guard let view = window.contentView else {
            return Result(name: "drag rotates the camera", passed: false,
                          note: "the window has no content view")
        }
        let b = view.bounds
        let mid = CGPoint(x: b.midX, y: b.midY)
        // A SHORT DRAG, in several steps. One big jump can be coalesced or
        // read as a click; a gesture recogniser needs movement over time.
        post(.leftMouseDown, at: mid, in: window)
        for step in 1...6 {
            let p = CGPoint(x: mid.x + CGFloat(step) * 12, y: mid.y)
            post(.leftMouseDragged, at: p, in: window)
        }
        post(.leftMouseUp, at: CGPoint(x: mid.x + 72, y: mid.y), in: window)
        // Let the run loop deliver them.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let after = camera()
        // THE CAMERA'S ORIENTATION, not its position: an orbit changes where
        // the camera looks from while the target stays put.
        let moved = after.eye != before.eye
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
                ? "eye moved \(shortly(before.eye)) → \(shortly(after.eye))"
                : "THE CAMERA DID NOT MOVE — a drag across the middle of the "
                  + "canvas did nothing. Something above the viewport is "
                  + "taking the mouse-down: look for a gesture or a "
                  + "background attached after an infinite frame.")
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

    static func run(window: NSWindow, camera: @escaping () -> Camera) -> Never {
        var results = [centreBelongsToTheViewport(window: window)]
        results.append(dragRotatesTheCamera(window: window, camera: camera))
        for r in results {
            print("\(r.passed ? "ok  " : "FAIL") \(r.name) — \(r.note)")
        }
        let failed = results.filter { !$0.passed }.count
        print("interaction \(results.count - failed)/\(results.count) passed")
        exit(failed == 0 ? 0 : 1)
    }

    // MARK: posting events

    private static func post(_ type: NSEvent.EventType, at p: CGPoint,
                             in window: NSWindow) {
        guard let e = NSEvent.mouseEvent(
            with: type, location: p, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        window.sendEvent(e)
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

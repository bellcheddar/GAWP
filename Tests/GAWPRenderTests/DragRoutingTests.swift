import Testing
import Foundation
@testable import GAWPRender
import GAWPStyle

/// **THE DRAG ROUTING THE LOCKED SCREEN TOOK WITH IT.**
///
/// Marc ruled on 2026-12-16 that the deleted pointer checks should be
/// replaced by tests of the routing they exercised. `dragRotatesTheCamera`,
/// `theFirstDragDoesNotLurch` and the lasso check all posted real events
/// and all three are gone; what they were really asking — does a drag turn
/// the camera, does the title strip keep its hands off it, does lasso mode
/// change what a drag does — is a decision about three inputs and needs no
/// pointer at all.
///
/// **WHAT THIS DOES NOT COVER, SAID PLAINLY.** `--dragtest` measured a real
/// rotation held for six seconds and failed on a p95 over two display
/// intervals, a traced share under 95%, or any scene rebuild. That is a
/// frame-rate measurement and no in-process test replaces it; it needs a
/// hand on a mouse and a screen that can take focus. These tests cover the
/// routing, which is where the three shipped defects actually were.
@Suite("what a drag across the viewport is routed to")
struct DragRoutingTests {

    /// The window's strip drags the WINDOW. Measured 2026-12-07: one hand
    /// was doing both, so the window moved and the figure orbited inside it.
    @Test("a drag starting on the title strip does not touch the camera")
    func titleStripWins() {
        let a = DragRouting.change(tool: .select,
                                   titleStripOwnsStart: true,
                                   location: CGPoint(x: 400, y: 20),
                                   translation: CGSize(width: 90, height: 4),
                                   lastDrag: .zero)
        #expect(a == .titleStrip,
                "a drag the strip owns must route to .titleStrip, got \(a)")
    }

    /// **AND IT WINS OVER THE LASSO TOO**, which is the ordering rather
    /// than either branch. A lasso drag begun on the strip moves the
    /// window; it does not start drawing a path across the chrome.
    @Test("the title strip wins even in lasso mode")
    func titleStripBeatsLasso() {
        let a = DragRouting.change(tool: .lasso,
                                   titleStripOwnsStart: true,
                                   location: CGPoint(x: 400, y: 20),
                                   translation: CGSize(width: 90, height: 4),
                                   lastDrag: .zero)
        let why = "the strip is tested before the tool, so this must be "
                + ".titleStrip rather than .lasso; got \(a)"
        #expect(a == .titleStrip, "\(why)")
    }

    /// §2 groups the lasso with select and measure as a mode that "changes
    /// what a drag DOES". For a release no drag did anything different.
    @Test("in lasso mode a drag draws a path instead of orbiting")
    func lassoDraws() {
        let a = DragRouting.change(tool: .lasso,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 612, y: 383),
                                   translation: CGSize(width: 40, height: 12),
                                   lastDrag: .zero)
        let why = "lasso mode must append the pointer's CURRENT location, "
                + "not its translation; got \(a)"
        #expect(a == .lasso(CGPoint(x: 612, y: 383)), "\(why)")
    }

    /// Every other tool orbits.
    @Test("every tool but the lasso orbits the camera", arguments:
            [Shell.Tool.select, .measure, .cartoon, .sticks, .surface, .map])
    func othersOrbit(tool: Shell.Tool) {
        let a = DragRouting.change(tool: tool,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 612, y: 383),
                                   translation: CGSize(width: 40, height: 0),
                                   lastDrag: .zero)
        guard case .orbit = a else {
            Issue.record("\(tool) should orbit, got \(a)")
            return
        }
    }

    /// **POINTS ARE NOT RADIANS.** These went in raw once, so one point was
    /// one radian and the smallest drag threw the camera across the
    /// molecule. A 40-point drag is 10 degrees, not 40 radians.
    @Test("the translation arrives as radians, not points")
    func pointsBecomeRadians() {
        let a = DragRouting.change(tool: .select,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 612, y: 383),
                                   translation: CGSize(width: 40, height: 0),
                                   lastDrag: .zero)
        guard case .orbit(let dx, _) = a else {
            Issue.record("expected an orbit, got \(a)")
            return
        }
        let degrees = Double(dx) * 180 / .pi
        let why = "40 points at Camera.radiansPerPoint is 10 degrees; this "
                + "came out as \(degrees) degrees (\(dx) radians). A value "
                + "near 40 means the points were passed through unconverted."
        #expect(abs(degrees - 10) < 0.001, "\(why)")
    }

    /// **THE DELTA IS INCREMENTAL, which is the lurch.** `translation` is
    /// cumulative from the gesture's start, so a frame's angle is the
    /// difference from the last one. Passing the cumulative value instead
    /// re-applies the whole drag every frame and the figure accelerates for
    /// as long as the button is held.
    @Test("a frame turns by the step, not by the whole drag so far")
    func deltaIsIncremental() {
        let a = DragRouting.change(tool: .select,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 652, y: 383),
                                   translation: CGSize(width: 80, height: 0),
                                   lastDrag: CGSize(width: 40, height: 0))
        guard case .orbit(let dx, _) = a else {
            Issue.record("expected an orbit, got \(a)")
            return
        }
        let degrees = Double(dx) * 180 / .pi
        let why = "a drag that has reached 80 points, 40 of them already "
                + "applied, must turn by the remaining 40 — 10 degrees. "
                + "This turned \(degrees) degrees; 20 means it re-applied "
                + "the whole drag."
        #expect(abs(degrees - 10) < 0.001, "\(why)")
    }

    /// A frame in which the pointer did not move asks for no rotation at
    /// all. Without this the camera drifts while the hand is held still.
    @Test("a change that moved nothing turns nothing")
    func stillPointerDoesNotTurn() {
        let a = DragRouting.change(tool: .select,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 652, y: 383),
                                   translation: CGSize(width: 40, height: 7),
                                   lastDrag: CGSize(width: 40, height: 7))
        #expect(a == .orbit(dx: 0, dy: 0),
                "an unmoved pointer must ask for a zero turn, got \(a)")
    }

    /// Both axes, because width and height have been crossed before.
    @Test("vertical drag turns the other axis")
    func verticalUsesDY() {
        let a = DragRouting.change(tool: .select,
                                   titleStripOwnsStart: false,
                                   location: CGPoint(x: 612, y: 423),
                                   translation: CGSize(width: 0, height: 40),
                                   lastDrag: .zero)
        guard case .orbit(let dx, let dy) = a else {
            Issue.record("expected an orbit, got \(a)")
            return
        }
        let why = "a purely vertical drag must put its angle in dy and "
                + "leave dx at zero; got dx \(dx), dy \(dy)"
        #expect(dx == 0 && dy > 0, "\(why)")
    }

    /// The end of the drag asks a different question with the same first
    /// branch, and the lasso spends the tool even on a path too short to
    /// close — otherwise an accidental flick leaves the tool armed.
    @Test("the lasso finishes on release and everything else writes a sentence")
    func endingRoutes() {
        #expect(DragRouting.ended(tool: .lasso) == .finishLasso,
                "a released lasso must close its path")
        #expect(DragRouting.ended(tool: .select) == .writeSentenceAndSettle,
                "a released orbit must write its sentence and settle")
        #expect(DragRouting.ended(tool: .measure) == .writeSentenceAndSettle,
                "measure is not the lasso")
    }
}

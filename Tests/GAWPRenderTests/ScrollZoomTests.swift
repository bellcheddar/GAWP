import Testing
import Foundation
@testable import GAWPRender

/// **WHAT A SCROLL IS WORTH — the third pointer input, covered by nothing
/// since the locked screen took `theWheelZooms` and `--zoomtest`.**
///
/// Same construction as `DragRoutingTests`: one branch and one conversion,
/// each tested against the failure it has. Written under Marc's ruling of
/// 2026-12-16 that the deleted pointer checks be replaced by tests of the
/// routing they exercised.
@Suite("what a scroll notch is worth")
struct ScrollZoomTests {

    /// **SCROLLING UP ZOOMS IN.** Every molecular viewer does this and it
    /// is the opposite of what `distance * (1 + delta)` gives, so the sign
    /// is a decision rather than an accident. `Camera.zoom(factor:)` moves
    /// closer for a factor below 1.
    @Test("scrolling up zooms in, not out")
    func upZoomsIn() {
        let f = ScrollZoom.factor(deltaY: 1, precise: false)
        let why = "a positive delta must come back under 1 so the camera "
                + "moves closer; got \(f)"
        #expect(f < 1, "\(why)")
    }

    @Test("scrolling down zooms out")
    func downZoomsOut() {
        let f = ScrollZoom.factor(deltaY: -1, precise: false)
        #expect(f > 1,
                "a negative delta must come back above 1; got \(f)")
    }

    /// **A NOTCH UP EXACTLY UNDOES A NOTCH DOWN.** This is what
    /// multiplicative means, and it is why the step is an exponent rather
    /// than an addition: one notch is a few percent of whatever the
    /// distance currently is, so it feels the same at every scale and the
    /// pair cancels. An additive step crawls when zoomed out and leaps
    /// through the molecule when zoomed in.
    @Test("a notch up and a notch down cancel exactly", arguments: [true, false])
    func reciprocal(precise: Bool) {
        let up = ScrollZoom.factor(deltaY: 3, precise: precise)
        let down = ScrollZoom.factor(deltaY: -3, precise: precise)
        let product = up * down
        let why = "equal and opposite scrolls must multiply back to 1, or "
                + "scrolling in and out again lands somewhere else; got "
                + "\(up) × \(down) = \(product)"
        #expect(abs(product - 1) < 1e-5, "\(why)")
    }

    /// **THE BRANCH, which is a 20× difference.** A trackpad sends several
    /// small precise deltas per displayed frame; a mouse notch arrives as
    /// 1. Using the notch step for a trackpad overshoots every one of
    /// them.
    @Test("a trackpad delta moves far less than a mouse notch")
    func trackpadIsGentler() {
        let trackpad = ScrollZoom.factor(deltaY: 1, precise: true)
        let mouse = ScrollZoom.factor(deltaY: 1, precise: false)
        let why = "the same delta must do much less on a trackpad than on a "
                + "wheel; got \(trackpad) precise and \(mouse) not"
        #expect(trackpad > mouse, "\(why)")
        // The ratio of the steps, stated so a change to either constant is
        // deliberate rather than noticed later by hand.
        let ratio = ScrollZoom.notchStep / ScrollZoom.preciseStep
        #expect(abs(ratio - 20) < 0.001,
                "the wheel step is \(ratio)× the trackpad's, not 20")
    }

    /// **A CONTROL FOR THE BRANCH ITSELF.** Every expectation above but
    /// this one holds just as well if `precise` were ignored and both
    /// paths used one step. This is the one that would not.
    @Test("the precise flag is load-bearing")
    func theFlagDoesSomething() {
        let a = ScrollZoom.factor(deltaY: 2, precise: true)
        let b = ScrollZoom.factor(deltaY: 2, precise: false)
        let why = "a trackpad and a wheel must not get the same factor for "
                + "the same delta; both gave \(a)"
        #expect(a != b, "\(why)")
    }

    /// No movement, no zoom — so a caller that does not filter zero deltas
    /// cannot drift.
    @Test("a zero delta is exactly no change")
    func zeroIsIdentity() {
        #expect(ScrollZoom.factor(deltaY: 0, precise: true) == 1,
                "a zero delta must be exactly 1")
        #expect(ScrollZoom.factor(deltaY: 0, precise: false) == 1,
                "a zero delta must be exactly 1 on a wheel too")
    }

    /// **AND THE WHEEL MUST ACTUALLY CALL IT.** Everything above tests a
    /// type; none of it shows that `scrollWheel` reaches it, and a correct
    /// conversion reached from nowhere is this project's commonest defect.
    /// With `theWheelZooms` and `--zoomtest` both gone there is no
    /// behavioural way to press a real wheel, so this reads the source —
    /// deliberately, and of the whole file rather than a window above a
    /// line, which is the fault `OrbitSensitivityTests` was rewritten for
    /// on the same day.
    @Test("the wheel handler dispatches through ScrollZoom")
    func theWheelIsWired() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/MetalLayerHost.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let unwired = "scrollWheel no longer calls ScrollZoom.factor, so "
                    + "every test above is measuring a type the wheel does "
                    + "not use"
        #expect(src.contains("ScrollZoom.factor("), "\(unwired)")
        // And the constants must not have been re-inlined beside it: one
        // rule, one place.
        let dup = "MetalLayerHost names a scroll step itself as well as "
                + "calling ScrollZoom, which is two copies of one rule"
        #expect(!src.contains("0.004"), "\(dup)")
    }

    /// And the magnitude is sane: a single wheel notch should be a few
    /// percent, not a jump across the molecule. The drag's own defect was
    /// exactly this — one point of movement was 57.3 degrees.
    @Test("one wheel notch is a few percent, not a leap")
    func notchIsAFewPercent() {
        let f = ScrollZoom.factor(deltaY: 1, precise: false)
        let percent = (1 - f) * 100
        let why = "one notch should move the camera a few percent closer; "
                + "this one moves it \(percent)%"
        #expect(percent > 2 && percent < 15, "\(why)")
    }
}

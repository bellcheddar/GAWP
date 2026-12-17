// OrbitSensitivityTests.swift — a drag is an angle, not a pixel count.
import Testing
import Foundation
@testable import GAWPRender

@Suite("dragging rotates by a sane angle")
struct OrbitSensitivityTests {

    /// **MARC: "the rotation speed is far to fast and erratic."**
    ///
    /// `Camera.orbit(dx:dy:)` takes RADIANS. The viewport's drag handler
    /// passed it `v.translation.width - lastDrag.width` — points. One point
    /// of mouse movement was one radian, 57.3°, so a 100-point drag was
    /// sixteen revolutions. "Erratic" as well as "fast": composing
    /// quaternions of that magnitude tumbles, because each frame's axis
    /// bears no relation to the last.
    @Test("a drag across a viewport is under one full turn")
    func aDragIsNotSixteenRevolutions() {
        let viewportPoints: Float = 1100
        let turn = viewportPoints * Camera.radiansPerPoint
        #expect(turn < 2 * .pi,
                "a drag across the viewport is \(turn / (2 * .pi)) turns")
        #expect(turn > .pi / 2,
                "a drag across the viewport is only \(turn * 180 / .pi)°, too slow to be useful")
    }

    /// The number itself, so a change to it is deliberate. 0.25° per point
    /// is where PyMOL, ChimeraX and Mol* all sit.
    @Test("the sensitivity is a quarter degree per point")
    func sensitivityIsConventional() {
        let degrees = Camera.radiansPerPoint * 180 / .pi
        #expect(abs(degrees - 0.25) < 0.001,
                "the orbit sensitivity is \(degrees)°/pt, not the conventional 0.25")
    }

    /// **AND THE LIVE CLOSURE MUST GO THROUGH THE ROUTER, which is the
    /// one thing `DragRoutingTests` cannot show.**
    ///
    /// This test used to read 420 characters above
    /// `engine.camera.orbit(dx: dx, dy: dy)` and require the text
    /// `Camera.radiansPerPoint` inside that window. It was green for
    /// months and **broke on 2026-12-16 on an edit that made the thing it
    /// cares about more true, not less**: the conversion moved into
    /// `DragRouting`, where nine tests now exercise it against real
    /// numbers, and the character window stopped containing the words. A
    /// character count above a call site is the shape this repository has
    /// been bitten by repeatedly — it measures the source rather than the
    /// behaviour, and it fails on edits that are not the defect.
    ///
    /// The conversion itself is now covered properly by
    /// `DragRoutingTests.pointsBecomeRadians`, which calls the router with
    /// 40 points and checks it comes back as 10 degrees. What no
    /// behavioural test can show, with the screen locked and the pointer
    /// checks deleted, is that the app's own gesture actually CALLS the
    /// router — a correct router reached from nowhere is this project's
    /// commonest defect, and it would leave every test above green while a
    /// drag threw the camera across the molecule.
    ///
    /// So this is deliberately a wiring check and says so. It asks two
    /// things of the whole file rather than of a window: that the gesture
    /// dispatches through `DragRouting.change`, and that the closure does
    /// not do its own points-to-radians arithmetic alongside it. Either
    /// alone would pass while the app was wrong.
    @Test("the live drag gesture dispatches through DragRouting")
    func theGestureIsWiredToTheRouter() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        let unwired = "the viewport's drag no longer calls "
                    + "DragRouting.change, so the nine routing tests are "
                    + "measuring a type the app does not use"
        #expect(src.contains("DragRouting.change("), "\(unwired)")
        guard let r = src.range(of: "engine.camera.orbit(dx: dx, dy: dy)")
        else {
            Issue.record("the orbit drag handler is gone")
            return
        }
        // The orbit must be reached FROM the router's decision, not from
        // the closure's own arithmetic. `case .orbit` is what binds dx and
        // dy, so its absence above the call means they came from somewhere
        // else.
        let head = String(src[src.startIndex..<r.lowerBound])
        let why = "the orbit call is no longer inside `case .orbit(let dx, "
                + "let dy)`, so the angles it passes were computed "
                + "somewhere other than DragRouting"
        #expect(head.contains("case .orbit(let dx, let dy):"), "\(why)")
        // And the conversion must not have been re-added beside it. The
        // app passes the router's radians straight through; a
        // `radiansPerPoint` anywhere in the drag path means two copies of
        // one rule, which is the defect this file was written for.
        // **FROM THE GESTURE, NOT FROM THE ROUTER CALL.** The first
        // version of this check started the window at
        // `DragRouting.change(` and so could not see anything ABOVE it:
        // its own control — a `Camera.radiansPerPoint` inserted one line
        // before the switch — passed. A check whose window starts after
        // the place the duplicate would go is the same character-window
        // fault this test was rewritten to escape, committed again inside
        // the rewrite. The window now starts at the gesture that owns the
        // closure.
        let closure = String(src[(head.range(
            of: "DragGesture()", options: .backwards)?.lowerBound
            ?? src.startIndex)..<r.lowerBound])
        let dup = "the drag closure converts points to radians itself as "
                + "well as calling the router. One rule, one place: the "
                + "router owns the conversion and the closure passes its "
                + "answer through."
        #expect(!closure.contains("radiansPerPoint"), "\(dup)")
    }
}

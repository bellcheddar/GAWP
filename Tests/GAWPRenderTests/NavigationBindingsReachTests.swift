import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPRender

/// **A BINDING CANNOT BE DOCUMENTED AND NOT EXIST.**
///
/// That sentence is the decision sheet's argument for legend 2+4, which Marc
/// chose on 2026-12-17, and `NavigationBindingsTests` can only get half way
/// to it: the table lives in `GAWPStyle` and the routing that implements it
/// lives here. So this is the other half — every row the table calls
/// `.works` is put to the code that would have to be doing the work.
///
/// **NOT A SOURCE GREP WHERE A CALL WILL DO.** Two of the three live actions
/// are decidable values — `DragRouting` and `ScrollZoom` were extracted on
/// 2026-12-16 for exactly this reason, after Marc ruled that the pointer
/// checks lost with the locked screen be replaced by tests of the routing
/// they exercised. The third, ⇧-drag, is a SwiftUI gesture modifier on the
/// view and has no value to call; it is asserted in `GAWPStyleTests`, which
/// holds this repository's source assertions.
@Suite("every binding GAWP claims works is answered by the code")
struct NavigationBindingsReachTests {

    /// **"Turn the figure" — a bare drag orbits.** The table says so for
    /// both devices; `DragRouting` is what decides it.
    @Test("a bare drag is routed to orbit, which is what the table claims")
    func bareDragOrbits() {
        let claimed = NavigationBindings.all.filter {
            $0.action == "Turn the figure" && $0.status.isLive
        }
        #expect(!claimed.isEmpty, "nothing claims the bare drag any more")

        let action = DragRouting.change(
            tool: .select, titleStripOwnsStart: false,
            location: CGPoint(x: 100, y: 100),
            translation: CGSize(width: 10, height: 4),
            lastDrag: .zero)
        guard case .orbit(let dx, let dy) = action else {
            let wrong = "a bare drag routes to \(action), not to orbit — "
                + "the table tells users it turns the figure"
            Issue.record("\(wrong)")
            return
        }
        // Not just "an orbit": the right sign and scale, because a router
        // that returned `.orbit(0, 0)` would satisfy the case and move
        // nothing, which is what the table's claim would then be worth.
        #expect(dx > 0 && dy > 0, "a drag right and down orbits backwards")
        #expect(dx == 10 * Camera.radiansPerPoint)
        #expect(dy == 4 * Camera.radiansPerPoint)
    }

    /// **"Zoom" — scroll zooms, on both devices.** Three live rows: the
    /// mouse's scroll, the trackpad's scroll, and the trackpad's pinch.
    /// `ScrollZoom` answers the first two.
    @Test("a scroll is worth a zoom on both devices, as the table claims")
    func scrollZooms() {
        let rows = NavigationBindings.all.filter {
            $0.action == "Zoom" && $0.gesture == "scroll" && $0.status.isLive
        }
        let devices = Set(rows.map(\.device))
        let branches = "the table claims scroll zooms on \(devices), and "
            + "`ScrollZoom` has exactly two branches"
        #expect(devices == [.mouse, .trackpad], "\(branches)")

        // **THE SIGN THE TABLE IMPLIES.** "scroll zooms" with scrolling up
        // zooming OUT would be a true sentence and the wrong program; every
        // comparable viewer zooms in.
        for precise in [true, false] {
            let up = ScrollZoom.factor(deltaY: 3, precise: precise)
            let down = ScrollZoom.factor(deltaY: -3, precise: precise)
            let which = precise ? "trackpad" : "mouse wheel"
            #expect(up < 1, "scrolling up on a \(which) zooms out")
            #expect(down > 1, "scrolling down on a \(which) zooms in")
            // A notch up undoes a notch down, which is what makes the
            // binding feel like one gesture rather than two.
            #expect(abs(up * down - 1) < 1e-5,
                    "a \(which) notch does not undo itself")
            #expect(ScrollZoom.factor(deltaY: 0, precise: precise) == 1,
                    "a \(which) event with no movement still zooms")
        }
    }

    /// **AND THE TWO DEVICES ARE REALLY DIFFERENT**, which is concept D's
    /// entire premise — *"designed for the hardware on your desk"*. If the
    /// branch collapsed, the table would be describing one device twice.
    @Test("the table's two devices are two branches, not one")
    func theDevicesDiffer() {
        let wheel = ScrollZoom.factor(deltaY: 1, precise: false)
        let pad = ScrollZoom.factor(deltaY: 1, precise: true)
        let same = "a trackpad delta and a wheel notch are worth the same, "
            + "so concept D's two columns describe one device"
        #expect(wheel != pad, "\(same)")
        let ratio = (1 - wheel) / (1 - pad)
        let collapsed = "the 20x step difference is \(ratio)x — one of the "
            + "two devices is being driven at the other's scale"
        #expect(ratio > 15 && ratio < 25, "\(collapsed)")
    }

    /// **THE LASSO AND THE TITLE STRIP STILL WIN**, which the table does not
    /// mention and must not break. A navigation hint that said "drag turns
    /// the figure" while a drag in lasso mode drew a path would be accurate
    /// about the camera and wrong about the app.
    @Test("the hint's bare drag yields to the two things that outrank it")
    func whatOutranksTheBareDrag() {
        #expect(DragRouting.change(
            tool: .select, titleStripOwnsStart: true,
            location: .zero, translation: CGSize(width: 10, height: 10),
            lastDrag: .zero) == .titleStrip)
        let lasso = DragRouting.change(
            tool: .lasso, titleStripOwnsStart: false,
            location: CGPoint(x: 7, y: 9),
            translation: CGSize(width: 10, height: 10), lastDrag: .zero)
        #expect(lasso == .lasso(CGPoint(x: 7, y: 9)))
    }
}

import Testing
import Foundation
@testable import GAWPStyle


// **`InspectorDuplicationTests` WAS HERE**, four tests of a function whose
// only job was to stop the corner inspector repeating the context bar: the
// chrome render of 2026-11-22 showed the same atom count in both, 1,900
// pixels apart.
//
// A suppressor is an argument for deleting one of the two surfaces. Both are
// deleted now (the bar and the inspector, 2026-11-25) and
// `ContextBar.inspectorDetail` with them. The duplication this suite guarded
// against cannot recur, because there is one surface; what guards THAT is
// `AppSurfaceTests.oneSelectionSurface`, which fails if a second one
// appears.

/// **The viewer panel is the whole area, and every overlay is inside it.**
///
/// Marc said it twice. First: "All status overlays should be on screen and
/// main viewer panel should always stay the same full size." The ribbon's
/// strip was given a constant height, which stopped the viewport CHANGING
/// size. Then: "I still see overlays outside of the viewer panel at the
/// bottom … all overlays inside the main panel" — because a constant-height
/// sibling in a vertical stack still takes the space it occupies.
///
/// `GAWPApp` is an executable target no test bundle can import, so the
/// layout itself is asserted by source in `AppSurfaceTests`. What lives here
/// is the arithmetic both sides depend on.
@Suite("overlays stay inside the viewer panel")
struct FloatingStripTests {

    @Test("furniture clears a strip it is as tall as")
    func clearsExactly() {
        #expect(Shell.figureFurnitureClears(inset: 144, stripHeight: 144),
                "an inset equal to the strip was judged not to clear it")
    }

    /// THE FAILURE THAT HAPPENED. The first inset was a constant adding up
    /// the ribbon, the spacing and a guess at the command bar. It came to
    /// 136 against a strip of about 144, and the legend was drawn with its
    /// last line sliced off by the ribbon panel.
    @Test("an inset shorter than the strip does not clear it")
    func shortInsetIsCaught() {
        #expect(!Shell.figureFurnitureClears(inset: 136, stripHeight: 144),
                "a 136 pt inset under a 144 pt strip was judged to clear it")
    }

    @Test("no strip means nothing to clear")
    func noStrip() {
        #expect(Shell.figureFurnitureClears(inset: 0, stripHeight: 0),
                "with no strip the furniture was still judged to overlap")
    }
}

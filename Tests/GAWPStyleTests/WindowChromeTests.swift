import Testing
import Foundation
@testable import GAWPStyle

/// **THE WINDOW'S STRIP, AND NOTHING BELOW IT.**
///
/// The behaviour this guards is measured in the running app by
/// `--movetest`, which is in the gate: before the rule, one title-bar drag
/// moved the window 90.2 pt and turned the camera 4.39 Å; after it, the
/// camera moves 0.0000 Å and the window still travels its 90.2 pt. What
/// cannot be measured there is the rule's edges, and those are here.
@Suite("a drag that starts in the window's strip belongs to the window")
struct WindowChromeTests {
    @Test("a drag starting inside the strip is the window's")
    func insideTheStrip() {
        #expect(WindowChrome.titleStripOwns(startY: 0, stripHeight: 32))
        #expect(WindowChrome.titleStripOwns(startY: 14, stripHeight: 32))
        #expect(WindowChrome.titleStripOwns(startY: 31.9, stripHeight: 32))
    }

    /// **THE BOUNDARY BELONGS TO THE CANVAS.** A strip 32 points tall
    /// covers rows 0 through 31; row 32 is the first row of the figure,
    /// and giving it away would take a point of the molecule with it.
    @Test("the first point below the strip is the canvas's")
    func theBoundary() {
        #expect(!WindowChrome.titleStripOwns(startY: 32, stripHeight: 32))
        #expect(!WindowChrome.titleStripOwns(startY: 33, stripHeight: 32))
        #expect(!WindowChrome.titleStripOwns(startY: 450, stripHeight: 32))
    }

    /// A window with no strip owns nothing: the canvas keeps the whole
    /// surface, which is what a borderless or full-screen window needs.
    @Test("no strip owns nothing")
    func noStrip() {
        #expect(!WindowChrome.titleStripOwns(startY: 0, stripHeight: 0))
        #expect(!WindowChrome.titleStripOwns(startY: 5, stripHeight: 0))
        #expect(!WindowChrome.titleStripOwns(startY: 5, stripHeight: -32))
    }

    /// A gesture above the view's own top is not in the strip either: it
    /// is not in the view at all, and reporting it as the window's would
    /// be a guess about something nobody asked.
    @Test("a point above the view is not the strip's")
    func aboveTheView() {
        #expect(!WindowChrome.titleStripOwns(startY: -1, stripHeight: 32))
        #expect(!WindowChrome.titleStripOwns(startY: -100, stripHeight: 32))
    }
}

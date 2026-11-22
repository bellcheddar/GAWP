import Testing
import Foundation
@testable import GAWPStyle


/// **The corner inspector stops repeating the context bar.**
@Suite("the inspector does not repeat the bar")
struct InspectorDuplicationTests {

    /// The case seen in a chrome render on 2026-11-22: the atom count in
    /// both the bar and the corner.
    @Test("a duplicated count is dropped from the corner")
    func dropsTheRepeatedCount() {
        let r = ContextBar.inspectorDetail(
            subject: "7 residues", detail: "54 atoms",
            barSubject: "residues from 44 to 50 of chain A",
            barDetail: "54 atoms")
        #expect(r?.subject == "7 residues",
                "the count of what it resolved to is not in the bar")
        #expect(r?.detail == nil,
                "the corner repeated the bar's atom count: \(String(describing: r?.detail))")
    }

    /// Both the same: the corner has nothing left to add.
    @Test("an inspector with nothing of its own does not appear")
    func suppressedEntirely() {
        #expect(ContextBar.inspectorDetail(
            subject: "the protein", detail: "602 atoms",
            barSubject: "the protein", barDetail: "602 atoms") == nil,
                "a wholly duplicated inspector was still shown")
    }

    /// POSITIVE CONTROL. An inspector carrying something the bar does not
    /// must survive, or this rule has simply deleted a feature.
    @Test("an inspector that adds something is kept whole")
    func keepsWhatIsNew() {
        let r = ContextBar.inspectorDetail(
            subject: "LYS48/A", detail: "B 12.4",
            barSubject: "residues from 44 to 50 of chain A",
            barDetail: "54 atoms")
        #expect(r?.subject == "LYS48/A", "the picked atom was dropped")
        #expect(r?.detail == "B 12.4", "its B-factor was dropped: \(String(describing: r?.detail))")
    }

    @Test("no subject means no inspector")
    func noSubject() {
        #expect(ContextBar.inspectorDetail(subject: nil, detail: "x",
                                           barSubject: nil, barDetail: nil) == nil,
                "an inspector with no subject was shown")
    }
}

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

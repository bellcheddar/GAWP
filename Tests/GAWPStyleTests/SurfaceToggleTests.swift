import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **WHAT THE SECOND CLICK OF THE SURFACE BUTTON DOES.**
///
/// Marc, 2026-12-17: *"The second click of the 'surface' button displays
/// spheres; it should just hide the surface and revert to how the structure
/// was."*
///
/// The bug and its fix are both about ONE KEY. `show the protein as surface`
/// writes `styles["the protein"] = "surface"` over the load default's
/// `"cartoon"`, so by the time the off switch ran there was no cartoon left to
/// put back and `hide the surface` left the key naming nothing — which the
/// renderer draws as spheres. The cure is to take the LINE back out, after
/// which a rebuild replays the cartoon that was never deleted from the script.
@Suite("what the surface button does on each click")
struct SurfaceToggleTests {

    /// What the app's own state looks like after a 1ATP load.
    private let loaded = ["load \"1atp\"",
                          "show the protein as cartoon",
                          "show the small molecules as sticks",
                          "colour the protein by chain"]

    @Test("nothing surfaced: the first click says the sentence")
    func firstClick() {
        let action = SurfaceToggle.next(
            styles: ["the protein": "cartoon"],
            lines: loaded, subject: "the protein")
        #expect(action == .show("show the protein as surface"))
    }

    @Test("the subject is the one the rail chose, not a constant")
    func subjectIsAsked() {
        // `the protein` selects nothing in a B-DNA duplex, which is how the
        // load defaults went wrong once already. The button asks
        // `LoadDefaults.polymerSubject`, so this must carry it through.
        let action = SurfaceToggle.next(
            styles: [:], lines: [], subject: "the nucleic acid")
        #expect(action == .show("show the nucleic acid as surface"))
    }

    @Test("surfaced by a line of ours: the second click withdraws that line")
    func secondClickWithdraws() {
        let script = loaded + ["show the protein as surface"]
        let action = SurfaceToggle.next(
            styles: ["the protein": "surface"],
            lines: script, subject: "the protein")
        let why = "Withdrawing the line is what puts the cartoon back: it is "
                + "still line 2 of the script and a rebuild replays it. "
                + "`hide the surface` leaves the protein's style key naming "
                + "nothing, and nothing renders as spheres."
        #expect(action == .withdraw("show the protein as surface"), "\(why)")
    }

    @Test("the LAST surface line is the one withdrawn")
    func lastLineWins() {
        // A script may surface, hide, and surface again. The line holding
        // the surface that is on screen NOW is the last one — the same rule
        // `ExportClause.read` and `look at` already follow.
        let script = ["load \"1atp\"",
                      "show the protein as surface",
                      "hide the surface",
                      "show the ligand as surface"]
        let action = SurfaceToggle.next(
            styles: ["the ligand": "surface"],
            lines: script, subject: "the protein")
        #expect(action == .withdraw("show the ligand as surface"))
    }

    @Test("surfaced with no line behind it falls back to the sentence")
    func noLineToWithdraw() {
        // `--surface` applies the statement to the SCENE and writes no script
        // line. There is nothing to withdraw, so `hide the surface` is the
        // honest answer rather than a button that does nothing.
        let action = SurfaceToggle.next(
            styles: ["the protein": "surface"],
            lines: loaded, subject: "the protein")
        #expect(action == .hide)
    }

    @Test("a line that is not a show-as-surface is never withdrawn")
    func neverTheWrongLine() {
        // **THE FIRST VERSION OF THIS TEST PASSED UNDER A TEXT MATCH**, which
        // is to say it proved nothing about the thing it was written to
        // prove: none of its decoys contained the substring `as surface`, so
        // `line.contains("as surface")` scored identically to the parser.
        // Caught by running that control, 2026-12-17.
        //
        // The two that discriminate are the two that CONTAIN the words and
        // are not the statement: a path and a label's text. A button that
        // deleted either would silently edit a sentence the user did not
        // click on — and deleting a `load` would empty the viewport.
        let decoys = ["load \"/data/1atp as surface.cif\"",
                      "label the ligand as surface",
                      "hide the surface",
                      "colour the surface in orange",
                      "show the protein as cartoon",
                      "show the ligand as sticks",
                      "load \"surface.cif\""]
        for line in decoys {
            #expect(!SurfaceToggle.isSurfaceStatement(line),
                    "`\(line)` is not a show-as-surface")
        }
        #expect(SurfaceToggle.isSurfaceStatement("show the protein as surface"),
                "and the real one still is")
    }

    @Test("a disabled line is not in the figure and is not withdrawn")
    func disabledLinesAreNotPassedIn() {
        // The contract, stated as a test because the caller is a view no test
        // bundle can import: `next` is given the ACTIVE lines. If it were
        // given all of them it would withdraw a card that was already doing
        // nothing and leave the surface on screen — a click that appears to
        // do the opposite of what it says.
        let active = loaded          // the surface line disabled, so absent
        let action = SurfaceToggle.next(
            styles: ["the protein": "surface"],
            lines: active, subject: "the protein")
        #expect(action == .hide,
                "a surface with no ACTIVE line behind it cannot be withdrawn")
    }

    @Test("whether anything is surfaced reads the scene, not the script")
    func surfacedReadsTheScene() {
        #expect(!SurfaceToggle.isSurfaced(styles: [:]))
        #expect(!SurfaceToggle.isSurfaced(styles: ["the protein": "cartoon"]))
        #expect(SurfaceToggle.isSurfaced(styles: ["the protein": "surface"]))
        // Any subject, not just the polymer: `show the ligand as surface`
        // lights the button too, because the button says whether there is a
        // surface in the picture.
        #expect(SurfaceToggle.isSurfaced(
            styles: ["the protein": "cartoon", "the ligand": "surface"]))
    }
}

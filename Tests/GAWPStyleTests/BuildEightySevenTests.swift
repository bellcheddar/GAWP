import Testing
import Foundation
import CoreGraphics
@testable import GAWPStyle

/// **THE FIXES MARC REPORTED ON 2026-12-23, EACH HELD BY THE CLAIM IT
/// MAKES.**
///
/// Source-text assertions, which this project is rightly suspicious of —
/// `tests-that-measure-the-source` records four that were green for months
/// and broke on unrelated edits. What makes these worth writing is that
/// every one of them guards a defect that SHIPPED: the panel over the
/// splash went out in 1.85 and the ruler has been mislabelling residues for
/// as long as it has had numbers on it. A test that fails when someone
/// rewrites the line is a cost worth paying for a defect a user already hit.
///
/// Each asserts the RELATIONSHIP rather than a literal where it can.
@Suite("build 87's reported defects")
struct BuildEightySevenTests {

    // ------------------------------------------------------------------
    // ITEM 5 — THE RULER.

    /// **A LABELLED COLUMN IS NAMED BY ITS OWN FIRST DIGIT.**
    ///
    /// Marc, 2026-12-23: *"SER 139 is residue 140 according to the ruler
    /// (aligned with the '1' of '140')"*. He was reading it correctly:
    /// `drawRuler` centred the number on its cell, so a three-character
    /// label — over a cell the step rule only guarantees is 2.6 pt wide —
    /// put its first digit on the residue BEFORE the one it names.
    ///
    /// The selection engine was never wrong: `all SER` finds 90 atoms on
    /// 1ATP and `SER 139` finds 6. `SER 140` finds none because 140 is a
    /// glutamate. The ruler was what sent him to the wrong number.
    ///
    /// **THE FIRST ANSWER WAS A TICK UNDER EACH LABEL**, and this test
    /// required one. On 2026-12-26 Marc asked for the ticks to go and for
    /// PyMOL's rule instead — *"align the first digit to identify the
    /// residue"* — so requiring a tick would now be requiring the patch
    /// over the fix. The claim this test exists to hold has not changed:
    /// **a labelled column is identifiable from the label alone.** What
    /// satisfies it has.
    ///
    /// It asks `RulerLabels` rather than the source now, because the rule
    /// moved out of the `Canvas` closure and into a function a test can
    /// call. That is the point of the move: this assertion used to be a
    /// string match on a drawing call, and it is arithmetic now.
    @Test("a labelled ruler column is named by its own first digit")
    func labelledColumnsNameThemselves() throws {
        let digit: CGFloat = 5.5
        let cell: CGFloat = 2.6   // the width Marc's report was made at
        let centre: CGFloat = 400
        let x = RulerLabels.leadingX(centreOfCell: centre, text: "140",
                                     digitWidth: digit)
        let firstDigitCentre = x + digit / 2
        #expect(abs(firstDigitCentre - centre) < 0.001,
                "the first digit of `140` sits at \(firstDigitCentre) and the cell it names is centred on \(centre)")
        // **AND THE DEFECT ITSELF, STATED AS A CONTROL.** Centring the
        // string is what Marc photographed: at a 2.6 pt cell it moves the
        // first digit more than two cells to the left, which is why 140
        // was sitting over 139 and 138.
        let centredFirstDigit = centre - CGFloat("140".count) * digit / 2
            + digit / 2
        let cellsWrong = (centre - centredFirstDigit) / cell
        #expect(cellsWrong > 2,
                "centring the string should put the first digit more than two cells off, and it is \(cellsWrong) cells")
        // **AND NO TICKS, WHICH IS THE 2026-12-26 HALF.**
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let ruler = src.components(separatedBy: "static func drawRuler")
        #expect(ruler.count == 2, "drawRuler is not where this test looks")
        let body = ruler.last?.components(separatedBy: "static func").first ?? ""
        #expect(!body.contains("context.stroke"),
                "the ruler strokes something: the ticks were asked for by name on 2026-12-26 and the digit is the pointer now")
    }

    // ------------------------------------------------------------------
    // ITEM 3 — THE RAMACHANDRAN.

    /// **IT IS NO LONGER SQUARE BY CONSTRUCTION.**
    ///
    /// Reported three times. The first two answers kept the square and
    /// moved the contents, because the panel's own comment argued that
    /// "stretching it would be a lie about the axes". Marc, 2026-12-23:
    /// *"ramachandran doesnt need to be square"* — so the constraint went
    /// and the plot took the room.
    ///
    /// **AND EACH AXIS IS HIT-TESTED BY ITS OWN LENGTH**, which is the
    /// part that would fail silently: while the plot was square one
    /// divisor served both, and a filled plot still dividing y by its
    /// WIDTH would select a residue the reader did not click — and would
    /// do it worse the better the plot filled.
    ///
    /// **SUPERSEDED 2026-12-29: SQUARE, AND THE LIST FILLS THE REST.** The
    /// plot that took the room was measured at 445 x 1179 px in the
    /// README's own picture — φ and ψ at 2.65 to 1 — and Marc chose the
    /// square back, with the outlier list in the leftover. This test used
    /// to demand `heightOverride` in both files; it now refuses it, and
    /// the arithmetic is held by `RamaLayoutTests`, which can be asked for
    /// a panel shape instead of grepped for a word.
    @Test("the plot is one length on both axes, and picks by it")
    func ramachandranIsSquare() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let stretched = "the Ramachandran plot can be handed a height of"
            + " its own again, which is how it was drawn 2.65 to 1"
        #expect(!src.contains("heightOverride:"), "\(stretched)")
        let wrongAxis = "the plot's hit test no longer divides y by the"
            + " length the plot is drawn at"
        #expect(src.contains("value.location.y / plotHeight"), "\(wrongAxis)")
        let caller = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/MarginView.swift")
        #expect(!caller.contains("heightOverride:"), "\(stretched)")
        let unarranged = "the panel does not ask RamaLayout where the"
            + " plot and the list go"
        #expect(caller.contains("RamaLayout.arrange("), "\(unarranged)")
    }

    // ------------------------------------------------------------------
    // ITEM 9a — THE SPLASH.

    /// **THE RIGHT MARGIN IS NOT DRAWN OVER THE SPLASH**, by the same
    /// complement the navigation card now uses: the doors draw on an
    /// absent structure, the margin on a present one.
    @Test("the margin and the splash doors cannot both draw")
    func marginIsNotOverTheSplash() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        let gate = src.components(separatedBy: "if workspace == .canvas, scriptVisible")
        #expect(gate.count == 2, "the margin's own guard moved")
        let after = gate.last?.prefix(120) ?? ""
        // **`shownStructure`, NOT `structure` — 2026-12-29.** The margin
        // reads the snapshot fallback that four other surfaces already
        // read; keying on the raw `@State` is why the right-hand column
        // was absent from every offscreen render of the app.
        #expect(after.contains("shownStructure != nil"),
                "the right margin draws over the splash screen")
        let doorsMoved = "the splash doors no longer key on an absent"
            + " structure, so the margin's guard is no longer their complement"
        #expect(src.contains("if structure == nil, GAWPApp.snapshotFigure == nil {"),
                "\(doorsMoved)")

        // **AND THE COMPLEMENT SURVIVES THE FALLBACK, because of this.**
        //
        // `shownStructure` is `structure ?? GAWPApp.snapshotStructure`, so
        // the two gates are strict complements only while they were equal
        // — which they are in the running app, where `snapshotStructure`
        // is nil. In a STORE SHOT it is not nil, and the margin draws on a
        // structure the doors cannot see.
        //
        // What stops both drawing there is the doors' SECOND clause: a
        // store shot always has a figure. Both branches below assign one,
        // and a figure that will not render exits non-zero rather than
        // falling back — so `snapshotStructure != nil` implies
        // `snapshotFigure != nil`, and the doors stay shut. If that ever
        // stops being true, the splash will appear behind the store
        // screenshots and this is the line that says why.
        let app = src.components(separatedBy: "GAWPApp.snapshotFigure = ")
        #expect(app.count == 3, """
            a store shot no longer sets the snapshot figure on exactly two \
            paths (supplied and canned), so the splash doors may now draw \
            underneath a store screenshot
            """)
    }

    // ------------------------------------------------------------------
    // ITEM 6 — THE WINDOW.

    /// **ONE WAY BACK TO THE WINDOW, AND NOBODY GUESSES AT IT.**
    ///
    /// The reopen item looked for `contentViewController != nil`, which a
    /// SwiftUI `WindowGroup` window need not have — so it could match
    /// nothing while the real window sat ordered-out, and `openWindow`
    /// made a SECOND scene: `structure` nil, hence the splash, over a
    /// Metal layer still holding the first one's molecule. That is the
    /// picture Marc reported twice, and why it was intermittent.
    @Test("every menu route to the window raises the one that exists")
    func oneRaisePath() throws {
        let reopen = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/WindowReopenCommand.swift")
        let guessed = "the Window menu is guessing at which window is ours"
            + " again; it matched nothing and openWindow made a second"
        #expect(!reopen.contains("contentViewController"), "\(guessed)")
        #expect(reopen.contains("raiseShellWindow"),
                "the Window menu no longer goes through the one raise path")
        let shell = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(shell.contains("WindowKeepsItsSession.shellWindow"),
                "nothing records which window the shell is in")
        let notDemini = "a minimised window is not deminiaturized, which"
            + " is the half Marc saw 'sometimes, not always'"
        #expect(shell.contains("isMiniaturized"), "\(notDemini)")
    }

    /// **`GAWP > RESET` RUNS THE CANVAS'S OWN RESET**, rather than a
    /// second implementation of "start again". `SessionResetTests` already
    /// guards that function against forgetting a field; a parallel one
    /// would be unguarded by construction.
    @Test("the Reset menu item ends at resetSession")
    func resetMenuItem() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("resetRequested"),
                "there is no menu route to the reset")
        #expect(src.contains("requests.resetRequested) { _, _ in resetSession()"),
                "the Reset menu item does not run the canvas's reset")
    }

    // ------------------------------------------------------------------
    // ITEM 10 — THE DOWNLOAD INDICATOR.

    /// **A COUNT, NOT A FLAG.** Loading a kinase fires the structure fetch
    /// and then Pfam, KLIFS and GPCRdb; a Bool is cleared by the first of
    /// four to land, leaving three downloads running with nothing shown.
    @Test("the download indicator counts, and the big fetches raise it")
    func downloadIndicator() throws {
        let src = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(src.contains("var downloadsInFlight = 0"),
                "the in-flight count is gone")
        // The two Marc named: structures, and electron-density maps.
        let wrapped = src.components(separatedBy: "requests.downloading").count - 1
        let unwrapped = "a fetch runs without raising the indicator: Marc "
            + "asked for it on 'large electron density maps or structures'"
        #expect(wrapped >= 2, "\(unwrapped)")
        let margin = try AppSurfaceTests.code(
            at: "Sources/GAWPApp/MarginView.swift")
        #expect(margin.contains("LoadingPip"),
                "the indicator is not on the row with the light/dark switch")
    }

    // ------------------------------------------------------------------
    // ITEMS 4a AND 7 — THE BUTTON AND THE SIX.

    /// **HYDROPHOBICITY SITS RIGHT OF CHEMISTRY**, which `allCases` order
    /// is what draws, and reads the same Kyte–Doolittle bands the figure
    /// reads — one table, or the row and the molecule come to disagree
    /// about what colour a tryptophan is.
    @Test("hydrophobicity is right of chemistry and shares one table")
    func hydrophobicityButton() {
        let all = SequenceColouring.allCases
        guard let c = all.firstIndex(of: .chemistry),
              let h = all.firstIndex(of: .hydrophobicity) else {
            Issue.record("the hydrophobicity mode is gone")
            return
        }
        #expect(h == c + 1,
                "hydrophobicity is not immediately right of chemistry")
        #expect(SequenceColouring.hydrophobicity.structureStatement
                  == "colour the protein by hydrophobicity",
                "the button does not put the figure in the same scheme")
        // The scale itself: a leucine is greasy, an aspartate is not, and
        // a guanine is not something Kyte and Doolittle had a view on.
        #expect(ColourScheme.hydrophobicity(ofOneLetter: "I") != nil,
                "isoleucine has no hydrophobicity colour")
        #expect(ColourScheme.hydrophobicity(ofOneLetter: "D") != nil,
                "aspartate has no hydrophobicity colour")
        let greasy = ColourScheme.hydrophobicity(ofOneLetter: "I")
        let polar = ColourScheme.hydrophobicity(ofOneLetter: "D")
        let flatScale = "the greasiest and the most polar residue come out"
            + " the same colour, so the scale is not being read"
        #expect(greasy != polar, "\(flatScale)")
    }
    /// **AND NO LEGEND OVER THE SPLASH EITHER.**
    ///
    /// Marc, 2026-12-23: *"hide the right margin glass panel and ensure
    /// nothing shows through (i.e. old legends; they are often visible
    /// after clicking restore and returning to the splash)"*.
    ///
    /// The scale bar in the corner above was given `structure != nil` on
    /// 2026-12-03 for this exact complaint. The legend four lines below it
    /// was not, and `resetSession` does not clear `engine.legend` — so the
    /// chain colours of the molecule just closed sat in the corner of the
    /// splash screen, captioning three doors.
    @Test("the legend is gated on a structure, like the scale bar beside it")
    func legendNotOverTheSplash() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath:
                "Sources/GAWPApp/GAWPApp.swift"), encoding: .utf8)
        let ungated = "the viewport legend draws whenever a legend exists,"
            + " with no test for a loaded structure, so an old one shows"
            + " through the splash after a reset"
        // **THE GATE MOVED INTO `keysOverlay()` — 2026-12-28**, when the
        // two keys became tabs of one panel. Same rule, same force: both
        // keys are nil without a structure, so neither can sit over the
        // splash captioning three doors.
        // …and since 2026-12-30 it is also nil when a script hid it.
        #expect(src.contains("colour: structure == nil ||"), "\(ungated)")
        #expect(src.contains("map: structure == nil ? nil"), """
            the density key draws whenever a map was last shown, with no \
            test for a loaded structure, so it shows through the splash \
            after a reset
            """)
    }

}

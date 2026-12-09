// ResidueColouringTests.swift — the sequence is coloured by what the grammar means.
import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

@Suite("the sequence is coloured by chemistry")
struct ResidueColouringTests {

    /// **THE CLASSES COME FROM THE GRAMMAR.**
    ///
    /// `ResidueChemistry` exists because §5 lets a user SELECT by these
    /// words — `show the hydrophobic residues as sticks`. A panel that
    /// coloured by its own private definitions would disagree with the
    /// selection the user then made from it, and nothing would report it.
    @Test("the colouring agrees with the selection grammar")
    func agreesWithTheGrammar() {
        for name in ResidueChemistry.positive {
            #expect(ResidueColouring.chemistry(of: name) == .positive,
                    "\(name) selects as positive but does not colour as it")
        }
        for name in ResidueChemistry.negative {
            #expect(ResidueColouring.chemistry(of: name) == .negative,
                    "\(name) selects as negative but does not colour as it")
        }
        // Aromatics minus histidine, which is charged first by precedence.
        for name in ResidueChemistry.aromatic.subtracting(["HIS"]) {
            #expect(ResidueColouring.chemistry(of: name) == .aromatic,
                    "\(name) selects as aromatic but does not colour as it")
        }
    }

    /// **PRECEDENCE IS STATED, BECAUSE THE SETS STILL OVERLAP** — just not
    /// where they used to. Histidine is charged AND polar AND aromatic, and
    /// without an order its colour would depend on dictionary iteration.
    ///
    /// Cysteine WAS the other example: hydrophobic and polar at once. On
    /// 2026-11-26 Marc adopted VMD's hydrophobic set, which leaves cysteine
    /// out, and polar became its complement — so cysteine is polar now, by
    /// the same precedence and without a special case. The test below
    /// checks exactly that, because a residue quietly changing colour is
    /// the kind of thing a figure's author notices and cannot explain.
    @Test("an overlapping residue takes the documented class")
    func precedenceIsDeterministic() {
        #expect(ResidueColouring.chemistry(of: "HIS") == .positive,
                "histidine is in four sets; charge must win")
        #expect(ResidueColouring.chemistry(of: "CYS") == .polar,
                "cysteine left the hydrophobic set on 2026-11-26 and polar is its complement, so it falls through to polar")
        #expect(ResidueColouring.chemistry(of: "TRP") == .aromatic,
                "tryptophan is aromatic and hydrophobic; aromatic must win")
        // And it is the same answer every time.
        for _ in 0..<50 {
            #expect(ResidueColouring.chemistry(of: "HIS") == .positive)
        }
    }

    @Test("a ligand or an unknown code is not forced into a class")
    func unknownsAreOther() {
        for code in ["ATP", "HOH", "MN", "XYZ", ""] {
            #expect(ResidueColouring.chemistry(of: code) == .other,
                    "\(code) was classified as a standard amino acid")
        }
        #expect(ResidueColouring.chemistry(ofOneLetter: "X") == .other)
    }

    /// **THE PAIRS A READER MUST TELL APART DO NOT RELY ON RED vs GREEN.**
    /// ~8% of men cannot make that distinction, and this panel's whole job
    /// is to be read at a glance.
    @Test("no two classes differ only in a red-green direction")
    func colourVisionSafe() {
        let classes = ResidueColouring.Chemistry.allCases
        for a in classes {
            for b in classes where a != b {
                let x = ResidueColouring.colour(a)
                let y = ResidueColouring.colour(b)
                // Differ in lightness or in blue-yellow, not only in
                // red-green: that is the axis deuteranopes and protanopes
                // lose.
                let dL = abs(OKLab.lightness(sRGB: (x.r, x.g, x.b))
                             - OKLab.lightness(sRGB: (y.r, y.g, y.b)))
                let dB = abs((x.b - (x.r + x.g) / 2)
                             - (y.b - (y.r + y.g) / 2))
                #expect(dL > 0.06 || dB > 0.10,
                        "\(a.label) and \(b.label) differ only in red-green")
            }
        }
    }

    /// One-letter and three-letter must agree, or the panel and the
    /// structure disagree about the same residue.
    @Test("one-letter and three-letter give the same class")
    func lettersAgree() {
        for (one, three) in ResidueColouring.threeLetter {
            #expect(ResidueColouring.chemistry(ofOneLetter: one)
                    == ResidueColouring.chemistry(of: three),
                    "\(one) and \(three) classify differently")
        }
    }
}

@Suite("the sequence panel and the structure agree both ways")
struct RibbonLinkTests {

    static func app() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **PANEL → STRUCTURE.** A click writes a `select` statement, which is
    /// §1: no route may change the scene without a script line. Clicking the
    /// RULER counts, because the gesture is attached per track row and the
    /// ruler is a row.
    @Test("a click on any row writes a select statement")
    func clickWritesAStatement() throws {
        let app = try Self.app()
        #expect(app.contains("private func handleRibbon("),
                "the ribbon's gesture handler is gone")
        guard let r = app.range(of: "private func handleRibbon(") else { return }
        // To the end of the method, not a character count — the site
        // branch pushed the fallback past a fixed window and the test
        // failed on correct code, for the third time in this file.
        let after = app[r.upperBound...]
        let end = after.range(of: "\n    private ")?.lowerBound
            ?? after.endIndex
        let body = String(after[..<end])
        // **THE SAME THING A CLICK ON THE STRUCTURE DOES**, through the
        // same funnel: `setOpenResidues` writes the `show … as sticks` and
        // `submit` writes the selection. It used to apply to the scene and
        // append to the cards here, which was a second route into the
        // figure and gave a different answer from the viewport's.
        #expect(body.contains("ResidueOpening.after(click:"),
                "a click on the ruler no longer opens the residue it names")
        #expect(body.contains("setOpenResidues(open)"),
                "the ruler no longer shows sticks, so it disagrees with the viewport")
        #expect(body.contains("submit(ResidueOpening.selectStatement(open))"),
                "a click changes the scene without writing a script line")
        // Attached to every row, so the ruler is clickable too.
        #expect(app.contains("ForEach(tracks, id: \\.self)"),
                "the rows are no longer built from the track list")

        // **AND A SITE MARKER SELECTS WHAT IT STANDS FOR.** Clicking one
        // cysteine of a disulphide selects both: the annotation is the
        // pair, and selecting half of it answers a different question from
        // the one the click asked. Only on a CLICK — a drag is a
        // deliberate range and must not be widened.
        #expect(body.contains("ribbon.siteStatement(atColumn:"),
                "a click on a site marker no longer selects the annotation")
        #expect(body.contains("if case .click(let c, .sites) = gesture"),
                "a click outside the sites row is widened to an annotation the user did not aim at")
    }

    /// **STRUCTURE → PANEL.** And from the EXPLICIT selection, not the
    /// pronoun antecedent: `lastSelection` is set by every show, colour and
    /// hide, so reading it highlighted the whole chain after `show the
    /// protein as cartoon`. The atom halo had this bug and it was fixed; the
    /// ribbon kept it.
    @Test("the panel highlights the explicit selection")
    func panelReadsTheSelection() throws {
        let app = try Self.app()
        guard let r = app.range(of: "private var selectedSpan:") else {
            Issue.record("the panel no longer reads a selection back")
            return
        }
        // To the end of the property, not a character count: a comment
        // explaining WHY it must not read the antecedent pushed the code
        // past a fixed window, and the test failed on a correct fix. The
        // same trap as the `GAWPMigrate` linkage check earlier today.
        let after = app[r.upperBound...]
        let end = after.range(of: "\n    private ")?.lowerBound
            ?? after.endIndex
        // **COMMENTS STRIPPED.** The note explaining why this must not read
        // the antecedent names the antecedent, so a raw search found it and
        // failed on correct code. Assert against what EXECUTES.
        let body = String(after[..<end])
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                guard let i = line.range(of: "//") else { return String(line) }
                return String(line[line.startIndex..<i.lowerBound])
            }
            .joined(separator: "\n")
        #expect(body.contains("scene.scene.selected"),
                "the panel reads something other than the explicit selection")
        #expect(!body.contains("scene.scene.lastSelection"),
                "the panel is back on the pronoun antecedent, so any styling statement highlights the whole chain")
    }
}

@Suite("the sequence row's colouring is a toggle, and it is chrome")
struct SequenceColouringTests {

    static func app() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **CHROME, BY FABLE'S RULE 3.** Would the exported figure, or the
    /// session on reload, differ? It would not: this changes which question
    /// the row answers, not what the figure is. So it writes no sentence —
    /// and a sentence here would be worse than useless, since it would
    /// appear in the script and the export.
    @Test("the toggle writes no sentence")
    func toggleIsChrome() throws {
        let app = try Self.app()
        guard let r = app.range(of: "ForEach(SequenceColouring.allCases") else {
            Issue.record("the sequence-colour menu item is gone")
            return
        }
        let item = String(app[r.lowerBound...].prefix(400))
        #expect(item.contains("sequenceColouring = c"),
                "the menu item does not set the toggle")
        #expect(!item.contains("statementRequested"),
                "the toggle submits a sentence; it is chrome and must not")
    }

    /// **THE FIGURE'S COLOURS COME FROM THE RENDERER, NOT A SECOND
    /// CALCULATION.** The renderer decides what colour a residue is; a panel
    /// that worked it out again would disagree with the picture above it,
    /// and nothing would report the disagreement.
    @Test("figure colours are read from the built scene")
    func readsTheBuiltScene() throws {
        let app = try Self.app()
        #expect(app.contains("Engine.current?.scene?.ribbonResidueColours"),
                "the panel no longer reads the renderer's own colours")
        // **NO PALETTE LOOKUP IN THE APP MAY FORGET THE RAMP.**
        //
        // This asserted the source contained `PaletteTexture.indices()`
        // exactly, and on 2026-12-08 it became
        // `indices(scale: figureScale)` — the sixth source-reading
        // proxy in two days to fail on a correct change. The claim it
        // stands for is that the panel maps indices the way the
        // renderer does, and since the table now has a block holding
        // the FIGURE's ramp, mapping them the same way means carrying
        // that ramp. A no-argument lookup is the defect: it would
        // read viridis out of a charge figure.
        #expect(!app.contains("PaletteTexture.indices()"), """
            the app builds a palette table with no scale, so a
            continuous figure's colours would be read against
            whichever ramp the default names rather than the one the
            figure draws
            """)
        #expect(app.contains("PaletteTexture.indices(scale:"),
                "the panel no longer maps palette indices to colours the way the renderer does")
    }

    /// **THE DEFAULT IS A DECISION, SO IT IS PINNED.**
    ///
    /// It was `.figure` for one day and `.chemistry` before that, and in
    /// neither case did any test say which. A default nothing asserts is a
    /// default that can be changed by an editing accident and reported by
    /// nobody — and this one decides what a reader sees in the first second
    /// after a structure opens.
    ///
    /// Read from the source rather than from a live `FileRequests`, because
    /// constructing one here would drag the whole app's observable object
    /// into a style test.
    @Test("the row answers chemistry until asked otherwise")
    func defaultIsChemistry() throws {
        let app = try Self.app()
        #expect(app.contains("var sequenceColouring: SequenceColouring = .chemistry"),
                "the sequence row's default colouring has changed; Marc reversed this to chemistry on 2026-11-25 because a freshly loaded structure is one colour and a figure-coloured row then says nothing")
    }

    /// **EVERY MODE MUST EXIST AND BE REACHABLE** — counted by name, not
    /// by number.
    ///
    /// This asserted `count == 2`, which is a fact about the enum's size
    /// rather than about the row's behaviour, so adding the third mode
    /// Marc asked for broke a test that had nothing to say about it. A
    /// count fights an addition; a list of required cases does not, and
    /// still fails if one is removed.
    @Test("both modes exist and the row honours them")
    func bothModes() throws {
        for mode in [SequenceColouring.chemistry, .secondary, .figure] {
            #expect(SequenceColouring.allCases.contains(mode),
                    "\(mode.rawValue) is no longer offered")
        }
        let app = try Self.app()
        #expect(app.contains("if colouring == .figure,"),
                "the row ignores the toggle")
        // Falls back rather than drawing a gap: a residue the figure has no
        // colour for still has a chemistry.
        guard let r = app.range(of: "if colouring == .figure,") else { return }
        // **ORDER, NOT DISTANCE.** This took the next 1200 characters and
        // looked in them, with a comment admitting that "a tight count
        // measures the prose" — and then a fourth colouring mode, with
        // the paragraph explaining it, pushed the fallback past the
        // window and failed a test about something else entirely.
        //
        // What the row must do is fall back AFTER the figure branch, and
        // that is what is asserted: the chemistry call exists, and it
        // comes later in the file. Prose between them is free.
        let after = String(app[r.lowerBound...])
        #expect(after.contains("ResidueColouring.chemistry(ofOneLetter:"),
                "a residue the figure has no colour for draws nothing instead of falling back")
    }
}

@Suite("the panel highlights what is selected, not its range")
struct SelectionBandTests {

    /// **A SELECTION OF TWO RESIDUES MUST NOT LIGHT UP THIRTY-EIGHT.**
    ///
    /// `selectedSpan` used to return `RibbonSpan(from: min, to: max)` — a
    /// contiguous band. Crambin's disulphide is residues 3 and 40, so
    /// selecting it drew a bar across every residue between them, thirty-six
    /// of which are not selected.
    ///
    /// It survived because every fixture a test selected on used a
    /// contiguous range, where min…max and the set are the same thing.
    /// Measured live with `--sitetest` on 1CRN after the fix: 2 columns.
    @Test("the selected columns are a set, not a range")
    func selectionIsASet() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("private var selectedSpan: Set<Int>"),
                "the selection collapsed back to a contiguous span")
        #expect(!app.contains("return RibbonSpan(from: lo, to: hi)"),
                "the selection is being rebuilt from min and max")
        // And the drawing iterates them rather than filling one rect.
        guard let r = app.range(of: "if !selected.isEmpty {") else {
            Issue.record("the selection highlight no longer draws per column")
            return
        }
        let body = String(app[r.lowerBound...].prefix(400))
        #expect(body.contains("for c in selected"),
                "the highlight fills a range instead of the selected columns")
    }
}

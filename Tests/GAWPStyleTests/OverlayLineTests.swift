// OverlayLineTests.swift — what wins when two things want to speak.
import Testing
import Foundation
@testable import GAWPStyle

/// **THE PRIORITY TABLE, AS ASSERTIONS.**
///
/// The hard part of a context-sensitive readout is not drawing it. It is
/// deciding what wins when two contexts are live at once, and that decision
/// made inside a SwiftUI body is one no test can reach — which is how the
/// five surfaces this replaces each came to answer the same question
/// differently.
///
/// Marc chose the order on 2026-11-25, with the trade stated for the one
/// that is genuinely arguable (`pointer` over `selection`).
@Suite("one line, and what wins when two things want it")
struct OverlayLineTests {

    static let loaded = OverlayLine.Loaded(
        name: "1ATP", provenance: "X-ray 2.20 Å · 3 chains · 370 residues",
        siteCount: 7)
    static let selected = OverlayLine.Selected(
        phrase: "residues from 50 to 55 of chain E",
        detail: "6 residues · 41 atoms")
    static let answer = OverlayLine.Answered(
        value: "8.31 Å", criteria: "distance, centroid to centroid")
    static let pointed = OverlayLine.Pointed(
        label: "disulphide 6–127", evidence: "SG–SG ≤ 2.5 Å")

    /// Nothing loaded is nothing said. A line reading "no structure" is
    /// furniture claiming to be information, and the viewport already shows
    /// the drop hint.
    @Test("an empty app says nothing")
    func emptySaysNothing() {
        #expect(OverlayLine.resolve(OverlayLine.Input()) == nil)
    }

    /// **THE RESIDUE'S NAME, NOT ONLY THE PHRASE THAT SELECTS IT.**
    ///
    /// Marc, 2026-12-02: *"residue name in bottom panel should report the
    /// residue name for example, 'Residue GLU 170 of chain E 9 atoms' for
    /// 1atp"*. `phrase` is what the GRAMMAR selects by and says nothing
    /// about which residue it is.
    @Test("a selection that resolved to one residue is named")
    func oneResidueIsNamed() throws {
        let l = try #require(OverlayLine.resolve(OverlayLine.Input(
            selection: OverlayLine.Selected(
                phrase: "residue 170 of chain E",
                detail: "9 atoms",
                resolved: "Residue GLU 170 of chain E"),
            structure: Self.loaded)))
        #expect(l.subject == "Residue GLU 170 of chain E",
                "the line said \(l.subject)")
        #expect(l.detail == "9 atoms")
    }

    /// And a selection with nothing better to say still shows the script's
    /// own words: a count is not a name, and putting "6 residues" where the
    /// phrase goes would lose what was selected.
    @Test("a selection of several residues keeps the script's phrase")
    func severalKeepThePhrase() throws {
        let l = try #require(OverlayLine.resolve(
            OverlayLine.Input(selection: Self.selected,
                              structure: Self.loaded)))
        #expect(l.subject == "residues from 50 to 55 of chain E",
                "the line said \(l.subject)")
        #expect(l.detail == "6 residues · 41 atoms")
    }

    @Test("at rest it names the structure, with its sites")
    func atRest() throws {
        let l = try #require(OverlayLine.resolve(
            .init(structure: Self.loaded)))
        #expect(l.level == .structure)
        #expect(l.subject == "1ATP")
        #expect(l.detail.contains("370 residues"))
        #expect(l.controls == .structure(sites: 7, hasMap: false))
    }

    /// A structure with nothing to say offers no menu rather than an empty
    /// one — the same rule the workspace tabs and the margin's list follow.
    @Test("a structure with no sites and no map offers no menu")
    func noSitesNoMenu() throws {
        let bare = OverlayLine.Loaded(name: "1UBQ", provenance: "X-ray",
                                      siteCount: 0)
        let l = try #require(OverlayLine.resolve(.init(structure: bare)))
        #expect(l.controls == .none)
    }

    /// **THE CONTOUR MENU NEARLY WENT MISSING.** It lived on the context
    /// bar, the bar was deleted, and its own test is what noticed — so a map
    /// would have been openable with no way to contour it.
    ///
    /// Both menus hang off one case, because a structure can have sites AND
    /// a map and the line has one trailing slot. Modelling them separately
    /// is how one of them goes missing the first time both are true.
    @Test("a map offers its contour menu, with or without sites")
    func mapOffersContour() throws {
        let mapOnly = OverlayLine.Loaded(name: "1ATP", provenance: "X-ray",
                                         siteCount: 0, hasMap: true)
        let l1 = try #require(OverlayLine.resolve(.init(structure: mapOnly)))
        #expect(l1.controls == .structure(sites: 0, hasMap: true))
        let both = OverlayLine.Loaded(name: "1ATP", provenance: "X-ray",
                                      siteCount: 7, hasMap: true)
        let l2 = try #require(OverlayLine.resolve(.init(structure: both)))
        #expect(l2.controls == .structure(sites: 7, hasMap: true),
                "a structure with both offers only one of them")
    }

    /// **THE LADDER, EVERY RUNG.** Each case adds one context to all the
    /// ones below it and asserts the new one wins — so a reordering shows
    /// up here as several failures rather than one.
    @Test("each context beats everything under it", arguments: [
        (0, OverlayLine.Level.structure),
        (1, OverlayLine.Level.selection),
        (2, OverlayLine.Level.result),
        (3, OverlayLine.Level.pointer),
        (4, OverlayLine.Level.tool),
        (5, OverlayLine.Level.problem),
    ])
    func ladder(_ step: (Int, OverlayLine.Level)) throws {
        var i = OverlayLine.Input(structure: Self.loaded)
        if step.0 >= 1 { i.selection = Self.selected }
        if step.0 >= 2 { i.result = Self.answer }
        if step.0 >= 3 { i.pointer = Self.pointed }
        if step.0 >= 4 { i.tool = OverlayLine.ArmedTool(name: "measure") }
        if step.0 >= 5 { i.problem = "\"make\" is not one of the 22 verbs" }
        let l = try #require(OverlayLine.resolve(i))
        #expect(l.level == step.1,
                "with \(step.0) contexts live the line showed \(l.level)")
    }

    /// **THE CALL MARC MADE, AND THE REASON IT IS SAFE.**
    ///
    /// Pointing at a ligand while a helix is selected shows the ligand. The
    /// selection is not lost: it keeps its halo and its band in the sequence
    /// row, and the line returns to it the instant the pointer leaves. The
    /// alternative makes hover useless whenever anything is selected, which
    /// is nearly always.
    @Test("pointing wins over the selection, and gives it straight back")
    func pointerWinsAndReturns() throws {
        var i = OverlayLine.Input(selection: Self.selected,
                                  structure: Self.loaded)
        i.pointer = Self.pointed
        let while_ = try #require(OverlayLine.resolve(i))
        #expect(while_.subject == "disulphide 6–127")
        #expect(while_.detail == "SG–SG ≤ 2.5 Å")
        i.pointer = nil
        let after = try #require(OverlayLine.resolve(i))
        #expect(after.level == .selection)
        #expect(after.subject == Self.selected.phrase,
                "the selection did not come back unchanged")
    }

    /// **NO VERB IS EVER DRAWN BESIDE A NOUN IT WOULD NOT ACT ON.**
    ///
    /// This is the invariant that makes the popover safe to delete. The
    /// popover put the verb next to its object in space; the line puts it
    /// next to its object in the sentence, and only there. Swept over every
    /// combination rather than argued, because this is the one way the
    /// consolidation could be actively dangerous rather than merely untidy.
    @Test("the verbs appear only beside the selection")
    func verbsOnlyBesideSelection() {
        let all: [OverlayLine.Input] = (0..<64).map { bits in
            var i = OverlayLine.Input()
            if bits & 1 != 0 { i.structure = Self.loaded }
            if bits & 2 != 0 { i.selection = Self.selected }
            if bits & 4 != 0 { i.result = Self.answer }
            if bits & 8 != 0 { i.pointer = Self.pointed }
            if bits & 16 != 0 { i.tool = OverlayLine.ArmedTool(name: "measure") }
            if bits & 32 != 0 { i.problem = "no" }
            return i
        }
        for i in all {
            guard let l = OverlayLine.resolve(i) else { continue }
            guard l.controls == .verbs else { continue }
            #expect(l.level == .selection,
                    "verbs were offered at level \(l.level)")
            #expect(l.subject == Self.selected.phrase,
                    "verbs were offered beside \(l.subject), which is not the selection")
        }
    }

    /// **A QUESTION IS NOT A REFUSAL**, and the line said "Not run" to both.
    ///
    /// `CommandLayer` labels its cards — `Out of scope`, `Not understood`,
    /// `Needs a criterion` — and the only reader of those labels was
    /// `ResultCard`, drawn by nothing since the status overlay went. So the
    /// app knew which kind of problem it had and the line said the same two
    /// words to all four, including to the one that is the app ASKING the
    /// user for a criterion rather than refusing what they asked for.
    @Test("a problem says what kind it is")
    func problemSaysItsKind() throws {
        var i = OverlayLine.Input(structure: Self.loaded)
        i.problem = "which chain?"
        let plain = try #require(OverlayLine.resolve(i))
        #expect(plain.subject == "Not run", "the default head is gone")
        i.problemHead = "Needs a criterion"
        let asked = try #require(OverlayLine.resolve(i))
        #expect(asked.subject == "Needs a criterion",
                "the line calls a question a refusal")
        #expect(asked.detail == "which chain?")
        #expect(asked.controls == .dismiss)
        // An empty label is not a label.
        i.problemHead = ""
        #expect(try #require(OverlayLine.resolve(i)).subject == "Not run",
                "an empty head leaves the line with no word at all")
    }

    /// **THE `frozen` MARK IS A CLAIM, SO NOT EVERY ANSWER WEARS IT.**
    ///
    /// §3: a measurement is a claim with a method attached, and the mark
    /// says this number was frozen into the script. The app's other answers
    /// — a fetch receipt, an import summary, the reason a statement changed
    /// nothing — are not records of anything. They reached this level on
    /// 2026-11-26, when `note(…)` was given a surface again, and they must
    /// not arrive wearing a provenance mark that is false of them.
    @Test("only a frozen record carries the frozen mark")
    func onlyRecordsAreMarked() throws {
        let frozen = try #require(OverlayLine.resolve(
            .init(result: Self.answer, structure: Self.loaded)))
        #expect(frozen.controls == .provenance)
        let said = OverlayLine.Answered(
            value: "No style sheet called Elora.", criteria: "",
            isFrozen: false)
        let note = try #require(OverlayLine.resolve(
            .init(result: said, structure: Self.loaded)))
        #expect(note.level == .result, "an answer that is not a record cannot reach the line")
        #expect(note.controls == .none,
                "a sentence that records nothing is wearing the frozen mark")
    }

    /// An armed tool says what the next click will do, before and after the
    /// first pick.
    @Test("an armed tool talks the user through it")
    func armedTool() throws {
        var i = OverlayLine.Input(selection: Self.selected,
                                  structure: Self.loaded)
        i.tool = OverlayLine.ArmedTool(name: "measure")
        let first = try #require(OverlayLine.resolve(i))
        #expect(first.subject == "Measure")
        #expect(first.detail == "click two residues",
                "the measure tool no longer volunteers what it does")
        #expect(first.controls == .cancel)
        i.tool = OverlayLine.ArmedTool(name: "measure", firstPick: "LYS 72 of chain E")
        let second = try #require(OverlayLine.resolve(i))
        #expect(second.subject.contains("from LYS 72 of chain E"))
        #expect(second.detail == "click the second residue")
    }

    /// **THE ONE MERGE.** A measurement with one pick made, plus a hover,
    /// previews exactly what the click will write. It is the only case where
    /// two live contexts are about the same act, which is why it is the only
    /// place two of them appear at once.
    @Test("a hover during a measurement previews the second operand")
    func measurePreview() throws {
        var i = OverlayLine.Input(structure: Self.loaded)
        i.tool = OverlayLine.ArmedTool(name: "measure", firstPick: "LYS 72 of chain E")
        i.pointer = OverlayLine.Pointed(label: "GLU 91 of chain E")
        let l = try #require(OverlayLine.resolve(i))
        #expect(l.level == .tool, "the hover took the line from the tool")
        #expect(l.subject == "Measure from LYS 72 of chain E → GLU 91 of chain E")
        #expect(l.detail == "click to measure")
    }

    /// A problem is the only state in which what the reader believes about
    /// the scene is wrong, so it beats everything — and it lasts one act, so
    /// it cannot become a banner.
    @Test("a problem beats everything and is dismissible")
    func problemWins() throws {
        var i = OverlayLine.Input(selection: Self.selected,
                                  structure: Self.loaded)
        i.tool = OverlayLine.ArmedTool(name: "measure", firstPick: "LYS 72")
        i.pointer = Self.pointed
        i.result = Self.answer
        i.problem = "\"make\" is not one of the 22 verbs"
        let l = try #require(OverlayLine.resolve(i))
        #expect(l.level == .problem)
        #expect(l.isProblem)
        #expect(l.subject == "Not run")
        #expect(l.detail.contains("22 verbs"))
        #expect(l.controls == .dismiss)
    }

    /// **MOVING THE POINTER IS NOT AN ACT.**
    ///
    /// A result holds "until the next act". If a mouse-move counted, the
    /// number would vanish the moment you reached for the mouse to copy it
    /// — and reading the line is done with the pointer in the first place.
    @Test("an act clears the line, and moving the pointer is not one")
    func whatCounts() {
        #expect(OverlayLine.clears(.statement))
        #expect(OverlayLine.clears(.edit))
        #expect(OverlayLine.clears(.escape))
        #expect(OverlayLine.clears(.click))
        #expect(!OverlayLine.clears(.pointerMove),
                "a result would vanish as the user reached for it")
    }

    /// The levels order as the ladder says, so a comparison in a view
    /// cannot disagree with `resolve`.
    @Test("the levels compare in priority order")
    func levelsCompare() {
        let order: [OverlayLine.Level] =
            [.structure, .selection, .result, .pointer, .tool, .problem]
        for (a, b) in zip(order, order.dropFirst()) {
            #expect(a < b, "\(a) does not rank below \(b)")
        }
    }
}

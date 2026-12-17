import Testing
import Foundation
@testable import GAWPStyle

/// **WHAT ⌘-CLICK DOES, WHICH NOTHING TESTED UNTIL THE MOUSE SUITE WENT.**
///
/// Marc ruled on 2026-12-16 that the deleted pointer checks should be
/// replaced by tests of the routing they exercised. This is the click half.
///
/// `ResidueOpening` was already the shared, testable type the ruling asks
/// for — `handleViewportClick` reaches a hit, hands it to
/// `ResidueOpening.after(click:open:adding:)`, and writes whatever that
/// returns — so no refactor was needed here. **What was missing was any
/// test of `adding: true` at all.** The whole tree calls
/// `after(click:open:adding:)` with `adding:` false or not at all; the only
/// thing that ever exercised the ⌘ path was
/// `InteractionTest.clickOpensAndClosesAResidue`, which posted a real
/// ⌘-click and is now deleted.
///
/// That path is worth a test on its own history. The check that covered it
/// failed on 2026-12-11 reporting "⌘-click left 0 residues open" while the
/// app had done exactly the right thing twice: `residueOfAtom` holds
/// INDICES and every comparison the harness made was against an
/// `authSeqID`, which on 1UBQ differ by one — so it aimed at the one
/// residue it meant to avoid and closed it. The rule below is what it was
/// aiming at, and it can be stated without a pointer.
@Suite("what a ⌘-click adds and takes away")
struct AdditiveClickTests {

    /// Plain click: one residue, and the others close.
    @Test("a plain click replaces whatever was open")
    func plainReplaces() {
        let open = ResidueOpening.after(
            click: "residue 21 of chain A",
            open: ["residue 45 of chain A", "residue 46 of chain A"],
            adding: false)
        let why = "a click without ⌘ opens the residue clicked and closes "
                + "the rest; this returned \(open)"
        #expect(open == ["residue 21 of chain A"], "\(why)")
    }

    /// ⌘-click: the new one joins the others rather than replacing them,
    /// and the ORDER is the order they were opened in.
    @Test("⌘-click adds to what is open, keeping the order")
    func commandAdds() {
        var open = ResidueOpening.after(click: "residue 45 of chain A",
                                        open: [], adding: true)
        open = ResidueOpening.after(click: "residue 46 of chain A",
                                    open: open, adding: true)
        open = ResidueOpening.after(click: "residue 47 of chain A",
                                    open: open, adding: true)
        let why = "three ⌘-clicks should leave three residues open in the "
                + "order they were clicked; this left \(open)"
        #expect(open == ["residue 45 of chain A",
                         "residue 46 of chain A",
                         "residue 47 of chain A"], "\(why)")
    }

    /// **THE CASE THE HARNESS GOT WRONG.** ⌘-clicking a residue that is
    /// already open CLOSES it — correctly — and leaves the rest standing.
    /// A check that aims at a residue already open, believing it to be a
    /// different one, measures this and reports it as a failure to add.
    @Test("⌘-click on an already-open residue closes just that one")
    func commandOnOpenCloses() {
        let open = ResidueOpening.after(
            click: "residue 46 of chain A",
            open: ["residue 45 of chain A",
                   "residue 46 of chain A",
                   "residue 47 of chain A"],
            adding: true)
        let why = "⌘-clicking an open residue should close that one and "
                + "keep the others; this returned \(open)"
        #expect(open == ["residue 45 of chain A", "residue 47 of chain A"],
                "\(why)")
    }

    /// And a PLAIN click on an already-open residue closes everything —
    /// which is a different answer to the same pixel, and the one a reader
    /// is most likely to get the wrong way round.
    @Test("a plain click on an already-open residue closes everything")
    func plainOnOpenClosesAll() {
        let open = ResidueOpening.after(
            click: "residue 46 of chain A",
            open: ["residue 45 of chain A", "residue 46 of chain A"],
            adding: false)
        let why = "a plain click on an open residue takes its show line "
                + "back out and closes the rest; this returned \(open)"
        #expect(open.isEmpty, "\(why)")
    }

    /// The statement that follows, which is what actually reaches the
    /// script. `selectStatement` is flat per chain rather than one `and`
    /// per residue — sixty of those overflowed the parser's stack.
    @Test("the selection that follows is one flat phrase, not a chain of and")
    func selectionIsFlat() {
        let open = ["residue 45 of chain A",
                    "residue 46 of chain A",
                    "residue 47 of chain A"]
        let s = ResidueOpening.selectStatement(open)
        #expect(s.contains("45") && s.contains("46") && s.contains("47"),
                "all three open residues should be named; got \(s)")
        let flat = "the phrase should list residues under one chain rather "
                 + "than repeating `of chain A` per residue, which is what "
                 + "overflowed the parser at sixty; got \(s)"
        #expect(!s.contains("of chain A and residue"), "\(flat)")
    }

    /// And closing the last one says so, rather than writing an empty
    /// `select` that the grammar would refuse.
    @Test("closing the last residue selects nothing")
    func emptySelectsNothing() {
        let got = ResidueOpening.selectStatement([])
        let why = "an empty opening should write `select nothing`; got "
                + "\(got)"
        #expect(got == "select nothing", "\(why)")
    }

    /// **A CONTROL FOR THE SUITE ITSELF.** Every expectation above would
    /// hold just as well if `adding:` were ignored entirely and the rule
    /// always replaced. This is the one that would not: with `adding`
    /// ignored, a second ⌘-click would return one residue instead of two.
    /// Without it this suite could not tell the ⌘ path from its absence,
    /// which is the whole thing it was written to cover.
    @Test("the flag is load-bearing: adding and not adding differ")
    func theFlagDoesSomething() {
        let withFlag = ResidueOpening.after(click: "residue 46 of chain A",
                                            open: ["residue 45 of chain A"],
                                            adding: true)
        let without = ResidueOpening.after(click: "residue 46 of chain A",
                                           open: ["residue 45 of chain A"],
                                           adding: false)
        let why = "⌘ should add and a plain click should replace, so the "
                + "two must differ; got \(withFlag) and \(without)"
        #expect(withFlag.count == 2 && without.count == 1, "\(why)")
    }
}

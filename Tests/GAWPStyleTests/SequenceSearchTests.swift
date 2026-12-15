// SequenceSearchTests.swift — ⌥⌘F.
import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("the sequence search")
struct SequenceSearchTests {

    /// Crambin's first twelve: T T C C P S I V A R S N, numbered from 1.
    static func columns() -> [RibbonColumn] {
        let seq = Array("TTCCPSIVARSN")
        return seq.enumerated().map { i, c in
            RibbonColumn(column: i, residueIndex: i, oneLetter: c,
                         secondary: nil, isObserved: true,
                         authorNumber: i + 1)
        }
    }

    /// **A QUERY HAS READINGS, NOT A CLASSIFICATION.**
    ///
    /// This asserted `classify(q) == oneKind`, and that single answer was
    /// the defect: a string that could be read three ways was assigned one
    /// reading silently, and the silent one was the pattern. `readings`
    /// lists them in the order they are tried, and `run` is what decides
    /// which of them actually answers — because that needs the chain and
    /// its columns, which `readings` deliberately does not have.
    @Test("a query's readings come back in order of specificity")
    func classification() {
        #expect(SequenceSearch.readings("170") == [.number(170)])
        #expect(SequenceSearch.readings("  ").isEmpty)

        // **`E170` IS CHAIN E RESIDUE 170 FIRST**, because that is how a
        // paper writes it — and glutamate 170 SECOND, which is what makes
        // it find GLU170 on a single-chain file instead of answering "no
        // match in chain A" as it used to.
        #expect(SequenceSearch.readings("E170")
                == [.named(chain: "E", number: 170),
                    .residue(code: "GLU", number: 170)])

        // **EVERY NUMBERING MARC LISTED, all reading the same.** His own
        // examples, 2026-12-11: *"PHE-129, PHE129, 129PHE, PHENYLALANINE
        // 129, etc etc"*.
        for q in ["PHE129", "PHE-129", "PHE 129", "129PHE", "129-PHE",
                  "phenylalanine 129", "PHENYLALANINE 129", "F129",
                  "find PHE 129"] {
            let r = SequenceSearch.readings(q)
            #expect(r.contains(.residue(code: "PHE", number: 129)),
                    "\(q) reads as \(r)")
        }

        // A type with no number means all of them, which is the reading
        // `Find all PHE` has to produce.
        for q in ["PHE", "all PHE", "find all phe", "phenylalanine",
                  "every phenylalanine", "F"] {
            #expect(SequenceSearch.readings(q)
                        .contains(.residue(code: "PHE", number: nil)),
                    "\(q) reads as \(SequenceSearch.readings(q))")
        }

        // **`DFG` IS A NAMED MOTIF BEFORE IT IS A PEPTIDE.** It used to be
        // only the peptide. The pattern reading is still there, last,
        // which is where it belongs.
        let dfg = SequenceSearch.readings("DFG")
        #expect(dfg.first == .annotated("dfg"), "DFG reads as \(dfg)")
        #expect(dfg.last == .motif("DFG"), "DFG reads as \(dfg)")
        #expect(SequenceSearch.readings("GxGxxG").last == .motif("GXGXXG"))

        // Generic nouns have one reading and it is the grammar's own
        // phrase, never the word typed.
        #expect(SequenceSearch.readings("ligand") == [.generic("the ligand")])
        #expect(SequenceSearch.readings("the ligands")
                == [.generic("the ligand")])
        #expect(SequenceSearch.readings("small molecules")
                == [.generic("the small molecules")])
        #expect(SequenceSearch.readings("waters") == [.generic("the water")])
        #expect(SequenceSearch.readings("ions") == [.generic("the metal")])

        // A short token that is no amino acid is offered as a component,
        // BEFORE the pattern reading — which is the whole of the `ATP`
        // bug: Ala-Thr-Pro is a tripeptide and ATP is not.
        let atp = SequenceSearch.readings("ATP")
        guard let c = atp.firstIndex(of: .component("ATP")),
              let m = atp.firstIndex(of: .motif("ATP")) else {
            Issue.record("ATP reads as \(atp)")
            return
        }
        #expect(c < m, "ATP is read as a peptide before it is a component")
    }

    /// **THE BUG, AS A TEST.** `GLY` in 1n8z, 1ppn and 9pap matched the
    /// tripeptide Gly-Leu-Tyr and reported "1 match" — a confident answer
    /// to a question nobody asked, outlined and offered for selection.
    ///
    /// Crambin's first twelve have no glycine, so the residue reading
    /// misses and the pattern reading is reached. It must still say what
    /// it did.
    @Test("a pattern match says it is a pattern match")
    func aPatternSaysSo() {
        // TTCCPSIVARSN: "SIV" is a real tripeptide here and no residue is
        // called SIV, so this can only be the pattern reading.
        let r = SequenceSearch.run("SIV", columns: Self.columns(), chain: "A")
        #expect(r.columns == [5, 6, 7], "columns: \(r.columns)")
        #expect(r.summary.contains("as a sequence pattern"), """
            the box reported \"\(r.summary)\" for a tripeptide match, \
            which is what made GLY in 1n8z a confident wrong answer
            """)
    }

    /// **A MISS NAMES WHAT IT TRIED.** "no match" on its own is the same
    /// answer for a residue that is not there and for a word the box never
    /// understood, and a user can act on only one of those.
    @Test("a miss says what was tried")
    func aMissSaysWhatItTried() {
        let r = SequenceSearch.run("TRP", columns: Self.columns(), chain: "A")
        #expect(r.columns.isEmpty)
        #expect(r.summary.contains("TRP"), "summary: \(r.summary)")
        // Crambin's twelve have no tryptophan, and TRP is also not a
        // pattern that matches, so both readings are reported.
        #expect(r.summary.contains("no match"), "summary: \(r.summary)")
    }

    /// Marc asked for free English in this box. The library owns no model,
    /// so it says when it has run out of readings rather than reporting a
    /// miss it cannot stand behind.
    @Test("a query that was never a pattern asks for the model")
    func unreadableQueriesAskForTheModel() {
        // U and O are not one-letter codes, so `nucleotide` was never a
        // pattern. The grammar refuses the word on purpose and names ATP
        // instead, which is the answer the user needs.
        let n = SequenceSearch.run("nucleotide",
                                   columns: Self.columns(), chain: "A")
        #expect(n.askTheModel, "summary: \(n.summary)")
        // `GxGxxG` on a chain with no glycine-rich loop is a real miss:
        // every letter is a code or the wildcard, so it was understood.
        let g = SequenceSearch.run("GxGxxG",
                                   columns: Self.columns(), chain: "A")
        #expect(!g.askTheModel, "a understood pattern was sent to the model")
    }

    @Test("a number finds the residue with that author number")
    func byNumber() {
        let r = SequenceSearch.run("3", columns: Self.columns(), chain: "A")
        #expect(r.columns == [2], "columns: \(r.columns)")
        #expect(r.statement == "select residue 3 of chain A")
    }

    /// A name naming a DIFFERENT chain from the one on screen must not
    /// match it: the panel is showing one chain, and reporting a hit in
    /// another is an answer to a question nobody asked.
    ///
    /// **AND THEN THE OTHER READING IS TRIED.** Crambin's residue 3 is a
    /// cysteine, not a glutamate, so neither reading answers and the
    /// summary names both — where it used to say only "no match in chain
    /// A", which is a true sentence about the question it did not ask.
    @Test("a name in another chain does not match this one")
    func wrongChain() {
        let r = SequenceSearch.run("E3", columns: Self.columns(), chain: "A")
        #expect(r.columns.isEmpty)
        #expect(r.statement == nil)
        #expect(r.summary.contains("chain E"), "summary: \(r.summary)")
        #expect(r.summary.contains("GLU"), "summary: \(r.summary)")
    }

    @Test("a motif matches, and x is any residue")
    func motifWildcard() {
        // TTCCPSIVARSN: "CxP" matches C-C-P at columns 3,4,5 (1-based 4..6).
        let r = SequenceSearch.run("CxP", columns: Self.columns(), chain: "A")
        #expect(r.columns == [2, 3, 4], "columns: \(r.columns)")
        #expect(r.statement == "select residues 3 to 5 of chain A")
    }

    /// **ONE MATCH SELECTS; SEVERAL ONLY OUTLINE — FOR A PATTERN.** Two
    /// occurrences of a motif are two different answers to "where is it",
    /// and picking one silently is the confident wrong answer R2 forbids.
    @Test("several pattern matches are outlined but select nothing")
    func ambiguousSelectsNothing() {
        // TTCCPSIVARSN. `Sx` matches S-I at 6 and S-N at 11 in author
        // numbering — two answers to one question, so the outlines show
        // both and Return does nothing. A two-letter pattern is needed
        // now that a single letter is read as the residue it names, and
        // the two matches must not OVERLAP: `Tx` looks like two matches
        // and is one, because the regex consumes TT and then finds no
        // further T. Measured, not assumed.
        let r = SequenceSearch.run("Sx", columns: Self.columns(), chain: "A")
        #expect(r.columns == [5, 6, 10, 11], "columns: \(r.columns)")
        #expect(r.statement == nil,
                "an ambiguous pattern picked one match silently")
        #expect(r.summary == "2 matches as a sequence pattern",
                "summary: \(r.summary)")
    }

    /// **A RESIDUE TYPE IS ONE ANSWER WITH MANY MEMBERS, so it selects.**
    ///
    /// This is the difference the pattern path's refusal does not apply
    /// to. Marc, 2026-12-11: *"'Find all PHE', which should select all
    /// PHENYLALANINE residues"* — so a type with no number must produce a
    /// statement, and the statement is the one phrase that says it.
    ///
    /// `T` used to be read as a one-letter PATTERN, match twice, and
    /// select nothing. It is threonine.
    @Test("a residue type selects every one of them, in one phrase")
    func aTypeSelectsAllOfThem() {
        for q in ["T", "THR", "threonine", "all THR", "find all threonine"] {
            let r = SequenceSearch.run(q, columns: Self.columns(),
                                       chain: "A")
            #expect(r.columns == [0, 1], "\(q) -> columns \(r.columns)")
            #expect(r.statement == "select residues named THR of chain A",
                    "\(q) -> \(r.statement ?? "(nothing)")")
        }
    }

    /// **`E170` ON A CHAIN THAT IS NOT E.** It answered "no match in
    /// chain A" while GLU170 sat in front of it. The chain reading is
    /// still first, and when it does not apply the residue reading is
    /// tried instead of the search giving up.
    @Test("a one-letter name falls back to the residue it names")
    func oneLetterFallsBackToTheResidue() {
        // Crambin's fourth residue is C, numbered 4.
        let r = SequenceSearch.run("C4", columns: Self.columns(), chain: "A")
        #expect(r.columns == [3], "columns: \(r.columns)")
        #expect(r.statement == "select residue 4 named CYS",
                "statement: \(r.statement ?? "(nothing)")")
    }

    /// A component and a generic noun are not in the protein chain, so
    /// there is nothing to outline — but Return still has somewhere to
    /// look, and the summary says where.
    @Test("a ligand outlines nothing and still selects")
    func ligandsSelectWithoutColumns() {
        // **THE STRUCTURE IS ASKED, NOT THE SPELLING.** Ala-Thr-Pro is a
        // legal peptide and so is Asp-Phe-Gly; the only thing that tells
        // `ATP` from `DFG` is whether the file holds that component.
        let atp = SequenceSearch.run("ATP", columns: Self.columns(),
                                     chain: "A", components: ["ATP", "MG"])
        #expect(atp.columns.isEmpty)
        #expect(atp.statement == "select ATP")
        // Without it, the component reading does not apply and the
        // pattern reading answers — saying that it is a pattern.
        let blind = SequenceSearch.run("ATP", columns: Self.columns(),
                                       chain: "A")
        #expect(blind.statement != "select ATP",
                "a component was claimed in a structure that has none")
        let lig = SequenceSearch.run("the ligand", columns: Self.columns(),
                                     chain: "A")
        #expect(lig.statement == "select the ligand")
        let wat = SequenceSearch.run("waters", columns: Self.columns(),
                                     chain: "A")
        #expect(wat.statement == "select the water")
    }

    /// **A QUERY IS NOT A REGULAR EXPRESSION.** Someone typing `C(2)` or a
    /// bare `[` means those characters. Compiling them would either match
    /// the wrong thing or, for an unbalanced bracket, make the whole
    /// search silently stop working.
    ///
    /// The pattern reading is now offered only for a query that is
    /// letters alone, which makes the claim stronger rather than weaker:
    /// a dot cannot be a wildcard because a string with a dot in it is
    /// never read as a pattern. The escaping in `motif` stays, because
    /// `x` is not the only thing a letters-only query can contain that a
    /// regex engine would take an interest in.
    ///
    /// And a query with no letter and no digit still says `no match`
    /// rather than going quiet, which is what an empty summary under a
    /// field with text in it looks like.
    @Test("regex metacharacters in a query are literal")
    func metacharactersAreLiteral() {
        let r = SequenceSearch.run("[", columns: Self.columns(), chain: "A")
        #expect(r.columns.isEmpty)
        #expect(r.summary == "no match",
                "an unbalanced bracket broke the search: \(r.summary)")
        // And a dot is a dot, not "any residue" — only x is special.
        let dot = SequenceSearch.run("T.C", columns: Self.columns(), chain: "A")
        #expect(dot.columns.isEmpty, "a dot behaved as a wildcard")
    }

    /// Every statement a search can submit must parse, or Return is a dead
    /// key on a result the user can see.
    @Test("every statement a search produces parses")
    func statementsParse() {
        for q in ["3", "A3", "CxP", "C", "SIV", "T", "THR", "all THR",
                  "C4", "cysteine 4", "4CYS", "ATP", "the ligand",
                  "waters", "ions", "the small molecules", "find all THR"] {
            let r = SequenceSearch.run(q, columns: Self.columns(), chain: "A")
            guard let line = r.statement else { continue }
            #expect((try? Canon.parse(line)) != nil,
                    "\(q) would submit \"\(line)\", which does not parse")
        }
    }

    /// **THE NOUN SPELLED OUT.** Marc's instruction was "all combinations
    /// of numbering". A bare `129` resolved and `residue 129` — the way a
    /// person says it out loud — found nothing, because "residue" was read
    /// as the residue's NAME and no amino acid is called that.
    @Test("the word residue is a word, not a name")
    func theNounIsStripped() {
        // A number only resolves against a column that carries it, so
        // this uses the suite's own twelve-residue chain and asks for
        // residue 5 — which is in it. Bare `5` already worked; what is
        // being tested is that the NOUN in front of it is not read as the
        // residue's name.
        let bare = SequenceSearch.run("5", columns: Self.columns(),
                                      chain: "A")
        #expect(bare.statement == "select residue 5 of chain A",
                "the bare number stopped working: \(bare.statement ?? "-")")
        for q in ["residue 5", "res 5", "residues 5", "position 5"] {
            let r = SequenceSearch.run(q, columns: Self.columns(),
                                       chain: "A")
            #expect(r.statement == "select residue 5 of chain A",
                    "\(q) gave \(r.statement ?? "nothing")")
        }
    }

    /// **PLURAL ENGLISH NAMES.** Marc asked for "common words using the
    /// language model, for example 'Find all PHE'". `all PHE` and
    /// `lysine` both resolved; `tyrosines`, `phenylalanines` and `all the
    /// glycines` found nothing — the same request in the words most
    /// people use.
    ///
    /// Asserted on `residueCode`, which is the thing that changed. Going
    /// through `run` would also need every one of these residues to be in
    /// the test sequence, so a miss would mean "not in this peptide"
    /// rather than "not understood" — and the test would be measuring the
    /// fixture.
    @Test("a plural English name resolves to its code")
    func pluralNames() {
        let cases = [("phenylalanines", "PHE"), ("tyrosines", "TYR"),
                     ("glycines", "GLY"), ("lysines", "LYS"),
                     ("histidines", "HIS"), ("cysteines", "CYS"),
                     ("tryptophans", "TRP"), ("prolines", "PRO")]
        for (q, code) in cases {
            #expect(SequenceSearch.residueCode(q) == code, """
                \(q) gave \(SequenceSearch.residueCode(q) ?? "nothing")
                """)
        }
    }

    /// **THE REASON THE PLURAL RULE IS NOT "DROP THE TRAILING S".**
    ///
    /// LYS, HIS and CYS are three-letter codes that END IN S. Trimming
    /// theirs would turn three amino acids into `LY`, `HI` and `CY` and
    /// lose them, and two of the three are in almost every structure.
    /// This is the positive control for that hazard: the de-pluralisation
    /// is reached only after the whole name has already failed to
    /// resolve, so these never meet it.
    @Test("the three codes that end in S still resolve")
    func codesEndingInS() {
        for code in ["LYS", "HIS", "CYS"] {
            #expect(SequenceSearch.residueCode(code) == code)
            #expect(SequenceSearch.residueCode(code.lowercased()) == code)
        }
        // And a word that is neither a name nor a name with an S on the
        // end is still nothing, rather than whatever dropping a letter
        // happens to produce.
        #expect(SequenceSearch.residueCode("ligands") == nil)
        #expect(SequenceSearch.residueCode("zzzz") == nil)
    }

    /// And it reaches the sentence, over a sequence that holds the
    /// residues being asked for.
    @Test("a plural English name selects all of them")
    func pluralSelects() {
        let seq = Array("FYGKHCWP")
        let columns = seq.enumerated().map { i, c in
            RibbonColumn(column: i, residueIndex: i, oneLetter: c,
                         secondary: nil, isObserved: true,
                         authorNumber: i + 1)
        }
        for (q, code) in [("phenylalanines", "PHE"), ("glycines", "GLY"),
                          ("histidines", "HIS"), ("cysteines", "CYS")] {
            let r = SequenceSearch.run(q, columns: columns, chain: "A")
            #expect(r.statement == "select residues named \(code) of chain A",
                    "\(q) gave \(r.statement ?? "nothing")")
        }
    }
}

@Suite("the search is wired, and outlines read as matches")
struct SequenceSearchWiringTests {

    /// **A SEARCH IS A QUESTION; A SELECTION IS AN ANSWER.** Typing in the
    /// field must change nothing — every keystroke of a query reaching the
    /// script would fill it with noise, which is the reason hover does not
    /// mutate either. Return is what commits, and what it commits is the
    /// SELECTION, through the same `submit` a typed line uses.
    ///
    /// **THE EIGHTH FAILURE OF A SOURCE PROXY, AND THE LAST.** The version
    /// before this one walked the braces of the `.onSubmit` closure and
    /// asserted the closure's TEXT contained `submit(line)`. Its own
    /// comment records that it was the seventh such guard in this package
    /// to fail on a correct change; it then became the eighth, on
    /// 2026-12-15, when Return's two statements moved into a named
    /// function so that the `--find` harness could press the same button
    /// the user presses. Behaviour unchanged, test red.
    ///
    /// Seven failures is not bad luck. A guard that reads the shape of the
    /// code is measuring the author's formatting, and this package cannot
    /// link `GAWPApp` to measure anything better. So it does the least
    /// that is still worth doing: it anchors on a NAME rather than on a
    /// region, which survives anything but renaming the function, and the
    /// REAL proof lives where it can run the code —
    /// `./build/GAWP.app/Contents/MacOS/GAWP --open 1atp --find "PHE-129"`,
    /// which prints the script after Return and is checked by
    /// `scripts/ci.sh`. See `BUILD.md` item 5.
    @Test("typing searches; only Return writes a sentence")
    func onlyReturnCommits() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        // 1. Return calls the one function, and does not do the work inline.
        guard let r = app.range(of: "private var searchField: some View") else {
            Issue.record("the search field is gone")
            return
        }
        let after = app[r.upperBound...]
        let end = after.range(of: "\n    /// What Return in the find box")?
            .lowerBound ?? after.endIndex
        let field = String(after[..<end])
        #expect(field.contains(".onSubmit {"),
                "Return does not commit the search")
        #expect(field.contains("submitSearch()"),
                "Return no longer calls submitSearch()")

        // 2. And that function selects, then looks at what it selected.
        guard let f = app.range(of: "func submitSearch() -> Bool {") else {
            let why = "submitSearch is gone — if it was renamed, rename it "
                + "here and in scripts/ci.sh's --find check"
            Issue.record("\(why)")
            return
        }
        var depth = 1
        var close = f.upperBound
        var i = f.upperBound
        while i < app.endIndex, depth > 0 {
            if app[i] == "{" { depth += 1 }
            if app[i] == "}" {
                depth -= 1
                if depth == 0 { close = i; break }
            }
            i = app.index(after: i)
        }
        #expect(depth == 0, "submitSearch is not closed")
        let body = String(app[f.upperBound..<close])
        #expect(body.contains("searchResult?.statement"),
                "Return submits something other than the search's result")
        #expect(body.contains("submit(line)"),
                "Return does not submit the search's statement")
        // **AND IT LOOKS AT WHAT IT SELECTED.** Marc, 2026-12-11: *"The
        // find should select and zoom into the part of the protein that is
        // searched for"*. Return used to write the selection and leave the
        // camera alone, so a hit on the far side of the protein was
        // outlined in the ruler and invisible in the figure.
        #expect(body.contains("look at the selection"), """
            Return selects without moving the camera, so a match the \
            figure is not already pointing at cannot be seen
            """)
        // A sentence, not a camera call: §1 makes the script the state and
        // a camera moved behind the script is a silent state change.
        #expect(!body.contains("camera ="),
                "the search moves the camera behind the script")
    }

    /// ⌥⌘F must reach a panel that is on screen, or it focuses a field
    /// nobody can see and appears to do nothing.
    @Test("asking to search shows the panel being searched")
    func searchRevealsThePanel() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: ".onChange(of: requests.focusSearch)") else {
            Issue.record("⌥⌘F is not handled")
            return
        }
        let body = String(app[r.lowerBound...].prefix(400))
        #expect(body.contains("showSequence = true"),
                "⌥⌘F can focus a field that is not on screen")
        #expect(body.contains("leaveFocusMode()"),
                "⌥⌘F does nothing in focus mode")
    }

    /// A six-residue motif at five points per column drew six adjacent
    /// dashed boxes that merged into a solid block, hiding the residues
    /// the outline was pointing at. A run is one match.
    @Test("contiguous matches outline as one box")
    func runsMerge() {
        #expect(SequenceSearch.runs(of: [49, 50, 51, 52, 53, 54]) == [49...54])
        #expect(SequenceSearch.runs(of: [3, 40]) == [3...3, 40...40])
        #expect(SequenceSearch.runs(of: [1, 2, 5, 6, 7]) == [1...2, 5...7])
        #expect(SequenceSearch.runs(of: []).isEmpty)
    }
}

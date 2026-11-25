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

    /// **THREE SHAPES, TOLD APART BY WHAT THEY LOOK LIKE.** A structural
    /// biologist types whichever is shortest and should not have to say
    /// which kind it was.
    @Test("a number, a name and a motif are told apart")
    func classification() {
        #expect(SequenceSearch.classify("170") == .number(170))
        #expect(SequenceSearch.classify("E170")
                == .named(chain: "E", number: 170))
        #expect(SequenceSearch.classify("DFG") == .motif("DFG"))
        #expect(SequenceSearch.classify("GxGxxG") == .motif("GXGXXG"))
        #expect(SequenceSearch.classify("  ") == nil)
    }

    @Test("a number finds the residue with that author number")
    func byNumber() {
        let r = SequenceSearch.run("3", columns: Self.columns(), chain: "A")
        #expect(r.columns == [2], "columns: \(r.columns)")
        #expect(r.statement == "select residue 3 of chain A")
    }

    /// A name naming a DIFFERENT chain from the one on screen must not
    /// match: the panel is showing one chain, and reporting a hit in
    /// another is an answer to a question nobody asked.
    @Test("a name in another chain does not match this one")
    func wrongChain() {
        let r = SequenceSearch.run("E3", columns: Self.columns(), chain: "A")
        #expect(r.columns.isEmpty)
        #expect(r.statement == nil)
        #expect(r.summary.contains("chain A"))
    }

    @Test("a motif matches, and x is any residue")
    func motifWildcard() {
        // TTCCPSIVARSN: "CxP" matches C-C-P at columns 3,4,5 (1-based 4..6).
        let r = SequenceSearch.run("CxP", columns: Self.columns(), chain: "A")
        #expect(r.columns == [2, 3, 4], "columns: \(r.columns)")
        #expect(r.statement == "select residues 3 to 5 of chain A")
    }

    /// **ONE MATCH SELECTS; SEVERAL ONLY OUTLINE.** Two occurrences of a
    /// motif are two different answers to "where is it", and picking one
    /// silently is the confident wrong answer R2 forbids.
    @Test("several matches are outlined but select nothing")
    func ambiguousSelectsNothing() {
        // "T" appears twice at the start.
        let r = SequenceSearch.run("T", columns: Self.columns(), chain: "A")
        #expect(r.columns.count == 2, "columns: \(r.columns)")
        #expect(r.statement == nil,
                "an ambiguous motif picked one match silently")
        #expect(r.summary == "2 matches")
    }

    /// **A QUERY IS NOT A REGULAR EXPRESSION.** Someone typing `C(2)` or a
    /// bare `[` means those characters. Compiling them would either match
    /// the wrong thing or, for an unbalanced bracket, make the whole
    /// search silently stop working.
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
        for q in ["3", "A3", "CxP", "C", "SIV"] {
            let r = SequenceSearch.run(q, columns: Self.columns(), chain: "A")
            guard let line = r.statement else { continue }
            #expect((try? Canon.parse(line)) != nil,
                    "\(q) would submit \"\(line)\", which does not parse")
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
    @Test("typing searches; only Return writes a sentence")
    func onlyReturnCommits() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: "private var searchField: some View") else {
            Issue.record("the search field is gone")
            return
        }
        let after = app[r.upperBound...]
        let end = after.range(of: "\n    /// What the current query")?.lowerBound
            ?? after.endIndex
        let body = String(after[..<end])
        // **THE SUBMIT IS INSIDE THE onSubmit, not merely nearby.**
        // Counting call sites in a fixed window counted the rest of the
        // file when the window failed to anchor — the same way three other
        // guards in this package have failed on correct code. So: take
        // the onSubmit closure itself and look in that.
        guard let o = body.range(of: ".onSubmit {") else {
            Issue.record("Return does not commit the search")
            return
        }
        let closure = String(body[o.upperBound...].prefix(120))
        #expect(closure.contains("submit(line)"),
                "Return does not submit the search's statement")
        #expect(closure.contains("searchResult?.statement"),
                "Return submits something other than the search's result")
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

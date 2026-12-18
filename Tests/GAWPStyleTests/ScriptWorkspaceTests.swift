import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Script workspace · INTERFACE.md §3")
struct ScriptWorkspaceTests {

    static func workspace(_ lines: [String]) throws -> ScriptWorkspace {
        var w = ScriptWorkspace()
        for l in lines { w.append(try Canon.parse(l)) }
        return w
    }

    /// TASK 3.11'S ACCEPTANCE CRITERION. GRAMMAR.md §7.3: "Every script line is
    /// self-contained. Reorder, delete, or copy any line and the meaning never
    /// changes."
    @Test("self-contained lines reorder freely")
    func reorderSelfContained() throws {
        var w = try Self.workspace([
            "show the protein as cartoon",
            "show ATP as sticks with yellow carbons",
            "hide water",
            "colour chain A in light grey",
        ])
        #expect(w.isFullyReorderable)
        let before = w.cards.map(\.line)

        try w.move(w.cards[3].id, to: 0)
        try w.move(w.cards[3].id, to: 1)
        // Every line still means exactly what it meant: the set is unchanged
        // and each statement re-renders identically.
        #expect(Set(w.cards.map(\.line)) == Set(before))
        for card in w.cards {
            #expect(try! Canon.parse(card.line).render() == card.line)
        }
    }

    /// §7.3's claim is UNQUALIFIED and it is false of pronouns, which §5.3
    /// explicitly provides. `colour them in red` means whatever the previous
    /// line selected; move it and it means something else. §7.3 is really
    /// asserting that `work on` is expanded away so no line inherits a hidden
    /// scope — a narrower claim that is easy to conflate with order
    /// independence.
    @Test("a pronoun line is not self-contained and the workspace says so")
    func pronounIsNotSelfContained() throws {
        let w = try Self.workspace([
            "select residues within 4.5 Å of ATP",
            "colour them in red",
        ])
        #expect(ScriptWorkspace.dependency(of: w.cards[0].statement)
                == .selfContained)
        #expect(ScriptWorkspace.dependency(of: w.cards[1].statement)
                == .dependsOnPrevious(pronoun: "them"))
        #expect(!w.isFullyReorderable)
        #expect(!w.header.reorderable)
    }

    /// Refused, with the remedy. Reordering anyway would change the figure
    /// without saying so; resolving the pronoun silently into a residue list
    /// would invent a binding the register owns, and that expansion is where a
    /// wrong residue enters.
    @Test("a reorder that would change meaning is refused with the fix")
    func reorderRefused() throws {
        var w = try Self.workspace([
            "select residues within 4.5 Å of ATP",
            "colour them in red",
            "show the protein as cartoon",
        ])
        let pronounCard = w.cards[1].id
        do {
            try w.move(pronounCard, to: 0)
            Issue.record("moving a pronoun line was allowed")
        } catch let e as ScriptWorkspace.ReorderError {
            guard case .wouldChangeMeaning(_, let p, let remedy) = e else {
                Issue.record("wrong error: \(e)"); return
            }
            #expect(p == "them")
            #expect(remedy.contains("call that"), "\(remedy)")
        }
        // Moving another line ACROSS it is refused too — the check is
        // symmetric, because the damage is the same either way.
        do {
            try w.move(w.cards[2].id, to: 0)
            Issue.record("moving a line across a pronoun line was allowed")
        } catch let e as ScriptWorkspace.ReorderError {
            guard case .wouldChangeMeaning = e else {
                Issue.record("wrong error: \(e)"); return
            }
        }
        // Nothing moved.
        #expect(w.cards.map(\.line) == [
            "select residues within 4.5 Å of ATP",
            "colour them in red",
            "show the protein as cartoon",
        ])
    }

    /// §5.4 says what `call that` is for, and this is it: naming the result
    /// turns a pronoun line into a self-contained one, after which §7.3's
    /// claim genuinely holds.
    @Test("naming the result makes the script reorderable")
    func callThatRestoresReorderability() throws {
        var w = try Self.workspace([
            "select residues within 4.5 Å of ATP",
            "call that the pocket",
            "colour the pocket in red",
            "show the protein as cartoon",
        ])
        #expect(w.isFullyReorderable, "naming did not remove the dependency")
        // And the move now succeeds.
        try w.move(w.cards[3].id, to: 0)
        #expect(w.cards[0].line == "show the protein as cartoon")
    }

    /// Deleting a line a following pronoun depends on changes what that
    /// pronoun means, so it is refused for the same reason.
    @Test("deleting a line a pronoun depends on is refused")
    func deleteRefused() throws {
        var w = try Self.workspace([
            "select residues within 4.5 Å of ATP",
            "colour them in red",
        ])
        #expect(throws: (any Error).self) { try w.delete(w.cards[0].id) }
        #expect(w.cards.count == 2)
        // Deleting the dependent line itself is fine.
        try w.delete(w.cards[1].id)
        #expect(w.cards.count == 1)
    }

    /// §3: "Every line can be disabled". A disabled line stays in the file as
    /// a comment, so the script remains a complete record rather than quietly
    /// losing what was switched off.
    @Test("a disabled line is kept in the file as a comment")
    func disabledLinesPersist() throws {
        var w = try Self.workspace([
            "show the protein as cartoon",
            "hide water",
        ])
        try w.setEnabled(w.cards[1].id, false)
        #expect(w.activeStatements.count == 1)
        #expect(w.header.disabled == 1)
        let text = w.text()
        #expect(text.contains("# off: hide the water"), "\(text)")
        // The file still parses, and the disabled line is a comment in it.
        let parsed = try Script.parse(text)
        #expect(parsed.statements.count == 1)
    }

    /// §3: "edited in place". Re-parsed, so an edit cannot introduce a line
    /// the grammar would not accept.
    @Test("an edit is re-parsed and a bad edit is rejected")
    func editIsValidated() throws {
        var w = try Self.workspace(["show the protein as cartoon"])
        try w.edit(w.cards[0].id, to: "show the protein as surface")
        #expect(w.cards[0].line == "show the protein as surface")
        // Rejected, and the card is unchanged.
        #expect(throws: (any Error).self) {
            try w.edit(w.cards[0].id, to: "show the protein as banana")
        }
        #expect(w.cards[0].line == "show the protein as surface")
    }

    /// §3: "Frozen bindings are visible, indented under their own line…
    /// Provenance is never hidden." And GRAMMAR.md §6 requires an
    /// "everything frozen in this script" surface.
    @Test("frozen bindings are surfaced with the line that produced them")
    func frozenPanel() throws {
        var w = ScriptWorkspace()
        var st = try Canon.parse("colour the pocket in yellow")
        st.bindings = [FreezeBinding(subject: "the pocket",
                                      resolution: "A:45,A:48,A:52",
                                      stamp: "sifts 2026-11")]
        w.append(st)
        w.append(try Canon.parse("show the protein as cartoon"))

        #expect(w.header.frozen == 1)
        #expect(w.header.lines == 2)
        let frozen = w.everythingFrozen
        #expect(frozen.count == 1)
        #expect(frozen[0].line == "colour the pocket in yellow")
        #expect(frozen[0].binding.render().contains("A:45"))

        // The binding is written indented under its own line.
        let text = w.text()
        let lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(of: "colour the pocket in yellow") else {
            Issue.record("statement line missing"); return
        }
        #expect(lines[i + 1].hasPrefix("  "), "binding not indented")
        #expect(lines[i + 1].contains("A:45"))
    }

    /// An edit drops the frozen bindings: they were resolved against the OLD
    /// statement, and carrying them over would attach a stale residue list to a
    /// different question — a frozen binding that no longer matches its line is
    /// worse than none.
    @Test("editing a line drops its stale bindings")
    func editDropsBindings() throws {
        var w = ScriptWorkspace()
        var st = try Canon.parse("colour the pocket in yellow")
        st.bindings = [FreezeBinding(subject: "the pocket", resolution: "A:45",
                                      stamp: "sifts 2026-11")]
        let id = w.append(st)
        #expect(w.header.frozen == 1)
        try w.edit(id, to: "colour the pocket in red")
        #expect(w.header.frozen == 0, "a stale binding survived an edit")
    }

    /// The file the workspace writes is a real `.gawp` file: stamped and
    /// re-parseable, so "the script is the artifact handed to a reviewer" (§3)
    /// is a fact rather than a slogan.
    @Test("the workspace writes a stamped, re-parseable file")
    func writesRealFile() throws {
        var w = try Self.workspace([
            "show the protein as cartoon in light grey, 60% transparent",
            "show ATP as sticks with yellow carbons",
        ])
        w.authoredWith = "gawp_qwen3-1.7b_250k_r2"
        let text = w.text()
        let parsed = try Script.parse(text)
        #expect(parsed.stamp?.authoredWith == "gawp_qwen3-1.7b_250k_r2")
        #expect(parsed.statements.map { $0.render() } == w.cards.map(\.line))
    }

    @Test("the header counts what §3 says it shows")
    func header() throws {
        var w = try Self.workspace([
            "show the protein as cartoon",
            "hide water",
            "colour chain A in red",
        ])
        try w.setEnabled(w.cards[1].id, false)
        let h = w.header
        #expect(h.lines == 3)
        #expect(h.disabled == 1)
        #expect(h.frozen == 0)
        #expect(h.reorderable)
    }
}

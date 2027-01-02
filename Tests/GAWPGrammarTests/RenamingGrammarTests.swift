import Testing
@testable import GAWPGrammar

/// `rename` and `renumber`, 2027-01-01: one canonical sentence each, and
/// the ways English, ChimeraX and PyMOL say them.
@Suite("renaming a chain and renumbering it are sentences")
struct RenamingGrammarTests {

    @Test("every spelling is the one sentence", arguments: [
        ("rename chain I to chain P", "rename chain I to chain P"),
        ("rename chain I to P", "rename chain I to chain P"),
        ("rename chain I as chain P", "rename chain I to chain P"),
        ("change the chain ID from I to B", "rename chain I to chain B"),
        ("change the chain ID of chain I to B", "rename chain I to chain B"),
        ("set the chain name of I to P", "rename chain I to chain P"),
        ("relabel chain I as B", "rename chain I to chain B"),
        ("changechains I B", "rename chain I to chain B"),
        ("changechains /I B", "rename chain I to chain B"),
        ("alter chain I, chain='B'", "rename chain I to chain B"),
        ("renumber chain I from 1", "renumber chain I from 1"),
        ("renumber the residues of chain I starting from 1",
         "renumber chain I from 1"),
        ("renumber chain I to start at 10", "renumber chain I from 10"),
        ("renumber chain I from -5", "renumber chain I from -5"),
        ("renumber /I start 1", "renumber chain I from 1"),
    ])
    func canonical(said: String, means: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == means, "\(said) → \(st.render())")
        // And the canonical sentence reads back as itself.
        #expect(try Canon.parse(means).render() == means)
    }

    @Test("the verb is the verb, and the new name or start is where the executor reads it")
    func whereTheValueIs() throws {
        let rename = try Canon.parse("rename chain I to chain P")
        #expect(rename.verb == .rename)
        #expect(rename.object?.text == "chain I", "\(rename.object?.text ?? "")")
        #expect(rename.modifiers.first { $0.kind == .toTarget }?.operands == ["P"])
        let renumber = try Canon.parse("renumber chain I from -5")
        #expect(renumber.verb == .renumber)
        #expect(renumber.modifiers.first { $0.kind == .toTarget }?.operands == ["-5"])
    }

    /// A chain's name keeps the case it was typed in: `b` and `B` are
    /// two chains in a large assembly.
    @Test("a name keeps its case")
    func caseKept() throws {
        #expect(try Canon.parse("rename chain I to chain b").render()
                == "rename chain I to chain b")
    }

    @Test("a colour is not a chain name, and half a sentence is not one", arguments: [
        "change chain I to red",
        "set the chain colour of I to red",
        "rename chain I",
        "renumber chain I",
        "renumber chain I 5",
        "rename chain I to chain P Q",
        "changechains A,B C,D",
        "alter chain E and resi 72, resn='ALA'",
        "alter all, b=0",
    ])
    func notARenaming(said: String) {
        let st = try? Canon.parse(said)
        #expect(st?.verb != .rename && st?.verb != .renumber,
                "\(said) → \(st?.render() ?? "")")
    }
}

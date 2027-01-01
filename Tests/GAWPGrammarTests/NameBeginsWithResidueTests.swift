import Testing
@testable import GAWPGrammar

/// **A NAME THAT BEGINS WITH AN AMINO ACID, 2027-01-01.**
///
/// `call the selection the glycine loop` has always bound the name: a name
/// is whatever follows. `select the glycine loop` then read `the glycine`
/// as the residue and stopped at `loop` — so the name could be given and
/// never used. Both viewers' own naming example is a kinase's glycine
/// loop, and the second corpus carries it as a pair of lines.
///
/// The statement is read a second time only when the first reading fails,
/// so these are in two groups: names that now parse, and residues that
/// must go on meaning the residue.
@Suite("a name may begin with an amino acid")
struct NameBeginsWithResidueTests {

    @Test("the name is read whole", arguments: [
        ("select the glycine loop", "select the glycine loop"),
        ("colour the glycine loop in red", "colour the glycine loop in red"),
        ("show the proline hinge as sticks",
         "show the proline hinge as sticks"),
        ("label the lysine gate", "label the lysine gate"),
        ("select glycine loop of chain E", "select glycine loop of chain E"),
        ("select the glycine loop within 5 Å of the ligand",
         "select the glycine loop within 5 Å of the ligand"),
    ])
    func named(_ said: String, _ want: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == want)
        // And it is a NAME, not the residue with a word left over.
        #expect(!st.render().contains("residues named"),
                "\(said) is still the amino acid")
    }

    @Test("a residue is still the residue", arguments: [
        ("select glycine", "select residues named GLY"),
        ("select the glycine residues", "select residues named GLY"),
        ("show glycine as sticks", "show residues named GLY as sticks"),
        ("colour glycine in red", "colour residues named GLY in red"),
        ("select glycine and proline",
         "select residues named GLY and residues named PRO"),
        ("count the glycine", "count residues named GLY"),
        ("mutate residue 72 to glycine", "mutate residue 72 to glycine"),
    ])
    func residue(_ said: String, _ want: String) throws {
        #expect(try Canon.parse(said).render() == want)
    }

    /// The second reading is not a way to make a broken sentence parse:
    /// when it fails too, the error is the FIRST one, about the word the
    /// plain reading stopped at.
    @Test("a sentence neither reading finishes keeps its first error")
    func firstError() {
        #expect {
            try Canon.parse("select the glycine foo bar baz as")
        } throws: { error in
            "\(error)".contains("found \"foo\"")
        }
    }
}

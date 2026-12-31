import Testing
@testable import GAWPGrammar

/// `select the ligand and chain I` parsed and `select chain I and the
/// ligand` did not: the chain's identifier list took the word after `and`
/// for a second chain. `select ATP and MN` stopped at the `and`, because a
/// component code is a name rather than a noun phrase and only noun
/// phrases joined.
@Suite("chains and component codes join like any other phrase")
struct ConjoinedNamesTests {

    @Test("the sentence round-trips", arguments: [
        "select chain E and chain I",
        "select chain E and the ligand",
        "show chain E and chain I as cartoon",
        "colour chain E and chain I in red",
        "select model 1 and model 2",
        "select ATP and MN",
        "show ATP and MN as spheres",
        "colour ATP and MN in red",
        "select the ligand and MN",
        "select ATP and residue 72",
        "show ATP and MN and the water as sticks",
    ])
    func joins(said: String) throws {
        #expect(try Canon.parse(said).render() == said, "\(said)")
    }

    @Test("each part is a part of the object", arguments: [
        ("select chain E and chain I", 2),
        ("select ATP and MN", 2),
        ("select chain E, chain I and the ligand", 3),
        ("select chains E and I and the ligand", 2),
    ])
    func parts(said: String, count: Int) throws {
        guard case .conjunction(let parts)? = try Canon.parse(said).object
        else {
            Issue.record("\(said) is not a conjunction")
            return
        }
        #expect(parts.count == count, "\(said): \(parts)")
    }

    @Test("a list of chain names is still one phrase", arguments: [
        "select chains E and I", "select chains A, B and C",
        "select chain A and B", "select models 1 and 2",
        // `h` is a word for the hydrogens, and H is the heavy chain.
        "show chains A and H as cartoon", "select chains H, L and C",
        "show chains L and H as surface in grey",
    ])
    func list(said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said)")
        if case .conjunction? = st.object {
            Issue.record("\(said) was split into phrases")
        }
    }

    @Test("what follows a separator and is not a name is left alone",
          arguments: [
        "show the ligand, 50% transparent",
        "show atoms as ball and stick",
        "measure the distance between ATP and MN",
    ])
    func untouched(said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == said, "\(said)")
        if case .conjunction? = st.object {
            Issue.record("\(said) grew a conjunction")
        }
    }

    @Test("a lower-case word after `and` is not a component code")
    func notACode() {
        #expect(!Parser.looksLikeAComponentCode("stick"))
        #expect(!Parser.looksLikeAComponentCode("E"))
        #expect(Parser.looksLikeAComponentCode("ATP"))
        #expect(Parser.looksLikeAComponentCode("2PG"))
        #expect(!Parser.looksLikeAComponentCode("100"))
    }
}

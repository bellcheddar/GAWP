import Testing
@testable import GAWPGrammar

/// The spellings of `split atoms by chain`, `tile` and `combine`,
/// 2027-01-01 — Marc's decision that day to build separate objects. Every
/// one of these was declined until then: the split with advice to select
/// chains instead, “tile” naming a figure with panels GAWP has not got,
/// and “combine the two models” as not understood.
@Suite("separate objects, as three programs and a person say them")
struct ObjectsGrammarTests {

    @Test("a split by chain", arguments: [
        ("split atoms by chain", "split atoms by chain"),
        ("split the chains", "split atoms by chain"),
        ("split chains", "split atoms by chain"),
        ("split the chain", "split atoms by chain"),
        ("split_chains", "split atoms by chain"),
        ("split the model by chain", "split atoms by chain"),
        ("split the chains into separate objects", "split atoms by chain"),
        // What is split may be narrower than everything loaded.
        ("split the protein by chain", "split the protein by chain"),
    ])
    func split(_ pair: (String, String)) throws {
        let st = try Canon.parse(pair.0)
        #expect(st.render() == pair.1)
        #expect(st.verb == .split)
        #expect(st.modifiers.contains { $0.canonical == "by chain" },
                "\(st.modifiers.map(\.canonical))")
    }

    @Test("a tiling", arguments: [
        "tile", "tile the models", "tile the objects", "tile the chains",
    ])
    func tile(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "tile")
        #expect(st.verb == .tile && st.object == nil)
    }

    @Test("a combining", arguments: [
        "combine", "combine the two models", "combine the objects",
        "combine them",
    ])
    func combine(_ said: String) throws {
        let st = try Canon.parse(said)
        #expect(st.render() == "combine")
        #expect(st.verb == .combine && st.object == nil)
    }

    /// There is no sentence that picks two objects of several, or lays
    /// them out to a count; neither is read as the one that exists.
    @Test("what the three do not do is not read as what they do", arguments: [
        "combine chain E and chain I", "tile 3", "tile in two columns",
        "split the file", "split the ligand in two",
    ])
    func notThese(_ said: String) {
        #expect(throws: (any Error).self) { try Canon.parse(said) }
    }

    /// `tile` and `combine` name no atoms; `split` does, and a split that
    /// names nothing must be reported as every dead selection is.
    @Test("which of them names atoms")
    func atoms() {
        #expect(Verb.tile.objectIsNotAnAtomSelection)
        #expect(Verb.combine.objectIsNotAnAtomSelection)
        #expect(!Verb.split.objectIsNotAnAtomSelection)
    }
}

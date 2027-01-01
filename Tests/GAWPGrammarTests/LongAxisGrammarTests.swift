import Testing
@testable import GAWPGrammar

/// `look along the long axis of …`: see `LongAxisTests` for what it does.
@Suite("the long axis of a thing is something to look along")
struct LongAxisGrammarTests {

    @Test("every way of saying it is the one sentence", arguments: [
        ("look along the long axis of the protein",
         "look along the long axis of the protein"),
        ("orient the view along the longest axis of the protein",
         "look along the long axis of the protein"),
        ("look down the long axis of chain I",
         "look along the long axis of chain I"),
        ("view down the principal axis of the ligand",
         "look along the long axis of the ligand"),
        ("look along the main axis of residues 10 to 30 in chain E",
         "look along the long axis of residues from 10 to 30 in chain E"),
    ])
    func said(_ sentence: String, _ expected: String) throws {
        let st = try Canon.parse(sentence)
        #expect(st.render() == expected)
        #expect(try Canon.parse(st.render()).render() == expected,
                "it does not read back as itself")
        let m = try #require(st.modifiers.first { $0.kind == .alongAxis })
        #expect(m.operands.first == "long")
        #expect(m.operands.count == 2)
    }

    @Test("the file's own axes are as they were")
    func named() throws {
        let st = try Canon.parse("look along x")
        #expect(st.render() == "look along the x axis")
        #expect(st.modifiers.first { $0.kind == .alongAxis }?.operands == ["x"])
    }

    @Test("an axis of nothing, and an axis nobody named, are refused")
    func refused() {
        #expect(throws: GrammarError.self) {
            try Canon.parse("look along the long axis of")
        }
        #expect(throws: GrammarError.self) {
            try Canon.parse("look down the helix axis")
        }
    }
}

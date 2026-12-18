import Testing
@testable import GAWPGrammar

/// **`load smiles <string>` — AND WHY IT IS NOT `load <string>`.**
///
/// A SMILES and an accession are fetched from different places: one is
/// built here and the other is asked for from the PDB. A sentence that did
/// not say which would send `CCO` to a resolver, which would look for a
/// structure called CCO and report, correctly and uselessly, that there
/// isn't one.
@Suite("load smiles")
struct SMILESGrammarTests {

    @Test("the string survives the parse exactly as typed")
    func verbatim() throws {
        let aspirin = "CC(=O)Oc1ccccc1C(=O)O"
        let st = try Canon.parse("load smiles \(aspirin)")
        #expect(st.verb == .load)
        guard case .smiles(let s)? = st.object else {
            Issue.record("""
                the object is \(String(describing: st.object)), not a SMILES
                """)
            return
        }
        #expect(s == aspirin, """
            the brackets, the equals signs and the ring digits all have to \
            come through untouched: \(s)
            """)
    }

    /// **CASE IS THE MOLECULE.** `c1ccccc1` is benzene and `C1CCCCC1` is
    /// cyclohexane. A parser that lowercased the chunk — as it does for
    /// every word it recognises — would silently load the wrong compound.
    @Test("upper and lower case mean different molecules")
    func caseMatters() throws {
        let aromatic = try Canon.parse("load smiles c1ccccc1")
        let saturated = try Canon.parse("load smiles C1CCCCC1")
        guard case .smiles(let a)? = aromatic.object,
              case .smiles(let b)? = saturated.object else {
            Issue.record("one of the two did not parse as a SMILES")
            return
        }
        #expect(a == "c1ccccc1" && b == "C1CCCCC1", """
            the case was changed in the parse: \(a) and \(b)
            """)
    }

    @Test("it renders back as the line that was typed")
    func rendersBack() throws {
        for line in ["load smiles CCO",
                     "load smiles CC(=O)Oc1ccccc1C(=O)O"] {
            let st = try Canon.parse(line)
            let back = st.render()
            #expect(back == line, """
                §1 asks that a script regenerate the figure, so the line \
                has to survive the round trip: "\(line)" came back as \
                "\(back)"
                """)
        }
    }

    @Test("a name can be given to it")
    func named() throws {
        let st = try Canon.parse("load smiles CCO as the solvent")
        guard case .smiles(let s)? = st.object else {
            Issue.record("the object is not a SMILES")
            return
        }
        #expect(s == "CCO")
        #expect(st.modifiers.contains { $0.kind == .asName }, """
            `as the solvent` has to survive alongside the string, or a \
            typed molecule cannot be referred to afterwards
            """)
    }

    @Test("the word alone, with nothing after it, is refused")
    func bare() {
        #expect(throws: (any Error).self) {
            _ = try Canon.parse("load smiles")
        }
    }

    @Test("an accession still loads as an accession")
    func accessionUnaffected() throws {
        let st = try Canon.parse("load 1ubq")
        guard case .literal(let id, _)? = st.object else {
            Issue.record("""
                `load 1ubq` stopped being a literal, which would send every \
                structure down the SMILES path
                """)
            return
        }
        #expect(id.lowercased() == "1ubq")
    }
}

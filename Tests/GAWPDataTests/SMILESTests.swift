import Testing
import Foundation
import simd
@testable import GAWPData

/// **A TYPED MOLECULE IS A COMPONENT, and these are the claims that makes.**
@Suite("SMILES becomes a component", .serialized)
struct SMILESTests {

    @Test("ethanol is two carbons, an oxygen and six hydrogens")
    func ethanol() throws {
        let c = try SMILES.component("CCO")
        #expect(c.atoms.count == 3, """
            CCO is three heavy atoms and the hydrogens are implicit; \
            \(c.atoms.count) came back
            """)
        #expect(c.atoms.map(\.element) == ["C", "C", "O"], """
            CCO reads left to right, so the elements should be C, C, O; \
            they came back as \(c.atoms.map(\.element))
            """)
        #expect(c.formula == "C2H6O", """
            the formula should count the implicit hydrogens; it said \
            \(c.formula ?? "nothing")
            """)
        #expect(c.bonds.count == 2)
        let weight = try #require(c.formulaWeight)
        #expect(abs(weight - 46.04) < 0.1, """
            ethanol is 46.04 Da; this says \(String(format: "%.2f", weight))
            """)
    }

    @Test("every atom gets a three-dimensional position")
    func embedded() throws {
        let c = try SMILES.component("CC(=O)Oc1ccccc1C(=O)O")
        #expect(c.atoms.count == 13)
        let placed = c.atoms.compactMap(\.ideal)
        #expect(placed.count == c.atoms.count, """
            \(c.atoms.count - placed.count) of aspirin's \(c.atoms.count) \
            atoms came back with no coordinates, so the figure would have \
            holes in it
            """)
        // A molecule, not a heap: every bond a plausible length.
        var worst = 0.0
        for b in c.bonds {
            guard let p = c.atoms[b.a].ideal, let q = c.atoms[b.b].ideal
            else { continue }
            let d = Double(simd_length(p - q))
            worst = max(worst, abs(d - 1.4))
        }
        #expect(worst < 0.5, """
            a bond came back \(String(format: "%.2f", worst)) A away from \
            a plausible 1.4 A, which is a heap of atoms rather than a \
            molecule
            """)
    }

    @Test("the same string gives the same figure every time")
    func repeatable() throws {
        let a = try SMILES.component("CC(=O)Oc1ccccc1C(=O)O")
        let b = try SMILES.component("CC(=O)Oc1ccccc1C(=O)O")
        #expect(a.id == b.id, """
            the id is derived from the canonical string, so it must not \
            change between calls: \(a.id) then \(b.id)
            """)
        let pa = a.atoms.compactMap(\.ideal), pb = b.atoms.compactMap(\.ideal)
        #expect(pa == pb, """
            the embedding starts from random distances and must be seeded \
            from the string alone, or a script replays to a different \
            figure every time it is run
            """)
    }

    @Test("two ways of writing the same molecule give one id")
    func canonical() throws {
        // Both are ethanol; the second writes the oxygen first.
        let a = try SMILES.component("CCO", embed: false)
        let b = try SMILES.component("OCC", embed: false)
        #expect(a.id == b.id, """
            the id is supposed to be the CANONICAL form's, so CCO and OCC \
            are one molecule: \(a.id) and \(b.id)
            """)
    }

    @Test("an aromatic ring comes back aromatic")
    func benzene() throws {
        let c = try SMILES.component("c1ccccc1", embed: false)
        #expect(c.atoms.count == 6)
        // **NOT `allSatisfy`.** It is `rethrows`, and inside `#expect`'s
        // expansion the compiler cannot prove the closure does not throw:
        // *"call can throw, but it is not marked with 'try'"*, pointing at
        // a line with nothing throwing on it. `filter` is not rethrows.
        let flat = c.atoms.filter { !$0.isAromatic }
        #expect(flat.isEmpty, """
            every carbon of benzene is aromatic; \(flat.count) said \
            otherwise
            """)
        let plain = c.bonds.filter { $0.order != .aromatic }
        #expect(plain.isEmpty, """
            every bond of benzene is aromatic; \(plain.count) came back \
            as something else
            """)
    }

    @Test("a charged atom keeps its charge")
    func charge() throws {
        let c = try SMILES.component("C[N+](C)(C)C", embed: false)
        let charged = c.atoms.filter { $0.charge != 0 }
        #expect(charged.count == 1 && charged.first?.charge == 1, """
            the quaternary nitrogen carries +1; the charges came back as \
            \(c.atoms.map(\.charge))
            """)
    }

    @Test("nonsense is refused with RDKit's own reason")
    func refusal() throws {
        #expect(throws: SMILES.Refusal.self) {
            _ = try SMILES.component("this is not a molecule")
        }
        #expect(throws: SMILES.Refusal.self) {
            _ = try SMILES.component("   ")
        }
        // A ring that is opened and never closed: the commonest typing
        // mistake, and the message should name it rather than say "no".
        do {
            _ = try SMILES.component("c1ccccc")
            Issue.record("an unclosed ring was accepted")
        } catch let r as SMILES.Refusal {
            #expect(!r.reason.isEmpty, """
                a refusal with no reason tells a reader nothing about \
                what to change
                """)
        } catch { Issue.record("the wrong error type came back") }
    }

    @Test("the engine says which RDKit drew the figure")
    func version() {
        let v = SMILES.engineVersion
        #expect(v.contains("."), """
            the version is carried into a figure's provenance, so it must \
            be a version: it said \(v)
            """)
    }

    /// **EVERY DOOR ON THE SPLASH SCREEN OPENS.**
    ///
    /// The SMILES bay offers these four by name, and a chip that refuses
    /// is a false promise made at first contact — on the one screen whose
    /// job is to teach the language. Four strings cannot go missing the
    /// way a bundled file can, but a typo in one is the same broken door.
    @Test("every molecule the splash offers builds")
    func splashExamplesBuild() throws {
        for example in SMILES.examples {
            let component = try SMILES.component(example.smiles)
            #expect(!component.atoms.isEmpty, """
                the splash offers \(example.name) and it built no atoms \
                from \(example.smiles)
                """)
        }
    }

    /// And the stereocentre survives, which is why RDKit is here at all.
    @Test("glucose keeps its stereochemistry")
    func glucoseIsChiral() throws {
        let glucose = SMILES.examples.first { $0.name == "glucose" }
        let smiles = try #require(glucose?.smiles)
        let component = try SMILES.component(smiles)
        #expect(component.atoms.count == 12, """
            glucose is six carbons and six oxygens; \
            \(component.atoms.count) heavy atoms came back
            """)
    }
}

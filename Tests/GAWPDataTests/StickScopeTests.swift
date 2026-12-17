import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("Sticks are drawn for what asked for them")
struct StickScopeTests {

    /// **`show ATP as sticks` drew every bond in the file.**
    ///
    /// The bond table was inferred for the whole structure and all of it
    /// handed to the renderer, whatever selection had asked for sticks — so
    /// a ligand-site figure came out as the entire protein in sticks. That is
    /// what `BUILD.md` §7's own demo produced.
    @Test("a restricted table keeps only internal bonds")
    func restrictionKeepsInternalBonds() throws {
        let s = try StickScopeTests.structure("1atp")
        let all = BondInference.infer(s)
        let engine = SelectionEngine(structure: s)
        let atp = try engine.resolve(Canon.parse("show ATP").object!)
        let atoms = Set(atp.atomIndices.map(Int32.init))
        let only = all.restricted(to: atoms)

        #expect(only.count < all.count, "\(only.count) of \(all.count)")
        #expect(only.count > 20, "ATP has ~33 bonds, got \(only.count)")
        for b in only.bonds {
            #expect(atoms.contains(b.a) && atoms.contains(b.b),
                    "a bond escaped the selection")
        }
    }

    /// **Both atoms, not either.** A bond with one end outside the selection
    /// would be drawn half in space, which reads as a modelling error rather
    /// than a selection boundary.
    @Test("a bond crossing the boundary is dropped")
    func boundaryBondsDropped() throws {
        let s = try StickScopeTests.structure("1ubq")
        let all = BondInference.infer(s)
        // One residue's atoms: every bond to its neighbours crosses out.
        let first = s.residues[0].atoms.map(Int32.init)
        let only = all.restricted(to: Set(first))
        for b in only.bonds {
            #expect(first.contains(b.a) && first.contains(b.b),
                    "\(b.a)-\(b.b) crosses the boundary")
        }
        // And the peptide bond to residue 2 is gone.
        let crossing = all.bonds.filter {
            first.contains($0.a) != first.contains($0.b)
        }
        #expect(!crossing.isEmpty, "the fixture has no crossing bond to test")
        #expect(only.count == all.bonds.filter {
            first.contains($0.a) && first.contains($0.b)
        }.count)
    }

    /// `perAtom` is rebuilt, not carried over: a valence computed from the
    /// restricted table must count only the bonds that survived, or a
    /// caller checking valences would see neighbours that are not drawn.
    @Test("neighbour lists match the kept bonds")
    func neighboursAreRebuilt() throws {
        let s = try StickScopeTests.structure("1atp")
        let all = BondInference.infer(s)
        let engine = SelectionEngine(structure: s)
        let atp = try engine.resolve(Canon.parse("show ATP").object!)
        let atoms = Set(atp.atomIndices.map(Int32.init))
        let only = all.restricted(to: atoms)
        for b in only.bonds {
            #expect(only.neighbours(of: Int(b.a)).contains(b.b),
                    "\(b.a) does not list \(b.b)")
        }
        // An atom outside the selection has no neighbours left.
        let outside = (0..<s.atomCount).first { !atoms.contains(Int32($0)) }
        #expect(only.neighbours(of: outside ?? 0).isEmpty)
    }

    /// **A LONE ION DRAWN AS STICKS IS DRAWN AS NOTHING.**
    ///
    /// The opening default `show the small molecules as sticks` claims
    /// KcsA's three potassiums, and the stick pass shrinks every atom it
    /// claims to the bond radius so the figure does not read as
    /// space-filling. That shrink is justified by the cylinders it serves —
    /// and no cylinder reaches an ion. Measured before the fix: zero
    /// pixels, with the log reporting "full van der Waals radii".
    ///
    /// Marc, 2026-12-14: *"the metal label on K 403 on the built in example
    /// for 1BL8 is displaced and not on the metal"*. It was on the metal.
    @Test("1BL8's potassiums are in the stick selection and in no bond")
    func ionsInAStickSelectionHaveNoBonds() throws {
        let s = try StickScopeTests.structure("1bl8")
        let engine = SelectionEngine(structure: s)
        let small = try engine.resolve(
            Canon.parse("show the small molecules").object!)
        let selected = small.atomIndices
        let table = BondInference.infer(s)
            .restricted(to: Set(selected.map(Int32.init)))
        let spared = table.bondless(among: selected, atomCount: s.atomCount)

        let names = spared.map { s.residues[Int(s.atoms.residueIndex[$0])]
            .compID }.sorted()
        #expect(spared.count == 3,
                "1BL8 has three potassiums in the channel, found \(spared.count)")
        #expect(names == ["K", "K", "K"], "expected three K, found \(names)")
        #expect(table.bonds.isEmpty,
                "no bond reaches an ion, found \(table.bonds.count)")
    }

    /// The positive control the test above needs: a stick selection whose
    /// atoms DO have bonds must spare none of them, or `bondless` is simply
    /// returning its input and the guard above proves nothing.
    @Test("a bonded ligand spares nothing")
    func bondedLigandSparesNothing() throws {
        let s = try StickScopeTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let atp = try engine.resolve(Canon.parse("show ATP").object!)
        let selected = atp.atomIndices
        let table = BondInference.infer(s)
            .restricted(to: Set(selected.map(Int32.init)))
        let spared = table.bondless(among: selected, atomCount: s.atomCount)

        #expect(!selected.isEmpty, "ATP selects nothing")
        #expect(table.bonds.count > 20,
                "ATP has ~33 bonds, found \(table.bonds.count)")
        #expect(spared.isEmpty,
                "every ATP atom is bonded, yet \(spared.count) were spared")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

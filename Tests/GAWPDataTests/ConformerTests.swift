import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("Alternate conformations")
struct ConformerTests {

    /// **No committed fixture had a single altloc**, across seven structures —
    /// while any crystal structure better than about 1.8 Å has them. Crambin
    /// at 0.54 Å carries 381 of 843.
    ///
    /// `GRAMMAR.md` §7.1 is explicit: altlocs are "**both present at once**,
    /// occupancy-weighted… Conflating them is how a figure silently shows
    /// half a disordered sidechain." So showing both by default is correct —
    /// but `conformer A` parsed and then failed with *"nothing in this
    /// structure is called 'conformer A'"*.
    @Test("a conformer can be named")
    func conformerSelects() throws {
        let s = try ConformerTests.structure("1ejg")
        let engine = SelectionEngine(structure: s)
        let all = try engine.resolve(Canon.parse("show the protein").object!)
        let a = try engine.resolve(Canon.parse("show conformer A").object!)
        let b = try engine.resolve(Canon.parse("show conformer B").object!)

        // 462 atoms carry no altloc, 175 are A, 172 are B, 34 are C.
        #expect(all.count == 843, "\(all.count) atoms")
        #expect(a.count == 637, "conformer A: \(a.count)")
        #expect(b.count == 634, "conformer B: \(b.count)")
        // Three-way disorder is real at this resolution.
        let c = try engine.resolve(Canon.parse("show conformer C").object!)
        #expect(c.count == 496, "conformer C: \(c.count)")
    }

    /// **Atoms with no altloc belong to EVERY conformer.** A backbone shared
    /// by two side-chain conformations is part of both, and dropping it would
    /// break the very chain `conformer A` is meant to show — which is §7.1's
    /// "half a disordered sidechain" from the other direction.
    @Test("the shared backbone is in every conformer")
    func sharedAtomsInBoth() throws {
        let s = try ConformerTests.structure("1ejg")
        let engine = SelectionEngine(structure: s)
        let a = try engine.resolve(Canon.parse("show conformer A").object!)
        let b = try engine.resolve(Canon.parse("show conformer B").object!)
        var shared = 0, onlyA = 0
        for i in 0..<s.atomCount {
            let inA = a.contains(i), inB = b.contains(i)
            if inA && inB { shared += 1 }
            if inA && !inB { onlyA += 1 }
        }
        #expect(shared == 462, "\(shared) atoms are in both conformers")
        #expect(onlyA == 175, "\(onlyA) atoms are only in A")
        // Every shared atom must genuinely carry no altloc.
        for i in 0..<s.atomCount where a.contains(i) && b.contains(i) {
            #expect(s.atoms.altLoc[i] == 0,
                    "atom \(i) is in both conformers with an altloc")
        }
    }

    /// A conformer that does not exist is a LOUD failure, not an empty
    /// selection: an empty result would leave a reader wondering whether
    /// conformer Z is genuinely unoccupied.
    @Test("an absent conformer is refused")
    func absentConformerRefused() throws {
        let s = try ConformerTests.structure("1ejg")
        let engine = SelectionEngine(structure: s)
        #expect(throws: (any Error).self) {
            try engine.resolve(Canon.parse("show conformer Z").object!)
        }
        // And on a structure with no altlocs at all, every conformer is
        // absent rather than everything.
        let plain = SelectionEngine(structure: try ConformerTests
            .structure("1ubq"))
        #expect(throws: (any Error).self) {
            try plain.resolve(Canon.parse("show conformer A").object!)
        }
    }

    /// Computations take the primary conformer only, or a disordered side
    /// chain would bond to itself and clash with itself.
    @Test("bonds do not join two conformers")
    func bondsStayInOneConformer() throws {
        let s = try ConformerTests.structure("1ejg")
        let table = BondInference.infer(s)
        var crossing = 0
        for bond in table.bonds {
            let x = s.atoms.altLoc[Int(bond.a)], y = s.atoms.altLoc[Int(bond.b)]
            if x != 0 && y != 0 && x != y { crossing += 1 }
        }
        #expect(crossing == 0, "\(crossing) bonds join two conformers")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}


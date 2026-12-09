import Testing
import Foundation
@testable import GAWPData

/// **A TYPED MOLECULE HAS TO BE A STRUCTURE LIKE ANY OTHER**, or every
/// verb downstream has a second case to handle.
@Suite("a SMILES becomes a structure", .serialized)
struct SMILESStructureTests {

    @Test("aspirin arrives with its atoms, a chain and a residue")
    func aspirin() throws {
        let s = try SMILES.structure("CC(=O)Oc1ccccc1C(=O)O")
        #expect(s.atomCount == 13, """
            aspirin is thirteen heavy atoms; the structure has \(s.atomCount)
            """)
        #expect(s.chains.count == 1, """
            a typed molecule is one chain; there are \(s.chains.count)
            """)
        #expect(s.residues.count == 1, """
            and one residue; there are \(s.residues.count)
            """)
        let residue = try #require(s.residues.first)
        #expect(residue.atoms.count == 13, """
            the residue has to own every atom, or a selection by residue \
            finds \(residue.atoms.count) of 13
            """)
    }

    @Test("it is a het group, so hiding the water does not hide it")
    func hetatm() throws {
        let s = try SMILES.structure("CCO")
        let het = (0..<s.atomCount).filter { s.atoms.isHetatm[$0] }
        #expect(het.count == s.atomCount, """
            a typed molecule is not part of a polymer, so every atom is \
            HETATM; \(het.count) of \(s.atomCount) are
            """)
    }

    @Test("the atoms are where the embedding put them")
    func coordinates() throws {
        let s = try SMILES.structure("CCO")
        var spread = 0.0
        for i in 0..<s.atomCount {
            for j in (i + 1)..<s.atomCount {
                let dx = Double(s.atoms.x[i] - s.atoms.x[j])
                let dy = Double(s.atoms.y[i] - s.atoms.y[j])
                let dz = Double(s.atoms.z[i] - s.atoms.z[j])
                spread = max(spread, (dx * dx + dy * dy + dz * dz).squareRoot())
            }
        }
        #expect(spread > 1.0 && spread < 10.0, """
            ethanol is about 2.4 A across; this one measures \
            \(String(format: "%.2f", spread)) A, which is either a heap of \
            atoms at the origin or not ethanol
            """)
    }

    @Test("the same string gives the same structure id")
    func stableID() throws {
        let a = try SMILES.structure("CCO")
        let b = try SMILES.structure("OCC")
        #expect(a.id == b.id, """
            two spellings of ethanol have to be one structure, or the same \
            molecule loads twice under two names: \(a.id) and \(b.id)
            """)
        #expect(a.id.hasPrefix("SMI"), """
            the id has to be distinguishable from a four-character \
            accession; it is \(a.id)
            """)
    }

    @Test("the element of each atom survived the round trip")
    func elements() throws {
        let s = try SMILES.structure("CCO")
        let z = (0..<s.atomCount).map { s.atoms.elementZ[$0] }.sorted()
        #expect(z == [6, 6, 8], """
            ethanol is two carbons and an oxygen; the structure says \(z)
            """)
    }
}

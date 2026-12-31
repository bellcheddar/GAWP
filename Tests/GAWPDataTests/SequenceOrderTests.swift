import Testing
@testable import GAWPData
import GAWPGrammar

/// `the first N residues` and `the last N residues` are the residues the
/// file lists first and last. Until 2026-12-31 `the first residue of chain
/// I` selected every atom of chain I, and `the first 10 residues` was
/// refused as vague.
///
/// Every count here was made from 1atp.cif with `awk`, not read back from
/// the selection.
@Suite("the first and the last, in the file's order")
struct SequenceOrderTests {
    static func atoms(_ said: String, in id: String = "1atp") throws -> Int {
        let s = try ResidueListTests.structure(id)
        let engine = SelectionEngine(structure: s)
        let st = try Canon.parse(said)
        return try engine.resolve(st.object!).count
    }

    @Test("a superlative with no number is one", arguments: [
        ("select the first residue of chain I", 7),   // THR 5
        ("select the last residue of chain I", 9),    // residue 24, not a water
    ])
    func one(said: String, want: Int) throws {
        let got = try Self.atoms(said)
        #expect(got == want, "\(said): \(got) atoms, the file has \(want)")
    }

    @Test("a count takes that many, from the right end", arguments: [
        ("select the first 10 residues of chain I", 73),
        ("select the first 3 residues of chain I", 26),
        ("select the last 3 residues of chain E", 28),
        ("select the last 5 residues of chain E", 48),
        ("select the first 5 atoms", 5),
        ("select the first chain", 2899),
        ("select the last chain", 171),
    ])
    func counted(said: String, want: Int) throws {
        let got = try Self.atoms(said)
        #expect(got == want, "\(said): \(got) atoms, the file has \(want)")
    }

    @Test("the ends of a chain and a spelled count are the same sentence",
          arguments: [
        ("select the N-terminal ten residues of chain I",
         "select the first 10 residues of chain I"),
        ("select the C-terminal 5 residues of chain E",
         "select the last 5 residues of chain E"),
        ("select the first three amino acids of chain I",
         "select the first 3 residues of chain I"),
        ("select the first ten residues", "select the first 10 residues"),
    ])
    func words(said: String, canon: String) throws {
        let got = try Canon.parse(said).render()
        #expect(got == canon, "\(said) reads as \(got)")
        let a = try Self.atoms(said), b = try Self.atoms(canon)
        #expect(a == b && a > 0, "\(said): \(a) atoms against \(b)")
    }

    @Test("an ensemble's first residues are different residues")
    func ensemble() throws {
        let s = try ResidueListTests.structure("1d3z")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select the first 5 residues").object!)
        var seen = Set<Int>()
        for r in s.residues where r.atoms.contains(where: { sel.contains($0) }) {
            seen.insert(r.authSeqID ?? -1)
        }
        #expect(seen.sorted() == [1, 2, 3, 4, 5],
                "picked residues \(seen.sorted())")
    }

    @Test("with a property it is still a ranking")
    func ranked() throws {
        let s = try ResidueListTests.structure("1atp")
        var engine = SelectionEngine(structure: s)
        engine.rankingProperty = "B-factor"
        let byB = try engine.resolve(
            Canon.parse("select the first 10 residues by B-factor").object!)
        let top = try engine.resolve(
            Canon.parse("select the top 10 residues by B-factor").object!)
        #expect(byB.count == top.count && byB.count > 0,
                "\(byB.count) atoms against the top ten's \(top.count)")
    }

    @Test("a superlative that is not an order is still refused")
    func refused() throws {
        #expect(throws: (any Error).self) {
            _ = try Self.atoms("select the top 10 residues")
        }
    }
}

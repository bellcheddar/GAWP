import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// `the cavities`, 2027-01-01, on crambin: one hollow, between Thr2,
/// Phe13, Ala27 and Cys32–Ile34, which is the six residues the search
/// printed before this test was written and a place a reader can find.
@Suite("the cavities are the residues that line a hollow")
struct CavitySelectionTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/\(name).cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    @Test("crambin has one, and the statement records which residues and by what rule")
    func crambin() throws {
        let s = try Self.structure("1crn")
        let engine = SelectionEngine(structure: s)
        let st = try Canon.parse("find the cavities in the protein")
        #expect(st.render() == "select the cavities in the protein")
        let sel = try engine.resolve(try #require(st.object))
        let residues = Set(sel.atomIndices.map { Int(s.atoms.residueIndex[$0]) })
        let numbers = residues.compactMap { s.residues[$0].authSeqID }.sorted()
        #expect(numbers == [2, 13, 27, 32, 33, 34], "\(numbers)")
        // Whole residues.
        for r in residues {
            #expect(s.residues[r].atoms.allSatisfy { sel.contains($0) })
        }
        let frozen = try #require(engine.frozenCavities(of: st))
        #expect(frozen.residues == "A/2, A/13, A/27, A/32-34", "\(frozen.residues)")
        #expect(frozen.stamp.contains("1 cavity")
                && frozen.stamp.contains("1.4 Å probe")
                && frozen.stamp.contains("1.1 Å"), "\(frozen.stamp)")
        // A statement about something else freezes nothing.
        #expect(engine.frozenCavities(of: try Canon.parse("select the protein")) == nil)
    }

    @Test("how it may be said", arguments: [
        "select the cavities", "select the internal cavities",
        "select the buried cavities", "select the voids",
    ])
    func spellings(_ said: String) throws {
        #expect(try Canon.parse(said).render() == "select the cavities")
    }

    /// `buried` is still its own filter everywhere else.
    @Test("buried residues are not cavities")
    func buried() throws {
        #expect(try Canon.parse("select buried residues").render()
                == "select buried residues")
    }
}

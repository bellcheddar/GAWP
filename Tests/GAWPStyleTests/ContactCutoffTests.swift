import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **`measure contacts between the ligand and the protein within 3.2 Å`**,
/// 2026-12-31: every pair of atoms, one from each side, whose centres are
/// within the distance. What the other viewers draw for “all distances
/// shorter than 3.2 Å”.
///
/// The statement parsed and was answered *"GAWP could not resolve two
/// selections"*: the cutoff rode on the second operand, “the protein
/// within 3.2 Å”, which names nothing.
///
/// The counts on 1ATP are numpy's — a distance matrix between the ATP
/// atoms and the atoms of the protein's residues, read from the file by a
/// script that shares no code with the reader: 21 pairs within 3.2 Å, 131
/// within 4.0, none within 0.5. BENCHMARKS.md has the command.
@Suite("contacts within a distance are pairs of atoms that close")
struct ContactCutoffTests {

    private func oneATP() throws -> Structure {
        var dir = URL(fileURLWithPath: #filePath)
        dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
        dir.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: dir.appendingPathComponent("fixtures/cif/1atp.cif"))
    }

    @MainActor
    private func measured(_ sentence: String) throws -> MeasureResult {
        let s = try oneATP()
        return try #require(LoadDefaults.measure(try Canon.parse(sentence),
                                                 in: s),
                            "`\(sentence)` was not measured")
    }

    @Test("the count is the file's", arguments: [
        ("3.2 Å", 21), ("4 Å", 131), ("0.5 Å", 0), ("4 angstroms", 131),
    ])
    @MainActor
    func counts(_ cutoff: String, _ want: Int) throws {
        let r = try measured("measure contacts between the ligand and "
                             + "the protein within \(cutoff)")
        #expect(r.pairs.count == want, "\(r.pairs.count) pairs")
    }

    @Test("every pair is within the distance, and none is left out twice")
    @MainActor
    func everyPair() throws {
        let s = try oneATP()
        let r = try measured("measure contacts between the ligand and "
                             + "the protein within 3.2 Å")
        var seen = Set<[Int]>()
        for p in r.pairs {
            let dx = s.atoms.x[p.a] - s.atoms.x[p.b]
            let dy = s.atoms.y[p.a] - s.atoms.y[p.b]
            let dz = s.atoms.z[p.a] - s.atoms.z[p.b]
            let d = (dx * dx + dy * dy + dz * dz).squareRoot()
            #expect(d <= 3.2 + 1e-4)
            #expect(abs(d - p.value) < 1e-4)
            #expect(seen.insert([p.a, p.b]).inserted)
        }
        #expect(r.criteria.contains("within 3.2 Å"), "\(r.criteria)")
    }

    /// The control: without a cutoff the rule is van der Waals contact,
    /// and it gives a different number for the same two selections.
    @Test("and without a distance it is the rule it always was")
    @MainActor
    func unchanged() throws {
        let r = try measured("measure contacts between the ligand and "
                             + "the protein")
        #expect(r.pairs.count == 86)
        #expect(r.criteria.contains("van der Waals"), "\(r.criteria)")
    }

    @Test("a `within` that is part of a name stays part of it")
    @MainActor
    func partOfAName() throws {
        let r = try measured("measure contacts between the ligand and "
                             + "residues within 4 Å of the ligand")
        #expect(r.criteria.contains("van der Waals"), "\(r.criteria)")
        var operands = ["the ligand", "residues within 4 Å of the ligand"]
        #expect(LoadDefaults.pairCutoff(subject: "contacts",
                                        operands: &operands) == nil)
        #expect(operands[1] == "residues within 4 Å of the ligand")
        // And a distance is not a contact: its `within` is left alone.
        var other = ["the ligand", "the protein within 3.2 Å"]
        #expect(LoadDefaults.pairCutoff(subject: "the distance",
                                        operands: &other) == nil)
    }

    @Test("the English is the one sentence", arguments: [
        "show all distances shorter than 3.2 Å between the ligand and the protein",
        "find the distances below 3.2 Å between the ligand and the protein",
        "list all the distances within 3.2 angstroms between the ligand and the protein",
        "measure contacts between the ligand and the protein within 3.2 Å",
    ])
    func english(_ said: String) throws {
        #expect(try Canon.parse(said).render()
                    == "measure contacts between the ligand and the protein "
                     + "within 3.2 Å")
    }
}

import Testing
import Foundation
@testable import GAWPData

@Suite("Alignment against known biology · task 1.11 on real homologs")
struct RealHomologAlignmentTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/pdb/\(name).cif"))
    }

    /// WHY REAL HOMOLOGS. Alignment was tested on self-alignment (the identity
    /// case), synthetic sequences, and two ubiquitin crystals. Those are
    /// necessary but they are all easy: one protein, one chain, no numbering
    /// surprises.
    ///
    /// These are independent crystal structures of the same proteins from
    /// different laboratories and decades, so the test is against **known
    /// biology** rather than against the implementation's own assumptions.
    /// Sub-ångström RMSD between crystal forms of an identical sequence is
    /// textbook; anything above about 2 Å would mean the superposition had
    /// failed, whatever the maths reported.
    static let homologs: [(mobile: String, reference: String, what: String,
                           chains: Int, maxRMSD: Float)] = [
        ("1hho", "4hhb", "human haemoglobin", 2, 2.0),
        ("1mbn", "1mbo", "sperm whale myoglobin", 1, 2.0),
        ("1gfl", "1ema", "green fluorescent protein", 1, 2.0),
        ("4dfr", "1rx2", "E. coli dihydrofolate reductase", 1, 2.0),
    ]

    @Test("identical sequences superpose to under 2 Å")
    func homologsSuperpose() throws {
        for h in Self.homologs {
            let mobile = try Self.structure(h.mobile)
            let reference = try Self.structure(h.reference)
            let a = try Aligner.align(mobile: mobile, named: h.mobile,
                                      to: reference, named: h.reference,
                                      frozen: "2026-11-18")
            let label = "\(h.what) (\(h.mobile)→\(h.reference))"

            // A real superposition, not a coincidence: nonzero because they are
            // different crystals, small because they are the same protein.
            #expect(a.rmsd > 0.01,
                    "\(label): two different crystals cannot be identical")
            #expect(a.rmsd < h.maxRMSD,
                    "\(label): RMSD \(a.rmsd) Å — the superposition failed")

            // High identity, since these ARE the same protein. Not demanded to
            // be exactly 1.0: real entries differ by engineered mutations and
            // by what each crystal resolved.
            let best = a.chainPairs.map(\.identity).max() ?? 0
            #expect(best > 0.95,
                    "\(label): best chain identity \(best)")
            #expect(a.atomPairCount > 100,
                    "\(label): only \(a.atomPairCount) atom pairs")
        }
    }

    /// Haemoglobin is a tetramer, so this is the case that exercises
    /// MULTI-CHAIN correspondence — two distinct chains each pairing with their
    /// own counterpart. A single-chain test cannot tell a correct assignment
    /// from one that paired everything with chain A.
    @Test("a multi-chain protein pairs each chain with its own counterpart")
    func multiChainCorrespondence() throws {
        let a = try Aligner.align(mobile: try Self.structure("1hho"),
                                  named: "1hho",
                                  to: try Self.structure("4hhb"),
                                  named: "4hhb", frozen: "2026-11-18")
        #expect(a.chainPairs.count >= 2,
                "haemoglobin paired only \(a.chainPairs.count) chain(s)")
        // Each reference chain is used at most once: an assignment that mapped
        // two mobile chains onto the same reference chain would be wrong and
        // would still produce a plausible RMSD.
        let used = a.chainPairs.map(\.reference)
        #expect(Set(used).count == used.count,
                "a reference chain was paired twice: \(used)")
        for pair in a.chainPairs {
            #expect(pair.identity > 0.9,
                    "\(pair.mobile)→\(pair.reference) at \(pair.identity)")
        }
    }

    /// TASK 1.11's INVARIANT on real data: "align then unalign returns
    /// bitwise-identical coordinates". Already tested on ubiquitin; repeated
    /// here across four proteins of different sizes and chain counts, because
    /// a transform applied in place would plausibly survive one small
    /// single-chain case and not a tetramer.
    @Test("coordinates are untouched on every real pair")
    func coordinatesUntouched() throws {
        for h in Self.homologs {
            let mobile = try Self.structure(h.mobile)
            let before = (x: mobile.atoms.x, y: mobile.atoms.y,
                          z: mobile.atoms.z)
            let a = try Aligner.align(mobile: mobile, named: h.mobile,
                                      to: try Self.structure(h.reference),
                                      named: h.reference, frozen: "2026-11-18")
            #expect(a.rmsd > 0)
            let after = (x: mobile.atoms.x, y: mobile.atoms.y,
                         z: mobile.atoms.z)
            #expect(before.x == after.x && before.y == after.y
                    && before.z == after.z,
                    "\(h.what): alignment moved the coordinates")
        }
    }
}

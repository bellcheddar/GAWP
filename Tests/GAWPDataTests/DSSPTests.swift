import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

private func str(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

/// Helper: the kind assigned to an author-numbered residue of a chain.
private func kindAt(_ s: Structure, _ ss: SecondaryStructure,
                    author: Int, chain: String = "A") -> SecondaryStructureKind? {
    for (i, r) in s.residues.enumerated()
    where r.authSeqID == author && s.chains[r.chainIndex].authAsymID == chain
          && Aligner.oneLetter(r.compID) != nil {
        return ss.kind(i)
    }
    return nil
}

@Suite("DSSP")
struct DSSPTests {

    /// Ubiquitin's fold is one of the best-characterised in the PDB: a five
    /// stranded β-sheet wrapped around one α-helix, with a short 3₁₀ helix.
    /// The assignment is checked against the published description rather than
    /// against itself, because a secondary-structure routine that agrees only
    /// with its own output is worthless.
    @Test("1UBQ reproduces the published ubiquitin β-grasp fold")
    func ubiquitinFold() throws {
        let s = try str("1ubq.cif")
        let ss = DSSP.assign(s)

        // The α-helix spans 23–34 in the literature; DSSP trims the ends.
        for n in 24...32 {
            #expect(kindAt(s, ss, author: n)?.isHelix == true,
                    "residue \(n) should be helical")
        }
        // The five β-strands, sampled in their cores.
        for n in [3, 5, 13, 15, 42, 44, 67, 70] {
            #expect(kindAt(s, ss, author: n)?.isSheet == true,
                    "residue \(n) should be β")
        }
        // The flexible C-terminal tail (73–76) is famously disordered: not a
        // strand, not a helix.
        for n in 74...76 {
            #expect(kindAt(s, ss, author: n)?.isLoop == true,
                    "residue \(n) is in the flexible tail")
        }
        // Counts in the right ballpark: one helix of ~11, five strands.
        let segs = ss.segments(in: s).filter { $0.range.count >= 2 }
        #expect(segs.filter { $0.kind == .alphaHelix }.count == 1)
        #expect(segs.filter { $0.kind == .betaStrand }.count == 5)
    }

    @Test("1CRN reproduces the crambin fold: two helices and a short sheet")
    func crambinFold() throws {
        let s = try str("1crn.cif")
        let ss = DSSP.assign(s)
        // α1 7–19, α2 23–30 in the literature.
        for n in 8...15 { #expect(kindAt(s, ss, author: n)?.isHelix == true, "\(n)") }
        for n in 24...28 { #expect(kindAt(s, ss, author: n)?.isHelix == true, "\(n)") }
        // The two-stranded sheet, 1–4 against 32–35.
        #expect(kindAt(s, ss, author: 2)?.isSheet == true)
        #expect(kindAt(s, ss, author: 33)?.isSheet == true)
        let helices = ss.segments(in: s).filter { $0.kind == .alphaHelix && $0.range.count >= 4 }
        #expect(helices.count == 2)
    }

    /// A membrane protein is the real test of a helix finder, because the
    /// transmembrane helices are long and must not be broken into fragments.
    @Test("2RH1 recovers the seven transmembrane helices of a GPCR")
    func gpcrSevenTM() throws {
        let s = try str("2rh1.cif")
        let ss = DSSP.assign(s)
        // Long helical runs in the receptor's own numbering (excluding the
        // T4-lysozyme insert, which the construct numbers from 1001).
        let long = ss.segments(in: s)
            .filter { $0.kind.isHelix && $0.range.count >= 14 }
            .filter { seg in
                let a = s.residues[seg.range.lowerBound]
                return (a.authSeqID ?? 0) < 1000
                    && s.chains[a.chainIndex].authAsymID == "A"
            }
        // Seven TM helices; DSSP may split one at a kink or a proline, so the
        // assertion is a floor rather than an equality.
        #expect(long.count >= 6, "found \(long.count) long helices, expected ~7")
        #expect(long.count <= 10)
        // TM3 carries Asp113. It must be helical, not loop.
        #expect(kindAt(s, ss, author: 113)?.isHelix == true)
        // The receptor is helix-dominated, with little β.
        let helixCount = ss.codes.filter(\.isHelix).count
        let sheetCount = ss.codes.filter(\.isSheet).count
        #expect(helixCount > 200)
        #expect(sheetCount < 40, "a GPCR should be almost all helix")
    }

    @Test("hydrogen bonds are found with sane energies")
    func hbondEnergies() throws {
        let s = try str("1ubq.cif")
        let ss = DSSP.assign(s)
        // `!isEmpty` IS A FLOOR OF ONE, GUARDING A LOOP.
        //
        // The loop below asserts an energy bound on every bond, so with a
        // single bond it would check one and pass — and `!isEmpty` is exactly
        // what lets that happen. MEASURED: 1UBQ gives 54 backbone H-bonds by
        // DSSP's energy criterion. (Not the 69 recorded elsewhere in
        // BENCHMARKS for 1UBQ — that is a geometric donor–acceptor count with
        // a different definition, and conflating the two would be inventing
        // agreement between two measures that never claimed to agree.)
        #expect(ss.hbonds.count >= 54, "only \(ss.hbonds.count) H-bonds")
        // Every recorded bond must be below the paper's cutoff, and none may be
        // absurdly strong — an unguarded singularity would show up here.
        for b in ss.hbonds {
            #expect(b.energy < -0.5)
            #expect(b.energy > -20, "energy \(b.energy) suggests a divide-by-near-zero")
            #expect(abs(b.donor - b.acceptor) >= 2, "a bond to an adjacent residue")
        }
        // The i→i+4 pattern of an α-helix must dominate inside the helix.
        let i4 = ss.hbonds.filter { $0.donor - $0.acceptor == 4 }
        #expect(i4.count >= 6, "ubiquitin's helix should give several i,i+4 bonds")
    }

    @Test("unobserved residues and non-amino-acids are coil, never asserted")
    func honestAboutMissingData() throws {
        let s = try str("2rh1.cif")
        let ss = DSSP.assign(s)
        #expect(ss.codes.count == s.residueCount)
        for (i, r) in s.residues.enumerated() {
            if !r.isObserved {
                // Nothing was modelled, so nothing can be claimed.
                #expect(ss.kind(i) == .coil, "unobserved residue \(i) was assigned")
            }
            if r.compID == "HOH" {
                #expect(ss.kind(i) == .coil)
            }
        }
    }

    @Test("a structure with no backbone yields no assignment rather than crashing")
    func degenerate() throws {
        let waters = try MMCIFReader().read(text: """
        data_w
        loop_
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_seq_id
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        1 O O HOH A . 0.0 0.0 0.0
        2 O O HOH A . 3.0 0.0 0.0
        3 O O HOH A . 6.0 0.0 0.0
        """)
        let ss = DSSP.assign(waters)
        #expect(ss.codes.allSatisfy { $0 == .coil })
        #expect(ss.hbonds.isEmpty)
    }

    @Test("the helices, sheets and loops nouns now resolve")
    func selectionNouns() throws {
        let s = try str("1ubq.cif")
        let ss = DSSP.assign(s)
        let engine = SelectionEngine(structure: s, secondary: ss)
        func pick(_ t: String) throws -> Selection {
            try engine.resolve(try #require(Canon.parse(t).object))
        }
        let helices = try pick("select helices")
        let sheets = try pick("select sheets")
        let loops = try pick("select loops")
        let protein = try pick("select the protein")

        #expect(!helices.isEmpty)
        #expect(!sheets.isEmpty)
        #expect(!loops.isEmpty)
        // The three partition the protein exactly: no residue is two of them,
        // and none is left out.
        #expect(helices.intersection(sheets).isEmpty)
        #expect(helices.intersection(loops).isEmpty)
        #expect(sheets.intersection(loops).isEmpty)
        #expect(helices.union(sheets).union(loops) == protein)
        // Waters are not loops.
        let water = try pick("select water")
        #expect(loops.intersection(water).isEmpty)
    }

    @Test("secondary structure composes with the other filters")
    func composes() throws {
        let s = try str("1ubq.cif")
        let engine = SelectionEngine(structure: s, secondary: DSSP.assign(s))
        func pick(_ t: String) throws -> Selection {
            try engine.resolve(try #require(Canon.parse(t).object))
        }
        let all = try pick("select helices")
        let scoped = try pick("select helices from 20 to 40")
        #expect(!scoped.isEmpty)
        #expect(scoped.subtracting(all).isEmpty)
        for r in s.residueIndices(of: scoped) {
            let n = try #require(s.residues[r].authSeqID)
            #expect(n >= 20 && n <= 40)
        }
    }
}

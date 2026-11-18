import Testing
import Foundation
import simd
@testable import GAWPData

@Suite("Ramachandran · ANNOTATION.md §1 layer ①")
struct RamachandranTests {

    static func fixtureURL(_ rel: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif").appendingPathComponent(rel)
    }

    /// A torsion's SIGN is its whole content: an unsigned version would
    /// collapse the left- and right-handed basins onto each other, which are
    /// different conformations.
    ///
    /// NOTE WHAT THIS TEST CANNOT CATCH. cis and trans are sign-symmetric, and
    /// the ±90 case only asserts the two senses DIFFER — so a global sign
    /// inversion satisfies every assertion here. My first implementation had
    /// exactly that bug, and only real coordinates with known conformations
    /// found it (see `ubiquitinIsClean`). A synthetic test of a signed quantity
    /// needs an absolute reference, not a relative one.
    @Test("the dihedral is signed and correct on a known geometry")
    func dihedralIsSigned() {
        // Four points in a cis (0°) arrangement.
        let cis = Ramachandran.dihedral(SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                        SIMD3(0, 0, 0), SIMD3(1, 0, 0))
        #expect(abs(cis) < 1, "cis read \(cis)")
        // Trans: 180°.
        let trans = Ramachandran.dihedral(SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                          SIMD3(0, 0, 0), SIMD3(-1, 0, 0))
        #expect(abs(abs(trans) - 180) < 1, "trans read \(trans)")
        // +90 and −90 must come out with opposite signs.
        let plus = Ramachandran.dihedral(SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                         SIMD3(0, 0, 0), SIMD3(0, 0, 1))
        let minus = Ramachandran.dihedral(SIMD3(1, 1, 0), SIMD3(0, 1, 0),
                                          SIMD3(0, 0, 0), SIMD3(0, 0, -1))
        #expect(abs(abs(plus) - 90) < 1, "got \(plus)")
        #expect(plus * minus < 0, "the two senses shared a sign")

        // An ABSOLUTE reference, which is what a sign test actually needs: a
        // right-handed arrangement about +z must give a positive torsion.
        let handed = Ramachandran.dihedral(SIMD3(1, 0, 0), SIMD3(0, 0, 0),
                                           SIMD3(0, 0, 1), SIMD3(0, 1, 1))
        #expect(handed > 0, "right-handed geometry gave \(handed)")
    }

    /// Ubiquitin is a well-refined 1.8 Å structure, so almost every residue
    /// should land in a favoured region. A classifier that called a third of
    /// them outliers would be useless whatever its regions were.
    @Test("a well-refined structure is almost entirely favoured")
    func ubiquitinIsClean() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let points = Ramachandran.analyse(s)
        #expect(points.count > 60, "only \(points.count) residues analysed")
        let summary = Ramachandran.summarise(points)
        // THE TEST THAT FOUND THE SIGN BUG. A negated φ/ψ put the β-sheet at
        // (+120, −140) instead of (−120, +135), so a correct classifier called
        // 46 of 74 residues outliers. Measured after the fix: 67 favoured,
        // 7 allowed, 0 outliers.
        #expect(summary.favouredFraction > 0.85,
                "only \(summary.favouredFraction) favoured")
        #expect(summary.outliers == 0,
                "\(summary.outliers) outliers in a 1.8 Å structure")
    }

    /// Glycine has no side chain, so it genuinely occupies regions that would
    /// be outliers for anything else. A classifier ignoring that flags
    /// ordinary glycines constantly — which is how a validation display trains
    /// people to ignore it.
    @Test("glycine is judged by its own distribution")
    func glycineIsPermissive() {
        // A left-handed conformation, common and unremarkable in glycine.
        let asGly = Ramachandran.classify(phi: 80, psi: 10, category: .glycine)
        let asGeneral = Ramachandran.classify(phi: 80, psi: 10,
                                              category: .general)
        #expect(asGly == .favoured, "glycine there read \(asGly)")
        #expect(asGeneral != .favoured,
                "the same φ/ψ should not be favoured for a general residue")
    }

    /// Proline's φ is locked near −60 by its ring, so a φ far from that is a
    /// genuine outlier regardless of ψ.
    @Test("proline's phi is constrained by its ring")
    func prolineIsConstrained() {
        #expect(Ramachandran.classify(phi: -60, psi: 145,
                                      category: .proline) == .favoured)
        #expect(Ramachandran.classify(phi: -60, psi: -35,
                                      category: .proline) == .favoured)
        // φ nowhere near −60 cannot be right for proline.
        #expect(Ramachandran.classify(phi: 60, psi: 145,
                                      category: .proline) == .outlier)
        #expect(Ramachandran.classify(phi: -150, psi: 145,
                                      category: .proline) == .outlier)
    }

    @Test("the three main basins are favoured for a general residue")
    func mainBasins() {
        // β / extended.
        #expect(Ramachandran.classify(phi: -120, psi: 135,
                                      category: .general) == .favoured)
        // Right-handed α.
        #expect(Ramachandran.classify(phi: -63, psi: -43,
                                      category: .general) == .favoured)
        // Left-handed α — real, and rarer.
        #expect(Ramachandran.classify(phi: 57, psi: 40,
                                      category: .general) == .favoured)
        // A genuinely disallowed region.
        #expect(Ramachandran.classify(phi: -120, psi: -120,
                                      category: .general) == .outlier)
    }

    /// A residue with no φ/ψ is OMITTED, not reported as zero. A zero would
    /// plot at the origin, which is an outlier region — so a placeholder would
    /// invent outliers out of missing data, the same failure as reporting an
    /// unmeasurable RSCC as a low score.
    @Test("residues without a defined phi or psi are omitted")
    func terminiAreOmitted() throws {
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let points = Ramachandran.analyse(s)
        // Neither chain terminus can have both angles.
        let indices = Set(points.map(\.residueIndex))
        #expect(!indices.contains(0), "the N-terminal residue has no φ")
        #expect(!indices.contains(s.residues.count - 1),
                "the C-terminal residue has no ψ")
        // Nothing reported a placeholder at the origin.
        #expect(!points.contains { $0.phi == 0 && $0.psi == 0 })
    }

    /// Chain breaks look like adjacency in the residue array and are not. A
    /// φ/ψ computed across a break is a torsion between atoms that are not
    /// bonded — a plausible number from unrelated geometry.
    @Test("angles are not computed across a chain break")
    func chainBreaksAreRespected() throws {
        // 2RH1's fusion construct has genuine numbering jumps.
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("2rh1.cif"))
        let points = Ramachandran.analyse(s)
        #expect(!points.isEmpty)
        for p in points {
            let r = s.residues[p.residueIndex]
            let prev = s.residues[p.residueIndex - 1]
            let next = s.residues[p.residueIndex + 1]
            #expect(prev.chainIndex == r.chainIndex)
            #expect(next.chainIndex == r.chainIndex)
            if let a = prev.authSeqID, let b = r.authSeqID {
                #expect(b == a + 1,
                        "φ computed across a break at \(b) after \(a)")
            }
        }
    }

    /// THE HONESTY REQUIREMENT. MolProbity classifies against smoothed
    /// probability contours from a large curated reference set; GAWP does not
    /// ship those. Saying so is a value rather than a comment, so a figure
    /// legend can carry it and nobody can read the region names as a
    /// MolProbity claim.
    ///
    /// `ANNOTATION.md` §7's premise is that trust claims must be auditable, and
    /// a trust annotation that is itself untrustworthy is worse than none —
    /// because a reader cannot tell.
    @Test("the classification does not claim MolProbity equivalence")
    func doesNotOverclaim() throws {
        #expect(Ramachandran.isMolProbityEquivalent == false)
        #expect(Ramachandran.basis.contains("not MolProbity"))
        // And the caveat travels with any summary quoted from it.
        let s = try MMCIFReader().read(contentsOf: Self.fixtureURL("1ubq.cif"))
        let summary = Ramachandran.summarise(Ramachandran.analyse(s))
        #expect(summary.basis == Ramachandran.basis)
    }

    @Test("an empty structure summarises without dividing by zero")
    func emptySummary() {
        let summary = Ramachandran.summarise([])
        #expect(summary.total == 0)
        #expect(summary.favouredFraction == 0)
        #expect(summary.outlierFraction == 0)
    }
}

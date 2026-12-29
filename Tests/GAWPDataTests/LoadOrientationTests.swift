import Testing
import Foundation
import simd
@testable import GAWPData

/// **WHICH WAY UP A STRUCTURE LOADS.**
///
/// Marc, 2026-12-03: *"kinases should load with the N-lobe at the top, and
/// GPCRs with the ECD at the top and TM helices vertical"*.
@Suite("the orientation a structure loads in")
struct LoadOrientationTests {

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try StructureFile.read(contentsOf: url)
    }

    /// **NO MOTIFS, NO OPINION.** A structure KLIFS and GPCRdb have said
    /// nothing about keeps the deposited frame. A rule that guessed from
    /// the shape alone would quietly turn things it had misread, and a
    /// figure silently rotated is worse than one left as deposited.
    @Test("a structure with no motif assignment is not turned")
    func noMotifs() throws {
        let s = try Self.kinase()
        #expect(s.motifs == nil, "the fixture arrived with motifs")
        #expect(LoadOrientation.upDirection(s) == nil)
        #expect(LoadOrientation.orientation(s) == nil)
    }

    /// **THE N-LOBE GOES UP.** The direction returned must point from the
    /// C-lobe centroid towards the N-lobe centroid.
    @Test("a kinase's up direction runs C-lobe to N-lobe")
    func kinaseUp() throws {
        var s = try Self.kinase()
        // A minimal, real assignment: three N-lobe motifs and three
        // C-lobe ones, by author number, through the same mapping the
        // app uses.
        let positions = [
            KlifsPosition(label: "I.1", residue: 47),       // β1, N-lobe
            KlifsPosition(label: "g.l.4", residue: 50),     // N-lobe
            KlifsPosition(label: "αC.28", residue: 84),     // N-lobe
            KlifsPosition(label: "hinge.46", residue: 121), // C-lobe
            KlifsPosition(label: "DFG.81", residue: 184),   // C-lobe
            KlifsPosition(label: "xDFG.80", residue: 183),  // C-lobe
        ]
        s.motifs = MotifGrouping.map(klifs: positions, in: s, chain: "E")
        s.motifSource = "KLIFS"
        let up = try #require(LoadOrientation.upDirection(s))
        #expect(abs(simd_length(up) - 1) < 1e-4, "not a unit vector")

        // **CHECKED AGAINST THE COORDINATES, not against itself.** The
        // N-lobe centroid must sit further along `up` than the C-lobe's.
        var nSum = SIMD3<Float>(), nCount = 0
        var cSum = SIMD3<Float>(), cCount = 0
        for (index, motif) in s.motifs! {
            guard let ca = LoadOrientation.alphaCarbon(of: index, in: s)
            else { continue }
            if LoadOrientation.kinaseNLobe.contains(motif) {
                nSum += ca; nCount += 1
            } else { cSum += ca; cCount += 1 }
        }
        #expect(nCount == 3, "mapped \(nCount) N-lobe positions")
        #expect(cCount == 3, "mapped \(cCount) C-lobe positions")
        let nProj = simd_dot(nSum / Float(nCount), up)
        let cProj = simd_dot(cSum / Float(cCount), up)
        #expect(nProj > cProj,
                "the N-lobe is not above the C-lobe: \(nProj) vs \(cProj)")
    }

    /// **AND THE CAMERA ACTUALLY PUTS IT THERE.** The orientation is only
    /// correct if acting on it carries +Y onto that direction — the thing
    /// a reader sees. Checking the quaternion's existence would pass with
    /// any rotation at all.
    @Test("the camera orientation carries +Y onto the up direction")
    func orientationActs() throws {
        var s = try Self.kinase()
        s.motifs = MotifGrouping.map(
            klifs: [KlifsPosition(label: "I.1", residue: 47),
                    KlifsPosition(label: "αC.28", residue: 84),
                    KlifsPosition(label: "DFG.81", residue: 184),
                    KlifsPosition(label: "hinge.46", residue: 121)],
            in: s, chain: "E")
        s.motifSource = "KLIFS"
        let up = try #require(LoadOrientation.upDirection(s))
        let q = try #require(LoadOrientation.orientation(s))
        let acted = simd_act(q, SIMD3<Float>(0, 1, 0))
        let agreement = simd_dot(simd_normalize(acted), up)
        #expect(agreement > 0.999,
                "the camera's up lands \(agreement) from the N-lobe")
    }

    /// A GPCR's two ends are its loops, not its helices: TM1 spans the
    /// membrane and belongs to neither side.
    @Test("a GPCR's ends are named by its loops")
    func gpcrSides() {
        #expect(LoadOrientation.extracellular.contains("ECL2"))
        #expect(LoadOrientation.intracellular.contains("ICL2"))
        #expect(!LoadOrientation.extracellular.contains("TM1"))
        #expect(!LoadOrientation.intracellular.contains("TM1"))
    }

    /// **A HALF-MODEL GETS NO OPINION.** A kinase construct containing
    /// only its C-lobe has no up that this rule can state.
    @Test("one lobe alone is not enough to turn a structure")
    func oneLobe() throws {
        var s = try Self.kinase()
        s.motifs = MotifGrouping.map(
            klifs: [KlifsPosition(label: "DFG.81", residue: 184),
                    KlifsPosition(label: "hinge.46", residue: 121)],
            in: s, chain: "E")
        s.motifSource = "KLIFS"
        #expect(LoadOrientation.upDirection(s) == nil,
                "a C-lobe-only model was given an up direction")
    }
}

/// **A POTASSIUM CHANNEL LOADS WITH ITS FILTER UP.**
///
/// Marc, 2026-12-23: *"the built in potassium channel is not oriented with
/// the ECD up (make ecd up a default for all proteins)"*. 1BL8 is KcsA, it
/// is bundled, and it loaded in its deposited frame because `upDirection`
/// knew about KLIFS and GPCRdb only — while the channel is annotated by
/// GAWP's own measurement, `ComputedFamilies.pore`.
///
/// The filter sits at the OUTER mouth of the pore, so the direction from
/// the protein's centroid to the filter's is the extracellular one. These
/// use the real fixture and the real family finder rather than a hand-made
/// assignment, because the claim is about what the bundled structure does.
@Suite("a potassium channel's filter points out")
struct PoreOrientationTests {

    /// The bundled KcsA, annotated by the same call the app makes.
    static func kcsa() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1bl8.cif")
        // **READ, AND NOTHING ELSE.** `MMCIFReader` runs
        // `FamilyMotifs.assignment` itself, so a structure arrives from the
        // reader already carrying its family — which is exactly what the
        // app's load path hands to `LoadOrientation`. Assigning it here by
        // hand would make these tests pass even if the reader had stopped
        // annotating, which is the whole thing they are for.
        return try StructureFile.read(contentsOf: url)
    }

    @Test("the bundled channel is found to be one")
    func kcsaIsAPore() throws {
        let s = try Self.kcsa()
        #expect(s.motifSource == ComputedFamilies.pore,
                "1BL8 is annotated `\(s.motifSource ?? "nothing")`, so the orientation branch below is reached for the wrong reason or not at all")
        #expect(!(s.motifs ?? [:]).isEmpty,
                "the pore family named no residues, so there is no filter centroid to point at")
    }

    @Test("the up direction points from the protein out through the filter")
    func filterIsUp() throws {
        let s = try Self.kcsa()
        let up = try #require(LoadOrientation.upDirection(s),
                              "KcsA still has no up direction, which is the defect of 2026-12-23")
        #expect(abs(simd_length(up) - 1) < 1e-4,
                "the direction is not a unit vector: \(simd_length(up))")
        // **THE CONTROL.** A direction is only meaningful if the filter is
        // genuinely off-centre along it: project both centroids onto `up`
        // and the filter must be the further out of the two.
        var filter = SIMD3<Float>(), fn = 0, all = SIMD3<Float>(), an = 0
        let motifs = s.motifs ?? [:]
        for i in 0..<s.residues.count {
            guard let ca = LoadOrientation.alphaCarbon(of: i, in: s) else { continue }
            all += ca; an += 1
            if motifs[i] != nil { filter += ca; fn += 1 }
        }
        let fc = filter / Float(fn), ac = all / Float(an)
        #expect(simd_dot(fc - ac, up) > 1,
                "the filter centroid is \(simd_dot(fc - ac, up)) Å along `up` from the protein's — not far enough out for the direction to mean anything")
    }

    /// **AND IT IS NOT AN OPINION ABOUT EVERY PROTEIN.** A structure with
    /// no family assignment keeps its deposited frame, which is the rule
    /// this file has had since it was written: guessing from shape alone
    /// turns things it has misread.
    @Test("a protein with no family assignment is still not turned")
    func unannotatedIsLeftAlone() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1crn.cif")
        let s = try StructureFile.read(contentsOf: url)
        #expect(LoadOrientation.upDirection(s) == nil,
                "crambin gained an up direction, so the rule is now guessing from shape")
    }
}

/// **A FETCHED ANNOTATION CARRIES ITS SOURCE, or it orients nothing.**
///
/// The defect these cover shipped in two places at once and was invisible
/// to every existing test, because every existing test sets `motifs` and
/// `motifSource` together — which is exactly what the production paths did
/// not do. See `Structure.apply(annotation:)`.
@Suite("a fetched annotation carries its source")
struct AnnotationSourceTests {
    /// The same six KLIFS positions the kinase test uses, so this measures
    /// the assignment and not the mapping.
    static func motifs(in s: Structure) -> [Int: String] {
        MotifGrouping.map(klifs: [
            KlifsPosition(label: "I.1", residue: 47),
            KlifsPosition(label: "g.l.4", residue: 50),
            KlifsPosition(label: "αC.28", residue: 84),
            KlifsPosition(label: "hinge.46", residue: 121),
            KlifsPosition(label: "DFG.81", residue: 184),
            KlifsPosition(label: "xDFG.80", residue: 183),
        ], in: s, chain: "E")
    }

    @Test("applying an annotation sets both fields, so orientation works")
    func applySetsBoth() throws {
        var s = try LoadOrientationTests.kinase()
        let got = (motifs: Self.motifs(in: s), source: "KLIFS")
        try #require(!got.motifs.isEmpty, "the fixture named no motifs")

        // **THE INVERTED CHECK FIRST.** Assign the residues the way both
        // store-shot paths used to, and nothing orients — the bug as it
        // shipped, reproduced, so the assertion below cannot pass for some
        // other reason.
        var wrong = s
        wrong.motifs = got.motifs
        #expect(LoadOrientation.upDirection(wrong) == nil,
                """
                motifs without a source oriented something, so this no \
                longer reproduces the defect it was written for
                """)

        s.apply(annotation: got)
        #expect(s.motifSource == "KLIFS")
        #expect(s.motifs?.count == got.motifs.count)
        _ = try #require(LoadOrientation.upDirection(s),
                         "a sourced annotation did not orient")
    }

    /// An empty map must not claim a source: a failed fetch returning no
    /// residues would otherwise label the structure as annotated by a
    /// database that said nothing.
    @Test("an empty annotation changes nothing")
    func emptyChangesNothing() throws {
        var s = try LoadOrientationTests.kinase()
        s.apply(annotation: (motifs: [:], source: "KLIFS"))
        #expect(s.motifSource == nil)
        #expect(s.motifs == nil)
    }
}

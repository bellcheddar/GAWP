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

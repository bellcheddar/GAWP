import Testing
import Foundation
import GAWPData
import GAWPStyle
import Metal
import simd
@testable import GAWPRender

/// **A nucleic-acid cartoon was a bare backbone trace.**
///
/// `AssemblyRenderTests.dnaBuildsRibbons` already proved the two strands of
/// 1BNA build two ribbons, and it passed throughout — because tracing the
/// backbone was never the part that was missing. What a reader of a duplex
/// figure actually looks at is the ladder: the base pairs, how they stack, and
/// which way the grooves run. Without it a B-DNA duplex and a single-stranded
/// hairpin draw the same picture, and the one thing the figure exists to show
/// is the thing it does not show.
///
/// These checks are geometric rather than pictorial on purpose. "The DNA looks
/// right" is what I would have claimed from the render, and the render is a
/// view down the helix axis in which a base plane fitted to the wrong atoms
/// would look much the same.
@Suite("A nucleic acid draws its bases, not just its backbone")
struct NucleicLadderTests {

    static func fixture(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }

    @Test("every nucleotide of a duplex gets a slab")
    func oneSlabPerNucleotide() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        // 1BNA is the Drew–Dickerson dodecamer: two strands of twelve.
        let message = "\(rungs.count) slabs for a 24-nucleotide duplex"
        #expect(rungs.count == 24, "\(message)")
    }

    @Test("a protein has no ladder")
    func proteinHasNoLadder() throws {
        let protein = try NucleicLadderTests.fixture("1ubq")
        let rungs = RibbonBuilder.ladder(protein)
        let message = "\(rungs.count) base slabs fitted to a protein"
        #expect(rungs.isEmpty, "\(message)")
    }

    /// **The plate must be the ring, and a purine's ring is bigger.**
    ///
    /// A purine is a fused bicycle — nine atoms around its outer edge — and a
    /// pyrimidine a single six-membered ring. If the two came out the same
    /// shape, the fill would not be reading the ring atoms at all.
    @Test("a purine fills nine sides and a pyrimidine six")
    func purinesAreLarger() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        var purine: [Float] = [], pyrimidine: [Float] = []
        for rung in rungs {
            let comp = dna.residues[Int(rung.residueIndex)].compID
            let sides = "\(comp) filled \(rung.ring.count) sides"
            if comp == "DA" || comp == "DG" {
                #expect(rung.ring.count == 9, "\(sides)")
                purine.append(rung.radius)
            }
            if comp == "DC" || comp == "DT" {
                #expect(rung.ring.count == 6, "\(sides)")
                pyrimidine.append(rung.radius)
            }
        }
        #expect(!purine.isEmpty && !pyrimidine.isEmpty,
                "the duplex produced no purines or no pyrimidines to compare")
        let pu = purine.reduce(0, +) / Float(purine.count)
        let py = pyrimidine.reduce(0, +) / Float(pyrimidine.count)
        let message = "purine radius \(pu) Å, pyrimidine \(py) Å"
        #expect(pu > py + 0.3, "\(message)")
        // And neither may be a stray value: a base is a few angstroms across,
        // not a tenth of one and not a dozen.
        for rung in rungs {
            #expect(rung.radius > 1.2 && rung.radius < 4.0,
                    "base radius \(rung.radius) Å")
        }
    }

    /// **B-DNA's base planes stand square to the helix axis.**
    ///
    /// This is the check a wrong plane fit cannot survive. The normal comes
    /// from the ring's own atoms; the axis comes from the backbone's
    /// end-to-end direction, which shares none of those numbers. They have to
    /// agree.
    @Test("base planes stand square to the helix axis")
    func basePlanesFaceAlongTheAxis() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        #expect(rungs.count >= 12, "too few bases to judge an axis")
        let strand = Array(rungs.prefix(12))
        var axis = strand[strand.count - 1].centre - strand[0].centre
        #expect(simd_length(axis) > 10, "the first strand is not a helix run")
        axis = simd_normalize(axis)

        var worst: Float = 1
        for rung in rungs {
            worst = min(worst, abs(simd_dot(rung.planeNormal, axis)))
        }
        // MEASURED, NOT GUESSED. The threshold started at 0.8 with a comment
        // allowing the terminal bases to fray; printing the 24 values showed
        // the smallest is 0.959 and nothing frays, so the allowance was
        // protecting a failure that does not happen while leaving room for one
        // that does. Fitting the plane to the sugar as well as the ring —
        // the actual defect this guards — only tilts it a few degrees, and at
        // 0.8 it passed.
        let message = "worst base plane \(worst) against the helix axis"
        #expect(worst > 0.93, "\(message)")
    }

    /// **Stacked bases sit one base step apart.**
    ///
    /// 3.4 Å is B-DNA's rise. Allowing 2.5–5.5 Å covers roll and slide
    /// without admitting a plate fitted to the wrong residue, which would land
    /// at a nucleotide step — about 7 Å — or further.
    @Test("consecutive bases stack a base step apart")
    func basesStack() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        var steps: [Float] = []
        for k in 1..<min(12, rungs.count) {
            steps.append(simd_distance(rungs[k].centre, rungs[k - 1].centre))
        }
        let worst = steps.max() ?? 0
        let message = "largest stacking step \(worst) Å across \(steps.count) steps"
        #expect(steps.allSatisfy { $0 > 2.5 && $0 < 5.5 }, "\(message)")
    }

    /// **The ladder stick is a real bond.**
    ///
    /// It runs C1'→N9 on a purine and C1'→N1 on a pyrimidine — the glycosidic
    /// bond — rather than to the middle of the ring, which is not a bond and
    /// would cross the plate it joins. A C–N bond is 1.47 Å, so if this ever
    /// measured 4 Å the stick would be being drawn to the centroid again.
    @Test("the ladder stick runs along the glycosidic bond")
    func stickIsTheGlycosidicBond() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        for rung in RibbonBuilder.ladder(dna) {
            let d = simd_distance(rung.anchor, rung.glycosidic)
            let message = "C1' to the glycosidic nitrogen is \(d) Å"
            #expect(d > 1.2 && d < 1.8, "\(message)")
        }
    }

    /// **A nucleic backbone is a tube, and a fatter one than a protein loop.**
    ///
    /// DSSP calls every nucleotide coil, so a duplex fell through to
    /// `cartoon_loop_radius` — PyMOL's 0.2 Å thread — and drew as wire. PyMOL
    /// uses `cartoon_tube_radius`, 0.5.
    @Test("a duplex backbone is drawn at PyMOL's tube radius")
    func nucleicBackboneIsATube() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let geo = RibbonBuilder.build(dna)
        let allNucleic = geo.samples.allSatisfy { $0.isNucleic }
        #expect(allNucleic, "the samples do not know they are nucleic")
        let nucleic = RibbonProfile.dimensions(style: .cartoon, kind: .coil,
                                               nucleic: true)
        let loop = RibbonProfile.dimensions(style: .cartoon, kind: .coil)
        let message = "nucleic \(nucleic.halfWidth), protein loop \(loop.halfWidth)"
        #expect(nucleic.halfWidth == 0.5, "\(message)")
        #expect(nucleic.halfWidth > loop.halfWidth * 2, "\(message)")
        // Round, not flat: a tube has no face to orient.
        #expect(nucleic.halfWidth == nucleic.halfThickness, "\(message)")

        let protein = try NucleicLadderTests.fixture("1ubq")
        let proteinSamples = RibbonBuilder.build(protein).samples
        #expect(proteinSamples.allSatisfy { !$0.isNucleic },
                "a protein's samples claim to be nucleic")
    }

    /// **The ladder must reach the MESH, not only the geometry.**
    ///
    /// Every check above would pass with `RibbonMesh.build` ignoring `rungs`
    /// entirely — which is the shape of the defect that shipped `use` as a
    /// silent no-op with five green guards around it. So the triangles are
    /// counted, and a style that is meant to stay a bare path is counted too.
    @Test("drawing a duplex as cartoon adds the base triangles")
    func ladderReachesTheMesh() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let dna = try NucleicLadderTests.fixture("1bna")
        let geo = RibbonBuilder.build(dna)
        #expect(!geo.rungs.isEmpty, "the built ribbon carries no rungs")

        let mesh = try RibbonMesh(device: device)
        #expect(try mesh.build(geo, style: .cartoon))
        let withLadder = mesh.indexCount

        // The SAME geometry, drawn as a trace: a trace is a claim about where
        // the backbone runs and nothing else, so it must not gain bases.
        let bare = try RibbonMesh(device: device)
        #expect(try bare.build(geo, style: .trace))
        let withoutLadder = bare.indexCount

        // Per base: two fans of n triangles, a rim of n quads, and a stick of
        // `stickSides` quads.
        var expected = 0
        for rung in geo.rungs {
            let n = rung.ring.count
            expected += (n * 2 + n * 2 + RibbonMesh.stickSides * 2) * 3
        }
        let message = "cartoon \(withLadder) indices, trace \(withoutLadder)"
        #expect(withLadder > withoutLadder, "\(message)")
        #expect(withLadder - withoutLadder == expected,
                "\(message), expected a difference of \(expected)")
    }

    /// A plate's two faces and its rim must carry different normals. Sharing
    /// them rounds the edge in the shading and turns a flat base into a
    /// pillow.
    @Test("a base plate's faces each carry their own normal")
    func plateFacesHaveOwnNormals() {
        // A unit hexagon in the xy plane.
        var ring: [SIMD3<Float>] = []
        for k in 0..<6 {
            let th = 2 * Float.pi * Float(k) / 6
            ring.append(SIMD3(cos(th), sin(th), 0))
        }
        let rung = RibbonRung(anchor: SIMD3(2, 0, 0),
                              glycosidic: SIMD3(1, 0, 0), ring: ring,
                              centre: .zero, planeNormal: SIMD3(0, 0, 1),
                              halfThickness: 0.2, residueIndex: 0)
        var verts: [Float] = [], idx: [UInt32] = []
        RibbonMesh.appendPlate(rung, colour: 3, into: &verts, &idx)
        var normals = Set<String>()
        for v in stride(from: 0, to: verts.count, by: 8) {
            normals.insert("\(verts[v + 4]),\(verts[v + 5]),\(verts[v + 6])")
        }
        // Two faces and six rim edges, each with its own.
        let message = "\(normals.count) distinct normals, expected 8"
        #expect(normals.count == 8, "\(message)")
        #expect(idx.count == (6 * 2 + 6 * 2) * 3,
                "\(idx.count) indices for a hexagonal plate")
    }
}

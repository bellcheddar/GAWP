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
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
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

        // `with a base ladder` is the one option whose triangle count is
        // arithmetic rather than a sum of shapes: one stick per base and
        // nothing else. Counted exactly, because an exact count is what
        // catches a plate quietly reappearing in a mode that must not have
        // one.
        let rungsOnly = try RibbonMesh(device: device)
        #expect(try rungsOnly.build(geo, style: .cartoon,
                                    options: RibbonOptions(bases: .ladder)))
        let oneStick = RibbonMesh.stickSides * 2 * 3
        let expected = geo.rungs.count * oneStick
        let counted = rungsOnly.indexCount - withoutLadder
        #expect(counted == expected,
                "\(counted) ladder indices, expected \(expected)")

        // THE FOUR OPTIONS MUST BE FOUR PICTURES.
        //
        // A decoration that parses, maps to a case, reaches the mesh and then
        // draws the same triangles as the default is the defect this whole
        // file exists to catch — `use` shipped exactly that way with five
        // green guards around it. Ordering them by how much each one draws is
        // a claim that cannot be satisfied by accident.
        var counts: [BaseStyle: Int] = [:]
        for option in BaseStyle.allCases {
            let m = try RibbonMesh(device: device)
            #expect(try m.build(geo, style: .cartoon,
                                options: RibbonOptions(bases: option)))
            counts[option] = m.indexCount
        }
        let order = "hidden \(counts[.hidden]!), ladder \(counts[.ladder]!), "
            + "blocks \(counts[.blocks]!), filled \(counts[.filled]!)"
        #expect(counts[.hidden]! == withoutLadder, "\(order)")
        #expect(counts[.hidden]! < counts[.ladder]!, "\(order)")
        #expect(counts[.ladder]! < counts[.blocks]!, "\(order)")
        #expect(counts[.blocks]! < counts[.filled]!, "\(order)")
        let message = "cartoon \(withLadder) indices, trace \(withoutLadder)"
        #expect(withLadder > withoutLadder, "\(message)")
        #expect(withLadder == counts[.filled]!,
                "\(message) — the default is not `filled`")
    }

    /// **THE DEFECT MARC REPORTED, MEASURED.**
    ///
    /// *"Nucleic acid bases should be connected to the strands."* They were
    /// not: the only stick GAWP drew ran C1'→N9, a real bond between two
    /// atoms that are both off the backbone path, so the whole base assembly
    /// floated beside the strand with a visible gap.
    ///
    /// This asserts both halves, and the second half is what makes it a guard
    /// rather than a tautology: the rung's start is ON the drawn path to
    /// within a thousandth of an Ångström, AND the old start — C1' — is
    /// further from that path than the tube's own radius, so a revert would
    /// fail here rather than merely look worse.
    @Test("every rung starts on the drawn backbone")
    func rungsStartOnTheBackbone() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let geo = RibbonBuilder.build(dna)
        #expect(!geo.rungs.isEmpty, "no rungs to check")
        let tube = RibbonProfile.dimensions(style: .cartoon, kind: .coil,
                                            nucleic: true).halfWidth
        var worstGap: Float = 0
        var closestOldAnchor = Float.greatestFiniteMagnitude
        for rung in geo.rungs {
            for option in [BaseStyle.filled, .blocks, .ladder] {
                let start = geo.attachment(rung, bases: option)
                let onPath = geo.onBackbone(start, residue: rung.residueIndex)
                worstGap = max(worstGap, simd_distance(start, onPath))
            }
            // What the rung used to start from.
            let old = geo.onBackbone(rung.anchor, residue: rung.residueIndex)
            closestOldAnchor = min(closestOldAnchor,
                                   simd_distance(rung.anchor, old))
        }
        let why = "widest gap \(worstGap) Å; C1' is \(closestOldAnchor) Å "
            + "off the path, tube radius \(tube) Å"
        #expect(worstGap < 0.001, "\(why)")
        #expect(closestOldAnchor > tube, "\(why)")
    }

    /// The ribose is filled too, which is PyMOL's default and ChimeraX's
    /// wording, and is the piece that physically bridges backbone and base.
    @Test("the sugar ring is filled as well as the base")
    func sugarRingIsFilled() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        let filled = rungs.filter { $0.sugar != nil }
        #expect(filled.count == rungs.count,
                "\(filled.count) of \(rungs.count) nucleotides filled a sugar")
        for rung in rungs {
            guard let sugar = rung.sugar else { continue }
            let n = sugar.ring.count
            #expect(n == 5, "a furanose with \(n) atoms")
            // It is the SUGAR, not a second copy of the base: the two
            // centroids are a bond apart, not on top of each other.
            let apart = simd_distance(sugar.centre, rung.base.centre)
            #expect(apart > 1.5 && apart < 6,
                    "sugar and base centroids \(apart) Å apart")
        }
    }

    /// PyMOL's `v_outer` is on the line between the two phosphates. A point
    /// that is not on that line is not PyMOL's rung, whatever it looks like.
    @Test("the rung's backbone end lies between the phosphates")
    func backbonePointIsOnThePhosphateLine() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        var checked = 0
        for rung in RibbonBuilder.ladder(dna) {
            guard let p5 = rung.phosphate5, let p3 = rung.phosphate3 else {
                continue
            }
            checked += 1
            let p = rung.backbonePoint(filled: true)
            // On the segment: the two part-lengths sum to the whole.
            let whole = simd_distance(p5, p3)
            let parts = simd_distance(p5, p) + simd_distance(p, p3)
            #expect(abs(parts - whole) < 1e-3,
                    "\(parts) Å along a \(whole) Å span")
            // And two thirds of the way along, as `ring_mode` asks.
            let f = simd_distance(p5, p) / whole
            #expect(abs(f - 0.666667) < 1e-3, "\(f) of the way along")
        }
        #expect(checked > 15, "only \(checked) rungs had both phosphates")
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
        var verts: [Float] = [], idx: [UInt32] = []
        // `rim: 0` is the block's flat-quad edge, where the normal count is
        // the thing being asserted.
        RibbonMesh.appendPlate(ring, centre: .zero,
                               planeNormal: SIMD3(0, 0, 1),
                               halfThickness: 0.25, rim: 0, colour: 3,
                               into: &verts, &idx)
        var normals = Set<String>()
        for v in stride(from: 0, to: verts.count, by: 8) {
            normals.insert("\(verts[v + 4]),\(verts[v + 5]),\(verts[v + 6])")
        }
        // Two faces and six rim edges, each with its own.
        let message = "\(normals.count) distinct normals, expected 8"
        #expect(normals.count == 8, "\(message)")
        #expect(idx.count == (6 * 2 + 6 * 2) * 3,
                "\(idx.count) indices for a hexagonal plate")

        // And the filled ring's rim is a TUBE, not a quad — PyMOL's ring
        // mode 3 draws a cylinder along every ring edge at three times the
        // halved ring width. A rim that stayed flat here would be the same
        // plate under a new name.
        var tubed: [Float] = [], tubedIdx: [UInt32] = []
        RibbonMesh.appendPlate(ring, centre: .zero,
                               planeNormal: SIMD3(0, 0, 1),
                               halfThickness: BaseStyle.filled.halfThickness,
                               rim: BaseStyle.filled.rungRadius, colour: 3,
                               into: &tubed, &tubedIdx)
        // **AND A BEAD ON EVERY CORNER**, since 2026-12-24: the edge
        // tubes are open-ended, so without one the frame is notched at
        // each vertex by half the rim radius. Counted here rather than
        // left out, because an expected count that ignored them would go
        // green again the moment they were removed — and this test is the
        // only one that looks at what a filled ring is MADE of.
        let beads = 6 * RibbonMesh.beadBands * RibbonMesh.beadSectors * 6
        let rimmed = (6 * 2 + 6 * RibbonMesh.stickSides * 2) * 3 + beads
        let why = "\(tubedIdx.count) indices for a tube-rimmed plate, "
            + "expected \(rimmed), of which \(beads) are the corner beads"
        #expect(tubedIdx.count == rimmed, "\(why)")
    }

    /// **A LADDER SPANS THE PAIR, which is what the word means.**
    ///
    /// `with a base ladder` drew one stub per nucleotide — PyMOL's behaviour
    /// and ChimeraX's `stubs` — so a duplex asked for a ladder came out as
    /// two rows of rungs pointing at each other across a gap. ChimeraX's
    /// `ladder` draws a rod BETWEEN hydrogen-bonded residues.
    ///
    /// The count alone cannot see this change: twelve pairs drawn as two
    /// halves each is twenty-four sticks, exactly as twenty-four stubs were,
    /// and the index-count assertion above passed unaltered through it. So
    /// this asserts the pairing itself.
    @Test("every base in a duplex is paired across the strands")
    func basesPairAcrossTheStrands() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let rungs = RibbonBuilder.ladder(dna)
        let byResidue = Dictionary(uniqueKeysWithValues:
            rungs.map { ($0.residueIndex, $0) })
        var paired = 0
        for rung in rungs {
            guard let other = rung.partner else { continue }
            paired += 1
            // Mutual, or one base is claiming a partner that is pairing with
            // somebody else — which a "best partner wins" rule must not do.
            let back = byResidue[other]?.partner
            let mutual = "\(rung.residueIndex) pairs \(other), which pairs "
                + "\(back.map(String.init) ?? "nothing")"
            #expect(back == rung.residueIndex, "\(mutual)")
            // Across the duplex, not within a strand. This subsumes the
            // neighbour rule for a duplex and states the stronger fact:
            // residue indices are GLOBAL, so 11 and 12 are one apart and
            // are the two strands' ends, which is a real pair and was
            // thrown away by an index-only neighbour test.
            let a = dna.residues[Int(rung.residueIndex)].chainIndex
            let b = dna.residues[Int(other)].chainIndex
            #expect(a != b, "a pair inside chain \(a)")
        }
        let why = "\(paired) of \(rungs.count) bases paired"
        #expect(paired == 24, "\(why)")
    }

    /// AND THE RUNG IS LONGER THAN A STUB, because it reaches the other
    /// strand rather than this base's own nitrogen. Without this the pairing
    /// could be computed perfectly and never drawn.
    @Test("a pair rung reaches across, a stub does not")
    func pairRungSpansTheDuplex() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        let geo = RibbonBuilder.build(dna)
        let byResidue = Dictionary(uniqueKeysWithValues:
            geo.rungs.map { ($0.residueIndex, $0) })
        var spans: [Float] = []
        var stubs: [Float] = []
        for rung in geo.rungs {
            let near = geo.attachment(rung, bases: .ladder)
            stubs.append(simd_distance(near, rung.glycosidic))
            guard let other = rung.partner,
                  let far = byResidue[other] else { continue }
            spans.append(simd_distance(
                near, geo.attachment(far, bases: .ladder)))
        }
        let longestStub = stubs.max() ?? 0
        let shortestSpan = spans.min() ?? 0
        let why = "shortest span \(shortestSpan) Å, longest stub "
            + "\(longestStub) Å across \(spans.count) pairs"
        #expect(spans.count == 24, "\(why)")
        #expect(shortestSpan > longestStub * 1.5, "\(why)")
        // B-DNA's backbones sit about 18 Å apart across a pair; anything
        // near zero would mean the attachment collapsed.
        #expect(shortestSpan > 12 && shortestSpan < 24, "\(why)")
    }

    /// The numbers are PyMOL's own, and they are small enough that a drift
    /// would be invisible in a figure and obvious here.
    @Test("the base options carry PyMOL's and ChimeraX's numbers")
    func optionNumbersAreTheirs() {
        // cartoon_ring_width 0.125, halved by RepCartoon.cpp itself.
        #expect(BaseStyle.filled.halfThickness == 0.0625)
        // ring_mode 3 overrides cartoon_ladder_radius with ring_width * 3.
        #expect(BaseStyle.filled.rungRadius == 0.1875)
        // ChimeraX `nucleotides … thickness` defaults to 0.5 Å.
        #expect(BaseStyle.blocks.halfThickness == 0.25)
        // cartoon_ladder_radius 0.25, used where no ring is filled.
        #expect(BaseStyle.ladder.rungRadius == 0.25)
        #expect(BaseStyle.ladder.halfThickness == 0)
        #expect(BaseStyle.hidden.rungRadius == 0)
        #expect(!BaseStyle.ladder.fillsRings)
        #expect(!BaseStyle.hidden.fillsRings)
        #expect(BaseStyle.filled.fillsRings && BaseStyle.blocks.fillsRings)
    }

    /// A block is a rectangle in the base's OWN plane, not a world-axis box.
    @Test("a block is a rectangle in the base's plane")
    func blockLiesInThePlane() throws {
        let dna = try NucleicLadderTests.fixture("1bna")
        for rung in RibbonBuilder.ladder(dna) {
            let corners = rung.base.blockOutline()
            #expect(corners.count == 4, "\(corners.count) corners")
            for c in corners {
                let offPlane = abs(simd_dot(c - rung.base.centre,
                                            rung.base.planeNormal))
                #expect(offPlane < 1e-3, "a corner \(offPlane) Å off plane")
            }
            // It contains the ring it stands for.
            let diagonal = simd_distance(corners[0], corners[2])
            #expect(diagonal > rung.base.radius,
                    "a \(diagonal) Å block around a \(rung.base.radius) Å ring")
        }
    }
}

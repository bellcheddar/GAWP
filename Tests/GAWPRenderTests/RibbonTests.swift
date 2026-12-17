import Testing
import Foundation
import simd
import GAWPData
import GAWPStyle
@testable import GAWPRender

private func rf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Ribbon spline")
struct RibbonTests {

    /// The spline must pass THROUGH the Cα atoms. A B-spline only approximates
    /// its control points, which pulls the ribbon off the backbone and shifts a
    /// helix sideways relative to its own sidechains.
    @Test("the spline interpolates the Cα positions exactly")
    func interpolates() {
        let a = SIMD3<Float>(0, 0, 0), b = SIMD3<Float>(3.8, 0, 0)
        let c = SIMD3<Float>(7.6, 1, 0), d = SIMD3<Float>(11.4, 1, 1)
        // At t = 0 the curve is exactly at the second control point.
        #expect(simd_distance(RibbonBuilder.catmullRom(a, b, c, d, 0), b) < 1e-5)
        // At t = 1 it is exactly at the third.
        #expect(simd_distance(RibbonBuilder.catmullRom(a, b, c, d, 1), c) < 1e-5)
        // And in between it stays near the segment rather than wandering.
        let mid = RibbonBuilder.catmullRom(a, b, c, d, 0.5)
        #expect(simd_distance(mid, (b + c) / 2) < 1.0)
    }

    @Test("every sample sits on a real Cα, within spline tolerance")
    func followsBackbone() throws {
        let s = try rf("1ubq.cif")
        let r = RibbonBuilder.build(s)
        #expect(!r.isEmpty)
        let cas = (0..<s.atomCount).filter { s.atomName($0) == "CA" }
            .map { SIMD3(s.atoms.x[$0], s.atoms.y[$0], s.atoms.z[$0]) }
        #expect(cas.count == 76)
        // No sample may stray far from the backbone it is meant to trace.
        for sample in r.samples {
            let nearest = cas.map { simd_distance($0, sample.position) }.min() ?? .infinity
            #expect(nearest < 2.5, "a sample is \(nearest) Å from any Cα")
        }
    }

    /// The single most recognisable cartoon artifact: the normal reverses
    /// between residues and the ribbon shows a 180° twist mid-strand. Frames
    /// are propagated and sign-corrected precisely to prevent it.
    @Test("the frame never flips along a segment")
    func noFrameFlips() throws {
        for name in ["1ubq.cif", "1crn.cif", "2rh1.cif"] {
            let s = try rf(name)
            let r = RibbonBuilder.build(s)
            for segment in r.segments {
                var flips = 0
                for i in (segment.lowerBound + 1)..<segment.upperBound {
                    let d = simd_dot(r.samples[i].normal, r.samples[i - 1].normal)
                    // Consecutive samples are a fraction of a residue apart, so
                    // a genuine turn cannot reverse the normal.
                    if d < 0 { flips += 1 }
                }
                #expect(flips == 0, "\(name): \(flips) frame flips in one segment")
            }
        }
    }

    @Test("the frame is orthonormal everywhere")
    func orthonormalFrames() throws {
        let s = try rf("1crn.cif")
        let r = RibbonBuilder.build(s)
        #expect(!r.isEmpty)
        for sample in r.samples {
            #expect(abs(simd_length(sample.tangent) - 1) < 1e-3)
            #expect(abs(simd_length(sample.normal) - 1) < 1e-3)
            #expect(abs(simd_length(sample.binormal) - 1) < 1e-3)
            // Mutually perpendicular, or the swept quad shears.
            #expect(abs(simd_dot(sample.tangent, sample.normal)) < 1e-2)
            #expect(abs(simd_dot(sample.tangent, sample.binormal)) < 1e-2)
            #expect(abs(simd_dot(sample.normal, sample.binormal)) < 1e-2)
        }
    }

    /// Bridging a disordered loop with a smooth ribbon draws backbone that was
    /// never observed, which ANNOTATION.md's model-honesty layer forbids.
    /// A mid-chain gap must break the ribbon. 2RH1 is NOT the test for this
    /// even though it has 58 unobserved residues: its observed residues are
    /// contiguous in the LABEL frame, because the beta-2/T4-lysozyme fusion is
    /// one continuous polymer entity and only the AUTHOR numbering jumps to
    /// 1002. Every consecutive Ca pair is within 5 Å, so one ribbon is correct
    /// there — which is itself worth asserting.
    @Test("a mid-chain gap breaks the ribbon")
    func chainBreaksBreakTheRibbon() throws {
        // Two stretches of five residues, 40 Å apart, numbered with a gap.
        func chain() -> String {
            var rows = ""
            var id = 1
            for (block, offset) in [(0, Float(0)), (1, Float(40))] {
                for k in 0..<5 {
                    let seq = block * 20 + k + 1       // a 15-residue numbering gap
                    rows += "ATOM \(id) C CA . ALA A 1 \(seq) ? "
                          + "\(Float(k) * 3.8 + offset) 0.0 0.0 1.00 20.0 \(seq) A 1\n"
                    id += 1
                }
            }
            return rows
        }
        let s = try MMCIFReader().read(text: """
        data_gap
        _entry.id GAP
        loop_
        _entity.id
        _entity.type
        1 polymer
        loop_
        _atom_site.group_PDB
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_alt_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_entity_id
        _atom_site.label_seq_id
        _atom_site.pdbx_PDB_ins_code
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        _atom_site.occupancy
        _atom_site.B_iso_or_equiv
        _atom_site.auth_seq_id
        _atom_site.auth_asym_id
        _atom_site.pdbx_PDB_model_num
        \(chain())
        """)
        let r = RibbonBuilder.build(s)
        // Two ribbons, not one bridging 40 Å of backbone nobody observed.
        #expect(r.segments.count == 2, "got \(r.segments.count) segments")
        for segment in r.segments {
            for i in (segment.lowerBound + 1)..<segment.upperBound {
                let step = simd_distance(r.samples[i].position,
                                         r.samples[i - 1].position)
                #expect(step < RibbonBuilder.maximumCALeap,
                        "a \(step) Å step inside one segment")
            }
        }
    }

    /// The fusion case, stated positively: 2RH1's observed backbone is one
    /// continuous polymer in the label frame, so it gets one ribbon even though
    /// its author numbering jumps by 770.
    @Test("a fusion construct is one continuous ribbon")
    func fusionIsContinuous() throws {
        let s = try rf("2rh1.cif")
        let r = RibbonBuilder.build(s)
        #expect(r.segments.count == 1, "got \(r.segments.count) segments")
        // Author numbering really does jump, which is what makes this a
        // meaningful case rather than a trivial one.
        let authors = r.samples.compactMap { s.residues[Int($0.residueIndex)].authSeqID }
        #expect(authors.contains { $0 > 1000 })
        #expect(authors.contains { $0 < 300 })
        // And no sample bridges a spatial gap.
        for i in 1..<r.samples.count {
            #expect(simd_distance(r.samples[i].position, r.samples[i - 1].position)
                    < RibbonBuilder.maximumCALeap)
        }
        // A single gapless chain also gives exactly one segment.
        #expect(RibbonBuilder.build(try rf("1ubq.cif")).segments.count == 1)
    }

    @Test("secondary structure reaches the samples")
    func secondaryStructureCarried() throws {
        let s = try rf("1ubq.cif")
        let ss = DSSP.assign(s)
        let r = RibbonBuilder.build(s, secondary: ss)
        let kinds = Set(r.samples.map(\.kind))
        // Ubiquitin has helix, strand and coil, so all three must appear.
        #expect(kinds.contains { $0.isHelix })
        #expect(kinds.contains { $0.isSheet })
        #expect(kinds.contains { $0.isLoop })
        // And each sample's kind matches DSSP's for its residue.
        for sample in r.samples {
            #expect(sample.kind == ss.kind(Int(sample.residueIndex)))
        }
    }

    /// A cartoon distinguishes the three by SHAPE, which is the whole reason it
    /// is the default style.
    @Test("cartoon gives helix, strand and loop different cross-sections")
    func profiles() {
        let helix = RibbonProfile.dimensions(style: .cartoon, kind: .alphaHelix)
        let strand = RibbonProfile.dimensions(style: .cartoon, kind: .betaStrand)
        let loop = RibbonProfile.dimensions(style: .cartoon, kind: .coil)
        // Helix and strand are broad and flat; a loop is a thin tube.
        #expect(helix.halfWidth > loop.halfWidth * 3)
        #expect(strand.halfWidth > loop.halfWidth * 3)
        #expect(helix.halfWidth / helix.halfThickness > 3, "a helix must read as flat")
        #expect(abs(loop.halfWidth - loop.halfThickness) < 0.05, "a loop must be round")
        // A tube is round whatever the secondary structure is — that is the
        // difference between `tube` and `cartoon`.
        let tubeHelix = RibbonProfile.dimensions(style: .tube, kind: .alphaHelix)
        let tubeLoop = RibbonProfile.dimensions(style: .tube, kind: .coil)
        #expect(tubeHelix == tubeLoop)
    }

    /// The arrow is what makes sheet direction readable, which is why
    /// `without arrows` is a decoration rather than the default.
    @Test("a strand's arrowhead widens then tapers to a point")
    func arrowhead() {
        // Along the body, no change. The head is the LAST RESIDUE, so
        // anything a residue or more from the end is body whatever the
        // strand's length is — which is the whole point of counting
        // residues rather than taking a fraction of the run.
        #expect(RibbonProfile.widthScale(kind: .betaStrand, tail: 4) == 1)
        #expect(RibbonProfile.widthScale(kind: .betaStrand, tail: 2) == 1)
        // **AND AT `tail == 1` IT NECKS TO HALF.** PyMOL's
        // `if (a == subN) scale3f(s0, 0.50F, s0)`: the shaft's last ring,
        // the one sample where the head begins. This read `== 1` until
        // 2026-12-15, which is a shaft running straight into the barb —
        // a bulge rather than a shoulder. See `arrowProfile`.
        #expect(RibbonProfile.widthScale(kind: .betaStrand, tail: 1) == 0.5)
        // At the base of the head it is widest.
        let base = RibbonProfile.widthScale(kind: .betaStrand, tail: 0.99)
        #expect(base > 1.4, "\(base)")
        // And it tapers to nothing at the tip.
        let tip = RibbonProfile.widthScale(kind: .betaStrand, tail: 0)
        #expect(tip == 0)
        // Linearly between the two, so no sample sits on a cliff.
        let half = RibbonProfile.widthScale(kind: .betaStrand, tail: 0.5)
        #expect(abs(half - 0.75) < 1e-6, "\(half)")
        // A helix gets no arrow.
        #expect(RibbonProfile.widthScale(kind: .alphaHelix, tail: 0.5) == 1)
        // And `without arrows` suppresses it.
        #expect(RibbonProfile.widthScale(kind: .betaStrand, tail: 0.5,
                                         arrows: false) == 1)
    }

    /// The bug this pins: runFraction was computed along the whole backbone
    /// run rather than along each contiguous secondary-structure run, so only a
    /// strand ending at a chain terminus got an arrowhead and every interior
    /// strand got none. Ubiquitin has five strands, all interior.
    @Test("every strand reaches runFraction 1, not just one at a chain end")
    func perStrandFractions() throws {
        let s = try rf("1ubq.cif")
        let r = RibbonBuilder.build(s)

        // Group samples into contiguous strand stretches.
        var strandRuns: [[Float]] = []
        var current: [Float] = []
        for sample in r.samples {
            if sample.kind == .betaStrand {
                current.append(sample.runFraction)
            } else if !current.isEmpty {
                strandRuns.append(current); current = []
            }
        }
        if !current.isEmpty { strandRuns.append(current) }

        #expect(strandRuns.count >= 5, "found \(strandRuns.count) strand runs")
        // Each one spans the full 0 → 1 range of its own run, so each gets an
        // arrowhead.
        for (k, run) in strandRuns.enumerated() {
            #expect(run.min()! < 0.2, "strand \(k) starts at \(run.min()!)")
            #expect(run.max()! > 0.8, "strand \(k) ends at \(run.max()!)")
        }
        // Helices do too, which is what makes the fraction generally useful.
        let helix = r.samples.filter(\.kind.isHelix).map(\.runFraction)
        #expect(helix.max()! > 0.8)
    }

    /// **THE DEFECT THE TWO TESTS ABOVE COULD NOT SEE**, and the reason this
    /// one measures samples rather than a pure function.
    ///
    /// `widthScale` was driven by `runFraction`, which is assigned once per
    /// control point. Ubiquitin's five strands are five to seven residues
    /// long, so their fractions are 0, 1/6, … 1 and the taper
    /// `1.5 * (1 - (f - 0.85) / 0.15)` was only ever evaluated at `f = 1`,
    /// where it is **zero**. Every strand therefore ran at full width to its
    /// second-to-last residue and then collapsed to a zero-width sliver for a
    /// whole residue — no flare, no taper. `arrowhead()` passed because it
    /// asked the function for 0.86, a value no strand in any structure
    /// produces; `perStrandFractions` passed because `max() > 0.8` is true of
    /// the collapse as well as of an arrow.
    ///
    /// So this asserts the shape of the head over the samples that are
    /// actually drawn: one residue long, strictly tapering, zero at the tip.
    @Test("the arrowhead is one residue long and tapers over every sample of it")
    func arrowTapersOverAResidue() throws {
        let s = try rf("1ubq.cif")
        let r = RibbonBuilder.build(s)

        var runs: [[Float]] = []
        var current: [Float] = []
        for sample in r.samples {
            if sample.kind == .betaStrand {
                current.append(sample.arrowTail)
            } else if !current.isEmpty {
                runs.append(current); current = []
            }
        }
        if !current.isEmpty { runs.append(current) }
        #expect(runs.count >= 5, "found \(runs.count) strand runs")

        let subdivisions = RibbonBuilder.subdivisions
        for (k, run) in runs.enumerated() {
            // The tip is the stretch's last sample, and it is a point.
            #expect(run.last == 0, "strand \(k) ends at tail \(run.last!)")
            #expect(RibbonProfile.widthScale(kind: .betaStrand,
                                             tail: run.last!) == 0)
            // Counting down, one step per sample, so nothing jumps.
            for j in 1..<run.count {
                let step = run[j - 1] - run[j]
                #expect(abs(step - 1 / Float(subdivisions)) < 1e-5,
                        "strand \(k) stepped \(step) at sample \(j)")
            }
            // The head is ONE RESIDUE: `subdivisions` samples inside it, and
            // the widest of them is the 1.5x shoulder rather than the body.
            let inHead = run.filter { $0 < 1 }.count
            #expect(inHead == min(subdivisions, run.count),
                    "strand \(k) has \(inHead) samples in its head")
            let widest = run.map {
                RibbonProfile.widthScale(kind: .betaStrand, tail: $0)
            }.max()!
            #expect(widest > 1.3, "strand \(k) never flares: \(widest)")
        }
    }

    @Test("a structure with no polymer yields no ribbon rather than crashing")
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
        """)
        let r = RibbonBuilder.build(waters)
        #expect(r.isEmpty)
        #expect(r.segments.isEmpty)
    }

    @Test("a two-residue run is skipped rather than drawn as a sliver")
    func tooShort() throws {
        var rows = ""
        for k in 0..<2 {
            rows += "ATOM \(k + 1) C CA . ALA A 1 \(k + 1) ? \(Float(k) * 3.8) 0.0 0.0 1.00 20.0 \(k + 1) A 1\n"
        }
        let s = try MMCIFReader().read(text: """
        data_short
        loop_
        _atom_site.group_PDB
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_alt_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_entity_id
        _atom_site.label_seq_id
        _atom_site.pdbx_PDB_ins_code
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        _atom_site.occupancy
        _atom_site.B_iso_or_equiv
        _atom_site.auth_seq_id
        _atom_site.auth_asym_id
        _atom_site.pdbx_PDB_model_num
        \(rows)
        """)
        #expect(RibbonBuilder.build(s).isEmpty)
    }
}

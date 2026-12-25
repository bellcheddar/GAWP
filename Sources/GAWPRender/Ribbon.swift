// Backbone splines and ribbon frames (`RENDERER.md`, task 2.3, polymer half).
//
// A cartoon is a swept quad along a spline through the Cα atoms. Two things
// decide whether it looks right, and both are easy to get subtly wrong:
//
//  1. The spline must pass THROUGH the Cα positions, not near them. A B-spline
//     approximates its control points and pulls the ribbon off the backbone,
//     which shifts a helix sideways relative to its own sidechains. Catmull–Rom
//     interpolates, so the ribbon lies on the atoms.
//
//  2. The frame must not flip. The ribbon's flat face comes from the peptide
//     plane, and taking it independently per residue lets the normal reverse
//     between neighbours — which shows up as a 180° twist in the middle of a
//     strand, the single most recognisable cartoon artifact. So each frame is
//     propagated from the previous one and sign-corrected.
//
// A chain break is a break. Bridging a disordered loop with a smooth ribbon
// draws backbone that was never observed, which `ANNOTATION.md`'s model-honesty
// layer forbids.

import Foundation
import simd
import GAWPData
import GAWPStyle

public struct RibbonSample: Sendable {
    public var position: SIMD3<Float>
    /// Along the chain.
    public var tangent: SIMD3<Float>
    /// In the ribbon's flat plane, from the peptide geometry.
    public var normal: SIMD3<Float>
    /// Across the ribbon's width.
    public var binormal: SIMD3<Float>
    public var kind: SecondaryStructureKind
    public var residueIndex: Int32
    /// 0 at the start of a secondary-structure run, 1 at its end. The arrow on
    /// a strand needs to know where it is along the run.
    public var runFraction: Float
    /// **HOW MANY RESIDUES ARE LEFT BEFORE THIS STRAND STOPS BEING DRAWN**,
    /// as a continuous number: 0 at the last sample of the stretch, 1 one
    /// residue earlier, `.infinity` where no arrow applies.
    ///
    /// **WHY THIS EXISTS RATHER THAN `runFraction`.** The arrowhead was
    /// scaled from `runFraction`, which is assigned PER CONTROL POINT and so
    /// is piecewise constant across a residue's `subdivisions` samples. The
    /// taper `1.5 * (f - 0.85) / 0.15` was therefore sampled at the few
    /// values `k / span` a run happens to produce. For a six-residue strand
    /// those are 0, 1/6 … 1 — and the ONLY one inside the head is `f = 1`,
    /// where the scale is exactly **zero**. So a strand kept its full width
    /// to its second-to-last residue and then collapsed to a zero-width
    /// sliver for a whole residue: no flare, no taper, a hard cliff and a
    /// degenerate ribbon. The 1.5x base only ever appeared when a residue
    /// landed exactly on 0.85, which needs a run of 20, 40 … residues.
    /// Marc, 2026-12-07: *"weird-looking artifacts for beta strands where
    /// the sheet is a thin line edge on"* — that sliver, seen edge-on.
    ///
    /// Counting residues BACKWARDS from the end of the drawn stretch makes
    /// the head one residue long whatever the strand's length, which is what
    /// `ExtrudeCGOSurfaceStrand` does with its `sampling` samples, and it is
    /// continuous between samples because it is interpolated rather than
    /// looked up per residue.
    public var arrowTail: Float = .infinity
    /// True when this sample's strand is followed by something else — a
    /// loop, a turn, another strand. False when the strand ends the chain.
    ///
    /// An arrow that runs into a loop finishes AT the loop's cross-section
    /// so it leads straight into the tube; one that ends the chain still
    /// comes to a point, because there is nothing for it to lead into.
    public var arrowIntoLoop: Bool = false
    /// Whether this sample traces a nucleic-acid backbone.
    ///
    /// DSSP calls every nucleotide coil, so without this the duplex was drawn
    /// with `cartoon_loop_radius` — PyMOL's 0.2 Å thread, meant for the
    /// connecting loops of a protein. PyMOL draws a nucleic backbone with
    /// `cartoon_tube_radius`, 0.5, and the difference is most of why the
    /// strands read as wire rather than backbone.
    public var isNucleic: Bool = false
}

/// One base of a nucleic acid, drawn the way PyMOL draws one.
///
/// **A nucleic-acid cartoon was a bare backbone trace.** Both strands of 1BNA
/// came out as two smooth ribbons with nothing between them, which is not what
/// a reader of a duplex figure is looking at: the bases are *the* visible
/// feature — the ladder is how you see that it is a duplex at all, where the
/// base pairs stack, and which way the grooves run.
///
/// **The first attempt drew a rectangular slab fitted to the ring's bounding
/// extents, and Marc's verdict was "terrible".** He was right, and the reason
/// is worth keeping: a bounding box is not the shape of a base. A purine is a
/// nine-sided outline with a notch where its two rings fuse, and squaring that
/// off into a card throws away the one cue that says *base* rather than
/// *playing card floating near a wire*. PyMOL's `cartoon_ring_mode 3` fills
/// the ring itself, and so does this now: `ring` holds the ring's own atoms,
/// in order around the perimeter, and the mesh extrudes exactly that polygon.
///
/// Every number here is measured off the residue's own atoms, so a
/// propeller-twisted or syn base is drawn twisted, not idealised straight.
///
/// **Internal on purpose, and the reachability guard is why that was
/// decided rather than defaulted.** It was `public` first, and
/// `ReachabilityTests` failed with `["GAWPRender.RibbonRung"]`: a public type
/// no other module mentions is either dead or a feature nothing can reach.
/// Here it is neither — both consumers, `RibbonMesh` and `VectorExport`, live
/// in this module, and a caller outside it draws a cartoon by handing the
/// geometry to one of them. The fix was to stop advertising it, not to add it
/// to the exemption list.
/// One filled ring: the polygon and the plane it lies in.
///
/// A nucleotide has TWO of these, and that is the half of PyMOL's drawing I
/// had left out. `cartoon_ring_finder` defaults to 1, whose condition in
/// `RepCartoon.cpp` is a ring containing an atom named `C4` **or `C4'`** — so
/// PyMOL fills the ribose as well as the base, and ChimeraX's `nucleotides
/// fill` says the same in words: "filled rings (base and ribose)".
///
/// Two of the three packages therefore fill the sugar, and it is not a
/// flourish: the sugar ring is the piece that physically bridges the backbone
/// and the base. Without it a reader sees a tube, a gap, and a plate.
struct RingPlate: Sendable {
    /// The ring's own atoms, walked around the perimeter.
    var ring: [SIMD3<Float>]
    var centre: SIMD3<Float>
    /// Normal of the ring's best-fit plane.
    var planeNormal: SIMD3<Float>

    /// Distance from the centroid to the furthest ring atom.
    var radius: Float {
        ring.reduce(Float(0)) { max($0, simd_length($1 - centre)) }
    }

    /// The four corners of the smallest rectangle in the ring's own plane
    /// that contains it — ChimeraX's `nucleotides slab shape box`, and Mol*'s
    /// nucleotide block.
    ///
    /// **This is the shape Marc called "terrible", and it is here on purpose.**
    /// It was terrible as the ONLY way to draw a base, because squaring off a
    /// purine's notch throws away the one cue that says *base*. It is not
    /// terrible as a named option that two of the three packages ship and
    /// some figures want — a block reads cleanly at thumbnail size where a
    /// nine-sided outline turns to mush. The default is `filled`; this is
    /// what `with base blocks` asks for.
    ///
    /// The axes are the ring's own principal directions in plane, not the
    /// world axes, so the rectangle lies along the base rather than across
    /// it. The first attempt used a WORLD-axis bounding box, which is why it
    /// was not even square to the thing it enclosed.
    func blockOutline() -> [SIMD3<Float>] {
        guard ring.count >= 3 else { return ring }
        // An in-plane frame. The seed is the longest spoke from the centroid,
        // which for both a purine and a pyrimidine runs along the base.
        var long = SIMD3<Float>.zero
        var best: Float = -1
        for q in ring {
            let d = q - centre
            let l = simd_length(d - planeNormal * simd_dot(d, planeNormal))
            if l > best { best = l; long = d }
        }
        var u = long - planeNormal * simd_dot(long, planeNormal)
        guard simd_length(u) > 1e-6 else { return ring }
        u = simd_normalize(u)
        let v = simd_cross(planeNormal, u)
        var uMin = Float.greatestFiniteMagnitude, uMax = -uMin
        var vMin = Float.greatestFiniteMagnitude, vMax = -vMin
        for q in ring {
            let d = q - centre
            let a = simd_dot(d, u), b = simd_dot(d, v)
            uMin = min(uMin, a); uMax = max(uMax, a)
            vMin = min(vMin, b); vMax = max(vMax, b)
        }
        return [centre + u * uMin + v * vMin,
                centre + u * uMax + v * vMin,
                centre + u * uMax + v * vMax,
                centre + u * uMin + v * vMax]
    }
}

struct RibbonRung: Sendable {
    /// This nucleotide's own phosphorus, PyMOL's `phos5_at`.
    var phosphate5: SIMD3<Float>?
    /// The phosphorus on the 3' side — the next residue's P, or this
    /// residue's O3' where the phosphate is not modelled, which is the
    /// substitution `RepCartoon.cpp` makes itself:
    /// `if((o3_at >= 0) && (phos3_at < 0)) phos3_at = o3_at;`
    var phosphate3: SIMD3<Float>?
    /// C3'. PyMOL's `v_outer` falls back to the sugar atom when a phosphate
    /// is missing, which is what a terminal residue needs.
    var sugarAtom: SIMD3<Float>
    /// Where the rung leaves the backbone: C1', the sugar atom the base is
    /// bonded to.
    var anchor: SIMD3<Float>
    /// The glycosidic nitrogen, N9 on a purine and N1 on a pyrimidine.
    var glycosidic: SIMD3<Float>
    /// The base ring.
    var base: RingPlate
    /// The ribose, when enough of it is modelled to fit a plane to.
    var sugar: RingPlate?
    /// The residue this base is paired with, when it is paired.
    ///
    /// **This is what makes `with a base ladder` ChimeraX's ladder rather
    /// than its `stubs`.** ChimeraX draws a rung BETWEEN hydrogen-bonded
    /// residues and a half-rung for a residue that has no partner; PyMOL
    /// draws one stub per nucleotide and never spans a pair. GAWP drew
    /// stubs, so a duplex asked for a ladder came out as two rows of rungs
    /// pointing at each other across a gap — the same complaint Marc made
    /// about the bases, one rung further along.
    var partner: Int32?
    var residueIndex: Int32

    var ring: [SIMD3<Float>] { base.ring }
    var centre: SIMD3<Float> { base.centre }
    var planeNormal: SIMD3<Float> { base.planeNormal }
    var radius: Float { base.radius }

    /// PyMOL's `v_outer`: where the rung MEETS THE BACKBONE.
    ///
    /// **This one line is the defect Marc reported.** GAWP drew the rung from
    /// C1' to the glycosidic nitrogen — a real bond, and the right length,
    /// but C1' is a sugar atom roughly 4 Å off the phosphate path the tube is
    /// splined through. So the whole assembly floated beside the strand with
    /// nothing joining the two, and the bases read as detached.
    ///
    /// PyMOL does not start there. `RepCartoon.cpp`, verbatim:
    ///
    ///     if(ring_mode) { scale3f(p5, 0.333333F, outer);
    ///                     scale3f(p3, 0.666667F, tmp); }
    ///     else          { scale3f(p3, 0.5F, outer);
    ///                     scale3f(p5, 0.5F, tmp); }
    ///     add3f(tmp, outer, outer); v_outer = outer;
    ///     subtract3f(bas, v_outer, axis);
    ///
    /// — a point ON THE PHOSPHATE-TO-PHOSPHATE LINE, which is the line the
    /// backbone tube follows. The C1'→base stick PyMOL also draws is a
    /// SECOND cylinder, drawn only when a ring is filled; GAWP had been
    /// drawing the second one and not the first.
    ///
    /// The weighting differs by mode because PyMOL's rung has to clear a
    /// filled ring, and the bias moves it along the strand to do so.
    func backbonePoint(filled: Bool) -> SIMD3<Float> {
        guard let p5 = phosphate5, let p3 = phosphate3 else {
            // A terminal nucleotide with no phosphate on one side. PyMOL
            // falls back to the sugar atom here, and so does this — the
            // attachment pass below then puts it on the drawn path.
            return sugarAtom
        }
        return filled ? p5 * 0.333333 + p3 * 0.666667
                      : (p5 + p3) * 0.5
    }
}

public struct RibbonGeometry: Sendable {
    public let samples: [RibbonSample]
    /// One range per continuous stretch of backbone. Ranges never span a chain
    /// break, so the renderer draws separate ribbons rather than one that
    /// invents connectivity.
    public let segments: [Range<Int>]

    /// The base ladder. Empty for a protein, which has no bases.
    let rungs: [RibbonRung]

    public init(samples: [RibbonSample], segments: [Range<Int>]) {
        self.init(samples: samples, segments: segments, rungs: [])
    }

    init(samples: [RibbonSample], segments: [Range<Int>],
         rungs: [RibbonRung]) {
        self.samples = samples
        self.segments = segments
        self.rungs = rungs
    }

    public var isEmpty: Bool { samples.isEmpty }

    /// How many nucleotide bases the ladder holds.
    ///
    /// `rungs` itself stays internal — a public type no other module mentions
    /// is either dead or unreachable, and `ReachabilityTests` says so — but
    /// the COUNT is something a caller outside this module legitimately
    /// reports: the CLI uses it to answer "there is no nucleic acid here" for
    /// a base option asked on a protein, rather than filing it under "not
    /// applied in v1".
    public var baseCount: Int { rungs.count }

    /// The point on the DRAWN backbone closest to `p`.
    ///
    /// **Matching PyMOL's start point is necessary and not sufficient.** Its
    /// point lies on the straight chord between two phosphates while the tube
    /// follows a spline through them, so a curved strand leaves a sliver of
    /// daylight between the rung and the tube it is supposed to come out of.
    /// PyMOL can afford that: at `cartoon_tube_radius` 0.5 the chord is
    /// inside the tube for all but the sharpest turns. Relying on "all but"
    /// is how the first version of this looked fine on the fixture and wrong
    /// on a bent duplex.
    ///
    /// So the point is projected onto the sampled path — the tube's own axis,
    /// the exact curve the mesh extrudes — and the rung starts there. The gap
    /// is then not small but ZERO, by construction, and `NucleicLadderTests`
    /// measures it rather than trusting it.
    ///
    /// Samples of the SAME residue and its neighbours are preferred, so that
    /// a rung can never attach to the other strand of a duplex across a
    /// groove. Falling back to every sample matters for a nucleotide whose
    /// own residues were filtered out of the trace.
    func onBackbone(_ p: SIMD3<Float>, residue: Int32) -> SIMD3<Float> {
        guard !samples.isEmpty else { return p }
        var candidates = samples.indices.filter {
            abs(samples[$0].residueIndex - residue) <= 1
        }
        if candidates.isEmpty { candidates = Array(samples.indices) }
        var bestIndex = candidates[0]
        var bestDistance = Float.greatestFiniteMagnitude
        for j in candidates {
            let d = simd_distance_squared(samples[j].position, p)
            if d < bestDistance { bestDistance = d; bestIndex = j }
        }
        // Then slide along the two adjoining segments, which turns a nearest
        // SAMPLE into a nearest POINT — the samples are ~0.8 Å apart, so
        // stopping at the vertex would leave a visible step in the rung's
        // origin as the base rotates.
        var best = samples[bestIndex].position
        var bestD = simd_distance(best, p)
        guard let run = segments.first(where: { $0.contains(bestIndex) })
        else { return best }
        for other in [bestIndex - 1, bestIndex + 1] where run.contains(other) {
            let a = samples[bestIndex].position, b = samples[other].position
            let ab = b - a
            let len2 = simd_length_squared(ab)
            guard len2 > 1e-12 else { continue }
            let t = max(0, min(1, simd_dot(p - a, ab) / len2))
            let q = a + ab * t
            let d = simd_distance(q, p)
            if d < bestD { bestD = d; best = q }
        }
        return best
    }

    /// Where a rung starts, on the drawn strand, for the chosen base option.
    func attachment(_ rung: RibbonRung, bases: BaseStyle) -> SIMD3<Float> {
        onBackbone(rung.backbonePoint(filled: bases.fillsRings),
                   residue: rung.residueIndex)
    }

    /// Every rung by the residue it belongs to, built once by a caller that
    /// is about to ask `rungEnd` for all of them.
    func rungsByResidue() -> [Int32: RibbonRung] {
        Dictionary(rungs.map { ($0.residueIndex, $0) },
                   uniquingKeysWith: { a, _ in a })
    }

    /// Where a rung's cylinder ENDS.
    ///
    /// **One definition, because there are two renderers.** The mesh and the
    /// PDF exporter each draw this cylinder, and the exporter has already
    /// been caught once taking a default the screen did not — printing every
    /// polymer as a cartoon. A ladder that spanned a pair on screen and
    /// stopped at a nitrogen on paper would be that bug a third time, in the
    /// format a journal actually receives.
    ///
    /// A paired base in `ladder` mode meets its partner halfway, so the two
    /// halves form one rod and each half carries its own residue's colour.
    /// Everything else ends at its own glycosidic nitrogen.
    func rungEnd(_ rung: RibbonRung, bases: BaseStyle,
                 _ byResidue: [Int32: RibbonRung]) -> SIMD3<Float> {
        if bases == .ladder, let other = rung.partner,
           let far = byResidue[other] {
            return (attachment(rung, bases: bases)
                    + attachment(far, bases: bases)) * 0.5
        }
        // **A FILLED RING'S RUNG STOPS AT THE SUGAR — 2026-12-25.**
        //
        // Marc, looking at 1BNA: *"the sugar is not connected to the
        // backbone and the rod still goes through the sugar with multiple
        // connectivity"*, and then plainly: *"there should not be a rod
        // going through the sugar"*.
        //
        // Ending here at `glycosidic` sent ONE rod from the backbone past
        // the ribose to the base, so the filled ribose was impaled rather
        // than bonded: a pentagon floating on a rod that entered one side
        // and came out the other, with nothing joining it to the tube.
        //
        // **`RepCartoon.cpp` ends this rod at the sugar, and the two lines
        // that say so are easy to read past:**
        //
        //     int save_at = sugar_at;          // C3' (NUCLEIC_NORMAL2)
        //     sugar_at = c1_at;
        //       … cylinder C1' -> base_at …    // the glycosidic bond
        //     base_at = save_at;               // <- BOTH become C3'
        //     sugar_at = save_at;
        //     … cylinder v_outer -> coordPtr(bas) …
        //
        // `bas` is `base_at`, which those two assignments have just made
        // the SUGAR's C3'. So with a filled ring PyMOL draws two SHORT
        // bonds — backbone chord to C3', and C1' to N1/N9 — and neither
        // crosses the ribose. Without `ring_mode` the reassignment does
        // not happen and the rod runs to the base, which is the ordinary
        // ladder rung and is what `.blocks` and `.ladder` still want.
        //
        // `sugarAtom` is already C3': it was read for `v_outer`'s own
        // fallback, which is why the atom this needs was in hand and the
        // defect survived four rounds of looking at the bases.
        if bases == .filled { return rung.sugarAtom }
        return rung.glycosidic
    }
}

public enum RibbonBuilder {

    /// Subdivisions between consecutive Cα atoms. Eight is enough that a helix
    /// reads as smooth at figure resolution and cheap enough that a 2M-atom
    /// assembly's ribbons are not the bottleneck.
    public static let subdivisions = 8

    /// How hard to pull a guide point toward its neighbours' midpoint, before
    /// the spline runs.
    ///
    /// The file's opening comment argues the spline must pass THROUGH the Cα
    /// positions, and for a `trace` that is right — a trace is a claim about
    /// where the backbone is. **For a cartoon it is wrong.**
    ///
    /// A β-strand's Cα alternate about 1 Å either side of the strand axis —
    /// the pleat — so a curve through them WAVES, which a close-up of 1UBQ
    /// showed plainly. An α-helix's Cα spiral at ~2.3 Å radius, so a curve
    /// through them corkscrews rather than reading as a ribbon wound round an
    /// axis. Every other viewer smooths first: PyMOL ships
    /// `cartoon_flat_sheets` ON by default.
    ///
    /// A LOOP GETS NOTHING, because a loop's path is real information and
    /// moving it would put the ribbon where the backbone is not.
    static func smoothing(_ kind: SecondaryStructureKind) -> Float {
        switch kind {
        case .betaStrand, .isolatedBridge: 0.55
        // NONE FOR A HELIX. Smoothing a 3.6-residue spiral pulls it toward
        // its own axis: measured at 0.4 the ribbon collapsed into a thin
        // twisted strip. PyMOL's `cartoon_round_helices` regularises the path
        // it has already built; it is not a pass over raw Cα.
        case .alphaHelix, .helix310, .piHelix: 0
        default: 0
        }
    }

    static let smoothingPasses = 3

    /// The largest Cα–Cα separation still treated as connected. Consecutive
    /// residues sit 3.8 Å apart; beyond 5 Å the chain is broken, whatever the
    /// numbering says, and the ribbon must stop.
    public static let maximumCALeap: Float = 5.0

    /// The same test for a nucleic-acid backbone.
    ///
    /// **Consecutive phosphorus atoms in B-DNA are about 7 Å apart**, against
    /// 3.8 Å for Cα–Cα. Judged by the peptide threshold every nucleotide step
    /// looked like a chain break, every run came out one residue long, the
    /// `count >= 3` filter dropped them all, and `as cartoon` on DNA produced
    /// an empty mesh — which fell back to spheres without a word.
    ///
    /// A geometric constant that is right for one polymer and silently wrong
    /// for another is the kind of thing only a second polymer in the fixture
    /// set can expose.
    public static let maximumPLeap: Float = 9.0

    /// The ring perimeter of a purine: the outer edge of the fused bicycle,
    /// not either ring on its own.
    ///
    /// **The order turns out NOT to matter, and I had written that it did.**
    /// The comment here claimed the summed cross product would cancel to
    /// nothing if the atoms were taken out of order. Scrambling this list and
    /// running the suite says otherwise: every guard still passed. For points
    /// that are already coplanar — which a base's ring atoms are — every cross
    /// product lies along the true normal whatever order they are visited in,
    /// so only the sign and the magnitude move, never the direction.
    ///
    /// What the fit IS sensitive to is being given the wrong atoms. Adding
    /// C1' and O4' to the pyrimidine list, so the plane is fitted to the sugar
    /// as well as the base, tilts it enough to fail the helix-axis check and
    /// three others. That is the defect worth guarding, and the one the list
    /// being a ring rather than a set does nothing to prevent.
    static let purinePerimeter = ["N9", "C8", "N7", "C5", "C6",
                                  "N1", "C2", "N3", "C4"]

    static let pyrimidinePerimeter = ["N1", "C2", "N3", "C4", "C5", "C6"]

    /// The ribose perimeter — the furanose, five atoms.
    ///
    /// PyMOL's default `cartoon_ring_finder` of 1 fills any ring containing
    /// `C4` or `C4'`, which is the base ring and this one; ChimeraX's `fill`
    /// is documented as "base and ribose". Filling it is most of what makes
    /// the base look attached, because this ring is the physical bridge: C3'
    /// and C4' sit on the backbone path, C1' carries the glycosidic bond.
    static let sugarPerimeter = ["C1'", "C2'", "C3'", "C4'", "O4'"]

    /// Radius of the stick joining the sugar to the base, when no ring is
    /// filled. PyMOL's `cartoon_ladder_radius` is 0.25 — and with a filled
    /// ring PyMOL overrides its own setting, which `BaseStyle.rungRadius`
    /// records.
    static let rungHalfWidth: Float = 0.25

    /// Fits the rings of each nucleotide and finds its backbone attachment.
    ///
    /// Returns an empty array for a protein, so a caller never has to ask
    /// which polymer it is holding.
    static func ladder(_ s: Structure,
                       residues onlyResidues: Set<Int>? = nil)
        -> [RibbonRung] {
        // The 3'-side phosphate belongs to the NEXT residue, so the whole
        // chain's phosphates are needed before any one rung can be built.
        var phosphorus: [Int: SIMD3<Float>] = [:]
        for (i, r) in s.residues.enumerated() where r.isObserved {
            for a in r.atoms where s.atomName(a) == "P" {
                guard s.atoms.altLoc[a] == 0
                        || s.atoms.altLoc[a] == UInt8(ascii: "A") else { continue }
                phosphorus[i] = SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            }
        }

        /// Fits a plane to a named ring and returns it, or nil if too little
        /// of it is modelled.
        func plate(_ names: [String], _ byName: [String: Int])
            -> RingPlate? {
            var ring: [SIMD3<Float>] = []
            for name in names {
                guard let a = byName[name] else { continue }
                ring.append(SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a]))
            }
            // Five atoms is the smallest ring worth fitting a plane to; fewer
            // means the ring is partly unmodelled, and a slab across a hole
            // would draw atoms that are not there. A furanose has exactly
            // five, so a sugar missing one atom is not filled at all.
            guard ring.count >= 5 else { return nil }
            let centre = ring.reduce(SIMD3<Float>.zero, +) / Float(ring.count)
            var normal = SIMD3<Float>.zero
            for k in ring.indices {
                let a = ring[k] - centre
                let b = ring[(k + 1) % ring.count] - centre
                normal += simd_cross(a, b)
            }
            guard simd_length(normal) > 1e-6 else { return nil }
            return RingPlate(ring: ring, centre: centre,
                             planeNormal: simd_normalize(normal))
        }

        var out: [RibbonRung] = []
        for (i, r) in s.residues.enumerated() {
            guard r.isObserved else { continue }
            if let onlyResidues, !onlyResidues.contains(i) { continue }
            var byName: [String: Int] = [:]
            var hasCA = false
            for a in r.atoms {
                guard s.atoms.altLoc[a] == 0
                        || s.atoms.altLoc[a] == UInt8(ascii: "A") else { continue }
                let name = s.atomName(a)
                if name == "CA" { hasCA = true }
                byName[name.replacingOccurrences(of: "*", with: "'")] = a
            }
            // A residue with a Cα is an amino acid, whatever else it carries.
            guard !hasCA, let c1 = byName["C1'"] else { continue }
            let perimeter = byName["N9"] != nil
                ? purinePerimeter : pyrimidinePerimeter
            guard let base = plate(perimeter, byName) else { continue }

            func position(_ name: String) -> SIMD3<Float>? {
                guard let a = byName[name] else { return nil }
                return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            }
            let anchor = SIMD3(s.atoms.x[c1], s.atoms.y[c1], s.atoms.z[c1])
            // The glycosidic nitrogen: the atom C1' is actually bonded to.
            // Without it the stick would be drawn to the ring's centroid,
            // which is not a bond and crosses the plate it is joining.
            let glyName = byName["N9"] != nil ? "N9" : "N1"
            guard let glycosidic = position(glyName) else { continue }

            // The next residue's phosphate, and only when it really is the
            // next residue: same chain, next number. Reaching across a chain
            // break would aim the rung at a different strand.
            var p3: SIMD3<Float>? = nil
            if i + 1 < s.residues.count {
                let n = s.residues[i + 1]
                let here = r.labelSeqID ?? r.authSeqID ?? 0
                let there = n.labelSeqID ?? n.authSeqID ?? 0
                if n.chainIndex == r.chainIndex, there == here + 1 {
                    p3 = phosphorus[i + 1]
                }
            }
            // `if((o3_at >= 0) && (phos3_at < 0)) phos3_at = o3_at;`
            if p3 == nil { p3 = position("O3'") }

            out.append(RibbonRung(
                phosphate5: phosphorus[i],
                phosphate3: p3,
                sugarAtom: position("C3'") ?? anchor,
                anchor: anchor,
                glycosidic: glycosidic,
                base: base,
                sugar: plate(sugarPerimeter, byName),
                partner: nil,
                residueIndex: Int32(i)))
        }
        pair(&out, in: s)
        return out
    }

    /// Finds each base's Watson–Crick partner.
    ///
    /// **The rule is the one the measurement guard established, not a
    /// geometric guess.** `Measure.hydrogenBonds` over the bases' own polar
    /// atoms gives 42 bonds on 1BNA; 32 of them are Watson–Crick across
    /// exactly 12 pairs, and the three leftovers each join residues that are
    /// ADJACENT IN SEQUENCE — guanine's 2-amino reaching the next
    /// pyrimidine's O2 across the minor groove of a CpG step. So a pair is
    /// **two or more bonds between two bases that are not neighbours**, and
    /// both halves of that are load-bearing: one bond alone is a groove
    /// contact, and a neighbour is a neighbour however many bonds it makes.
    ///
    /// Only the base ring atoms are offered to the measurement, so the
    /// phosphate backbone — the strongest acceptor in a nucleic acid, and
    /// one that binds waters and proteins all over the place — cannot pair
    /// two bases that are not pairing.
    static func pair(_ rungs: inout [RibbonRung], in s: Structure) {
        guard rungs.count > 1 else { return }
        var baseAtoms: [Int] = []
        var residueOf: [Int: Int32] = [:]
        let names: Set<String> = ["N1", "N2", "N3", "N4", "N6", "N7",
                                  "O2", "O4", "O6"]
        for rung in rungs {
            let r = s.residues[Int(rung.residueIndex)]
            for a in r.atoms where names.contains(s.atomName(a)) {
                baseAtoms.append(a)
                residueOf[a] = rung.residueIndex
            }
        }
        guard baseAtoms.count > 1 else { return }
        let sel = Selection(universe: s.atomCount, atoms: baseAtoms)
        let bonds = Measure.hydrogenBonds(s, between: sel, and: sel)
        var counts: [Int64: Int] = [:]
        /// Adjacent IN THE SAME CHAIN.
        ///
        /// **Residue indices are global, so the last base of one strand and
        /// the first of the next are one apart.** A bare `abs(a - b) > 1`
        /// therefore threw away a real Watson–Crick pair: on 1BNA, residues
        /// 11 and 12 are the 3' end of chain A and the 5' end of chain B,
        /// they pair with each other, and 22 of 24 bases came out paired.
        /// The rule the measurement established is about SEQUENCE
        /// neighbours — a guanine reaching the next pyrimidine along its own
        /// strand — and a chain boundary is not that.
        func neighbours(_ a: Int32, _ b: Int32) -> Bool {
            abs(a - b) <= 1
                && s.residues[Int(a)].chainIndex == s.residues[Int(b)].chainIndex
        }
        for b in bonds.pairs {
            guard let ra = residueOf[b.a], let rb = residueOf[b.b],
                  ra != rb, !neighbours(ra, rb) else { continue }
            let key = Int64(min(ra, rb)) << 32 | Int64(max(ra, rb))
            counts[key, default: 0] += 1
        }
        // The best partner wins, so a base near two others pairs with the one
        // it actually pairs with rather than the first one found.
        var best: [Int32: (partner: Int32, bonds: Int)] = [:]
        for (key, n) in counts where n >= 2 {
            let a = Int32(key >> 32), b = Int32(key & 0xFFFF_FFFF)
            if best[a] == nil || best[a]!.bonds < n { best[a] = (b, n) }
            if best[b] == nil || best[b]!.bonds < n { best[b] = (a, n) }
        }
        for i in rungs.indices {
            rungs[i].partner = best[rungs[i].residueIndex]?.partner
        }
    }

    public static func build(_ s: Structure,
                             secondary: SecondaryStructure? = nil,
                             /// Trace only these residues.
                             ///
                             /// The ribbon was built from the STRUCTURE and
                             /// ignored visibility entirely — `visible` only
                             /// ever controlled atom impostors. So hiding
                             /// part of a chain left its cartoon drawn, and a
                             /// transparent cartoon could not be rendered as
                             /// its own layer because both layers came out
                             /// identical: 0 pixels differed.
                             ///
                             /// Nil traces everything, which is what every
                             /// existing caller wants.
                             residues onlyResidues: Set<Int>? = nil)
        -> RibbonGeometry {
        let ss = secondary ?? DSSP.assign(s)

        // Control points: one Cα per observed amino-acid residue, grouped into
        // runs that are both sequence-consecutive and spatially connected.
        var runs: [[Control]] = []
        var current: [Control] = []
        var previous: (residue: Int, chain: Int, seq: Int)? = nil

        for (i, r) in s.residues.enumerated() {
            guard r.isObserved, Aligner.oneLetter(r.compID) != nil else { continue }
            if let onlyResidues, !onlyResidues.contains(i) { continue }
            var ca: Int? = nil, c: Int? = nil, o: Int? = nil
            // NUCLEIC ACID BACKBONE, traced through P and C4'.
            //
            // The scan looked only for CA/C/O, so a DNA or RNA residue
            // produced no control point and `as cartoon` on a nucleic acid
            // fell silently back to spheres. Phosphorus is the backbone atom
            // a reader follows in a duplex, exactly as Cα is in a chain, and
            // C4' stands in when a terminal residue has no phosphate.
            var p: Int? = nil, c4: Int? = nil, c1: Int? = nil
            for a in r.atoms {
                guard s.atoms.altLoc[a] == 0
                        || s.atoms.altLoc[a] == UInt8(ascii: "A") else { continue }
                switch s.atomName(a) {
                case "CA": ca = a
                case "C": c = a
                case "O": o = a
                case "P": p = a
                case "C4'", "C4*": c4 = a
                case "C1'", "C1*": c1 = a
                default: break
                }
            }
            // A nucleotide traces its backbone; the glycosidic direction to
            // C1' orients the ribbon the way the carbonyl does for a peptide,
            // so the flat face points at the bases rather than spinning.
            var isNucleic = false
            if ca == nil, let backbone = p ?? c4 {
                ca = backbone
                c = c1 ?? c4
                o = nil
                isNucleic = true
            }
            guard let caIdx = ca else { continue }
            let caPos = SIMD3(s.atoms.x[caIdx], s.atoms.y[caIdx], s.atoms.z[caIdx])

            let seq = r.labelSeqID ?? r.authSeqID ?? 0
            var broken = false
            if let p = previous {
                // A break is any of: new chain, a sequence gap, or a Cα leap.
                if p.chain != r.chainIndex || seq != p.seq + 1 { broken = true }
                else if let last = current.last,
                        simd_distance(last.ca, caPos)
                            > (isNucleic ? maximumPLeap : maximumCALeap) {
                    broken = true
                }
            }
            if broken, current.count > 0 {
                runs.append(current)
                current = []
            }

            var carbonyl: SIMD3<Float>? = nil
            if let cIdx = c, let oIdx = o {
                let cp = SIMD3(s.atoms.x[cIdx], s.atoms.y[cIdx], s.atoms.z[cIdx])
                let op = SIMD3(s.atoms.x[oIdx], s.atoms.y[oIdx], s.atoms.z[oIdx])
                let d = op - cp
                if simd_length(d) > 1e-5 { carbonyl = simd_normalize(d) }
            }
            current.append(Control(ca: caPos, carbonyl: carbonyl,
                                   kind: ss.kind(i), residue: Int32(i),
                                   isNucleic: isNucleic))
            previous = (i, r.chainIndex, seq)
        }
        if !current.isEmpty { runs.append(current) }

        // Smooth the guide path before splining. The ENDS of each run never
        // move, so a ribbon still starts and finishes on its true first and
        // last Cα, and this never crosses a chain break because it runs
        // within a single `run`.
        for r in runs.indices where runs[r].count >= 3 {
            for _ in 0..<Self.smoothingPasses {
                var next = runs[r]
                for i in 1..<(runs[r].count - 1) {
                    let lambda = Self.smoothing(runs[r][i].kind)
                    guard lambda > 0 else { continue }
                    let mid = (runs[r][i - 1].ca + runs[r][i + 1].ca) * 0.5
                    next[i].ca = runs[r][i].ca
                        + (mid - runs[r][i].ca) * lambda
                }
                runs[r] = next
            }
            Self.flattenSheets(&runs[r])
        }

        var samples: [RibbonSample] = []
        var segments: [Range<Int>] = []

        for run in runs {
            // Two control points cannot define a curve, and a lone residue has
            // no ribbon. Both are skipped rather than drawn as a degenerate
            // sliver.
            guard run.count >= 3 else { continue }
            let start = samples.count

            // Fraction along each contiguous SECONDARY-STRUCTURE run, not along
            // the backbone run. The arrowhead belongs at the end of every
            // strand; computing this over the whole chain gave an arrow only to
            // a strand that happened to end at the chain terminus, and none to
            // any interior strand.
            var fractions = [Float](repeating: 0, count: run.count)
            var i = 0
            while i < run.count {
                var j = i
                while j + 1 < run.count && run[j + 1].kind == run[i].kind { j += 1 }
                let span = max(j - i, 1)
                for k in i...j { fractions[k] = Float(k - i) / Float(span) }
                i = j + 1
            }
            var carriedNormal: SIMD3<Float>? = nil
            var carriedTangent: SIMD3<Float>? = nil

            // Catmull–Rom needs a point either side, so the ends are duplicated
            // rather than extrapolated — extrapolation overshoots and makes the
            // ribbon flick outward at a terminus.
            func control(_ k: Int) -> Control {
                run[min(max(k, 0), run.count - 1)]
            }

            /// Where a helix ribbon's face points at control point `k`.
            ///
            /// From the local helix axis outward through the Cα: the residue
            /// minus the midpoint of its neighbours. Positions only — the
            /// whole point is that this is continuous where curvature is not.
            ///
            /// **PYMOL'S OWN FORMULA IS WORSE HERE, AND I MEASURED IT.**
            /// `RepCartoonComputeRoundHelices` estimates a point on the axis
            /// from four consecutive Cα — `0.2130*(v1+v4) + 0.2870*(v2+v3)`,
            /// the combination whose radial parts cancel over 300° of turn —
            /// and takes the face as `cross(axis direction, tangent)`. Four
            /// points average a residue of noise where three see it, so I
            /// ported it expecting steadier helices. Residual roll per
            /// sample, bisector against the port:
            ///
            ///     2RH1  sd 0.86° max 10.69°  |  sd 4.17° max 64.43°
            ///     1N8Z  sd 2.10° max 18.24°  |  sd 6.66° max 62.28°
            ///     1UBQ  sd 1.25° max  7.18°  |  sd 9.05° max 65.03°
            ///
            /// Five times the spread and a step that reverses. The reason is
            /// in the cross product: along a helix the AXIS and the CHAIN
            /// TANGENT are separated only by the pitch angle, so their cross
            /// product is short and its direction is mostly the noise in
            /// whichever estimate is rougher. PyMOL gets away with it because
            /// it computes one window per helix and back-fills the four Cα
            /// behind it from that single axis step; computing it per control
            /// point, as this builder must, feeds the estimate's own jitter
            /// straight into the face.
            ///
            /// So the bisector stays. Not because PyMOL is wrong — because
            /// the formula does not survive being lifted out of the loop it
            /// was written for, and the numbers above say so.
            ///
            /// Nil at a run's ends, where there is no pair of neighbours to
            /// bisect and inventing one would tilt the first and last turn.
            func outward(_ k: Int) -> SIMD3<Float>? {
                guard k >= 1, k + 1 < run.count else { return nil }
                let mid = (run[k - 1].ca + run[k + 1].ca) / 2
                let v = run[k].ca - mid
                return simd_length(v) > 1e-4 ? simd_normalize(v) : nil
            }

            for i in 0..<(run.count - 1) {
                let p0 = control(i - 1).ca, p1 = control(i).ca
                let p2 = control(i + 1).ca, p3 = control(i + 2).ca
                for step in 0..<subdivisions {
                    let t = Float(step) / Float(subdivisions)
                    let position = arcSpline(p0, p1, p2, p3, t)
                    var tangent = arcSplineTangent(p0, p1, p2, p3, t)
                    let len = simd_length(tangent)
                    tangent = len > 1e-6 ? tangent / len : SIMD3(0, 0, 1)

                    // The flat face comes from the peptide plane. Where the
                    // carbonyl is missing — a residue modelled without its O —
                    // the previous frame is carried rather than guessed.
                    // TRANSPORTED, THEN ROLLED TOWARD THE PEPTIDE PLANE.
                    //
                    // The frame used to be re-derived at every sample from
                    // `control(i).carbonyl`, sign-corrected by negating it
                    // whenever the dot product with the carried frame went
                    // negative. Two things were wrong with that.
                    //
                    // It was PIECEWISE-CONSTANT per residue — all eight
                    // subdivisions shared one orientation and then snapped —
                    // so a flat ribbon stepped once per residue.
                    //
                    // And the sign rule's premise is false. Consecutive
                    // carbonyls in a 3-10 helix are **120° apart** and in an
                    // α-helix ~100°, so "negate when the dot goes negative"
                    // mistakes a real turn for a reversal and inverts +120°
                    // into −60°. A probe found exactly that at 1UBQ residue 57
                    // and 1CRN residue 42, both helix310, with the tangent
                    // perfectly continuous.
                    //
                    // So: transport the frame along the curve by the rotation
                    // that takes the previous tangent to this one — which
                    // cannot flip, by construction — and then roll it a
                    // FRACTION of the way toward the peptide plane. Damping is
                    // what makes the roll safe at any angle: the step is
                    // bounded by k·π ≈ 27°, far short of a reversal. It also
                    // low-passes the β-pleat, whose carbonyls alternate either
                    // side of the sheet, onto the sheet's mean plane instead
                    // of twisting the ribbon 180° per residue chasing them.
                    var normal: SIMD3<Float>
                    if let carried = carriedNormal, let prevT = carriedTangent {
                        let axis = simd_cross(prevT, tangent)
                        let sinA = simd_length(axis)
                        if sinA > 1e-6 {
                            let ax = axis / sinA
                            let cosA = max(-1, min(1, simd_dot(prevT, tangent)))
                            let ang = atan2(sinA, cosA)
                            let c = cos(ang), sn = sin(ang)
                            normal = carried * c
                                + simd_cross(ax, carried) * sn
                                + ax * simd_dot(ax, carried) * (1 - c)
                        } else {
                            normal = carried
                        }
                    } else {
                        normal = control(i).carbonyl
                            ?? control(i + 1).carbonyl
                            ?? arbitraryPerpendicular(to: tangent)
                    }
                    normal -= tangent * simd_dot(normal, tangent)
                    var nlen = simd_length(normal)
                    normal = nlen > 1e-5
                        ? normal / nlen
                        : arbitraryPerpendicular(to: tangent)

                    // WHICH WAY THE FLAT FACE POINTS DEPENDS ON WHAT IT IS.
                    //
                    // A β-sheet's face belongs in the sheet plane, and the
                    // carbonyl says where that is. **A helix's does not.**
                    //
                    // In an α-helix the C=O vectors point very nearly ALONG
                    // the helix axis, so rolling the face toward the carbonyl
                    // turns the ribbon's flat side to face up the axis — and
                    // you then see its EDGE as it spirals. That is why 2RH1's
                    // seven transmembrane helices came out as narrow crinkled
                    // tape instead of the broad flat spirals every other
                    // viewer draws.
                    //
                    // A cartoon helix wants its WIDTH radial — pointing out
                    // from the helix axis — which is the curve's own geometry,
                    // not the peptide plane. The curvature vector dT/ds points
                    // at the axis, so the width axis is that, and the face
                    // normal is perpendicular to both it and the tangent.
                    var faceTarget = control(i).carbonyl
                    let kind0 = control(i).kind
                    let isHelix = kind0 == .alphaHelix || kind0 == .helix310
                        || kind0 == .piHelix
                    if isHelix {
                        // THE FACE COMES FROM POSITIONS, NOT CURVATURE.
                        //
                        // This used `tangent - previousTangent` — the spline's
                        // curvature vector. Catmull-Rom is C¹: position and
                        // tangent are continuous at a knot, **curvature is
                        // not**. So the face target jumped once per control
                        // point, by construction.
                        //
                        // Measured on 1UBQ's helix: the frame's rotation per
                        // sample repeated an exact eight-sample cycle —
                        // 12° 11° 14° 17° 15° 14° 23° 34° — against
                        // `subdivisions = 8`. One kick per residue, up to 34°,
                        // where an ideal helix turns a steady 12.5°. That is
                        // the kinked, rolled-over ribbon, and neither damping
                        // nor smoothing could fix it, because the target
                        // itself was discontinuous. I tried both first.
                        //
                        // The bisector `Cα(i) − midpoint(Cα(i−1), Cα(i+1))`
                        // points from the local helix axis out through the
                        // residue. It is built from POSITIONS, so it is as
                        // smooth as they are, and for an ideal helix it is
                        // exactly the radial direction the face should take.
                        // Interpolated between control points rather than
                        // recomputed per sample, so it varies linearly
                        // instead of stepping.
                        let oa = outward(i), ob = outward(i + 1)
                        if let oa, let ob {
                            faceTarget = simd_normalize(
                                simd_mix(oa, ob, SIMD3<Float>(repeating: t)))
                        } else if let only = oa ?? ob {
                            faceTarget = only
                        }
                    }
                    if var face = faceTarget {
                        face -= tangent * simd_dot(face, tangent)
                        if simd_length(face) > 1e-3 {
                            face = simd_normalize(face)
                            let bi = simd_cross(tangent, normal)
                            // The nearest of the two faces of the plane: a
                            // ribbon has no front, so ±face are the same
                            // target and taking the nearer one keeps the roll
                            // small without ever negating the FRAME.
                            let along = simd_dot(face, normal)
                            let across = simd_dot(face, bi)
                            var ang = atan2(across, along)
                            if ang > Float.pi / 2 { ang -= Float.pi }
                            if ang < -Float.pi / 2 { ang += Float.pi }
                            // A HELIX FOLLOWS ITS TARGET EXACTLY; everything
                            // else is damped.
                            //
                            // Damping at 0.25 corrects a quarter of the error
                            // per sample. On a loop that is right: the
                            // carbonyl target is noisy and a hard snap would
                            // chatter. On a HELIX it is fatal — the radial
                            // target rotates a full turn every 3.6 residues,
                            // about 13° per sample, so a correction that only
                            // ever closes a quarter of the gap **never catches
                            // up**. The frame lags further behind every step
                            // and the ribbon rolls over on itself: the twisted
                            // drill-bit Marc has now called out three times.
                            //
                            // The helix target is the one target that is NOT
                            // noisy — it comes from the curvature of a regular
                            // spiral, not from a carbonyl that flips — so
                            // damping buys nothing there and costs everything.
                            let k: Float = isHelix ? 1.0 : 0.25
                            let r = ang * k
                            let c = cos(r), sn = sin(r)
                            normal = normal * c + bi * sn
                            normal -= tangent * simd_dot(normal, tangent)
                            nlen = simd_length(normal)
                            if nlen > 1e-5 { normal /= nlen }
                        }
                    }
                    carriedTangent = tangent
                    carriedNormal = normal
                    let binormal = simd_normalize(simd_cross(tangent, normal))

                    let kind = control(i).kind
                    samples.append(RibbonSample(
                        position: position, tangent: tangent, normal: normal,
                        binormal: binormal, kind: kind,
                        residueIndex: control(i).residue,
                        runFraction: fractions[i],
                        isNucleic: control(i).isNucleic))
                }
            }
            // Close on the final control point so the ribbon reaches the last
            // residue instead of stopping one subdivision short.
            if let last = run.last, let previousSample = samples.last {
                samples.append(RibbonSample(
                    position: last.ca, tangent: previousSample.tangent,
                    normal: previousSample.normal, binormal: previousSample.binormal,
                    kind: last.kind, residueIndex: last.residue,
                    runFraction: fractions[run.count - 1],
                    isNucleic: last.isNucleic))
            }
            segments.append(start..<samples.count)
            Self.markArrows(&samples, in: start..<samples.count)
        }
        return RibbonGeometry(samples: samples, segments: segments,
                              rungs: ladder(s, residues: onlyResidues))
    }

    /// One residue's guide point, before any splining.
    ///
    /// Declared on the builder rather than inside `build` so that the
    /// passes over it — `flattenSheets` — can be written as functions and
    /// tested, which is what PyMOL's own `RepCartoonFlattenSheets` is.
    struct Control {
        var ca: SIMD3<Float>
        /// Carbonyl oxygen direction, which defines the peptide plane.
        var carbonyl: SIMD3<Float>?
        var kind: SecondaryStructureKind
        var residue: Int32
        var isNucleic: Bool
    }

    /// **A STRAND IS A FLAT PLANK, AND THAT IS A PASS, NOT A SECTION.**
    ///
    /// PyMOL's `RepCartoonFlattenSheets` — `cartoon_flat_sheets` is 1 by
    /// default — runs `cartoon_flat_cycles` (4) rounds over each sheet run
    /// of three things:
    ///
    ///     box-average the Cα POINTS over three residues
    ///     box-average the ORIENTATION vectors over three residues
    ///     re-derive the tangent and take its component back out of them
    ///
    /// GAWP had the first of those and neither of the others: the Cα path
    /// is smoothed at λ 0.55 over three passes, which is close to PyMOL's
    /// ⅔ over four. **The face direction was never touched.**
    ///
    /// **WHAT THIS PASS DOES, AND WHAT IT DOES NOT.** I added it believing
    /// it would take the twist out of a strand, and the control says it
    /// does not. Measuring the residual roll about the tangent — the
    /// binormal parallel-transported onto the next sample's tangent, so
    /// that a strand which merely CURVES scores zero — over 1UBQ's and
    /// 1HVR's six strands, with `flatCycles` at 4 and then at 0:
    ///
    ///     1UBQ 8…55     153.0°  worst step  9.66°   |  153.6°  14.63°
    ///     1UBQ 88…127    97.9°  worst step  7.12°   |   97.9°   8.54°
    ///     1HVR 136…191  171.5°  worst step  8.00°   |  174.2°  11.76°
    ///
    /// The TOTAL barely moves. What the pass buys is the worst single
    /// step, which it cuts by a third to a half, and that is worth having
    /// now that a strand is a true rectangle: a ring is four flat faces,
    /// so every abrupt step in the roll shows as a facet where a rounded
    /// superellipse shaded it away.
    ///
    /// The ~26° per residue that remains is the SHEET'S OWN right-handed
    /// twist. It is in the coordinates, PyMOL draws it too, and a pass
    /// that removed it would be drawing a different protein. So: this is
    /// here because it is what PyMOL does and because it smooths the
    /// steps, NOT because it flattens a twist. Anyone reaching for it to
    /// fix a twisted ribbon should run that control first.
    ///
    /// **THE PLEAT ALTERNATES, SO THE SIGNS ARE ALIGNED FIRST.** Carbonyls
    /// in a β-strand point alternately up and down the sheet; averaged raw
    /// they very nearly cancel, and the result is noise with a small
    /// vector's direction. A ribbon has no front, so ±face are the same
    /// target — the sampler already relies on that when it folds the roll
    /// angle into ±90° — and flipping each residue's vector to agree with
    /// its predecessor is that same fact applied one stage earlier.
    ///
    /// The ends of a run never move, exactly as in PyMOL, where `b` runs
    /// `first + 1` to `last - 1`.
    static let flatCycles = 4

    static func flattenSheets(_ run: inout [Control]) {
        var i = 0
        while i < run.count {
            guard run[i].kind.isSheet else { i += 1; continue }
            var k = i
            while k + 1 < run.count, run[k + 1].kind.isSheet { k += 1 }
            // Fewer than three residues has no interior to average.
            guard k - i >= 2 else { i = k + 1; continue }

            var face: [SIMD3<Float>?] = (i...k).map { run[$0].carbonyl }
            for n in 1..<face.count {
                if let a = face[n - 1], let b = face[n], simd_dot(a, b) < 0 {
                    face[n] = -b
                }
            }
            for _ in 0..<flatCycles {
                var ca: [SIMD3<Float>] = (i...k).map { run[$0].ca }
                for n in 1..<(ca.count - 1) {
                    let a: SIMD3<Float> = run[i + n - 1].ca
                    let b: SIMD3<Float> = run[i + n].ca
                    let c: SIMD3<Float> = run[i + n + 1].ca
                    let sum: SIMD3<Float> = a + b + c
                    ca[n] = sum / 3
                }
                for n in 1..<(ca.count - 1) { run[i + n].ca = ca[n] }

                var next = face
                for n in 1..<(face.count - 1) {
                    guard let a = face[n - 1], let b = face[n],
                          let c = face[n + 1] else { continue }
                    next[n] = a + b + c
                }
                face = next

                for n in 1..<(face.count - 1) {
                    guard var v = face[n] else { continue }
                    let d = run[i + n + 1].ca - run[i + n - 1].ca
                    guard simd_length(d) > 1e-5 else { continue }
                    let t = simd_normalize(d)
                    v -= t * simd_dot(v, t)
                    face[n] = simd_length(v) > 1e-5 ? simd_normalize(v) : nil
                }
            }
            for n in 0..<face.count { run[i + n].carbonyl = face[n] }
            i = k + 1
        }
    }

    /// Counts each strand's samples back from its last one, so the arrowhead
    /// is one residue long wherever the strand ends.
    ///
    /// **MEASURED OVER THE SAMPLES, NOT THE RESIDUES.** The arrow has to
    /// reach zero at the last sample a strand actually draws, and where that
    /// sample is depends on what follows: a strand that runs into a loop is
    /// drawn as far as the junction, while one that ends the chain stops on
    /// its final Ca. Both are "the last sample with `kind == .betaStrand`",
    /// which is why this walks the samples instead of the control points —
    /// and walking them is also what makes the tail CONTINUOUS, which
    /// `runFraction` could not be. See `RibbonSample.arrowTail`.
    /// **A SHEET RUN IS A SHEET RUN, WHATEVER DSSP CALLS EACH RESIDUE.**
    ///
    /// This broke a run wherever the kind CHANGED, and `E` and `B` are two
    /// kinds. `DSSP.assign` writes ladders first and isolated bridges
    /// second, and `set` only ever fills a residue still marked coil — so a
    /// bridge residue lands exactly where a ladder stops, which is a
    /// strand's own end. The run was then cut mid-strand, the `E` part was
    /// "into a loop" because something followed it, and it grew an
    /// arrowhead there; the one-residue `B` that followed grew a second.
    /// Two arrowheads, a residue apart, in the middle of one strand.
    ///
    /// Marc, 2026-12-14: *"strands still look bad with double arrow
    /// heads"*. Measured on the fixtures: 1N8Z has 7 of these, in 113 sheet
    /// runs; the other five have none, which is why it survived.
    ///
    /// `isSheet` is the predicate `GRAMMAR.md` already uses for this, and
    /// `arrowProfile` accepts both kinds identically — so the two were
    /// never meant to be told apart here. `intoLoop` now means what its
    /// name says: the next sample is NOT a sheet.
    /// **AND A SHEET RUN OF ONE RESIDUE IS NOT A STRAND.**
    ///
    /// Marc, 2026-12-15: *"strands still have bad looking double arrows,
    /// this is the 4th time this has been requested"*. The three fixes
    /// before this one each repaired a mechanism that put a SECOND head
    /// on one strand. None of them asked the prior question: **which runs
    /// deserve a head at all.**
    ///
    /// Every sheet run got one, and a run can be a single residue. DSSP
    /// writes `B` for a residue whose only bridge partner is on no ladder
    /// — a β-bridge, which by its own definition is not a strand — and
    /// those land scattered through the loops. Measured over the emitted
    /// width profile, a one-residue run reads
    ///
    ///     0.25 0.34 0.49 0.68 | 1.23 1.30 1.25 1.11 0.89 0.62 0.38 0.20 | 0.68 …
    ///
    /// a flare from the loop to five times its width and a taper back to
    /// a point, all inside one residue: a spearhead floating in a tube,
    /// with no shaft for the barb to step off. **62 of them across the
    /// five fixtures** — 34 of 1N8Z's 113 heads, 16 of 4CHA's 46, 9 of
    /// 9PAP's 18, 2 of 1UBQ's 7, 1 of 1HVR's 22. Every single
    /// one-residue run in all five is `allB`; every run containing an `E`
    /// is two residues or longer. Land one a residue from a real
    /// strand's tip and the figure has two arrowheads in it.
    ///
    /// That is what the count-based gate could never see: `ArrowRunTests`
    /// asserted heads ≤ runs, and each of these WAS one head on one run.
    ///
    /// Arrowheads a residue or two apart along the chain, before → after:
    /// 1N8Z 12 → 3, 4CHA 2 → 0, 9PAP 2 → 0, 1HVR 1 → 0, 1UBQ 0 → 0. The
    /// three that remain in 1N8Z are a genuine two-residue ladder three
    /// residues after a longer one (LEU46/TYR49 and ASN137/TYR140 of A,
    /// LYS150/PHE153 of B); suppressing those would delete a real strand.
    ///
    /// The rule is written as a SHAFT rule and not as "`B` gets no head",
    /// because the geometry is what fails: a one-residue `E` run, were
    /// DSSP ever to write one, would draw exactly the same spearhead.
    static func markArrows(_ samples: inout [RibbonSample],
                           in segment: Range<Int>) {
        var j = segment.lowerBound
        while j < segment.upperBound {
            guard samples[j].kind.isSheet else {
                j += 1; continue
            }
            var k = j
            while k + 1 < segment.upperBound,
                  samples[k + 1].kind.isSheet { k += 1 }
            // **AN ARROWHEAD NEEDS A SHAFT.** The head is ONE RESIDUE long
            // whatever the run's length, so on a run of one residue the
            // head IS the run: the ribbon steps from the loop's 0.20 Å
            // half-width straight out to 1.30 and tapers back to 0.20 over
            // that single residue. There is no plateau for the barb to
            // step off, and what gets drawn is a spearhead floating in a
            // loop. Land one of those a residue from a real strand's tip
            // and you are looking at two arrowheads.
            //
            // Leaving `arrowTail` at `.infinity` is what "no arrow" is
            // spelled as: `widthScale` and `arrowProfile` both guard on
            // `tail < 1`, so the run keeps its own cross-section and
            // `RibbonMesh.blendedDimensions` eases it into the loop at
            // both ends, symmetrically. Nothing points.
            guard samples[j].residueIndex != samples[k].residueIndex else {
                j = k + 1; continue
            }
            let intoLoop = k + 1 < segment.upperBound
            for m in j...k {
                samples[m].arrowTail =
                    Float(k - m) / Float(subdivisions)
                samples[m].arrowIntoLoop = intoLoop
            }
            j = k + 1
        }
    }

    /// Catmull–Rom INTERPOLATES its control points, which is why it is used
    /// here: at t = 0 the curve is exactly at p1.
    /// The circular arc through `a`, `b`, `c`, evaluated from `b` toward `c`.
    ///
    /// **A CATMULL-ROM SPLINE CANNOT DRAW A HELIX.**
    ///
    /// An α-helix advances 100° per residue, so a full turn is 3.6 Cα.
    /// Catmull-Rom's midpoint between two points that far apart on a circle
    /// sits at **0.831 of the radius** — nearly 17% inside the true curve.
    /// Measured here on 1UBQ's helix: radius ranged 1.70…2.67 Å about a mean
    /// of 2.12, where an ideal α-helix is a constant 2.3. The helices came
    /// out as rounded triangles, and **no amount of tessellation fixes it,
    /// because the curve itself is the wrong shape.**
    ///
    /// Three points define a circle exactly. Blending the two arcs through
    /// each overlapping triple reproduces a circle, so a helix is drawn at
    /// its true radius, and the join stays C¹.
    ///
    /// The straightness guard is on the SINE of the turn, not the length of
    /// the cross product: at 3.8 Å spacing a sine of a hundred-millionth
    /// still clears 1e-7, and the circle it describes has a centre computed
    /// from the difference of two nearly equal large numbers, so the arc
    /// wanders. Strands bite hardest, being near-straight already. Below the
    /// floor a straight line is not an approximation but the correct answer;
    /// between floor and ceiling the two blend so no seam appears where the
    /// treatment changes.
    ///
    /// From Marc's ButtFold, which had this solved before GAWP started.
    static func arcPoint(_ a: SIMD3<Float>, _ b: SIMD3<Float>,
                         _ c: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        let u = b - a, v = c - a
        let normal = simd_cross(u, v)
        let normalLength = simd_length(normal)
        let line = b + (c - b) * t
        let sine = normalLength
            / max(simd_length(u) * simd_length(v), 1e-12)
        let straightBelow: Float = 0.02, curvedAbove: Float = 0.10
        guard sine > straightBelow else { return line }
        let arcWeight = min((sine - straightBelow)
                            / (curvedAbove - straightBelow), 1)
        let uu = simd_dot(u, u), vv = simd_dot(v, v)
        let centre = a + (simd_cross(normal, u) * vv
                          + simd_cross(v, normal) * uu)
            / (2 * normalLength * normalLength)
        let radius = simd_length(b - centre)
        guard radius > 1e-6, radius.isFinite else { return line }
        let e1 = (b - centre) / radius
        let nHat = normal / normalLength
        let e2 = simd_cross(nHat, e1)
        let toC = c - centre
        // The short way round: consecutive Cα never subtend more than half a
        // turn.
        let sweep = atan2(simd_dot(toC, e2), simd_dot(toC, e1))
        let angle = sweep * t
        let arc = centre + e1 * (cos(angle) * radius)
            + e2 * (sin(angle) * radius)
        guard arc.x.isFinite, arc.y.isFinite, arc.z.isFinite else {
            return line
        }
        return line + (arc - line) * arcWeight
    }

    /// The guide curve: the two arcs through each overlapping triple, blended.
    ///
    /// Reproduces a circle exactly, so a helix is drawn at its true radius,
    /// and is C¹ at the joins.
    static func arcSpline(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                          _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                          _ t: Float) -> SIMD3<Float> {
        let before = arcPoint(p0, p1, p2, t)
        let after = arcPoint(p3, p1, p2, t)
        return before * (1 - t) + after * t
    }

    /// The tangent of `arcSpline`, by central difference.
    ///
    /// Differentiating the blend analytically means differentiating `atan2`
    /// of a centre that itself depends on the points; a central difference is
    /// exact to second order and cannot disagree with the curve it is taken
    /// from, which an analytic derivative of a slightly different expression
    /// can.
    static func arcSplineTangent(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                                 _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                                 _ t: Float) -> SIMD3<Float> {
        let h: Float = 1e-3
        let lo = max(t - h, 0), hi = min(t + h, 1)
        let a = arcSpline(p0, p1, p2, p3, lo)
        let b = arcSpline(p0, p1, p2, p3, hi)
        let d = b - a
        return simd_length(d) > 1e-9 ? d : p2 - p1
    }

    static func catmullRom(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                           _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                           _ t: Float) -> SIMD3<Float> {
        let t2 = t * t, t3 = t2 * t
        return 0.5 * ((2 * p1)
                      + (-p0 + p2) * t
                      + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2
                      + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
    }

    static func catmullRomTangent(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                                  _ p2: SIMD3<Float>, _ p3: SIMD3<Float>,
                                  _ t: Float) -> SIMD3<Float> {
        let t2 = t * t
        return 0.5 * ((-p0 + p2)
                      + (2 * p0 - 5 * p1 + 4 * p2 - p3) * 2 * t
                      + (-p0 + 3 * p1 - 3 * p2 + p3) * 3 * t2)
    }

    /// Any unit vector perpendicular to `v`, chosen to avoid the degenerate
    /// case where the seed is parallel to it.
    static func arbitraryPerpendicular(to v: SIMD3<Float>) -> SIMD3<Float> {
        let seed: SIMD3<Float> = abs(v.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let p = seed - v * simd_dot(seed, v)
        let l = simd_length(p)
        return l > 1e-6 ? p / l : SIMD3(0, 1, 0)
    }
}

/// Ribbon cross-section per style and secondary structure (`STYLE.md` §2).
public enum RibbonProfile {
    /// Half-width across the ribbon, and half-thickness through it, in Å.
    public static func dimensions(style: Style, kind: SecondaryStructureKind,
                                  nucleic: Bool = false)
        -> (halfWidth: Float, halfThickness: Float) {
        // A NUCLEIC BACKBONE IS A TUBE, AND A FATTER ONE THAN A PROTEIN LOOP.
        //
        // PyMOL's `cartoon_tube_radius` is 0.5 and its `cartoon_loop_radius`
        // is 0.2. DSSP assigns every nucleotide `coil`, so a duplex fell
        // through to the loop case and was drawn at 0.2 — a thread, two and a
        // half times too thin, which is what made 1BNA read as two bent wires
        // with cards floating between them.
        if nucleic, style == .cartoon || style == .ribbon { return (0.5, 0.5) }
        return switch style {
        case .cartoon:
            // A cartoon distinguishes the three by SHAPE, which is the whole
            // reason it is the default: helix as a broad flat coil, strand as
            // a broad flat arrow, loop as a thin tube.
            // PYMOL'S OWN NUMBERS, from `layer1/SettingInfo.h`.
            //
            // Taken rather than guessed, because Marc asked the question I
            // should have asked myself — PyMOL, ChimeraX and Mol* are open
            // source, so the proportions are a lookup, not a judgement.
            //
            //   cartoon_rect_length 1.40  cartoon_rect_width 0.4   (sheet)
            //   cartoon_oval_length 1.35  cartoon_oval_width 0.25  (helix)
            //   cartoon_loop_radius 0.2                            (loop)
            //
            // PyMOL's "length" is the half-WIDTH across the ribbon and its
            // "width" is the half-THICKNESS, which is the opposite of what
            // the names suggest and worth stating so nobody swaps them back.
            //
            // The thickness is what GAWP had most wrong: strands were 0.18
            // against PyMOL's 0.4, less than half, which is why they read as
            // flimsy tape rather than a solid ribbon.
            switch kind {
            case .alphaHelix, .helix310, .piHelix: (1.35, 0.25)
            case .betaStrand, .isolatedBridge: (1.40, 0.40)
            default: (0.20, 0.20)
            }
        case .ribbon: (0.9, 0.08)
        case .tube: (0.4, 0.4)
        case .trace: (0.15, 0.15)
        case .worm: (0.5, 0.5)          // width is modulated by a property
        default: (0.4, 0.4)
        }
    }

    /// HOW ROUND THE CROSS-SECTION IS, as a superellipse exponent.
    ///
    /// `|x/w|^e + |y/t|^e = 1`. At **e = 2** that is an ellipse; at large e it
    /// approaches a rectangle; **e ≈ 5** is the rounded rectangle every other
    /// viewer draws a helix with.
    ///
    /// This exists because the cross-section used to be literally four
    /// corners — a box extruded along the spline, with hard 90° edges down its
    /// whole length. Marc's words at the G4 review: *jagged, and doesn't look
    /// like a traditional cartoon ribbon made by PyMOL, ChimeraX or Mol\**.
    ///
    /// The box was worse than it looks. A loop, tube, trace and worm all have
    /// EQUAL width and thickness — they are meant to be round tubes, and a
    /// four-corner section drew them as **square prisms**. So roundness is not
    /// a polish setting; it is part of the shape vocabulary, alongside the
    /// width and thickness just above.
    public static func profileExponent(style: Style,
                                       kind: SecondaryStructureKind,
                                       nucleic: Bool = false) -> Float {
        // Round, because a nucleic backbone is a tube and has no flat face to
        // orient. e = 2 is a true ellipse; with equal width and thickness,
        // a circle.
        if nucleic, style == .cartoon || style == .ribbon { return 2 }
        return switch style {
        case .cartoon:
            switch kind {
            // **A HELIX IS AN OVAL, AND PYMOL SAYS SO IN ONE WORD.**
            // `CartoonExtrudeOval` calls `ExtrudeOval(ex, quality,
            // cartoon_oval_width, cartoon_oval_length)` — a true ellipse,
            // 0.25 by 1.35, which are already the numbers above. It is
            // `cCartoon_oval` that a default helix resolves to:
            // `cartoon_fancy_helices` is 0 and `cartoon_cylindrical_helices`
            // is 0, so neither the dumbbell nor the cylinder applies.
            // Marc, 2026-12-15: *"make the helices more like pymols"*.
            // e = 5 drew it as a rounded rectangle, which is a shape PyMOL
            // uses for no kind at all.
            case .alphaHelix, .helix310, .piHelix: 2
            // A SHEET IS NOT A SUPERELLIPSE AT ALL — it is a rectangle with
            // duplicated corners, built by `RibbonMesh.rectangleSection`.
            // This value is what the arrowhead interpolated toward until
            // today and is now only a fallback for callers that ask for an
            // exponent without building a ring.
            case .betaStrand, .isolatedBridge: 5
            // A loop is a round tube, and (0.25, 0.25) says so.
            default: 2
            }
        case .ribbon: 5
        // Equal width and thickness: circular by construction.
        case .tube, .trace, .worm: 2
        default: 2
        }
    }

    /// Strands get an arrowhead over their LAST RESIDUE. The arrow is what
    /// makes sheet direction readable, and it is why `without arrows` is a
    /// decoration rather than the default.
    ///
    /// `tail` is `RibbonSample.arrowTail` — residues remaining before the
    /// strand stops being drawn, 0 at the tip. **It is not a fraction of the
    /// run**, and the comment that replaced says why: a fraction is assigned
    /// per residue, so the taper was only ever evaluated at `k / span` and a
    /// strand of ordinary length hit exactly one value inside the head —
    /// 1, where the scale is zero. The head was a cliff to nothing.
    ///
    /// `ExtrudeCGOSurfaceStrand` scales by `1.5 * ((N-1) - a) / sampling`:
    /// 1.5 one `sampling` — one residue — from the end, 0 at the end. This
    /// is that, said in residues.
    ///
    /// **The shoulder at the base is a step, and it belongs there.** An
    /// arrowhead is wider than its shaft; the barbs ARE a discontinuity, and
    /// smoothing them away is how the arrow stopped reading as an arrow.
    ///
    /// **AND THE WAIST IS PART OF THE STEP.** PyMOL necks the shaft's last
    /// ring to half width at the one sample where the head begins —
    /// `if (a == subN) scale3f(s0, 0.50F, s0)` — so the silhouette reads
    /// 1.0, 0.5, 1.31, 0: shaft, waist, barb, point. Without the waist the
    /// barb is a bulge on a band; with it, it is a shoulder. This is the
    /// single factor `arrowProfile` multiplies the half-width by, so the
    /// two cannot drift apart.
    public static func widthScale(kind: SecondaryStructureKind,
                                  tail: Float,
                                  arrows: Bool = true) -> Float {
        guard arrows, kind == .betaStrand || kind == .isolatedBridge,
              tail <= 1 else { return 1 }
        if tail == 1 { return 0.5 }
        return 1.5 * max(0, tail)
    }

    /// **THE ARROWHEAD, AS PYMOL BUILDS IT.**
    ///
    /// Marc, 2026-12-15, with a PyMOL screenshot: *"arrows should be crisp
    /// and clean like this pymol example attached, take a deep dive into
    /// pymol to learn how it does it"*. So this is read out of
    /// `layer1/Extrude.cpp`, `ExtrudeCGOSurfaceStrand`, rather than
    /// reasoned about:
    ///
    ///     subN = I->N - sampling;                       // head = ONE residue
    ///     if (a == subN) scale3f(s0, 0.50F, s0);        // the WAIST
    ///     s0[2] = s0[2] * ((1.5F * ((I->N - 1) - a)) / sampling);
    ///
    /// Three facts in those three lines, and GAWP had the first and
    /// neither of the others.
    ///
    /// **ONLY THE BROAD DIMENSION TAPERS.** `s0[2]` is the component
    /// carrying `cartoon_rect_length` (1.40, the half-width across);
    /// `s0[1]` carries `cartoon_rect_width` (0.40, the half-thickness)
    /// and is never touched. The section stays the strand's rectangle
    /// from the barb to the point. **It tapers to EXACTLY ZERO** — a
    /// true point, not a cross-section.
    ///
    /// What was here until today interpolated half-width, half-thickness
    /// AND the profile exponent from the strand's to the LOOP's, so the
    /// head grew round as it shortened and ended as a tube. That was the
    /// 2026-12-13 fix for the second arrow, and it worked — by replacing
    /// the arrowhead with a leaf. It is why the arrows read soft.
    ///
    /// **THE WAIST.** At the one sample where the head begins, PyMOL
    /// scales the shaft's ring to HALF in all three components. The
    /// silhouette is then shaft 1.0 → waist 0.5 → barb 1.31 → point 0,
    /// and that waist is most of why a PyMOL barb reads as a hard
    /// shoulder rather than a bulge.
    ///
    /// **AND THE TIP DOES NOT HAVE TO LEAD ANYWHERE**, which is the fact
    /// that made the other two affordable. PyMOL extrudes each
    /// secondary-structure run separately — `CheckExtrudeContigFlags`
    /// raises `extrudeFlag` wherever the cartoon type changes — so the
    /// arrow is its own surface and the loop after it is another,
    /// sharing one point and nothing else. A zero-width tip beside a
    /// 0.2 Å tube is not a flare, because there is no face between them.
    /// `RibbonMesh.build` now breaks its strip at the same place, which
    /// is what lets the point be a point. See `RibbonSample.arrowIntoLoop`.
    /// **`intoLoop` WAS A PARAMETER NOTHING READ, so it is gone.** It was
    /// live on 2026-12-13, when the head interpolated its half-thickness
    /// and exponent to the loop's; `6ca4fd4` on 2026-12-15 replaced that
    /// with PyMOL's own behaviour — the width scales, the thickness does
    /// not — and left the argument in the signature, read by no line of
    /// the body. Swift does not warn about that. Its own test asserted
    /// that passing `false` and `true` gave the same answer, which is a
    /// function compared with itself, and it passed for nine days.
    /// `RibbonSample.arrowIntoLoop` stays: `ArrowRunTests` and
    /// `RibbonMeshTests` use it to find which tips run into a loop, which
    /// is what gets a junction band.
    public static func arrowProfile(style: Style,
                                    kind: SecondaryStructureKind,
                                    nucleic: Bool,
                                    tail: Float,
                                    arrows: Bool = true,
                                    base given: (Float, Float)? = nil)
        -> (halfWidth: Float, halfThickness: Float, exponent: Float) {
        // **THE BASE IS WHAT THE CALLER ALREADY SMOOTHED.**
        //
        // `RibbonMesh.blendedDimensions` hands every sample a width and a
        // thickness averaged over a window, so the strand's own numbers are
        // not what the ring is built from. The first version of this
        // recomputed them from the kind and was overridden by the caller on
        // every single sample — it compiled, it was dead, and the figure
        // came out pixel for pixel identical.
        let base = given.map {
            (halfWidth: $0.0, halfThickness: $0.1)
        } ?? dimensions(style: style, kind: kind, nucleic: nucleic)
        let e = profileExponent(style: style, kind: kind, nucleic: nucleic)
        guard arrows, kind == .betaStrand || kind == .isolatedBridge,
              tail <= 1
        else { return (base.halfWidth, base.halfThickness, e) }
        // THE WAIST, at the single sample where the head starts, is the
        // one place the THICKNESS moves too — PyMOL's `scale3f` takes all
        // three components. `arrowTail` is exact here: it is
        // `(k - m) / subdivisions` with `k - m == subdivisions`, so the
        // comparison is on 1.0 itself.
        let w = base.halfWidth
            * widthScale(kind: kind, tail: tail, arrows: arrows)
        return (w, tail == 1 ? base.halfThickness * 0.5 : base.halfThickness, e)
    }
}

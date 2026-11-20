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
}

public struct RibbonGeometry: Sendable {
    public let samples: [RibbonSample]
    /// One range per continuous stretch of backbone. Ranges never span a chain
    /// break, so the renderer draws separate ribbons rather than one that
    /// invents connectivity.
    public let segments: [Range<Int>]

    public var isEmpty: Bool { samples.isEmpty }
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
        struct Control {
            var ca: SIMD3<Float>
            /// Carbonyl oxygen direction, which defines the peptide plane.
            var carbonyl: SIMD3<Float>?
            var kind: SecondaryStructureKind
            var residue: Int32
        }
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
                                   kind: ss.kind(i), residue: Int32(i)))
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
                        runFraction: fractions[i]))
                }
            }
            // Close on the final control point so the ribbon reaches the last
            // residue instead of stopping one subdivision short.
            if let last = run.last, let previousSample = samples.last {
                samples.append(RibbonSample(
                    position: last.ca, tangent: previousSample.tangent,
                    normal: previousSample.normal, binormal: previousSample.binormal,
                    kind: last.kind, residueIndex: last.residue,
                    runFraction: fractions[run.count - 1]))
            }
            segments.append(start..<samples.count)
        }
        return RibbonGeometry(samples: samples, segments: segments)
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
    public static func dimensions(style: Style, kind: SecondaryStructureKind)
        -> (halfWidth: Float, halfThickness: Float) {
        switch style {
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
                                       kind: SecondaryStructureKind) -> Float {
        switch style {
        case .cartoon:
            switch kind {
            // A helix and a strand read as flat ribbons with rounded edges.
            case .alphaHelix, .helix310, .piHelix: 5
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

    /// Strands get an arrowhead over the last fifth of the run. The arrow is
    /// what makes sheet direction readable, and it is why `without arrows` is
    /// a decoration rather than the default.
    public static func widthScale(kind: SecondaryStructureKind,
                                  runFraction f: Float,
                                  arrows: Bool = true) -> Float {
        guard arrows, kind == .betaStrand, f > 0.85 else { return 1 }
        // 1.6x at the base of the head tapering to a point at the tip.
        // 1.5× at the base, tapering to a point — PyMOL's
        // `ExtrudeCGOSurfaceStrand` scales by `1.5 * ((N-1) - a) / sampling`,
        // which is 1.5 at the arrow's base and 0 at the tip. Its arrow spans
        // the last `sampling` samples, about one residue, so this tapers over
        // the last 15% of the run rather than the 20% it used.
        let u = (f - 0.85) / 0.15
        return 1.5 * (1 - u)
    }
}

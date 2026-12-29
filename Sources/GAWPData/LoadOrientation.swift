import Foundation
import simd

/// **WHICH WAY UP A STRUCTURE SHOULD LOAD.**
///
/// Marc, 2026-12-03: *"kinases should load with the N-lobe at the top, and
/// GPCRs with the ECD at the top and TM helices vertical"*.
///
/// A deposited frame is whatever the crystallographer's indexing produced;
/// it carries no meaning, so a kinase loads lying on its side as often as
/// not and the reader's first act is to drag it upright. Every textbook
/// kinase figure has the N-lobe up, and every GPCR figure has the membrane
/// vertical with the extracellular side at the top.
///
/// **THIS IS NOT A GUESS ABOUT SHAPE.** It reads the motif assignment a
/// database gave — the same `Structure.motifs` the figure is coloured by —
/// so it fires only when KLIFS has said "this is a kinase and here is its
/// αC helix", or GPCRdb has said "here is TM3". Anything else gets no
/// opinion and keeps the deposited frame, because a rule that guessed from
/// the shape alone would quietly turn things it had misread.
///
/// It returns a camera orientation, not a statement. The camera's own pose
/// is not part of the script in GAWP — `frame(points:)` sets position and
/// zoom on load and keeps whatever rotation the camera already had — so
/// this joins the framing rather than the script. (Camera verbs such as
/// `turn the view 90 degrees about y` are implemented in the app and NOT
/// in `gawp-cli`, so a script-borne orientation would not survive a
/// headless render at all. That gap is recorded in BENCHMARKS.md; it is
/// not this type's to fix.)
public enum LoadOrientation {

    /// KLIFS motif names that sit in the N-lobe. The rest of the pocket is
    /// the C-lobe, and the hinge is the join.
    ///
    /// Names as `MotifGrouping.readable` produces them, because that is
    /// what `Structure.motifs` holds.
    public static let kinaseNLobe: Set<String> = [
        "β1", "β2", "β3", "β4", "β5", "glycine-rich loop", "αC helix",
    ]

    /// GPCRdb segments facing the extracellular side, and the intracellular
    /// ones. The loops are what tell the two ends apart: the helices
    /// themselves span the membrane and belong to neither.
    public static let extracellular: Set<String> = [
        "ECL1", "ECL2", "ECL3", "N-term",
    ]
    public static let intracellular: Set<String> = [
        "ICL1", "ICL2", "ICL3", "H8", "C-term",
    ]

    /// The direction, in the coordinates' own frame, that should appear to
    /// point UP the screen — or nil when nothing in the structure says.
    ///
    /// **CA ATOMS ONLY**, so a long side chain or a bound lipid cannot drag
    /// a lobe's centroid sideways.
    public static func upDirection(_ s: Structure) -> SIMD3<Float>? {
        // **NUCLEIC ACID IS DECIDED BEFORE THE MOTIF GUARD, because a
        // duplex has no motifs at all.**
        //
        // Marc, 2026-12-23: *"The built-in 1bna structure should be
        // vertically aligned with the DNA helical axis ... do this when
        // loading all DNA-containing structures"*. 1BNA has no KLIFS, no
        // GPCRdb and no computed family -- `s.motifs` is empty -- so the
        // guard on the next line returned nil before anything here could
        // have an opinion, and the Dickerson dodecamer loaded lying
        // diagonally across the canvas.
        //
        // A duplex is the one case where the shape IS the answer and no
        // annotation is needed: the helix axis is the long axis of the
        // backbone, by construction. That is why this rule is allowed to
        // measure where the others refuse to.
        if let axis = nucleicAxis(s) { return axis }
        guard let motifs = s.motifs, !motifs.isEmpty else { return nil }
        let source = s.motifSource ?? ""
        let top: Set<String>, bottom: Set<String>
        if source == "KLIFS" {
            top = kinaseNLobe
            // Everything KLIFS named that is not N-lobe is C-lobe.
            bottom = Set(motifs.values).subtracting(kinaseNLobe)
        } else if source == "GPCRdb" {
            top = extracellular
            bottom = intracellular
        } else if source.contains(ComputedFamilies.fv) {
            // **AN ANTIBODY STANDS IN A Y, AND THE Y POINTS AT ITS CDRs.**
            //
            // Marc, 2026-12-23: *"the structure is oriented in the classic
            // 'Y' shape"*.
            //
            // The stem is the direction from the whole molecule's centroid
            // to its CDRs: in an intact IgG the six-per-arm CDRs sit at the
            // tips of both Fab arms and the Fc hangs below the hinge, so
            // that vector runs up the Y.
            //
            // **AND THE ARMS SPREAD THEMSELVES.** `Camera.orient(_:up:)`
            // puts the widest IN-PLANE direction across the screen, and
            // the widest direction perpendicular to the stem of a Y is
            // arm to arm. Giving it the stem is all a Y needs; nothing
            // here has to reason about the second axis.
            return fvAxis(s, motifs: motifs)
        } else if source == ComputedFamilies.pore {
            // **A CHANNEL'S EXTRACELLULAR END IS ITS SELECTIVITY FILTER.**
            //
            // Marc, 2026-12-23: *"the built in potassium channel is not
            // oriented with the ECD up"*. 1BL8 is KcsA and it loaded in its
            // deposited frame, because this rule knew about KLIFS and
            // GPCRdb and nothing else — the channel is annotated by GAWP's
            // OWN measurement (`ComputedFamilies.pore`, four copies of the
            // signature ringing one axis) and that source had no opinion
            // here.
            //
            // The filter is the narrowest part of the pore and it sits at
            // the OUTER mouth: in every textbook figure of a K⁺ channel the
            // filter is at the top and the gate at the bottom. So the
            // direction is the filter's centroid seen from the protein's,
            // which is the one statement the annotation supports.
            return poreAxis(s, motifs: motifs)
        } else {
            return nil
        }
        guard !top.isEmpty, !bottom.isEmpty else { return nil }
        // **A GPCR'S AXIS COMES FROM ITS HELICES, NOT ITS LOOPS.**
        //
        // Marc asked for "TM helices vertical", and the first version
        // took the direction from the extracellular and intracellular
        // loop centroids instead. On 6CM4 that put the bundle on a
        // diagonal: it is a fusion construct, with BRIL replacing ICL3,
        // so the "intracellular" centroid sat wherever the fusion had
        // dragged it.
        //
        // The bundle's own long axis is what vertical means, and the
        // loops are reliable for one thing only — which end of it is up.
        if source == "GPCRdb" {
            return transmembraneAxis(s, motifs: motifs,
                                     top: top, bottom: bottom)
        }
        var topSum = SIMD3<Float>(), topCount = 0
        var lowSum = SIMD3<Float>(), lowCount = 0
        for (index, motif) in motifs.sorted(by: { $0.key < $1.key }) {
            guard index >= 0, index < s.residues.count,
                  let ca = alphaCarbon(of: index, in: s) else { continue }
            if top.contains(motif) { topSum += ca; topCount += 1 }
            else if bottom.contains(motif) { lowSum += ca; lowCount += 1 }
        }
        // **BOTH ENDS MUST BE PRESENT.** A kinase model containing only
        // its C-lobe has no "up" that this rule can state, and pointing
        // the camera at the centroid of nothing would be worse than
        // leaving the deposited frame alone.
        guard topCount > 0, lowCount > 0 else { return nil }
        let v = topSum / Float(topCount) - lowSum / Float(lowCount)
        let length = simd_length(v)
        // Two centroids on top of each other give a direction that is pure
        // rounding error.
        guard length > 1e-3 else { return nil }
        return v / length
    }

    /// **FROM THE MIDDLE OF THE CHANNEL OUT THROUGH THE FILTER.**
    ///
    /// The whole structure's CA centroid sits in the middle of the membrane
    /// span; the filter's sits at the outer mouth. The vector between them
    /// is the pore axis pointed the way a reader expects it, and it needs
    /// no second annotated region — which matters, because the pore family
    /// names exactly ONE region and a rule wanting two ends would never
    /// fire. (The kinase and GPCR branches above both need two, and that is
    /// why this is a branch rather than another entry in their tables.)
    /// **A DOUBLE HELIX STANDS ON ITS OWN AXIS.**
    ///
    /// Marc, 2026-12-23: *"The built-in 1bna structure should be vertically
    /// aligned with the DNA helical axis"*.
    ///
    /// The axis is the principal axis of the backbone phosphorus atoms. For
    /// a duplex this is exact rather than approximate: the two strands wind
    /// about one line, so the spread of their phosphates is longest along
    /// that line and roughly equal in the two perpendicular directions.
    /// 1BNA is 12 base pairs -- about 40 A along the axis against 20 A
    /// across -- so the separation is unambiguous.
    ///
    /// **P, NOT C1'.** The phosphates trace the backbone, a helix of fixed
    /// radius about the axis. The C1' atoms do too, but the bases lean in
    /// towards the axis and a sugar pucker moves with them, so a C1' cloud
    /// is both narrower and less even. Taking the one atom per nucleotide
    /// that is furthest from the axis and always at the same distance is
    /// what makes a short duplex measurable at all.
    ///
    /// **NOT FOR A SINGLE STRAND, A LOOP OR AN RNA FOLD**, which have no
    /// helical axis to speak of. The anisotropy test below is the guard:
    /// the long axis must be clearly longer than the next one, which a
    /// duplex passes and a folded RNA or a short hairpin does not. A
    /// structure that fails it keeps its deposited frame, as everything
    /// without an opinion does.
    ///
    /// The SIGN is the first strand read 5' to 3', so a duplex loads the
    /// same way every time rather than flipping between runs on the
    /// arbitrary sign an eigenvector comes back with.
    static func nucleicAxis(_ s: Structure) -> SIMD3<Float>? {
        var p: [SIMD3<Float>] = []
        var firstChain: Int? = nil
        var firstP: SIMD3<Float>? = nil, lastP: SIMD3<Float>? = nil
        for index in 0..<s.residues.count {
            let r = s.residues[index]
            guard isNucleotide(r, in: s) else { continue }
            guard let at = atom(named: "P", of: index, in: s) else { continue }
            p.append(at)
            if firstChain == nil { firstChain = r.chainIndex }
            if r.chainIndex == firstChain {
                if firstP == nil { firstP = at }
                lastP = at
            }
        }
        // Six phosphates is three base pairs: below that there is no helix
        // to measure and the principal axis is noise.
        guard p.count >= 6 else { return nil }
        var centroid = SIMD3<Float>()
        for q in p { centroid += q }
        centroid /= Float(p.count)
        // The covariance of the phosphate cloud. Its leading eigenvector is
        // the axis; the ratio of the first two eigenvalues is the test.
        var c = simd_float3x3(0)
        for q in p {
            let d = q - centroid
            c += simd_float3x3(d * d.x, d * d.y, d * d.z)
        }
        c *= 1 / Float(p.count)
        guard let (axis, first, second) = leadingAxis(c) else { return nil }
        // A duplex's long axis carries far more variance than its width.
        // A folded RNA or a single strand does not reach 2:1, and keeps the
        // frame it was deposited in.
        guard first > 2 * second else { return nil }
        guard let a = firstP, let b = lastP else { return nil }
        return simd_dot(axis, b - a) < 0 ? -axis : axis
    }

    /// Whether a residue is a nucleotide -- the entity's own declaration
    /// where the file makes one, the component name otherwise. The same two
    /// steps, in the same order, as `SelectionEngine.isPolymerNucleicAcid`:
    /// a structure the selection calls nucleic acid and this did not would
    /// be turned by a rule the user could not see.
    public static func isNucleotide(_ r: Residue, in s: Structure) -> Bool {
        if let e = s.entities[r.entityID] {
            guard e.type == .polymer else { return false }
            if let kind = e.polymerKind { return kind.isNucleicAcid }
        }
        return ComponentRef.nucleotides.contains(r.compID)
    }

    static func atom(named name: String, of residue: Int, in s: Structure)
        -> SIMD3<Float>? {
        let r = s.residues[residue]
        for a in r.atoms where a >= 0 && a < s.atomCount {
            if s.atomName(a) == name {
                return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            }
        }
        return nil
    }

    /// The leading eigenvector of a symmetric 3x3, with the two largest
    /// eigenvalues. Power iteration with a deflation step: thirty rounds is
    /// far more than a covariance this well separated needs, and the
    /// alternative -- a closed form for the cubic -- is a great deal of
    /// code for a number used twice.
    static func leadingAxis(_ m: simd_float3x3)
        -> (SIMD3<Float>, Float, Float)? {
        func iterate(_ a: simd_float3x3, from v0: SIMD3<Float>)
            -> (SIMD3<Float>, Float)? {
            var v = v0
            for _ in 0..<30 {
                let w = a * v
                let n = simd_length(w)
                guard n > 1e-12 else { return nil }
                v = w / n
            }
            return (v, simd_dot(v, a * v))
        }
        // Three starts, because a single fixed start can be orthogonal to
        // the axis it is looking for and converge on nothing.
        var best: (SIMD3<Float>, Float)? = nil
        for seed in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0),
                     SIMD3<Float>(0, 0, 1)] {
            guard let r = iterate(m, from: seed) else { continue }
            if best == nil || r.1 > best!.1 { best = r }
        }
        guard let (axis, first) = best, first > 1e-6 else { return nil }
        // Deflate and repeat for the second axis, which is what says
        // whether the first one means anything.
        let d = simd_float3x3(axis * axis.x, axis * axis.y, axis * axis.z)
        let m2 = m - d * first
        var second: Float = 0
        for seed in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0),
                     SIMD3<Float>(0, 0, 1)] {
            if let r = iterate(m2, from: seed) { second = max(second, r.1) }
        }
        return (simd_normalize(axis), first, max(second, 0))
    }

    /// **THE Y OF AN ANTIBODY, pointed from the Fc towards the CDRs.**
    ///
    /// **ONLY WHEN THE ANTIBODY IS THE SUBJECT.** 6XOX is a GPCR complex
    /// with a Fab in it, and GAWP annotates that Fab — the entry's
    /// computed family reads `Fv (IMGT) + charge-relay triad`. Standing
    /// that structure on its antibody would turn a receptor to suit an
    /// accessory, so the Fv chains must be at least half of what is
    /// there. An intact IgG is all of it; 6XOX's Fab is a quarter and
    /// keeps the receptor's own frame.
    static func fvAxis(_ s: Structure, motifs: [Int: String])
        -> SIMD3<Float>? {
        var cdr = SIMD3<Float>(), cdrCount = 0
        var all = SIMD3<Float>(), allCount = 0
        var fvChains = Set<Int>()
        for index in 0..<s.residues.count {
            guard let ca = alphaCarbon(of: index, in: s) else { continue }
            all += ca; allCount += 1
            guard let name = motifs[index], name.hasPrefix("CDR-")
            else { continue }
            cdr += ca; cdrCount += 1
            fvChains.insert(s.residues[index].chainIndex)
        }
        // Six CDRs is one Fv; fewer than three is not an antibody standing
        // up, it is a fragment.
        guard cdrCount >= 10, allCount > cdrCount else { return nil }
        var inFv = 0
        for index in 0..<s.residues.count
        where fvChains.contains(s.residues[index].chainIndex) {
            if alphaCarbon(of: index, in: s) != nil { inFv += 1 }
        }
        guard inFv * 2 >= allCount else { return nil }
        let v = cdr / Float(cdrCount) - all / Float(allCount)
        let length = simd_length(v)
        guard length > 1e-3 else { return nil }
        return v / length
    }

    static func poreAxis(_ s: Structure,
                         motifs: [Int: String]) -> SIMD3<Float>? {
        var filter = SIMD3<Float>(), filterCount = 0
        var all = SIMD3<Float>(), allCount = 0
        for index in 0..<s.residues.count {
            guard let ca = alphaCarbon(of: index, in: s) else { continue }
            all += ca; allCount += 1
            if motifs[index] != nil { filter += ca; filterCount += 1 }
        }
        guard filterCount > 0, allCount > filterCount else { return nil }
        let v = filter / Float(filterCount) - all / Float(allCount)
        let length = simd_length(v)
        guard length > 1e-3 else { return nil }
        return v / length
    }

    /// **THE TM BUNDLE'S LONG AXIS, pointed towards the extracellular
    /// side.**
    ///
    /// The axis is the principal axis of the CA atoms of every segment
    /// named `TM…`: seven roughly parallel helices, so their combined
    /// spread is longest along the membrane normal. A fusion protein in a
    /// loop contributes nothing, because it is in no TM segment.
    ///
    /// The SIGN is then taken from the loops — the only thing they are
    /// needed for, and the one thing they are reliable for, since an
    /// extracellular loop is extracellular however the construct was
    /// engineered.
    static func transmembraneAxis(_ s: Structure, motifs: [Int: String],
                                  top: Set<String>, bottom: Set<String>)
        -> SIMD3<Float>? {
        var helix: [SIMD3<Float>] = []
        var topSum = SIMD3<Float>(), topCount = 0
        var lowSum = SIMD3<Float>(), lowCount = 0
        for (index, segment) in motifs.sorted(by: { $0.key < $1.key }) {
            guard index >= 0, index < s.residues.count,
                  let ca = alphaCarbon(of: index, in: s) else { continue }
            if segment.hasPrefix("TM") { helix.append(ca) }
            if top.contains(segment) { topSum += ca; topCount += 1 }
            else if bottom.contains(segment) { lowSum += ca; lowCount += 1 }
        }
        // Three CAs cannot describe a bundle, and both ends must exist
        // for the sign to mean anything.
        guard helix.count >= 12, topCount > 0, lowCount > 0 else {
            return nil
        }
        guard let axis = principalAxis(helix) else { return nil }
        let towards = topSum / Float(topCount) - lowSum / Float(lowCount)
        // Point it extracellular-ward. The axis from an eigenvector has
        // an arbitrary sign, and half the time that is upside down.
        return simd_dot(axis, towards) < 0 ? -axis : axis
    }

    /// The direction of greatest spread, by power iteration on the
    /// covariance matrix.
    ///
    /// Deterministic: a fixed start vector and a fixed iteration count,
    /// because a figure that came up differently on different runs is a
    /// defect this project has shipped before.
    static func principalAxis(_ points: [SIMD3<Float>]) -> SIMD3<Float>? {
        guard points.count >= 3 else { return nil }
        var centre = SIMD3<Float>()
        for p in points { centre += p }
        centre /= Float(points.count)
        var c = simd_float3x3(0)
        for p in points {
            let d = p - centre
            c.columns.0 += d * d.x
            c.columns.1 += d * d.y
            c.columns.2 += d * d.z
        }
        var v = simd_normalize(SIMD3<Float>(1, 1, 1))
        for _ in 0..<64 {
            let next = c * v
            let n = simd_length(next)
            guard n > 1e-12 else { return nil }
            v = next / n
        }
        return v
    }

    /// The CA of a residue, or nil where it was not modelled.
    static func alphaCarbon(of residue: Int, in s: Structure)
        -> SIMD3<Float>? {
        let r = s.residues[residue]
        for a in r.atoms where a >= 0 && a < s.atomCount {
            if s.atomName(a) == "CA" {
                return SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])
            }
        }
        return nil
    }

    /// **THE CAMERA ORIENTATION THAT PUTS THAT DIRECTION UP THE SCREEN.**
    ///
    /// The camera's `up` is `orientation` acting on +Y, so the rotation
    /// wanted is the one carrying +Y onto the molecular direction. The
    /// shortest such rotation is used: it leaves the view as close to the
    /// deposited frame as the constraint allows, so a reader who knows the
    /// entry still recognises it.
    ///
    /// For a GPCR this is also what "TM helices vertical" asks for — the
    /// extracellular-to-intracellular direction IS the bundle axis — so
    /// one rule serves both of Marc's cases rather than two that could
    /// disagree.
    public static func orientation(_ s: Structure) -> simd_quatf? {
        guard let up = upDirection(s) else { return nil }
        let y = SIMD3<Float>(0, 1, 0)
        let dot = simd_dot(y, up)
        // Already upright: no rotation rather than a near-identity one
        // built from a degenerate axis.
        if dot > 0.9999 { return simd_quatf(angle: 0, axis: y) }
        // Upside down: the shortest rotation is undefined (every axis in
        // the plane turns it), so pick one explicitly.
        if dot < -0.9999 {
            return simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 0, 1))
        }
        let axis = simd_normalize(simd_cross(y, up))
        return simd_quatf(angle: acos(max(-1, min(1, dot))), axis: axis)
    }
}

extension Structure {
    /// Apply a fetched annotation: the residue map AND the database that
    /// named it, together.
    ///
    /// **BECAUSE SETTING ONE WITHOUT THE OTHER IS SILENT.** Both store-shot
    /// annotate paths — `gawp-cli`'s `--annotate` and the app's — assigned
    /// `motifs` alone. Nothing failed: the figure coloured correctly, the
    /// selection engine answered, the gate was green. But `motifSource`
    /// was nil, so `LoadOrientation.upDirection` fell through every branch
    /// and returned nil, and the website's 7LCJ was published lying on its
    /// side under a caption promising its extracellular domain was at the
    /// top. The legend read `motifs` where it should have read
    /// `GPCRdb motifs` — the one visible symptom, and it reads like a
    /// style choice.
    ///
    /// `MMCIFReader` and `PDBReader` already set both, each with a comment
    /// recording the same bug found a different way. This is the third
    /// time, so it stops being a thing callers remember.
    public mutating func apply(
        annotation: (motifs: [Int: String], source: String)
    ) {
        guard !annotation.motifs.isEmpty else { return }
        motifs = annotation.motifs
        motifSource = annotation.source
    }
}

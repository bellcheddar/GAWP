import Foundation
import simd
import GAWPData

/// WHERE A LABEL GOES ON SCREEN.
///
/// `label residues 42 to 45 with their names` works today — but only in a PDF
/// export, which reports "4 of 4 residues named · all labels legible". **The
/// live viewport drew none of them.** So the one surface where a user decides
/// whether a label is in the right place was the one surface that did not show
/// it, and the only way to find out was to export and open the file.
///
/// IN THE MODEL, NOT THE APP. The app decides nothing the models already
/// decide, and "where does this residue appear on screen" is arithmetic with
/// one right answer — which also makes it testable, where a computation buried
/// in a SwiftUI body is not.
public enum ViewportLabels {

    /// A label and the fraction of the viewport it sits at.
    ///
    /// FRACTIONS, not pixels: the placement is independent of the drawable
    /// size, so the same answer serves a window, a Retina backing store and a
    /// 300 dpi export without three versions of the arithmetic.
    ///
    /// `x` runs 0 at the left edge to 1 at the right; `y` runs 0 at the TOP,
    /// matching how a view lays out rather than how clip space works, because
    /// every consumer of this is a view.
    public struct Placed: Sendable, Equatable {
        public let text: String
        public let x: Double
        public let y: Double
        /// Distance from the eye, so the nearest can be drawn last and land
        /// on top of the ones behind it.
        public let depth: Double
        public let residue: Int

        public init(text: String, x: Double, y: Double,
                    depth: Double, residue: Int) {
            self.text = text; self.x = x; self.y = y
            self.depth = depth; self.residue = residue
        }
    }

    /// Where each residue's label belongs, nearest last.
    ///
    /// A residue **behind the camera** is dropped. That is not an omission to
    /// apologise for: `clip.w <= 0` projects to a point mirrored onto the
    /// opposite side of the screen, so keeping it would put a label somewhere
    /// the residue visibly is not — a confident wrong answer, which is worse
    /// than a missing one.
    ///
    /// Nothing else is dropped. Labels that overlap are left overlapping: the
    /// user asked for these residues to be named, and quietly naming fewer of
    /// them than were asked for is exactly the silent shortfall §9 refuses.
    /// Rotating separates them; a label that was never drawn tells no one
    /// anything.
    /// Labels at points that are not a residue's anchor: an atom, the
    /// centre of a chain, the centre of a selection. The same projection
    /// as the residue labels below, so the two sit in one coordinate
    /// system; `residue` is a negative index, which no residue has, so a
    /// view keying on it never confuses the two.
    public static func place(points: [(SIMD3<Float>, String)],
                             camera: Camera, aspect: Float) -> [Placed] {
        guard !points.isEmpty else { return [] }
        let vp = camera.viewProjection(aspect: aspect)
        var out: [Placed] = []
        for (k, point) in points.enumerated() {
            let clip = vp * SIMD4<Float>(point.0, 1)
            guard clip.w > 0 else { continue }
            let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
            out.append(Placed(text: point.1,
                              x: Double((ndc.x + 1) / 2),
                              y: Double((1 - ndc.y) / 2),
                              depth: Double(ndc.z),
                              residue: -(k + 1)))
        }
        return out.sorted { $0.depth > $1.depth }
    }

    public static func place(residues: [Int], in s: Structure,
                             camera: Camera, aspect: Float) -> [Placed] {
        guard !residues.isEmpty else { return [] }
        let vp = camera.viewProjection(aspect: aspect)
        let caID = s.atomNames.firstIndex(of: "CA").map { Int32($0) }
        var out: [Placed] = []
        for r in residues where r >= 0 && r < s.residueCount {
            guard let p = anchor(of: r, in: s, caID: caID) else { continue }
            let clip = vp * SIMD4<Float>(p, 1)
            guard clip.w > 0 else { continue }
            let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
            // NDC y runs upward and the view's runs down, so it is flipped
            // once, here, rather than in each caller — which is how a sign
            // error becomes two sign errors that cancel in one place only.
            out.append(Placed(text: label(of: r, in: s),
                              x: Double((ndc.x + 1) / 2),
                              y: Double((1 - ndc.y) / 2),
                              // **`clip.w` IS THE CONSTANT 1 WHEN
                              // ORTHOGRAPHIC**, which is what the script path
                              // and the app both render with, so the eye
                              // distance gave this sort no key at all on the
                              // figures GAWP actually makes. `ndc.z` is
                              // defined under both projections, and is what
                              // `placeAnnotations` below already used — one
                              // field named `depth`, now one quantity in it.
                              // See `LabelDepthOrderTests`.
                              depth: Double(ndc.z),
                              residue: r))
        }
        // Far to near, so a nearer label draws over one further away. The
        // opposite order puts the label of a buried residue on top of the one
        // in front of it, which reads as the wrong residue being named.
        return out.sorted { $0.depth > $1.depth }
    }

    /// The label text: the residue under AUTHOR numbering.
    ///
    /// §9.1 makes the frame load-bearing, and a label is the single place a
    /// figure states a residue identity in words. A label-sequence number put
    /// where a reader expects an author one is a caption citing the wrong
    /// residue, silently.
    /// **A SPACE BETWEEN THE CODE AND THE NUMBER.** Marc, 2026-12-17:
    /// *"Label the residue in three-letter code format with a number, eg.,
    /// 'ARG 45'"*. It read `ARG45/A`, which is the PDB's own column layout
    /// and not how anyone writes a residue in a sentence.
    ///
    /// **THE CHAIN STAYS.** Marc's example names no chain, and on 1ATP —
    /// his own example structure — chains A, E and I each have a residue 45,
    /// so a bare `ARG 45` would be three labels claiming to be the same
    /// residue. §9.1 makes the author frame load-bearing and a label is the
    /// one place a figure states a residue identity in words, so dropping
    /// the only part that disambiguates it is the kind of confident wrong
    /// answer R2 forbids. If the chain is unwanted on single-chain figures
    /// that is a rule about when to show it, not about the format, and it
    /// belongs here as one.
    public static func label(of r: Int, in s: Structure) -> String {
        let res = s.residues[r]
        let chain = s.chains[Int(res.chainIndex)].authAsymID
        guard let n = res.authSeqID else {
            // No author number, so none is invented. Naming the compound and
            // the chain says exactly what is known.
            return "\(res.compID)/\(chain)"
        }
        return "\(res.compID) \(n)/\(chain)"
    }

    /// **HOW FAR A LABEL SITS FROM THE ATOM IT NAMES**, in points.
    ///
    /// Marc, 2026-12-17: *"place the label next to the C-alpha with suitable
    /// padding"*. The app's overlay called `.position(x:y:)` with the anchor
    /// itself, which centres the label's filled box ON the Cα — so the label
    /// covered the atom it was pointing at, and over a cartoon it covered the
    /// ribbon too.
    ///
    /// **THE EXPORT HAD ALWAYS DONE IT RIGHT**, which is how the two could
    /// disagree for as long as they did: `LabelRenderer.draw` has lifted its
    /// text by `size * 0.6` and drawn a halo rather than a box since the file
    /// was written. Two renderers of one thing, one of them correct — the
    /// repository's standing defect, and the reason the arithmetic now lives
    /// here where both can ask.
    ///
    /// Half the box clears the anchor and the gap is what is left over, so a
    /// label's near edge is exactly `gap` points from the Cα whatever the
    /// type size is. A constant offset would overlap at 15 pt and float away
    /// at 7.
    public static let labelGap: Double = 4

    /// The lift that puts a box of this height `gap` points clear of its
    /// anchor.
    public static func lift(labelHeight: Double,
                            gap: Double = labelGap) -> Double {
        labelHeight / 2 + gap
    }

    /// Where a label's CENTRE goes, in view points.
    ///
    /// Horizontally centred on the anchor and lifted above it — the same
    /// placement `LabelRenderer` uses for the exported figure, so the screen
    /// and the file name the residue in the same place.
    ///
    /// Takes the viewport in points rather than a `Placed` fraction times a
    /// size at the call site, because that multiplication plus an offset IS
    /// the thing that was wrong, and arithmetic in a SwiftUI body is
    /// arithmetic no test can reach.
    public static func screenPoint(_ p: Placed,
                                   width: Double, height: Double,
                                   labelHeight: Double,
                                   gap: Double = labelGap)
        -> (x: Double, y: Double) {
        (x: width * p.x,
         y: height * p.y - lift(labelHeight: labelHeight, gap: gap))
    }

    /// The point a label points at: the Cα, or the residue's centroid.
    ///
    /// The Cα rather than the centroid wherever there is one, because that is
    /// where the cartoon actually runs — a label anchored to the centroid of a
    /// long sidechain floats off the ribbon it is naming.
    /// **PUBLIC SINCE 2026-12-17, so the pivot centres where the label
    /// points.** Concept D's double-tap re-centres the view on a residue,
    /// and "the residue" has to mean the same point to both — a pivot on the
    /// centroid under a label on the Cα would put the swing centre visibly
    /// off the thing it is named for on any long sidechain. One answer, two
    /// readers, which is the rule this file's own `screenPoint` was made
    /// public for a week earlier.
    public static func anchor(of r: Int, in s: Structure,
                              caID: Int32?) -> SIMD3<Float>? {
        let res = s.residues[r]
        guard !res.atoms.isEmpty else { return nil }
        if let caID {
            for i in res.atoms where s.atoms.nameID[i] == caID {
                return SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
            }
        }
        var sum = SIMD3<Float>(repeating: 0)
        for i in res.atoms {
            sum += SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i])
        }
        return sum / Float(res.atoms.count)
    }

    /// **THE NEXT RESIDUE ALONG THAT CAN BE CENTRED ON**, at or after
    /// `from`, with the point to centre on — what the space key steps
    /// through.
    ///
    /// Here rather than in `GAWPApp` because the app target is not
    /// testable: `PivotAnchorTests`' own header says so, and the two
    /// behaviours below are the only ones in the step with a bug to find.
    /// The app keeps the cursor and writes the sentence; this decides which
    /// residue is next.
    ///
    /// **AN ATOMLESS RESIDUE IS STEPPED OVER.** `anchor(of:)` returns nil
    /// for a residue with no atoms, and a caller that treated that as the
    /// end of the walk would park on the first such residue in the file and
    /// never move again — space becoming a dead key with nothing on screen
    /// to explain it. Structures carry these: a chain terminator or an
    /// unmodelled gap is a residue record with an empty atom list.
    ///
    /// **AND THE WALK STOPS, RATHER THAN WRAPPING.** nil at the end of the
    /// chain, so one press at the C-terminus does nothing instead of flying
    /// the camera back to the N-terminus, which reads as a bug the first
    /// time it happens.
    public static func nextAnchored(
        from: Int, in s: Structure, caID: Int32?
    ) -> (residue: Int, point: SIMD3<Float>)? {
        var r = max(0, from)
        while r < s.residueCount {
            if let p = anchor(of: r, in: s, caID: caID) { return (r, p) }
            r += 1
        }
        return nil
    }

    /// The `CA` name id for this structure, or nil when it has none.
    ///
    /// Exposed with `anchor` so a caller cannot look it up differently:
    /// `s.atomNames.firstIndex(of: "CA")` appears twice in this file already
    /// and a third copy in the app would be the two-sources defect in its
    /// purest form.
    public static func alphaCarbonID(in s: Structure) -> Int32? {
        s.atomNames.firstIndex(of: "CA").map { Int32($0) }
    }
}

public extension ViewportLabels {

    /// **Annotations, drawn ON THE MOLECULE.**
    ///
    /// `annotate residues 44 to 50 of chain A as the hydrophobic patch`
    /// recorded a frozen assertion, added a lane to the sequence ribbon, and
    /// DREW NOTHING IN THE VIEWPORT. The annotation is the user's own claim
    /// about the structure — `ANNOTATION.md` §2 calls these the most valuable
    /// annotations a figure carries — and it appeared only as a coloured
    /// stripe under the molecule, 1,200 pixels from the thing it names.
    ///
    /// ONE LABEL PER ANNOTATION, not one per residue. A seven-residue patch
    /// is one claim; seven copies of "the hydrophobic patch" stacked on top
    /// of each other is the overlapping clutter §7.3 exists to prevent.
    ///
    /// The anchor is the residue NEAREST THE GROUP'S CENTROID rather than the
    /// centroid itself, so the label sits on the molecule instead of floating
    /// in the solvent in front of it — which is what a mean position does for
    /// anything curved, and a patch on a globular protein always is.
    /// **A SITE WITH A SUBJECT IS MARKED ON ITS SUBJECT.**
    ///
    /// The rule below — the residue nearest the group's mean — is right for
    /// a patch, which has no single thing in it, and WRONG for a metal
    /// site, whose whole content is "a metal is here". 1BL8's K403 is held
    /// by eight donors drawn from four symmetric chains, so their mean is
    /// on the pore axis and the residue nearest it is a protein residue
    /// most of a turn away. The `M` disc landed there while the potassium's
    /// own label sat correctly on the ion, and the two disagreed by most of
    /// the viewport: *"the metal label on K 403 … is displaced and not on
    /// the metal"*, Marc, 2026-12-14.
    ///
    /// `DerivedAnnotation.subject` names exactly the kinds this applies to
    /// — `.metalSite` and `.ligandContact`, "the kinds whose residues are
    /// defined by a distance to something" — and for both of them the
    /// subject is `residues[0]`.
    static func placeAnnotations(
        _ annotations: [(text: String, residues: [Int])],
        in s: Structure, camera: Camera, aspect: Float) -> [Placed] {
        placeAnnotations(annotations.map { ($0.text, $0.residues, nil) },
                         in: s, camera: camera, aspect: aspect)
    }

    static func placeAnnotations(
        _ annotations: [(text: String, residues: [Int], anchor: Int?)],
        in s: Structure, camera: Camera, aspect: Float) -> [Placed] {
        let caID = s.atomNames.firstIndex(of: "CA").map { Int32($0) }
        let vp = camera.viewProjection(aspect: aspect)
        var out: [Placed] = []
        for a in annotations {
            let valid = a.residues.filter { $0 >= 0 && $0 < s.residueCount }
            guard !valid.isEmpty else { continue }
            var points: [(Int, SIMD3<Float>)] = []
            for r in valid {
                if let p = anchor(of: r, in: s, caID: caID) {
                    points.append((r, p))
                }
            }
            guard !points.isEmpty else { continue }
            var mean = SIMD3<Float>(repeating: 0)
            for (_, p) in points { mean += p }
            mean /= Float(points.count)
            var best = points[0]
            if let want = a.anchor,
               let fixed = points.first(where: { $0.0 == want }) {
                // The subject itself, and no search: the mark names it.
                best = fixed
            } else {
                var bestD = Float.greatestFiniteMagnitude
                for (r, p) in points {
                    let d = simd_length_squared(p - mean)
                    if d < bestD { bestD = d; best = (r, p) }
                }
            }
            let clip = vp * SIMD4<Float>(best.1, 1)
            guard clip.w > 0 else { continue }
            let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
            let x = Double((ndc.x + 1) / 2)
            let y = Double((1 - ndc.y) / 2)
            // OFF SCREEN IS NOT DRAWN. An annotation whose anchor has been
            // rotated behind the molecule or out of frame would otherwise
            // pin its pill to the window edge, naming something the reader
            // cannot see — seen for real at y = -0.72, a pill sitting above
            // the top of the viewport.
            guard x > -0.02, x < 1.02, y > -0.02, y < 1.02 else { continue }
            out.append(Placed(text: a.text, x: x, y: y,
                              depth: Double(ndc.z),
                              residue: best.0))
        }
        // Nearest last, so a nearer annotation draws over a farther one.
        return out.sorted { $0.depth > $1.depth }
    }
}

/// **A MEASUREMENT, DRAWN.** `INTERFACE.md` open item 8.
///
/// `measure the distance between residue 10 of chain A and residue 20 of
/// chain A` reported `27.47 Å · centroid to centroid` and the figure showed
/// nothing; `measure hydrogen bonds between the ligand and those sidechains`
/// on 1ATP reported fifteen bonds and drew none. Two types already expected
/// this — `MeasuredPair` says it is "for drawing a dashed line between two
/// atoms", and `FigureContent.measurementLine` is classified `.vector` for
/// export beside cartoon and label — and nothing consumed either.
///
/// For a binding-site figure this is the difference between GAWP and PyMOL
/// in the one place a reviewer looks.
///
/// **NOT DEPTH-TESTED, AND SAID SO.** PyMOL draws its distance lines in the
/// scene, so the protein hides the far ones. These are placed the way the
/// residue labels are placed — projected to the viewport and drawn over it —
/// so a line whose midpoint is behind the molecule is still visible. That is
/// the labels' existing behaviour and this matches it rather than inventing a
/// second rule; a depth-tested primitive is a renderer change and is recorded
/// as still open.
public enum MeasurementLines {

    /// One line to draw: both ends and the midpoint, in viewport fractions.
    public struct Placed: Sendable, Equatable {
        public let ax: Double, ay: Double
        public let bx: Double, by: Double
        /// What to typeset at the midpoint, already formatted.
        public let text: String
        /// Distance from the eye at the midpoint, so the nearest draws last.
        public let depth: Double
        /// **The midpoint's NORMALISED DEVICE depth, in [0, 1].**
        ///
        /// `depth` above orders the lines against each other; this is the
        /// only one that can be compared with a rendered frame's depth
        /// buffer, which `ImpostorRenderer.Frame` documents as "normalised
        /// device depth in [0, 1]; 1 where nothing was drawn". Projected from
        /// the WORLD midpoint rather than averaged from the two ends, because
        /// a perspective divide is not linear and the average of two NDC
        /// depths is not the depth of the middle.
        ///
        /// Defaults to 0 — the near plane, which no scene depth can be in
        /// front of — so a `Placed` built without one is never treated as
        /// hidden. An unset depth must not be able to claim occlusion.
        public var ndcDepth: Double = 0

        public var midX: Double { (ax + bx) / 2 }
        public var midY: Double { (ay + by) / 2 }

        public init(ax: Double, ay: Double, bx: Double, by: Double,
                    text: String, depth: Double, ndcDepth: Double = 0) {
            self.ax = ax; self.ay = ay
            self.bx = bx; self.by = by
            self.text = text
            self.depth = depth
            self.ndcDepth = ndcDepth
        }
    }

    /// **A WHOLE RESULT, PAIRS OR ENDPOINTS.**
    ///
    /// A hydrogen-bond measurement is fifteen atom pairs; a distance
    /// between two residues is one line between two CENTROIDS and no atom
    /// pair at all. Both are "a measurement to draw", and a caller that
    /// had to know which kind it held would get it wrong for exactly the
    /// case this was written for — measured: `measure the distance
    /// between residue 10 and residue 30` reported one result with zero
    /// pairs, so the first version of this drew nothing.
    public static func place(_ results: [MeasureResult], in s: Structure,
                             camera: Camera, aspect: Float) -> [Placed] {
        var out: [Placed] = []
        for r in results {
            let unit = r.kind == .angle ? "°" : "Å"
            out += place(r.pairs, in: s, camera: camera,
                         aspect: aspect, unit: unit)
            guard r.pairs.isEmpty, r.endpoints.count == 2,
                  let v = r.value else { continue }
            let vp = camera.viewProjection(aspect: aspect)
            guard let a = project(r.endpoints[0], vp),
                  let b = project(r.endpoints[1], vp),
                  let mid = project((r.endpoints[0] + r.endpoints[1]) / 2, vp)
            else { continue }
            out.append(Placed(ax: a.x, ay: a.y, bx: b.x, by: b.y,
                              text: format(v, unit: unit),
                              depth: (a.z + b.z) / 2,
                              ndcDepth: mid.ndcZ))
        }
        // Sorted on `ndcDepth`: `depth` is `clip.w`, the constant 1 under
        // the orthographic projection every exported figure uses.
        return out.sorted { $0.ndcDepth > $1.ndcDepth }
    }

    /// Project each pair's two atoms.
    ///
    /// **A PAIR WITH EITHER END BEHIND THE CAMERA IS DROPPED.** The
    /// perspective divide flips such a point to the opposite side, so the
    /// line would cross the whole viewport to somewhere it does not go —
    /// a drawn measurement that is simply wrong, which is worse than an
    /// absent one.
    public static func place(_ pairs: [MeasuredPair], in s: Structure,
                             camera: Camera, aspect: Float,
                             unit: String = "Å") -> [Placed] {
        guard !pairs.isEmpty else { return [] }
        let vp = camera.viewProjection(aspect: aspect)
        var out: [Placed] = []
        for p in pairs {
            guard p.a >= 0, p.a < s.atomCount,
                  p.b >= 0, p.b < s.atomCount else { continue }
            let wa = SIMD3<Float>(s.atoms.x[p.a], s.atoms.y[p.a], s.atoms.z[p.a])
            let wb = SIMD3<Float>(s.atoms.x[p.b], s.atoms.y[p.b], s.atoms.z[p.b])
            guard let a = project(wa, vp), let b = project(wb, vp) else {
                continue
            }
            out.append(Placed(ax: a.x, ay: a.y, bx: b.x, by: b.y,
                              text: format(p.value, unit: unit),
                              depth: (a.z + b.z) / 2,
                              ndcDepth: project((wa + wb) / 2, vp)?.ndcZ ?? 0))
        }
        // Nearest last, so a close measurement lands on top of a far one —
        // the rule the labels already follow.
        // Sorted on `ndcDepth`: `depth` is `clip.w`, the constant 1 under
        // the orthographic projection every exported figure uses.
        return out.sorted { $0.ndcDepth > $1.ndcDepth }
    }

    /// Two decimals for an ångström, one for a degree: the precision a
    /// crystallographer writes, not the precision a Float can hold.
    public static func format(_ value: Float, unit: String) -> String {
        unit == "°" ? String(format: "%.1f°", value)
                    : String(format: "%.2f %@", value, unit)
    }

    /// **THE NDC DEPTH WAS COMPUTED AND THROWN AWAY.** `ndc.z` is in the
    /// same divide as x and y, and it is the only thing a depth buffer can
    /// be compared against — `z` here is `clip.w`, the EYE DISTANCE, which
    /// orders the lines among themselves and says nothing about the
    /// molecule. Both are returned now, named for which is which.
    /// **THE LINES THE MOLECULE HIDES — `INTERFACE.md` open item 8.**
    ///
    /// The item says it plainly: *"a line whose midpoint is behind the
    /// molecule is still visible. PyMOL draws its distance lines in the
    /// scene."* These are placed like the residue labels — projected to the
    /// viewport and drawn over it — so nothing ever consulted the depth the
    /// renderer had already produced.
    ///
    /// This is a PER-LINE test at the midpoint, not PyMOL's per-pixel one. It
    /// answers exactly the case the item describes and nothing more: a line
    /// crossing in front of the molecule at one end and behind it at the
    /// other is still drawn whole. A per-pixel test is a depth-tested
    /// primitive in the scene, which is the renderer change the item defers.
    ///
    /// `bias` is in NDC depth, so it scales with the frustum rather than with
    /// one molecule's size. The default is measured rather than chosen: see
    /// `MeasurementOcclusionTests`, which counts how many of 1ATP's real
    /// hydrogen-bond lines each value hides.
    public static func unoccluded(_ lines: [Placed], depth: [Float],
                                  width: Int, height: Int,
                                  bias: Double = 0.002) -> [Placed] {
        guard width > 0, height > 0, depth.count >= width * height
        else { return lines }
        return lines.filter { line in
            let px = Int((line.midX * Double(width)).rounded())
            let py = Int((line.midY * Double(height)).rounded())
            // Off-frame: nothing was drawn there to hide it.
            guard px >= 0, px < width, py >= 0, py < height else { return true }
            let scene = Double(depth[py * width + px])
            // 1 means nothing was drawn — empty background hides nothing.
            guard scene < 1 else { return true }
            return line.ndcDepth <= scene + bias
        }
    }

    private static func project(_ w: SIMD3<Float>, _ vp: simd_float4x4)
        -> (x: Double, y: Double, z: Double, ndcZ: Double)? {
        let clip = vp * SIMD4<Float>(w, 1)
        guard clip.w > 0 else { return nil }
        let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
        return (Double((ndc.x + 1) / 2), Double((1 - ndc.y) / 2),
                Double(clip.w), Double(ndc.z))
    }
}

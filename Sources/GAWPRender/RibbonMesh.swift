// The swept-quad ribbon mesh (`RENDERER.md`, task 2.3).
//
// Unlike atoms and bonds, a ribbon is genuinely swept geometry rather than an
// impostor: its cross-section varies along the curve (a helix is flat, a loop
// is round, a strand grows an arrowhead), and there is no closed-form surface to
// intersect. It is also cheap — a 450-residue chain is about 14k vertices,
// against 3,800 atoms needing their own impostors — so the mesh is built on the
// CPU and uploaded once per topology change.
//
// The cross-section is a box, not a flat strip. A zero-thickness ribbon
// disappears edge-on and lights wrongly from behind, which is why PyMOL's
// `ribbon` reads as thin and its `cartoon` does not.

import Foundation
import Metal
import simd
import GAWPData
import GAWPStyle

public final class RibbonMesh {
    public let device: MTLDevice
    public private(set) var vertexCount: Int = 0
    public private(set) var indexCount: Int = 0

    /// Interleaved: float4 (position.xyz, colourIndex) + float4 (normal.xyz, 0).
    public private(set) var vertices: MTLBuffer?
    public private(set) var indices: MTLBuffer?

    public static let bytesPerVertex = 32

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
    }

    /// The cross-section at one sample, in order so that consecutive samples
    /// can be stitched without a twist.
    ///
    /// **This returned FOUR CORNERS until 2026-11-20** — a box extruded along
    /// the spline, with hard 90° edges running its whole length, which is the
    /// jaggedness the G4 figure review found. It is now a superellipse of
    /// `sides` points, with `RibbonProfile.profileExponent` deciding how round:
    /// e = 2 for a loop or tube (which have equal width and thickness and were
    /// being drawn as square prisms), e ≈ 5 for the rounded-rectangle helices
    /// and strands every other viewer draws.
    ///
    /// `sides` is a parameter rather than a constant because the vector
    /// exporter and the raster mesh share this function deliberately, and a
    /// figure whose PDF and PNG disagree is worse than one that only
    /// rasterises. Both get the same ring.
    /// Internal rather than private so the VECTOR exporter uses this exact
    /// function. A PDF cartoon built from a second copy of this geometry
    /// would drift from the raster one the first time either was touched, and
    /// a figure whose vector and raster forms disagree is worse than one that
    /// only rasterises.
    /// 16 sides: enough that the silhouette reads as curved at figure
    /// resolution, cheap enough that 6VXX's 23,076 samples cost 369k vertices.
    public static let defaultSides = 16

    /// The outward normals of a superellipse cross-section.
    ///
    /// **THE GRADIENT OF THE IMPLICIT FORM, NOT THE RADIAL DIRECTION.**
    ///
    /// The mesh took its normal as `normalize(corner − centre)` — the way out
    /// from the axis. That is correct only for a circle. For the squared-off
    /// section a ribbon actually uses, the surface normal of
    /// `|x/w|^e + |y/h|^e = 1` is its gradient:
    ///
    ///     n ∝ ( sign(x)·|x/w|^(e−1) / w ,  sign(y)·|y/h|^(e−1) / h )
    ///
    /// Using the radial direction instead lights a flat slab as though it
    /// were still round: the broad face picks up a gradient across it that
    /// belongs to a cylinder, so the ribbon shades like a tube regardless of
    /// its actual shape. **That is most of what made Marc call the ribbons
    /// sausages**, and no change to the section's outline could fix it,
    /// because the outline was never the thing being shaded.
    ///
    /// Found in Marc's own ButtFold, which states it as design point 4 and
    /// had solved it before I started.
    static func crossSectionNormals(_ s: RibbonSample, style: Style,
                                    arrows: Bool,
                                    sides: Int = RibbonMesh.defaultSides,
                                    dimensions: (Float, Float)? = nil)
        -> [SIMD3<Float>] {
        // The arrowhead blends into the loop it runs into — width,
        // thickness AND profile — so its last ring is the tube's first and
        // there is no second arrow flaring off the tip. See
        // `RibbonProfile.arrowProfile`.
        let shape = RibbonProfile.arrowProfile(
            style: style, kind: s.kind, nucleic: s.isNucleic,
            tail: s.arrowTail, arrows: arrows,
            base: dimensions)
        let halfWidth = shape.halfWidth
        let halfThickness = shape.halfThickness
        let e = shape.exponent

        let n = max(4, sides)
        if Self.isFlat(s.kind, style: style, nucleic: s.isNucleic) {
            return Self.rectangleSection(s, halfWidth: halfWidth,
                                         halfThickness: halfThickness,
                                         sides: n).normals
        }
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let th = 2 * Float.pi * Float(i) / Float(n)
            let c = cos(th), sn = sin(th)
            // The exponent is 2(e−1)/e because the parametric form already
            // raises cos and sin to 2/e; the gradient's (e−1) applies to that
            // result, not to the raw cosine.
            let gu = copysign(pow(abs(c), 2 * (e - 1) / e), c)
                / max(halfWidth, 1e-4)
            let gv = copysign(pow(abs(sn), 2 * (e - 1) / e), sn)
                / max(halfThickness, 1e-4)
            let v = s.binormal * gu + s.normal * gv
            let len = simd_length(v)
            out.append(len > 1e-6 ? v / len : s.normal)
        }
        return out
    }

    static func crossSection(_ s: RibbonSample, style: Style,
                             arrows: Bool,
                             sides: Int = RibbonMesh.defaultSides,
                             dimensions: (Float, Float)? = nil)
        -> [SIMD3<Float>] {
        // The arrowhead blends into the loop it runs into — width,
        // thickness AND profile — so its last ring is the tube's first and
        // there is no second arrow flaring off the tip. See
        // `RibbonProfile.arrowProfile`.
        let shape = RibbonProfile.arrowProfile(
            style: style, kind: s.kind, nucleic: s.isNucleic,
            tail: s.arrowTail, arrows: arrows,
            base: dimensions)
        let halfWidth = shape.halfWidth
        let halfThickness = shape.halfThickness
        let e = shape.exponent

        let n = max(4, sides)
        // A SHEET IS A RECTANGLE, with duplicated corners and flat faces.
        if Self.isFlat(s.kind, style: style, nucleic: s.isNucleic) {
            return Self.rectangleSection(s, halfWidth: halfWidth,
                                         halfThickness: halfThickness,
                                         sides: n).points
        }
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(n)
        // Counter-clockwise seen along the tangent, so the winding stays
        // consistent and back-face culling would work if it were enabled.
        // i = 0 sits at the widest point, where a flat ribbon seen face-on
        // needs its silhouette to be exact.
        for i in 0..<n {
            let th = 2 * Float.pi * Float(i) / Float(n)
            let c = cos(th), sn = sin(th)
            // Superellipse: |x|^e + |y|^e = 1, carrying the sign so the ring
            // sweeps all four quadrants.
            let u = copysign(pow(abs(c), 2 / e), c)
            let v = copysign(pow(abs(sn), 2 / e), sn)
            out.append(s.position
                       + s.binormal * (halfWidth * u)
                       + s.normal * (halfThickness * v))
        }
        return out
    }

    /// `cartoon_flat_sheets` is 1 by default, and a flat sheet is the one
    /// cross-section PyMOL builds from corners rather than from a curve.
    /// Nothing else is: a helix is `ExtrudeOval`, a loop a circle.
    static func isFlat(_ kind: SecondaryStructureKind, style: Style,
                       nucleic: Bool) -> Bool {
        guard !nucleic, style == .cartoon else { return false }
        return kind == .betaStrand || kind == .isolatedBridge
    }

    /// **A TRUE RECTANGLE, THE WAY PYMOL EXTRUDES A SHEET.**
    ///
    /// `ExtrudeRectangle(ex, width, length, 0)` emits `Ns = 8` points —
    /// four corners, each listed TWICE, once per adjoining face, so each
    /// copy can carry its own face normal `(0,±1,0)` / `(0,0,±1)`. That
    /// duplication is the whole trick: a shared corner averages the two
    /// faces and shades the edge round, and a ribbon with round edges is
    /// the soft look Marc has been objecting to. `cartoon_flat_sheets`
    /// is 1 by default, so this is what a PyMOL strand IS.
    ///
    /// GAWP drew it as a superellipse at exponent 5 — a rounded rectangle.
    /// That exists for a good reason (`profileExponent` records it: the
    /// section was once literally four corners and loops came out as
    /// square prisms), but the fix was applied to every kind alike, and a
    /// SHEET is the one kind that is supposed to have edges.
    ///
    /// Sixteen points rather than PyMOL's eight, because every ring in a
    /// strip has to have the same count as its neighbours — a loop ring
    /// has sixteen and the stitch indexes by arithmetic. So each face
    /// carries four points: its two corners and two along it. The corners
    /// are still duplicated, and `sweptNormals` still resolves each copy
    /// to its own face, because the neighbour it differences against on
    /// one side IS the coincident duplicate and on the other lies along
    /// the face.
    static func rectangleSection(_ s: RibbonSample,
                                 halfWidth: Float, halfThickness: Float,
                                 sides: Int)
        -> (points: [SIMD3<Float>], normals: [SIMD3<Float>]) {
        let faces = 4
        let per = max(2, sides / faces)
        // (u, v) in the ring's plane: u along the binormal is the WIDTH,
        // v along the normal is the thickness.
        let corner: [SIMD2<Float>] = [
            SIMD2(halfWidth, -halfThickness), SIMD2(halfWidth, halfThickness),
            SIMD2(-halfWidth, halfThickness), SIMD2(-halfWidth, -halfThickness),
        ]
        let face: [SIMD2<Float>] = [
            SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1),
        ]
        var points: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        points.reserveCapacity(faces * per)
        normals.reserveCapacity(faces * per)
        for f in 0..<faces {
            let a = corner[f], b = corner[(f + 1) % faces]
            let n = s.binormal * face[f].x + s.normal * face[f].y
            for k in 0..<per {
                let t = Float(k) / Float(per - 1)
                let q = a + (b - a) * t
                points.append(s.position
                              + s.binormal * q.x + s.normal * q.y)
                normals.append(n)
            }
        }
        return (points, normals)
    }

    /// Sides of the stick that joins a sugar to its base.
    static let stickSides = 8

    /// Extrudes a base's ring polygon into a flat plate.
    ///
    /// **The polygon, not its bounding box.** A box fitted to the ring's
    /// extents is the shape this started as, and Marc's one-word review of it
    /// was "terrible": a purine's outline has a notch where its two rings
    /// fuse, and squaring that away is exactly the cue that distinguishes a
    /// base from a card. PyMOL fills the ring itself — `cartoon_ring_mode 3`
    /// — and so does this.
    ///
    /// Each face gets its own vertices so the two flat faces and the rim
    /// carry three different normals. Sharing them would round the edge in
    /// the shading and turn a plate into a pillow, which is the same mistake
    /// as shading a ribbon with its radial direction, one dimension down.
    /// **The fill is THIN and the rim is a tube, which is one setting and not
    /// a judgement.** `cartoon_ring_width` is 0.125 and `RepCartoon.cpp`
    /// halves it before use, so PyMOL's filled ring is a 0.125 Å slab — a
    /// third of what GAWP was drawing. What gives it body is the rim: ring
    /// mode 3 draws a cylinder along every ring edge at `3 * ring_width`,
    /// 0.1875 Å radius. A base is therefore a thin pane with a rounded frame,
    /// and that frame is why PyMOL's bases read as solid objects from
    /// edge-on while a uniform plate reads as a card.
    ///
    /// `rim` of 0 draws flat quads around the edge instead, which is what a
    /// thick block wants — a cylinder along the edge of a 0.5 Å slab would
    /// bulge past its own faces.
    static func appendPlate(_ outline: [SIMD3<Float>],
                            centre: SIMD3<Float>,
                            planeNormal: SIMD3<Float>,
                            halfThickness: Float,
                            rim: Float,
                            colour: Float,
                            into verts: inout [Float],
                            _ idx: inout [UInt32]) {
        let n = outline.count
        guard n >= 3 else { return }
        let up = planeNormal * halfThickness
        for side in [1, -1] as [Float] {
            let face = up * side
            let normal = planeNormal * side
            let base = UInt32(verts.count / 8)
            // Centre first, then the rim: a fan, which a ring outline is
            // convex enough for.
            for q in [centre] + outline {
                let v = q + face
                verts.append(contentsOf: [v.x, v.y, v.z, colour,
                                          normal.x, normal.y, normal.z, 0])
            }
            for k in 0..<n {
                let a = base + 1 + UInt32(k)
                let b = base + 1 + UInt32((k + 1) % n)
                // The winding reverses on the underside so both faces point
                // outward.
                idx.append(contentsOf: side > 0 ? [base, a, b] : [base, b, a])
            }
        }
        // A tube along every ring edge — PyMOL's ring-mode-3 frame.
        if rim > 0 {
            for k in 0..<n {
                Self.appendStick(from: outline[k], to: outline[(k + 1) % n],
                                 radius: rim, colour: colour,
                                 into: &verts, &idx)
            }
            // **AND A BEAD AT EVERY CORNER, OR THE FRAME IS NOTCHED.**
            //
            // Marc, with a photograph: *"there are gaps where the bond
            // corners join in the ring groups"*.
            //
            // `appendStick` is open at both ends, on the stated ground
            // that *"the ends are hidden inside the sugar and the plate"*.
            // That is true of the glycosidic rung, whose ends are buried,
            // and false of these: a rim cylinder's ends sit on the ring's
            // OUTER corners, in full view. Two open tubes meeting at a
            // hexagon's 120° interior angle leave a wedge of background
            // between them at every vertex — nine of them on a purine,
            // on every base in the figure.
            //
            // It is the arrow-to-loop gap of 2026-12-24 one representation
            // across: two tubes that touch and are not joined. The join
            // here is simpler because the tubes share an endpoint exactly,
            // so a sphere of the tube's own radius centred on that point
            // meets both of them along their whole end circles and fills
            // the wedge by construction rather than by fit.
            //
            // **AND IT IS WHAT PYMOL DRAWS**, which is the reason to pick
            // this join rather than a mitre. `RepCartoon.cpp` emits each
            // rim edge as
            //     cgo->add<cgo::draw::shadercylinder2ndcolor>(
            //         cgo, v_i[i], axis, ring_width_for_mode, 0x1f, …)
            // and `CGO.h` defines the cap bits as `cCylShaderCap1Flat`
            // 0x01, `cCylShaderCap2Flat` 0x02, `…Cap1RoundBit` 0x04,
            // `…Cap2RoundBit` 0x08, with `cCylShaderCap1Round` being
            // flat|round. 0x1f therefore sets BOTH caps and BOTH round
            // bits: PyMOL's ring-mode-3 frame is round-capped at both
            // ends of every edge. A hemisphere at each end, and at a
            // shared ring vertex two hemispheres of equal radius are a
            // sphere — so this is the port, not a repair invented for it.
            for q in outline {
                Self.appendBead(at: q, radius: rim, colour: colour,
                                into: &verts, &idx)
            }
            return
        }
        // The rim, one quad per ring edge, with the edge's own outward normal.
        for k in 0..<n {
            let a = outline[k], b = outline[(k + 1) % n]
            var outward = simd_cross(b - a, planeNormal)
            let len = simd_length(outward)
            outward = len > 1e-6 ? outward / len : planeNormal
            // Point it away from the centre rather than trusting the ring's
            // winding, which depends on which way the normal came out.
            if simd_dot(outward, (a + b) * 0.5 - centre) < 0 {
                outward = -outward
            }
            let base = UInt32(verts.count / 8)
            for q in [a + up, b + up, b - up, a - up] {
                verts.append(contentsOf: [q.x, q.y, q.z, colour,
                                          outward.x, outward.y, outward.z, 0])
            }
            idx.append(contentsOf: [base, base + 1, base + 2,
                                    base, base + 2, base + 3])
        }
    }

    /// A round stick between two points, open at both ends.
    ///
    /// The ends are hidden inside the sugar and the plate, so capping them
    /// would add triangles nobody can see.
    static func appendStick(from a: SIMD3<Float>, to b: SIMD3<Float>,
                            radius: Float, colour: Float,
                            into verts: inout [Float],
                            _ idx: inout [UInt32]) {
        let axis = b - a
        let length = simd_length(axis)
        guard length > 1e-4 else { return }
        let t = axis / length
        // Any perpendicular will do; take the world axis least aligned with
        // the stick so the cross product never collapses.
        let seed: SIMD3<Float> = abs(t.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let u = simd_normalize(simd_cross(t, seed))
        let v = simd_cross(t, u)
        let sides = Self.stickSides
        let base = UInt32(verts.count / 8)
        for k in 0..<sides {
            let th = 2 * Float.pi * Float(k) / Float(sides)
            let outward = u * cos(th) + v * sin(th)
            for end in [a, b] {
                let q = end + outward * radius
                verts.append(contentsOf: [q.x, q.y, q.z, colour,
                                          outward.x, outward.y, outward.z, 0])
            }
        }
        for k in 0..<sides {
            let k0 = base + UInt32(k * 2)
            let k1 = base + UInt32(((k + 1) % sides) * 2)
            idx.append(contentsOf: [k0, k0 + 1, k1 + 1,
                                    k0, k1 + 1, k1])
        }
    }

    /// A small sphere, for joining two sticks that meet at an angle.
    ///
    /// Coarse on purpose: these sit at a 0.1875 Å ring rim, a few pixels
    /// across at any zoom a reader uses, and one per ring corner means
    /// nine per purine on every base in a duplex. `beadBands` of 6 by 8 is
    /// 48 triangles each; the defect it closes is a gap of the tube's own
    /// radius, which no amount of tessellation makes smaller.
    static func appendBead(at centre: SIMD3<Float>, radius: Float,
                           colour: Float,
                           into verts: inout [Float],
                           _ idx: inout [UInt32]) {
        guard radius > 1e-5 else { return }
        let bands = Self.beadBands, sectors = Self.beadSectors
        let base = UInt32(verts.count / 8)
        for b in 0...bands {
            let phi = Float.pi * Float(b) / Float(bands)
            for s in 0...sectors {
                let th = 2 * Float.pi * Float(s) / Float(sectors)
                let normal = SIMD3<Float>(sin(phi) * cos(th), cos(phi),
                                          sin(phi) * sin(th))
                let q = centre + normal * radius
                verts.append(contentsOf: [q.x, q.y, q.z, colour,
                                          normal.x, normal.y, normal.z, 0])
            }
        }
        let row = UInt32(sectors + 1)
        for b in 0..<UInt32(bands) {
            for s in 0..<UInt32(sectors) {
                let a = base + b * row + s
                let c = a + row
                idx.append(contentsOf: [a, c, a + 1, a + 1, c, c + 1])
            }
        }
    }

    static let beadBands = 6
    static let beadSectors = 8

    /// Whether this style draws the base ladder.
    ///
    /// `trace`, `tube` and `worm` are deliberately bare paths — a trace is a
    /// claim about where the backbone runs and nothing else — so only the two
    /// styles that claim to show structure get the bases.
    static func drawsLadder(_ style: Style) -> Bool {
        style == .cartoon || style == .ribbon
    }

    /// Builds the mesh. `colourFor` maps a residue index to a palette index, so
    /// `colour by` on a cartoon is a mesh rebuild rather than a per-vertex
    /// recolour — acceptable because a ribbon is small, unlike the atom buffer.
    @discardableResult
    /// **A SELECTION HAS TO BE VISIBLE IN THE REPRESENTATION PEOPLE USE.**
    ///
    /// Marc, 2026-11-22: "selection not working". It was working: a click
    /// picked the atom, wrote `select residue 10 of chain A` through the
    /// command layer, set `lastSelection`, and lit the halo — in
    /// `ImpostorShaders`, which draws ATOMS. The default view after a load is
    /// a cartoon, so the highlight was lit on geometry nobody was drawing and
    /// the user saw nothing. Every stage reported success.
    ///
    /// `selectedResidue` is the fix, and it costs no vertex format change:
    /// the eighth float of each vertex has been a literal `0` since this mesh
    /// was written. It carries the flag, the shader reads `normal.w`, and a
    /// selected residue brightens and takes a rim.
    public func build(_ ribbon: RibbonGeometry, style: Style = .cartoon,
                      options: RibbonOptions = RibbonOptions(),
                      colourFor: (Int32) -> UInt8 = { _ in 0 },
                      selectedResidue: (Int32) -> Bool = { _ in false },
                      /// **WHICH ATOM A CLICK ON THIS RESIDUE MEANS.**
                      ///
                      /// The fragment shader wrote `atomID = 0` — "not a
                      /// pickable atom... residue picking goes through the
                      /// atom buffer underneath". In a cartoon view there IS
                      /// no atom buffer underneath: the atoms are not drawn,
                      /// so nothing was ever written, and clicking a residue
                      /// on the default view of any structure selected
                      /// nothing at all. Part of Marc's "selections still
                      /// not working".
                      ///
                      /// Returns -1 for a residue with no representative
                      /// atom, which encodes as "nothing here".
                      atomFor: (Int32) -> Int = { _ in -1 })
        throws -> Bool {
        let arrows = options.arrows
        var verts: [Float] = []
        var idx: [UInt32] = []
        let sides = Self.defaultSides
        verts.reserveCapacity(ribbon.samples.count * sides * 8)

        // The profile, blended across every secondary-structure boundary.
        // See `blendedDimensions`: without it the ribbon steps from a
        // helix's 1.35 Å half-width to a loop's 0.20 between two adjacent
        // samples, which is a square shoulder at every terminus.
        let profile = Self.blendedDimensions(ribbon.samples, style: style)
        for segment in ribbon.segments {
            guard segment.count >= 2 else { continue }
            let base = UInt32(verts.count / 8)
            // The arrow-to-loop joins of this segment: the arrow's last
            // ring, the loop's first, and the colour to draw the band in.
            //
            // **DEFERRED, BECAUSE THE STRIP INDEXES BY ARITHMETIC.** Ring
            // `offset` lives at `base + offset * m`, so geometry appended
            // between two rings shifts every ring after it and the whole
            // strand comes apart. This is collected here and emitted once
            // the segment's rings are all down. The flat disc that used to
            // be deferred here was replaced by the band on 2026-12-24; it
            // closed the loop's open end and nothing closed the gap.
            var joins: [([SIMD3<Float>], [SIMD3<Float>], Float, Float)] = []

            // **EVERY RING'S CORNERS FIRST, BECAUSE A NORMAL NEEDS ITS
            // NEIGHBOURS.** `crossSectionNormals` can only ever return a
            // vector perpendicular to the tangent: it is built from
            // `s.binormal` and `s.normal` and has no third term. That is
            // right for a tube of constant section and wrong everywhere the
            // ribbon CHANGES WIDTH, by exactly the ramp's own angle. See
            // `sweptNormals`.
            let rings: [[SIMD3<Float>]] = segment.map { j in
                Self.crossSection(ribbon.samples[j], style: style,
                                  arrows: arrows,
                                  dimensions: j < profile.count ? profile[j] : nil)
            }
            let ringNormals = Self.sweptNormals(
                rings: rings,
                fallback: segment.map { j in
                    Self.crossSectionNormals(ribbon.samples[j], style: style,
                                             arrows: arrows,
                                             dimensions: j < profile.count
                                                 ? profile[j] : nil)
                })

            for (offset, i) in segment.enumerated() {
                let sample = ribbon.samples[i]
                let dims = i < profile.count ? profile[i] : nil
                let corners = rings[offset]
                let colour = Float(colourFor(sample.residueIndex))
                // **TWO VALUES IN ONE FLOAT, AND NO FORMAT CHANGE.**
                //
                // `normal.w` has carried a 0-or-1 selected flag. An atom
                // index needs a channel and the vertex has no spare float,
                // so the two are packed: `(atom + 1) * 2 + selected`. A
                // Float holds integers exactly to 2^24, so this is lossless
                // to 8.3M atoms — four times the 2M the renderer is
                // specified for. `atom + 1` keeps the convention the ID
                // buffer already uses, where 0 means nothing here.
                let a = atomFor(sample.residueIndex)
                let sel = selectedResidue(sample.residueIndex) ? 1 : 0
                let chosen = Float((a + 1) * 2 + sel)
                let normals = ringNormals[offset]
                _ = dims
                for (k, c) in corners.enumerated() {
                    // THE GRADIENT OF THE SECTION'S IMPLICIT FORM. The radial
                    // direction shades a flat slab as a tube — the sausage.
                    let out = k < normals.count ? normals[k] : sample.normal
                    verts.append(contentsOf: [c.x, c.y, c.z, colour,
                                              out.x, out.y, out.z, chosen])
                    _ = k
                }
                // **THE STRIP BREAKS WHERE THE ARROW ENDS.**
                //
                // PyMOL extrudes each secondary-structure run separately —
                // `CheckExtrudeContigFlags` raises `extrudeFlag` wherever
                // the cartoon type changes — so a strand's surface and the
                // loop's are two surfaces that share one point and no face.
                // That is what lets the arrowhead taper to a true POINT:
                // there is nothing between the zero-width tip and the
                // loop's 0.2 Å tube to flare.
                //
                // GAWP stitches one continuous mesh through every sample,
                // so the tip's ring and the loop's first ring were joined
                // by a band that opened from nothing to full width over one
                // subdivision — and a flare on the end of a taper is a
                // second, smaller arrowhead. That band is why the head had
                // to be interpolated into the loop on 2026-12-13, and why
                // the arrows have read soft ever since. Dropping the band
                // is what buys the point back.
                // `segment` is contiguous, so the previous sample is
                // `i - 1` whenever there is one.
                let brokeAtTheTip = offset > 0
                    && ribbon.samples[i - 1].kind.isSheet
                    && ribbon.samples[i - 1].arrowTail < 1
                    && !sample.kind.isSheet
                // **AND A BROKEN STRIP HAS AN OPEN END.** PyMOL closes
                // every extrusion with `cCylCap::Flat`; without it the
                // loop leaving an arrowhead is a pipe you can see down,
                // and the first photograph of this change showed exactly
                // that — hollow boxes where the strands ended.
                //
                // Here the closing piece is the band itself: it runs the
                // whole way from the arrow's last ring to the loop's
                // first, so neither end is open and there is nothing
                // between them. A flat disc at the loop's end would also
                // close the pipe, and did, and left the gap.
                if brokeAtTheTip {
                    // **AND THE ARROW'S TIP IS A KNIFE EDGE, NOT A POINT —
                    // which is why a cone apexed on it still left a gap.**
                    //
                    // Marc, 2026-12-24, with a second photograph: *"Still a
                    // gap between arrows and loop... I want the arrow to go
                    // straight into the cylindrical loop with no
                    // artifacts"*.
                    //
                    // The fix of 2026-12-23 ran a fan from the loop's ring
                    // to a single apex at `samples[i-1].position`, on the
                    // stated ground that the head "tapers to a true POINT".
                    // Measured on 1ATP, it does not: `widthScale` tapers
                    // only the WIDTH (`1.5 * tail`, zero at the tip) and
                    // `arrowProfile` leaves the half-thickness at 0.40, so
                    // the last ring's sixteen corners lie 0.133 to 0.400 Å
                    // from the centreline — a blade 0.8 Å long. A fan to the
                    // midpoint of that blade touches it at one point and
                    // leaves a slit either side, which is exactly the wedge
                    // of black in the photograph.
                    //
                    // So the two surfaces are joined by a BAND from the
                    // arrow's last ring to the loop's first, with its own
                    // vertices. Its own, because sharing them is what made
                    // the arrows read soft: one vertex carries one normal,
                    // and a shared ring would average the blade's flat face
                    // into the tube's round one and round off the tip. A
                    // separate band seals the join and keeps the crease.
                    //
                    // It cannot flare into a second arrowhead — the reason
                    // the strip is broken at all — because it runs from a
                    // ZERO-WIDTH edge out to a 0.20 Å tube: it opens from
                    // nothing, it does not spread from the arrow's width.
                    joins.append((rings[offset - 1], corners, colour, chosen))
                }
                // Stitch this ring to the previous one: four quads, eight
                // triangles.
                if offset > 0 && !brokeAtTheTip {
                    // THE RING SIZE, not a literal 4. This was `* 4` and
                    // `% 4` in three places, which is what made the box a box.
                    let m = corners.count
                    let a = base + UInt32((offset - 1) * m)
                    let b = base + UInt32(offset * m)
                    for k in 0..<m {
                        let k1 = UInt32(k), k2 = UInt32((k + 1) % m)
                        idx.append(contentsOf: [a + k1, b + k1, b + k2,
                                                a + k1, b + k2, a + k2])
                    }
                }
            }
            // Now that every ring of this segment is down and nothing
            // else indexes by arithmetic, the arrow-to-loop bands.
            for join in joins {
                Self.appendJunctionBand(from: join.0, to: join.1,
                                        colour: join.2, chosen: join.3,
                                        into: &verts, &idx)
            }
        }

        // THE BASE LADDER. A duplex without it is two ribbons that could be
        // anything; with it the base pairs, the stacking and the grooves are
        // all visible, which is the whole reason a nucleic-acid figure exists.
        if Self.drawsLadder(style), options.bases != .hidden {
            let bases = options.bases
            // Where each base's partner is, for the one option that spans a
            // pair with a single rung.
            let byResidue = bases == .ladder
                ? ribbon.rungsByResidue() : [:]
            for rung in ribbon.rungs {
                let colour = Float(colourFor(rung.residueIndex))
                // ① THE RUNG, FROM THE STRAND. Every base option draws this
                // one, which is the half that was missing: the rung starts on
                // the drawn backbone, so there is nothing for a gap to open
                // in. Before this, the only stick was ② — a real bond
                // between two atoms, both of them off the tube.
                // ① A RUNG THAT SPANS THE PAIR, where there is a pair and
                // the option is the one that means "ladder".
                //
                // ChimeraX draws one rod between hydrogen-bonded residues
                // and a half-rung — a stub — for a base with no partner.
                // Drawn once, by the lower residue index, or the two halves
                // would be two overlapping cylinders fighting in the depth
                // buffer.
                // EACH BASE DRAWS ITS OWN HALF of a pair's rod, meeting
                // in the middle, and its own stub when it has no partner —
                // which is what a partner outside this ribbon leaves it with
                // when the other strand is hidden, and is honestly what it
                // then is. One cylinder spanning the whole pair would have
                // to take ONE residue's colour, and under `colour by chain`
                // every rung in a duplex would then claim to belong to chain
                // A. ChimeraX colours a rung "by the ring fill color of each
                // residue"; two halves is that, and it needs no draw-once
                // bookkeeping.
                Self.appendStick(from: ribbon.attachment(rung, bases: bases),
                                 to: ribbon.rungEnd(rung, bases: bases,
                                                    byResidue),
                                 radius: bases.rungRadius,
                                 colour: colour, into: &verts, &idx)
                guard bases.fillsRings else { continue }
                switch bases {
                case .filled:
                    Self.appendPlate(rung.base.ring, centre: rung.base.centre,
                                     planeNormal: rung.base.planeNormal,
                                     halfThickness: bases.halfThickness,
                                     rim: bases.rungRadius, colour: colour,
                                     into: &verts, &idx)
                    // The ribose, which PyMOL's default finder fills and
                    // ChimeraX's `fill` names outright. It is the piece that
                    // physically joins the two.
                    if let sugar = rung.sugar {
                        Self.appendPlate(sugar.ring, centre: sugar.centre,
                                         planeNormal: sugar.planeNormal,
                                         halfThickness: bases.halfThickness,
                                         rim: bases.rungRadius, colour: colour,
                                         into: &verts, &idx)
                    }
                    // ② PyMOL's SECOND cylinder, C1'→base: the glycosidic
                    // bond itself, drawn only when a ring is filled.
                    Self.appendStick(from: rung.anchor, to: rung.glycosidic,
                                     radius: bases.rungRadius,
                                     colour: colour, into: &verts, &idx)
                case .blocks:
                    // ChimeraX's box slab: one rectangle, thick, no rim
                    // tube and no ribose fill — its `slab` mode leaves the
                    // sugar as atoms and its `tube/slab` draws it as a tube.
                    Self.appendPlate(rung.base.blockOutline(),
                                     centre: rung.base.centre,
                                     planeNormal: rung.base.planeNormal,
                                     halfThickness: bases.halfThickness,
                                     rim: 0, colour: colour,
                                     into: &verts, &idx)
                case .ladder, .stubs, .hidden:
                    break
                }
            }
        }

        vertexCount = verts.count / 8
        indexCount = idx.count
        guard vertexCount > 0, indexCount > 0 else {
            vertices = nil; indices = nil
            held = ([], [])
            return false
        }
        // **`held` IS WHAT IS IN THE BUFFERS, and this path forgot to say
        // so.**
        //
        // `append` merges the incoming mesh with `held` and offsets the new
        // indices by `vertexCount`. Only `upload` set `held`, and the
        // cartoon is built HERE — so appending a surface onto a cartoon
        // merged the surface into an EMPTY array while offsetting its
        // indices by the cartoon's vertex count. The buffer then held the
        // surface alone and every index pointed thousands of vertices past
        // its end, drawing triangles from whatever memory followed: long
        // spikes radiating out of the figure, which is what Marc saw after
        // clicking 1atp and asking for a surface.
        //
        // Invisible to a surface with no cartoon under it, because
        // `vertexCount` is then 0 and `append` takes its `upload`
        // shortcut — which is why a script that only says `show the protein
        // as surface` looks perfect and the same figure over a cartoon does
        // not. Two paths, one of which maintained the invariant.
        held = (verts, idx)
        vertices = device.makeBuffer(bytes: verts,
                                     length: verts.count * 4,
                                     options: .storageModeShared)
        indices = device.makeBuffer(bytes: idx,
                                    length: idx.count * 4,
                                    options: .storageModeShared)
        return vertices != nil && indices != nil
    }

    /// Uploads an already-built mesh in this class's own vertex layout.
    ///
    /// The surface shares the ribbon's pipeline rather than getting one of
    /// its own: same interleaved float4+float4 vertices, same index buffer,
    /// same shader. A second triangle pipeline that differed only in where its
    /// vertices came from would be two things to keep in step for no gain.
    @discardableResult
    public func upload(vertices verts: [Float], indices idx: [UInt32]) -> Bool {
        // **THE WIREFRAME DIES WITH THE BUFFER IT INDEXES.**
        //
        // `lineIndices` addresses vertices by position in THIS buffer, so
        // the moment the buffer is replaced they point at whatever now
        // sits at those offsets. Left alone, hiding the map would leave
        // its lines on screen, drawn through the next structure loaded —
        // a map that is not shown, over a molecule it does not belong to,
        // and nothing in the scene state saying so. `appendLines` calls
        // this first and sets them afterwards, which is the only order
        // that is safe.
        lineIndices = nil
        lineIndexCount = 0
        vertexCount = verts.count / 8
        indexCount = idx.count
        guard vertexCount > 0, indexCount > 0 else {
            vertices = nil; indices = nil
            held = ([], [])
            return false
        }
        held = (verts, idx)
        vertices = device.makeBuffer(bytes: verts, length: verts.count * 4,
                                     options: .storageModeShared)
        indices = device.makeBuffer(bytes: idx, length: idx.count * 4,
                                    options: .storageModeShared)
        return vertices != nil && indices != nil
    }

    /// The vertices and indices last uploaded, so a second mesh can be added
    /// to this one. See `append`.
    private var held: (verts: [Float], idx: [UInt32]) = ([], [])

    /// **ADDS A SECOND MESH TO THIS ONE, in one buffer and one draw.**
    ///
    /// Marc, 2026-11-29: *"`show surface` should hide the space-filling and
    /// show a smooth molecular surface that matches the colour of the current
    /// displayed structure."*
    ///
    /// The app drew the raymarched surface, which carries ONE palette slot
    /// for the whole thing — so a rainbow protein got a surface in whichever
    /// colour the first surfaced atom happened to be, and `SceneRenderer`
    /// printed a caveat about it rather than drawing the right picture. The
    /// MESH is coloured per vertex and has been built and thrown away on
    /// every app frame that asked for a surface, because a surface over a
    /// cartoon went to `surfaceOverModel`, which only `gawp-cli` reads.
    ///
    /// Appending rather than adding a second slot to the renderer: the
    /// surface and the cartoon share this class's pipeline, vertex layout
    /// and shader already — the comment on `upload` says so — so one buffer
    /// draws both, depth-tested against each other, with no new parameter
    /// threaded through nine render overloads.
    @discardableResult
    public func append(vertices verts: [Float], indices idx: [UInt32]) -> Bool {
        guard !verts.isEmpty, !idx.isEmpty else { return false }
        guard vertexCount > 0 else { return upload(vertices: verts, indices: idx) }
        let base = UInt32(vertexCount)
        var merged = held.verts
        merged.append(contentsOf: verts)
        var mergedIdx = held.idx
        mergedIdx.append(contentsOf: idx.map { $0 + base })
        return upload(vertices: merged, indices: mergedIdx)
    }

    /// **THE MAP'S WIREFRAME: SAME VERTICES, A SECOND INDEX BUFFER.**
    ///
    /// Marc, 2026-12-13: *"The electron density should be a fine mesh,
    /// not a surface, use pymol like defaults."*
    ///
    /// The map's vertices already live in this buffer — the renderer has
    /// one ribbon slot and the map has been riding in it since density
    /// was first drawn. What changes is how they are JOINED: triangles
    /// for the cartoon, lines for the map, from the same positions. So
    /// this adds an index buffer rather than a mesh, and nothing that
    /// passes a `RibbonMesh` around needs to know.
    ///
    /// Returns false if the vertices will not fit the existing buffer's
    /// stride, which cannot happen today and would draw nonsense if it
    /// ever did.
    public func appendLines(vertices verts: [Float],
                            lines idx: [UInt32]) -> Bool {
        guard !verts.isEmpty, !idx.isEmpty else { return false }
        let base = UInt32(vertexCount)
        var merged = held.verts
        merged.append(contentsOf: verts)
        let rebased = idx.map { $0 + base }
        // **A MESH MAY BE NOTHING BUT LINES.**
        //
        // `upload` returns false on an empty index list, which is right for
        // a cartoon — a mesh with no triangles is a mesh that failed to
        // build — and wrong here. A wireframe LAYER has no triangles by
        // design, and routing it through that guard meant `appendLines`
        // returned false, silently, for every mesh that had not had a
        // cartoon uploaded into it first. Two composites in the CLI's
        // figure path were written against this method and drew nothing at
        // all; the condition read `if appendLines(...) { … }`, so there was
        // no error to see, just an absent box and an absent contour.
        //
        // The triangle indices are untouched either way: the cartoon still
        // draws when there is one.
        if held.idx.isEmpty {
            vertexCount = merged.count / 8
            indexCount = 0
            held = (merged, [])
            indices = nil
            vertices = device.makeBuffer(bytes: merged,
                                         length: merged.count * 4,
                                         options: .storageModeShared)
            guard vertices != nil else { return false }
        } else {
            guard upload(vertices: merged, indices: held.idx) else {
                return false
            }
        }
        lineIndexCount = rebased.count
        lineIndices = device.makeBuffer(bytes: rebased,
                                        length: rebased.count * 4,
                                        options: .storageModeShared)
        return lineIndices != nil
    }

    /// Line indices into the same vertex buffer, and how many. Zero when
    /// no map is shown, which is the common case.
    public private(set) var lineIndices: MTLBuffer?
    public private(set) var lineIndexCount: Int = 0

    /// The indices now in the buffer, so a test can assert the one
    /// invariant that matters: every index addresses a vertex that exists.
    /// Internal rather than public — it is the mesh's own bookkeeping, and
    /// the only caller outside this file is `@testable`.
    var uploadedIndices: [UInt32] { held.idx }

    public var residentBytes: Int {
        vertexCount * Self.bytesPerVertex + indexCount * 4
    }
}

/// **WHICH COLOUR A POINT ON A TRIANGLE IS, in one place for both tiers.**
///
/// A vertex carries one palette slot and a triangle has three vertices, so
/// somewhere inside a triangle whose corners disagree the colour changes.
/// This is where, and both the rasteriser's fragment and the tracer's hit
/// call it with the same three slots and the same three weights.
///
/// **THE WEIGHTS ARE SUMMED BY COLOUR FIRST.** Until 2026-12-11 the tracer
/// took the corner with the largest weight and the rasteriser the corner
/// whose colour the interpolated colour was nearest, under comments in
/// both saying those were the same choice. They are the same on a triangle
/// of three colours and not on one of two, which is every triangle a
/// cartoon has: a ring of the ribbon is one residue and one colour, so the
/// quad between two rings is an (A, B, B) triangle and an (A, B, A) one.
/// Nearest-colour puts the line where A's weight is a half, straight
/// through the middle of the quad. Largest-weight gives A only the kite
/// about its own corner, which reaches a half on the two edges and a THIRD
/// at the centroid — a sawtooth a sixth of a ring step to each side, one
/// tooth a quad, at any resolution. Marc, 2026-12-11: *"smooth jagged
/// color transitions like this"*. He was looking at the traced viewport.
///
/// **AND THE LINE IS ONE PIXEL SOFT, which is not attempt 2.** Attempt 2
/// (see `RibbonOut.colour`) blended the colours across the whole triangle
/// and drew a grey band half an angstrom wide between orange and blue.
/// Here the choice is still all-or-nothing everywhere but within half a
/// pixel of the line, where the pixel is shown as the share of it each
/// colour covers: what a box filter over the hard line gives, and what the
/// tracer's own jittered samples converge to at rest. `dx` and `dy` are
/// what one pixel to the right and one down are worth in weight; pass
/// `soft` false where there is no pixel to speak of (a bounce) or where
/// the samples already average (a jittered one).
///
/// The rasteriser mixes the two colours by `share` in its fragment. The
/// tracer does NOT mix in its hit: it shades the pixel `first`'s colour,
/// its `coverage` kernel works the share out afterwards, and `MovingFrame`
/// shows the pixel as so many eighths of the neighbour `inward` points
/// away from. Why is in that kernel; it was four wrong builds first.
///
/// With three colours the two with the most weight are blended and the
/// third is not, so the picture is discontinuous within a pixel of the
/// point where all three meet. Nothing finer was wanted there.
enum ColourBoundary {
    static let metal = #"""
    struct BoundaryChoice {
        uint first;     // the corner whose colour has the most weight
        uint second;    // the best corner of another colour, or `first`
        float share;    // of `first`; the rest is `second`
        float2 inward;  // towards more of `first`, a pixel right and down
    };

    static BoundaryChoice boundaryChoice(float3 slot, float3 w, float3 dx,
                                         float3 dy, bool soft) {
        float3 m0 = float3(1.0, float(slot.y == slot.x),
                           float(slot.z == slot.x));
        float3 m1 = float3(m0.y, 1.0, float(slot.z == slot.y));
        float3 m2 = float3(m0.z, m1.z, 1.0);
        float3 g = float3(dot(m0, w), dot(m1, w), dot(m2, w));
        BoundaryChoice c;
        c.first = (g.x >= g.y && g.x >= g.z) ? 0u : (g.y >= g.z ? 1u : 2u);
        float3 ma = c.first == 0u ? m0 : (c.first == 1u ? m1 : m2);
        c.second = c.first;
        c.share = 1.0;
        c.inward = float2(0.0);
        float best = -1.0e30;
        for (uint k = 0; k < 3u; ++k) {
            if (ma[k] < 0.5 && g[k] > best) { best = g[k]; c.second = k; }
        }
        if (!soft || c.second == c.first) { return c; }
        float3 mb = c.second == 0u ? m0 : (c.second == 1u ? m1 : m2);
        float3 d = ma - mb;
        // How far inside `first`'s side this point is, in pixels.
        c.inward = float2(dot(d, dx), dot(d, dy));
        float reach = length(c.inward);
        c.share = clamp(0.5 + dot(d, w) / max(reach, 1.0e-12), 0.5, 1.0);
        return c;
    }
    """#
}

public enum RibbonShaders {

    public static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct CameraUniforms {
        float4x4 viewProjection;
        float4x4 view;
        float4x4 projection;
        float4   eye;
        float4   viewport;
        float4   depthParams;
        float4   instancing;    // must match CameraUniforms exactly
        // ADDED WHEN THE SWIFT STRUCT GREW. Two Metal files declare their own
        // copy of this layout and the comment above says they must match —
        // and I added `material` to the Swift struct and to the impostor's
        // copy without touching this one. The mismatch was harmless only
        // because the new field sits LAST, so this shader read a short
        // struct rather than a misaligned one. A field added anywhere else
        // would have corrupted every matrix after it.
        float4   material;      // specExponent, specStrength, posterise,
                                // boundaryAA (this shader only)
        float4   lighting;      // key, fill, rim, ambient
        // **LAST, AND THAT IS NOT AN ACCIDENT.** See `CameraUniforms.seam`:
        // two of the three Metal copies of this layout stop short of the
        // end, and a field added anywhere else misaligns every matrix after
        // it in those copies.
        float4   seam;          // half width in A, on/off, 0, 0
    };

    struct RibbonVertex {
        float4 positionColour;   // xyz position, w palette index
        float4 normal;           // xyz normal
    };

    \#(ColourBoundary.metal)

    struct RibbonOut {
        float4 position [[position]];
        float3 normalView;
        // **THE COLOUR, NOT THE INDEX — AND IT IS A REFERENCE, NOT
        // WHAT GETS DRAWN.**
        //
        // A palette SLOT cannot be interpolated: index 17.4 is not "between"
        // slots 17 and 18, and `uint()` truncates it to whichever unrelated
        // hue the table holds there. The palette is twelve hues x five
        // steps, so a triangle spanning a blue vertex and an orange one read
        // every hue in between. Marc, 2026-12-07: *"weird-looking
        // artifacts"* -- 1.890% of the canvas in a hue that figure's three
        // slots cannot make.
        //
        // Three things were tried, in this order, and the first two are
        // written down because each fixed one complaint and caused the next:
        //
        //  1. `[[flat]]`. Kills the rainbow (1.890% -> 0.000%) and gives
        //     every triangle its provoking vertex's slot, so the colour
        //     steps along mesh edges. Marc: *"heavy triangulation"*.
        //  2. The lookup moved here, to the vertex stage, so an RGBA colour
        //     interpolates. Smooth -- and orange and blue are near
        //     complementary, so the blend is DESATURATED at the midpoint.
        //     Marc: *"still gray borders between the orange and blue"*. In a
        //     hydrophobicity figure grey is not a neutral artefact, it is
        //     the legend's third category, so that border claimed neutral
        //     residues that are not there.
        //  3. What is here. The interpolated colour is kept, and the
        //     fragment uses it only to choose: it draws whichever of its own
        //     triangle's three vertex colours this value is nearest, which
        //     is the vertex with the largest barycentric weight. No colour
        //     that no vertex holds is ever drawn, so no grey appears between
        //     orange and blue -- and the line where the choice changes runs
        //     through the triangle's INTERIOR on a continuous path, not
        //     along its edges, so it curves instead of stepping.
        //
        // Snapping to the figure's palette instead of to the triangle would
        // have been simpler and is wrong: grey 80% is in a hydrophobicity
        // figure's own set and sits near the orange-blue midpoint, so the
        // band would come back, crisp rather than soft.
        //
        //  4. 2026-12-11. "Nearest" and "largest barycentric weight" are
        //     NOT the same choice, though 3 says so and the tracer's
        //     comment said so: see `ColourBoundary`, which both tiers
        //     call now. This value is no longer what chooses -- the
        //     weights are solved from `object` below -- and is kept for
        //     its alpha and for `boundaryAA = false`. The line is also
        //     one pixel soft, which is not attempt 2 again: a pixel ON
        //     the line is shown as the share of it each side covers, and
        //     every other pixel is one vertex's colour as before.
        float4 colour;
        // 1 where the residue is selected. Interpolates across the ring, but
        // every vertex of a residue carries the same value, so the only
        // blending is at the boundary between a selected residue and its
        // neighbour — which is a soft edge rather than a stair, and is what
        // you want there anyway.
        float  selected;
        // **FLAT.** The atom a click on this residue means. Interpolating it
        // across the ring would blend two atom indices into a third that
        // belongs to neither, so a click near a residue boundary would
        // select an atom somewhere else in the structure entirely.
        float  pickID [[flat]];
        // Where on the mesh this fragment is, BEFORE the assembly's
        // transform, so its weights within its own triangle can be solved
        // against the three corners the fragment reads from the buffer.
        // See `ColourBoundary`.
        float3 object;
        // **HOW FAR FROM THE NEAREST COLOUR SEAM, AND WHAT IS ACROSS IT.**
        //
        // `other + fraction`, written by `SurfaceBuilder`. Negative when
        // the draw is not a surface, which is how the fragment knows to
        // leave the colour alone. Interpolates safely because every corner
        // of a triangle in a band agrees on `other` — only two-colour
        // triangles are cut, and a vertex out of range of any seam names
        // its OWN colour as the other side, so the mix is a no-op there.
        float  seam;
    };

    vertex RibbonOut ribbon_vertex(
        uint vid                            [[vertex_id]],
        uint iid                            [[instance_id]],
        const device RibbonVertex *verts    [[buffer(0)]],
        constant CameraUniforms &cam        [[buffer(3)]],
        const device float *instances       [[buffer(4)]],
        texture1d<float> palette            [[texture(0)]])
    {
        RibbonOut out;
        RibbonVertex v = verts[vid];

        // THE BIOLOGICAL ASSEMBLY APPLIES TO THE CARTOON TOO.
        //
        // The impostor pass was instanced and this was not, so haemoglobin's
        // tetramer rendered as the αβ dimer: the assembly was detected, the
        // transforms reached the GPU, and the ribbon ignored them. A figure
        // showing half a molecule is the worst kind of wrong, because nothing
        // about it looks broken.
        //
        // Row-major 3x4 per instance, as `InstanceTransforms` packs it.
        uint base = iid * 12;
        float3 p = v.positionColour.xyz;
        float3 n = v.normal.xyz;
        float3 tp = float3(
            instances[base + 0] * p.x + instances[base + 1] * p.y
          + instances[base + 2] * p.z + instances[base + 3],
            instances[base + 4] * p.x + instances[base + 5] * p.y
          + instances[base + 6] * p.z + instances[base + 7],
            instances[base + 8] * p.x + instances[base + 9] * p.y
          + instances[base + 10] * p.z + instances[base + 11]);
        // The normal takes the ROTATION only. Including the translation would
        // send every normal off towards the origin of the operator, and the
        // copy would shade as though lit from somewhere else entirely.
        float3 tn = float3(
            instances[base + 0] * n.x + instances[base + 1] * n.y
          + instances[base + 2] * n.z,
            instances[base + 4] * n.x + instances[base + 5] * n.y
          + instances[base + 6] * n.z,
            instances[base + 8] * n.x + instances[base + 9] * n.y
          + instances[base + 10] * n.z);

        out.object = p;
        v.positionColour.xyz = tp;
        v.normal.xyz = tn;
        out.position = cam.viewProjection * float4(v.positionColour.xyz, 1.0);
        // Normals transform by the view matrix's rotation. The view matrix here
        // is a rigid transform, so its upper 3x3 is orthonormal and the inverse
        // transpose is unnecessary.
        out.normalView = normalize((cam.view * float4(v.normal.xyz, 0.0)).xyz);
        out.colour = palette.read(uint(v.positionColour.w));
        // Unpacked; see the note where it is written.
        float packed = v.normal.w;
        // **AND THE TEST IS THE VERTEX'S OWN VALUE, not the uniform.**
        // A cartoon vertex reaching the seam branch also lost its
        // selection flag and its pick id to the two zeroes below, so a
        // selected residue under a surface drew no glow on this path while
        // the tracer drew one — the tracer tests `floor` and this did not.
        // Deciding the branch here instead of inside it fixes both.
        if (cam.seam.y > 0.5 && packed != floor(packed)) {
            // **A SURFACE PACKS SOMETHING ELSE IN THERE.** The cartoon
            // stores `(atom + 1) * 2 + selected`; a surface has no atom to
            // pick and stores the seam instead. One channel, two meanings,
            // told apart by the draw that set the uniform — which is why
            // the uniform exists at all.
            // **A CARTOON VERTEX IS NOT A SEAM, and the uniform cannot
            // tell them apart.** `seamBand` is set whenever a surface
            // rides in the ribbon buffer, and a surface is APPENDED to
            // the cartoon's own mesh — so the draw that "wants" the
            // uniform draws the cartoon too, and every cartoon vertex
            // arrived here with its pick id read as a seam. A pick id is
            // a whole number and a seam is `slot + distance`, so the
            // vertex's own value is the test. The tracer makes the same
            // test across all three corners; see `RayTracedTierC` and
            // `RENDERER.md` for what it cost there.
            out.seam = packed;
            out.selected = 0.0;
            out.pickID = 0.0;
        } else {
            out.seam = -1.0;
            // **A PICK ID IS A WHOLE NUMBER.** A surface packs
            // `colour + fraction` into this channel, so a draw that
            // renders one without setting the uniform would read 0.999 as
            // "selected" and highlight the whole surface. It cost 1.63 to
            // 3.40 of temporal error before anyone saw it, because the
            // highlight is subtle and the figure still looked like a
            // figure.
            bool whole = packed == floor(packed);
            out.selected = whole ? fmod(packed, 2.0) : 0.0;
            out.pickID   = whole ? floor(packed / 2.0) : 0.0;
        }
        return out;
    }

    struct RibbonFragmentOut {
        float4 colour [[color(0)]];
        uint   atomID [[color(1)]];
    };

    fragment RibbonFragmentOut ribbon_fragment(
        RibbonOut in                    [[stage_in]],
        // THE FRAGMENT STAGE NEEDS THE UNIFORMS TOO.
        //
        // Only the vertex stage took them, so `cam` was undeclared here and
        // the shader failed with "use of undeclared identifier 'cam'". The
        // material lives in the fragment stage because that is where
        // shading happens, so the buffer has to be bound to both.
        constant CameraUniforms& cam    [[buffer(1)]],
        // The triangle this fragment belongs to, and the mesh behind it, so
        // the three candidate colours can be read. See `RibbonOut.colour`.
        uint primitive                  [[primitive_id]],
        const device uint *meshIndex    [[buffer(5)]],
        const device RibbonVertex *meshVertex [[buffer(6)]],
        texture1d<float> palette        [[texture(0)]])
    {
        RibbonFragmentOut out;
        // **ONE OF THE TRIANGLE'S OWN THREE, NEVER A MIX OF THEM.**
        float3 candidate[3];
        uint corner[3];
        float3 slot;
        for (uint k = 0; k < 3u; ++k) {
            uint v = meshIndex[primitive * 3u + k];
            corner[k] = v;
            slot[k] = meshVertex[v].positionColour.w;
            candidate[k] = palette.read(uint(slot[k])).rgb;
        }
        float3 nearest = candidate[0];
        if (cam.material.w < 0.5) {
            // AS IT WAS: whichever of the three the interpolated colour is
            // nearest. Kept because the test of one is the difference from
            // the other.
            float nearestD = distance_squared(in.colour.rgb, candidate[0]);
            for (uint k = 1; k < 3u; ++k) {
                float d = distance_squared(in.colour.rgb, candidate[k]);
                if (d < nearestD) { nearestD = d; nearest = candidate[k]; }
            }
        } else {
            // **THE SAME FUNCTION THE TRACER CALLS, on the same weights.**
            // The weights are solved from the fragment's place on the mesh
            // against its triangle's three corners: an affine fact, so the
            // assembly's transform does not come into it.
            float3 q0 = meshVertex[corner[0]].positionColour.xyz;
            float3 e1 = meshVertex[corner[1]].positionColour.xyz - q0;
            float3 e2 = meshVertex[corner[2]].positionColour.xyz - q0;
            float3 across = cross(e1, e2);
            float area = dot(across, across);
            if (area > 1.0e-20) {
                float3 r = in.object - q0;
                float b1 = dot(cross(r, e2), across) / area;
                float b2 = dot(cross(e1, r), across) / area;
                float3 w = float3(1.0 - b1 - b2, b1, b2);
                // **THE DERIVATIVE IS TAKEN OF THE VARYING, NOT OF THE
                // WEIGHTS.** `dfdx(w)` was the first form of this and drew
                // pale dashes along the mesh's diagonals: a derivative is a
                // difference from the pixel beside this one, which on a
                // triangle's edge is a helper invocation, and what
                // `primitive` holds there is not this triangle. The weights
                // are linear in the position, so the position's own
                // derivative goes through the same solve instead.
                float3 rx = dfdx(in.object), ry = dfdy(in.object);
                float2 wx = float2(dot(cross(rx, e2), across),
                                   dot(cross(e1, rx), across)) / area;
                float2 wy = float2(dot(cross(ry, e2), across),
                                   dot(cross(e1, ry), across)) / area;
                BoundaryChoice c = boundaryChoice(
                    slot, w, float3(-wx.x - wx.y, wx.x, wx.y),
                    float3(-wy.x - wy.y, wy.x, wy.y), true);
                nearest = mix(candidate[c.second], candidate[c.first],
                              c.share);
            }
        }
        // **THE SEAM BAND.**
        //
        // The cut that made the boundary exact also made it a knife edge:
        // every sub-triangle is one colour, so the soft path above finds no
        // second colour and never fires. Measured across a chain boundary
        // on 1BL8, a ONE pixel transition.
        //
        // `0.5 + 0.5 * t` rather than `t` is what makes this continuous. At
        // the seam t is zero on BOTH sides and both compute the same even
        // mix, so the two ramps meet at the same colour instead of at a
        // step. A pixel's width of ramp either side is an antialias; this
        // is `SurfaceBuilder.seamBand` of real width, which also dissolves
        // the straight segment the boundary draws inside each triangle.
        //
        // Marc, 2026-12-14: *"smoother transitions between colors, and not
        // straight line edge transitions"*.
        if (cam.seam.y > 0.5 && in.seam >= 0.0) {
            float otherSlot = floor(in.seam);
            float t = clamp(in.seam - otherSlot, 0.0, 1.0);
            float3 across = palette.read(uint(otherSlot)).rgb;
            nearest = mix(across, nearest, 0.5 + 0.5 * t);
        }
        float4 base = float4(nearest, in.colour.a);
        // Two-sided lighting: a ribbon is thin and its inside face is visible
        // wherever the chain turns back on itself, so a one-sided term leaves
        // black patches inside every helix.
        float3 n = in.normalView;
        // §6'S THREE-POINT RIG, not one light.
        //
        // `cam.lighting` has carried (key, fill, rim, ambient) since task
        // 4.14, and this shader used **key and ambient only** — so a cartoon
        // was lit by a single lamp and read flat beside PyMOL's, which was on
        // Marc's list of things worse than PyMOL at the G4 review.
        //
        // The INTENSITIES come from the preset, which is what `--lighting`
        // changes. The DIRECTIONS are the standard placement and live here:
        // putting them in the uniform would mean editing the three Metal
        // files that each declare their own CameraUniforms and must match
        // exactly, for no gain — a rig's geometry is not per-preset, only its
        // levels are.
        //
        // Fill opposes the key and lifts the shadow side instead of letting it
        // crush to ambient. Rim comes from behind and separates the subject
        // from the ground, which is the half that makes a cartoon read as a
        // solid object rather than a coloured shape.
        float3 kDir = normalize(float3( 0.3,  0.5,  1.0));
        float3 fDir = normalize(float3(-0.6, -0.2,  0.8));
        float3 rDir = normalize(float3( 0.0,  0.35, -1.0));
        // Two-sided on all three: a ribbon is thin and its inside face is
        // visible, which is why these are abs() rather than max(…, 0).
        float dKey  = abs(dot(n, kDir));
        float dFill = abs(dot(n, fDir));
        float dRim  = abs(dot(n, rDir));
        float diffuse = dKey;
        // §6'S LIGHT RIG, not a hard-coded 0.25/0.75.
        //
        // `Lighting.intensities` and `.ambient` have carried these numbers
        // since task 4.14 and nothing read them, so all five presets
        // rendered byte-identically — while STYLE.md's decision log said
        // they were "implemented as a view-space light rig and reached
        // through --lighting". True of `gawp-cli raymarch`, false of every
        // figure.
        float amb = cam.lighting.w;
        float key = cam.lighting.x;
        float fill = cam.lighting.y;
        float rim  = cam.lighting.z;
        float3 lit = base.rgb * (amb + key * dKey + fill * dFill + rim * dRim);

        // §6'S MATERIAL ON THE CARTOON, which is §6's own example:
        // `show the protein as cartoon in waxy deep blue`. Materials reached
        // the impostors and the surface raymarch and not this shader — so
        // the one style the spec demonstrates them on was the one that
        // ignored them.
        //
        // Two-sided, like the diffuse term above: a ribbon's inside face is
        // visible where the chain turns, and a highlight that appeared on
        // only one side would read as a hole.
        float specStrength = cam.material.y;
        if (specStrength > 0.0) {
            // `RibbonOut` carries a VIEW-SPACE normal and no position, so
            // there is no world point to subtract from the eye — my first
            // version reached for `in.worldPos`, which does not exist, and
            // the shader failed to compile.
            //
            // In view space the eye looks down −z, so the direction TO it is
            // (0, 0, 1) — exact for an orthographic camera, which is what
            // every exported figure uses (`Camera(isOrthographic: true)`).
            float3 toEye = float3(0.0, 0.0, 1.0);
            // Specular from the KEY light, which is where a highlight comes
            // from on a three-point rig; fill and rim contribute diffuse only.
            float3 halfway = normalize(kDir + toEye);
            float spec = pow(abs(dot(n, halfway)),
                             max(cam.material.x, 2.0));
            lit += float3(spec * specStrength);
        }
        if (cam.material.z > 0.5) {
            lit = floor(lit * 4.0 + 0.5) / 4.0;
        }
        // **THE SELECTION, WHERE IT CAN BE SEEN.**
        //
        // Applied AFTER the posterise above, because a selection is chrome
        // and not part of the figure: it must not be quantised into the Ink
        // style's bands, and it must not survive into an export, which it
        // does not — the exporter builds its own mesh with no selection.
        //
        // TWO CUES, NOT ONE. A brightness lift alone is invisible on a pale
        // residue and a tint alone is invisible on a residue already that
        // hue, so a selected residue is both lifted towards white and given
        // a rim where the surface turns away from the eye. The rim is what
        // reads at a glance, the lift is what reads on a dark ground, and the
        // pair survives any `colour by` the figure is carrying.
        //
        // ~8% of men have red-green CVD, which is why this is not "make it
        // green": luminance and silhouette carry the signal, hue does not.
        if (in.selected > 0.5) {
            float facing = abs(dot(n, float3(0.0, 0.0, 1.0)));
            float rim = pow(1.0 - facing, 2.0);
            // **TWO-TONE, OR IT VANISHES ON A PALE CARTOON.**
            //
            // This lifted 28% toward white and ADDED a white rim. The note
            // above says in as many words that "a brightness lift alone is
            // invisible on a pale residue" — and then lifted, only ever
            // upward. `show the protein as cartoon in light grey` on a white
            // page is the commonest figure there is, and selecting on it
            // pushed pale grey toward white: the highlight disappeared into
            // the background. Marc, reporting it as broken: "selections
            // still not working."
            //
            // The signal now moves AWAY from the residue's own luminance, so
            // a pale cartoon darkens and a dark one brightens. Still
            // luminance and silhouette rather than hue, for the ~8% of men
            // with red-green CVD, and still absent from the exporter, which
            // builds its own mesh.
            float luma = dot(lit, float3(0.2126, 0.7152, 0.0722));
            float3 toward = (luma > 0.5) ? float3(0.0) : float3(1.0);
            // **A NEON HALO, AS MOL\* DRAWS ONE.** Marc, 2026-11-25:
            // *"Use neon halos for selected residues like Mol\* does"*.
            //
            // The achromatic lift stays and is reduced to a third of what
            // it was: it is what keeps the cue visible to the ~8% of men
            // with red-green CVD, and it is what keeps a selection legible
            // on a pale cartoon on a white page — the case Marc reported as
            // "selections still not working" the last time this changed.
            // Hue is now the loud part and luminance is the reliable part,
            // rather than luminance alone doing both jobs badly.
            //
            // ADDITIVE and unlit, so it glows rather than shades: a halo
            // that took the three-point rig would go dark on the shadowed
            // side of a helix, which is where a selection most needs to
            // read. The same cyan the impostor halo uses, so a selected
            // residue drawn as spheres and one drawn as cartoon are
            // recognisably the same mark rather than two conventions.
            //
            // The exponent is 1.5 rather than 2: Mol\*'s highlight reaches
            // further in from the silhouette than a specular rim does, and
            // at 2 the glow was a hairline on a thin ribbon edge.
            float glow = pow(1.0 - facing, 1.5);
            lit = mix(lit, toward, 0.10);
            lit = mix(lit, toward, rim * 0.25);
            lit += float3(0.25, 0.85, 1.0) * glow * 1.35;
        }
        out.colour = float4(lit, 1.0);
        // **THE CARTOON IS PICKABLE NOW.** This wrote 0 — "not a pickable
        // atom... residue picking goes through the atom buffer underneath" —
        // and in a cartoon view there is no atom buffer underneath, because
        // the atoms are not drawn. Clicking the default view of any
        // structure therefore selected nothing.
        //
        // Already +1 encoded by the packing, so 0 still means nothing here.
        out.atomID = uint(in.pickID);
        return out;
    }

    // ===== THE MAP IS DRAWN AS A MESH, AND A MESH IS NOT LIT. =====
    //
    // Marc, 2026-12-13: *"The electron density should be a fine mesh,
    // not a surface, use pymol like defaults."*
    //
    // Its own pipeline, for two reasons that both matter.
    //
    // **It cannot share the ribbon's fragment.** That one reads the
    // three corner colours of the TRIANGLE it is shading, out of the
    // index buffer, to put a colour boundary in the right place
    // (`ColourBoundary`). Drawn as lines, the same lookup reads a
    // triangle that is not there and shades from whatever two indices
    // happen to sit beside it.
    //
    // **And a map must not be lit.** Lighting a wireframe shades each
    // line by a normal that belongs to a surface which is no longer
    // being drawn, so the mesh would brighten and dim as the camera
    // moves — motion that reads as the DENSITY changing. PyMOL, Coot
    // and O all draw map lines in flat colour, and the flatness is the
    // feature: every line the same weight, so what varies in the
    // picture is the density and nothing else.
    struct MeshOut {
        float4 position [[position]];
        float4 colour;
    };

    // **HOW HEAVY THE LINE IS.** A line primitive is one pixel wide and
    // Metal has no other width. A heavier line is the same lines drawn
    // again, moved by part of a pixel (`MeshStroke.passes`); a lighter
    // one is drawn once at a fraction of its colour, which is what a
    // line thinner than a pixel is once it has been sampled.
    struct MeshStroke {
        float2 offset;      // in clip space, before the divide by w
        float  alpha;
        float  pad;
    };

    vertex MeshOut mesh_vertex(
        uint vid                            [[vertex_id]],
        uint iid                            [[instance_id]],
        const device RibbonVertex *verts    [[buffer(0)]],
        constant CameraUniforms &cam        [[buffer(3)]],
        const device float *instances       [[buffer(4)]],
        constant MeshStroke &stroke         [[buffer(5)]],
        texture1d<float> palette            [[texture(0)]])
    {
        MeshOut out;
        RibbonVertex v = verts[vid];
        // The assembly applies to the map as it does to the cartoon;
        // see the note in `ribbon_vertex`.
        uint base = iid * 12;
        float3 p = v.positionColour.xyz;
        float3 tp = float3(
            instances[base + 0] * p.x + instances[base + 1] * p.y
          + instances[base + 2] * p.z + instances[base + 3],
            instances[base + 4] * p.x + instances[base + 5] * p.y
          + instances[base + 6] * p.z + instances[base + 7],
            instances[base + 8] * p.x + instances[base + 9] * p.y
          + instances[base + 10] * p.z + instances[base + 11]);
        out.position = cam.viewProjection * float4(tp, 1.0);
        out.position.xy += stroke.offset * out.position.w;
        out.colour = palette.read(uint(v.positionColour.w));
        out.colour.a *= stroke.alpha;
        return out;
    }

    // **THE SAME MESH, ACCUMULATED INSTEAD OF DRAWN.**
    //
    // `TransparencyPass` implemented weighted blended OIT (McGuire &
    // Bavoil 2013) and was constructed only in its own tests: nothing in
    // `Sources/` ever built one. The math was right and tested, and it had
    // no geometry path — `accumulate` draws one SCREEN-FILLING quad per
    // layer, which proves order-independence and cannot composite a
    // surface. So `show the protein as surface, 50% transparent` drew an
    // opaque surface in the viewport and task 2.13's criterion, "50%
    // surface over cartoon correct, not approximate", was unmet by the
    // only pass written to meet it.
    //
    // This is that pass's fragment shader with a real vertex behind it:
    // `mesh_vertex` unchanged, so the surface keeps its per-vertex palette
    // colour, and the weight is `TransparencyPass.weight` transcribed —
    // one function, two implementations, which is a thing to watch. The
    // Swift copy stays the authority because its tests are what establish
    // that order does not matter.
    struct MeshAccumOut {
        float4 accum  [[color(0)]];
        float  reveal [[color(1)]];
    };

    // **AND THE SAME LIGHT RIG THE OPAQUE SURFACE GETS.**
    //
    // The first version of this ran off `mesh_vertex`, which is the MAP
    // pipeline: `mesh_fragment` writes the palette colour and nothing
    // else, because a density wire is unlit on purpose. A surface put
    // through it came out flat — every facet one constant grey, the mesh's
    // own polygons legible as patches, which is precisely the "blotchy and
    // not smooth" Marc reported of surfaces on 2026-12-12. The opaque
    // surface rides in the ribbon's mesh and is lit by `ribbon_fragment`;
    // the transparent one has to be lit the same way or the two figures
    // disagree about what a surface looks like.
    //
    // `in.normalView` and `cam.lighting` are the same inputs, and the three
    // directions are transcribed from `ribbon_fragment` rather than
    // imported, which is a thing to watch: if that rig changes, this one
    // has to change with it. The specular term is left out — a highlight
    // on a 50% shell reads as a hole in it.
    fragment MeshAccumOut ribbon_oit_fragment(
        RibbonOut in                [[stage_in]],
        constant CameraUniforms &cam [[buffer(1)]],
        constant float &alpha       [[buffer(0)]])
    {
        MeshAccumOut out;
        float a = clamp(alpha, 0.0, 1.0);
        float3 n = in.normalView;
        float3 kDir = normalize(float3( 0.3,  0.5,  1.0));
        float3 fDir = normalize(float3(-0.6, -0.2,  0.8));
        float3 rDir = normalize(float3( 0.0,  0.35, -1.0));
        float amb = cam.lighting.w;
        float3 lit = in.colour.rgb * (amb
            + cam.lighting.x * abs(dot(n, kDir))
            + cam.lighting.y * abs(dot(n, fDir))
            + cam.lighting.z * abs(dot(n, rDir)));
        float z = max(abs(in.position.w), 1e-5);
        float d = clamp(1.0 - z / 500.0, 0.0, 1.0);
        float w = max(a, 1e-4) * max(1e-2, 3e3 * d * d * d);
        out.accum = float4(lit * a * w, a * w);
        out.reveal = 1.0 - a;
        return out;
    }

    fragment MeshAccumOut mesh_oit_fragment(
        MeshOut in                  [[stage_in]],
        constant float &alpha       [[buffer(0)]])
    {
        MeshAccumOut out;
        float a = clamp(alpha, 0.0, 1.0);
        // View depth is not interpolated through `MeshOut`, which carries
        // position and colour alone. `in.position.w` is the clip-space w
        // of a perspective projection, which IS view depth, and 1 under
        // the orthographic camera a figure export uses — where every
        // fragment then takes the same weight, and weighted blending with
        // equal weights is the average, which is the right answer when
        // there is no depth to order by.
        float z = max(abs(in.position.w), 1e-5);
        float d = clamp(1.0 - z / 500.0, 0.0, 1.0);
        float w = max(a, 1e-4) * max(1e-2, 3e3 * d * d * d);
        out.accum = float4(in.colour.rgb * a * w, a * w);
        out.reveal = 1.0 - a;
        return out;
    }

    fragment RibbonFragmentOut mesh_fragment(MeshOut in [[stage_in]])
    {
        RibbonFragmentOut out;
        out.colour = in.colour;
        // **NOT PICKABLE, and that is deliberate.** A click that lands
        // on a map line means the atom behind it: density is what you
        // look through to see the model, so it must not take the click
        // off the thing it is drawn around. 0 is "nothing here".
        out.atomID = 0;
        return out;
    }
    """#
}

extension RibbonMesh {

    /// **THE CROSS-SECTION ACROSS A SECONDARY-STRUCTURE BOUNDARY.**
    ///
    /// Every sample takes its own residue's kind, so the profile STEPS where
    /// the kind changes: a cartoon helix is 1.35 Å of half-width and the
    /// loop after it is 0.20, and those two numbers used to meet between
    /// adjacent samples. The ribbon ended in a square shoulder seven times
    /// its own thickness, at every helix and strand terminus in the figure.
    ///
    /// **MOL* INTERPOLATES INSTEAD**, read from
    /// `packages/graphics/src/repr/structure/visual/polymer-trace-mesh.ts`
    /// on 2026-11-26: it takes the size of the PREVIOUS residue, this one
    /// and the NEXT (`w0`, `w1`, `w2`), and `interpolateSizes` ramps between
    /// them along the segment, with its half-residue shift putting the
    /// transition across the junction rather than inside either run.
    ///
    /// This is that, as a tent filter over half a residue either side of
    /// each sample. A long helix is unchanged — every sample in the window
    /// has the same size — and only the samples within half a residue of a
    /// boundary move, which is exactly where the step was.
    ///
    /// The arrow is NOT smoothed with it: `widthScale` multiplies the result
    /// per sample, so a strand keeps its full width to its last residue and
    /// then the arrowhead tapers, as `ExtrudeCGOSurfaceStrand` and Mol*'s
    /// `arrowFactor` both do.
    /// **THE NORMAL OF THE SWEPT SURFACE, NOT OF THE CROSS-SECTION.**
    ///
    /// `crossSectionNormals` returns the gradient of `|x/w|^e + |y/h|^e = 1`
    /// in the ring's own plane. It is built from `s.binormal` and `s.normal`,
    /// so **every normal it can return is perpendicular to the tangent**.
    /// That is exact for a tube whose section never changes, and wrong by the
    /// ramp's own angle everywhere the ribbon gets wider or narrower:
    ///
    ///   - a β-strand ARROWHEAD tapers from 1.5 × 1.40 Å of half-width to
    ///     zero over one residue, about 3.35 Å of arc. Its side face slopes
    ///     at atan(2.10 / 3.35) = **32°**, and was lit as though it were
    ///     parallel to the axis.
    ///   - the arrow's BARB steps 1.40 → 2.10 Å in a single sample, 0.42 Å
    ///     of arc: a **59°** shelf facing back down the strand, lit as a
    ///     sidewall. That is the dark wedge in Marc's second screenshot.
    ///   - every secondary-structure BOUNDARY ramps 1.40 → 0.20 across a
    ///     residue even after `blendedDimensions` smooths it: **19°**.
    ///
    /// All three of the screenshots Marc sent on 2026-12-11 are β-strand
    /// arrowheads, which is what this predicts: a helix is 1.35 Å from end
    /// to end and has no ramp to get wrong.
    ///
    /// This is the same defect as the radial-normal sausage, one dimension
    /// over. That fix made the normal right AROUND the ring; nothing made it
    /// right ALONG the sweep, and no change to the cross-section could,
    /// because the cross-section is not the thing being shaded.
    ///
    /// The surface is `S(s,u) = C(s) + w(s)·B(s)·x(u) + h(s)·N(s)·y(u)`, so
    /// its normal is `∂S/∂s × ∂S/∂u`. Both derivatives are taken from the
    /// rings that were actually emitted rather than differentiated in
    /// closed form, which means the twist, the width ramp, the arrow and
    /// anything added later are all carried without this function being
    /// told about them.
    ///
    /// **THE BARB STAYS SHARP.** A centred difference across a one-sample
    /// step tilts the two rings either side of it and rounds the barb off,
    /// and `RibbonProfile.widthScale` says in as many words that the barbs
    /// ARE a discontinuity and smoothing them away is how the arrow stopped
    /// reading as an arrow. So where one side's step is more than three
    /// times the other's, the SMALLER side is used alone: the shelf keeps
    /// its own normal and the shaft keeps its own.
    ///
    /// Falls back to the cross-section normal wherever the geometry cannot
    /// answer — a collapsed ring at an arrow's tip, a zero-length step, a
    /// degenerate cross product — rather than emitting a zero vector.
    static func sweptNormals(rings: [[SIMD3<Float>]],
                             fallback: [[SIMD3<Float>]])
        -> [[SIMD3<Float>]] {
        guard rings.count >= 2 else { return fallback }
        var out = fallback
        for j in 0..<rings.count {
            let ring = rings[j]
            let m = ring.count
            guard m >= 3, j < fallback.count, fallback[j].count == m else { continue }
            let jPrev = max(j - 1, 0), jNext = min(j + 1, rings.count - 1)
            guard rings[jPrev].count == m, rings[jNext].count == m else { continue }
            for k in 0..<m {
                let back = ring[k] - rings[jPrev][k]
                let fwd = rings[jNext][k] - ring[k]
                let lb = simd_length(back), lf = simd_length(fwd)
                // One-sided across a deliberate discontinuity; centred
                // everywhere else.
                let ds: SIMD3<Float>
                if j == 0 { ds = fwd }
                else if j == rings.count - 1 { ds = back }
                else if lb > 3 * lf && lf > 1e-6 { ds = fwd }
                else if lf > 3 * lb && lb > 1e-6 { ds = back }
                else { ds = back + fwd }
                let du = ring[(k + 1) % m] - ring[(k + m - 1) % m]
                let n = simd_cross(ds, du)
                let len = simd_length(n)
                guard len > 1e-7 else { continue }
                var unit = n / len
                // The cross product's sign depends on the ring's winding and
                // the direction of travel; the cross-section normal already
                // points outward, so it decides.
                if simd_dot(unit, fallback[j][k]) < 0 { unit = -unit }
                out[j][k] = unit
            }
        }
        return out
    }

    /// A flat disc closing one end of a broken strip: a triangle fan from
    /// the ring's centre, every vertex carrying the SAME normal, which is
    /// what makes it read as a cut face rather than as more tube.
    ///
    /// PyMOL's `cCylCap::Flat`, and its arrow's own back face, are both
    /// this. A zero-area ring — the arrowhead's tip — produces degenerate
    /// triangles rather than a visible disc, which is correct and is why
    /// there is no guard against it.
    /// **THE BAND THAT TAKES AN ARROW INTO THE LOOP LEAVING IT.**
    ///
    /// Marc, 2026-12-24: *"I want the arrow to go straight into the
    /// cylindrical loop with no artifacts"*. Two rings of the same corner
    /// count, stitched with their OWN vertices, which is the whole point:
    ///
    ///   * the strip is broken here so the arrowhead keeps a hard crease —
    ///     one vertex carries one normal, and sharing the rings would
    ///     average the blade's flat face into the tube's round one and
    ///     round the tip off;
    ///   * but a break with nothing across it is a hole, and the arrow's
    ///     last ring is a 0.8 Å knife edge rather than the point the first
    ///     fix assumed, so a fan to its midpoint left a slit either side.
    ///
    /// Its own vertices give both: the join is sealed and the crease
    /// survives. The normals are the BAND'S own surface, from the ring edge
    /// crossed with the direction of travel, so it is shaded as the short
    /// bevel it is and not as either of the things it joins.
    static func appendJunctionBand(from tip: [SIMD3<Float>],
                                   to loop: [SIMD3<Float>],
                                   colour: Float, chosen: Float,
                                   into verts: inout [Float],
                                   _ idx: inout [UInt32]) {
        let m = tip.count
        guard m >= 3, loop.count == m else { return }
        let base = UInt32(verts.count / 8)
        // **A NORMAL PER CORNER, NOT PER RING.** The tip ring is
        // degenerate — zero width — so several of its corners coincide and
        // a cross product taken there is the zero vector. Each corner takes
        // the normal of the quad it starts, and falls back along the band
        // when that quad has no area.
        let axis = (tip.reduce(SIMD3<Float>(repeating: 0), +)
                    + loop.reduce(SIMD3<Float>(repeating: 0), +))
            / Float(2 * m)
        // **ONE ORIENTATION FOR BOTH RINGS**, taken from the band's own
        // direction of travel. An earlier draft computed each ring's
        // normal from its own neighbour and negated one of the two to put
        // them back in agreement, which is the same answer by a route that
        // invites a sign error. `along` is tip -> loop for every corner.
        func normal(at k: Int, on ring: [SIMD3<Float>]) -> SIMD3<Float> {
            let k2 = (k + 1) % m
            let along = loop[k] - tip[k]
            var edge = ring[k2] - ring[k]
            // The tip ring is DEGENERATE — the head tapers to zero width —
            // so corners coincide there and its own edge can be the zero
            // vector. The other ring's edge is the same edge of the band.
            if simd_length(edge) < 1e-6 { edge = loop[k2] - loop[k] }
            if simd_length(edge) < 1e-6 { edge = tip[k2] - tip[k] }
            let n = simd_cross(edge, along)
            if simd_length(n) > 1e-6 { return simd_normalize(n) }
            // Degenerate both ways: outwards from the band's axis, which is
            // the best available answer and is never the zero vector.
            let r = (ring[k] + loop[k]) * 0.5 - axis
            return simd_length(r) > 1e-6 ? simd_normalize(r)
                : SIMD3<Float>(0, 0, 1)
        }
        for k in 0..<m {
            let n = normal(at: k, on: tip)
            verts.append(contentsOf: [tip[k].x, tip[k].y, tip[k].z, colour,
                                      n.x, n.y, n.z, chosen])
        }
        for k in 0..<m {
            let n = normal(at: k, on: loop)
            verts.append(contentsOf: [loop[k].x, loop[k].y, loop[k].z, colour,
                                      n.x, n.y, n.z, chosen])
        }
        // Wound the same way as the strip's own rings, so the band faces
        // out with them rather than being the one piece culled away.
        let a = base, b = base + UInt32(m)
        for k in 0..<m {
            let k1 = UInt32(k), k2 = UInt32((k + 1) % m)
            idx.append(contentsOf: [a + k1, b + k1, b + k2,
                                    a + k1, b + k2, a + k2])
        }
    }

    static func blendedDimensions(_ samples: [RibbonSample], style: Style)
        -> [(Float, Float)] {
        let raw = samples.map {
            RibbonProfile.dimensions(style: style, kind: $0.kind,
                                     nucleic: $0.isNucleic)
        }
        // Half a residue of samples either side. `RibbonBuilder.subdivisions` is
        // the number of samples a residue is drawn with, so this is the
        // same half-residue Mol*'s shift of 0.5 describes.
        let reach = max(1, RibbonBuilder.subdivisions / 2)
        var out = raw
        for j in 0..<raw.count {
            // **A SHEET IS NOT BLENDED, IN EITHER DIRECTION.**
            //
            // PyMOL does not blend across a secondary-structure boundary at
            // all: each run is its own extrusion and the junction is an
            // overlap, not a ramp. The tent filter was added here on
            // 2026-11-26 for the square shoulder at a terminus, and for a
            // helix running into a loop it is still the right answer — but
            // on a STRAND it eats the arrow. The barb is meant to be
            // `1.5 × 1.40 = 2.10` Å and the blend had already pulled the
            // base down to 1.0 by the time the head got there, so the
            // shoulder was a third shallower than PyMOL's before the
            // arrow was even applied. `RibbonMesh.build` breaks the strip
            // at the arrow's tip, so the ramp has nothing left to smooth.
            if samples[j].kind.isSheet { continue }
            var w: Float = 0, t: Float = 0, total: Float = 0
            for k in max(0, j - reach)...min(raw.count - 1, j + reach) {
                // And a sheet's own size does not leak OUT either, or the
                // loop leaving an arrow starts fat.
                if samples[k].kind.isSheet { continue }
                // A tent: full weight at the sample, falling to zero at the
                // edge of the window. A box filter would move the profile
                // of a long run's END residue as much as its middle.
                let weight = 1 - Float(abs(k - j)) / Float(reach + 1)
                w += raw[k].halfWidth * weight
                t += raw[k].halfThickness * weight
                total += weight
            }
            guard total > 0 else { continue }
            out[j] = (w / total, t / total)
        }
        return out
    }
}

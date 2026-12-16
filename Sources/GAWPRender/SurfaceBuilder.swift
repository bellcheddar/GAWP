// From a structure to a drawable solvent surface.
//
// `SparseSDF` could allocate, compute and sample; `SurfaceNets` can
// triangulate. This joins them to a `Structure`, which is the step that makes
// `as surface` a thing the renderer can actually draw rather than a style the
// grammar accepts and the card apologises for.

import Foundation
import GAWPData
import simd

/// `SurfaceMesh` in `RibbonMesh`'s vertex layout: interleaved float4
/// (position.xyz, colourIndex) + float4 (normal.xyz, 0).
///
/// Sharing that layout is what lets a surface use the ribbon's pipeline with
/// no new shader; the mesher is free to keep its own natural
/// positions/normals/indices form.
public struct InterleavedMesh: Sendable {
    public var vertices: [Float] = []
    public var indices: [UInt32] = []

    /// **MEASURED ON THE MESH, BEFORE THE COLOUR CUT.**
    ///
    /// Not computed from `vertices` and `indices`: the cut deliberately
    /// puts TWO vertices at every colour boundary, one per side, so the
    /// drawn mesh is coincident-sheeted by design and any measurement of
    /// it measures the cut. 1UBQ scored 11,670 edges with one triangle
    /// that way, against 4 for the surface the mesher actually built.
    ///
    /// Nil unless the caller asked for it: the live viewport rebuilds a
    /// surface on every contour drag and §9's budget has no room for a
    /// pass over ninety thousand edges inside it.
    public var manifoldness: Manifoldness?
    /// Floats per vertex: x y z slot nx ny nz pad.
    ///
    /// **STILL 8, AND THE REASON IS THE POINT.** I changed it to 10 for
    /// the candidate-slot pair, built it, and only then followed the
    /// mesh to the GPU: `SceneRenderer` pours an `InterleavedMesh`
    /// straight into `RibbonMesh.upload(vertices:indices:)`. The surface
    /// does not have a vertex format. It borrows the RIBBON's, which is
    /// 8 floats wide, and widening one side of a shared buffer
    /// reinterprets the other at the wrong offset — geometry that still
    /// draws, which is the failure a renderer cannot see.
    ///
    /// So the colour-boundary change is a change to the ribbon's format
    /// and shader, which the surface then inherits — and the ribbon's
    /// fragment already softens its own colour edges. Whether the
    /// surface can simply be given the fields that path already reads is
    /// the first thing to settle next, and it is a much smaller question
    /// than the one in the row above.
    ///
    /// **A CONSTANT because the colour-boundary fix changes it.** The
    /// 2026-12-13 design needs two candidate slots and a blend scalar
    /// where there is one spare channel, so this becomes 10. It was
    /// written as a bare `8` in three places here and read as `/ 8` by
    /// consumers that never named it; one of them missed is a mesh
    /// reinterpreted at the wrong offset, which draws something that
    /// looks like geometry and is not. Named once, changed once.
    /// Named `floatsPerVertex` and not `stride`: inside the type a
    /// static `stride` shadows `Swift.stride(from:to:by:)`, so walking
    /// the triangle list stopped compiling the moment the constant
    /// existed. The compiler caught it; a shadow that merely changed
    /// which overload was picked would not have.
    /// Half the width of the colour blend across a seam, in Ångström.
    ///
    /// 0.8 Å is a little over one voxel at the 0.5 Å sampling the mesher
    /// uses, so the band covers the straight segment the boundary polyline
    /// draws inside each triangle — which is the other half of what Marc
    /// asked for, *"not straight line edge transitions"*. Wider reads as a
    /// smear and stops saying where the boundary is.
    public static let seamBand: Float = 0.8
    public static let floatsPerVertex = 8
    public var vertexCount: Int { vertices.count / Self.floatsPerVertex }
    public var triangleCount: Int { indices.count / 3 }

    public init() {}

    /// **TWO MESHES AS ONE, keeping the second one's own colours.**
    ///
    /// §2.2 decision 2's signed pair is one claim drawn in two colours —
    /// the +3σ lobe and the −3σ lobe of the same residual map — and the
    /// renderer has a single slot for the map. Concatenating the vertex
    /// arrays and rebasing the indices is all that is needed, because
    /// colour is a per-vertex channel here rather than a draw-call
    /// uniform: that is what lets green and red live in one buffer.
    public func appending(_ other: InterleavedMesh) -> InterleavedMesh {
        guard !other.indices.isEmpty else { return self }
        guard !indices.isEmpty else { return other }
        var out = self
        let base = UInt32(vertexCount)
        out.vertices.append(contentsOf: other.vertices)
        out.indices.append(contentsOf: other.indices.map { $0 + base })
        return out
    }

    /// **A COLOUR BOUNDARY IS REFINED; THE REST OF THE SURFACE IS NOT.**
    ///
    /// A vertex carries one palette slot, so the line where two categories
    /// meet can only run between vertices — and at the 0.5 Å sampling that
    /// is a visible staircase on a 300 dpi page, which is what Marc reported
    /// on 2026-12-07 as *"heavy triangulation"* in the colour transitions.
    /// Nothing about the SHADING fixes that: the path itself is quantised.
    ///
    /// Making the whole surface finer would fix it and costs everywhere —
    /// 1ATP is 88k vertices at 0.5 Å and would be ~350k at 0.25 Å, for
    /// detail no part of the figure but the boundary can show. So only the
    /// triangles that actually straddle a colour change are split, each into
    /// four, and only those; a triangle whose three vertices agree is passed
    /// through untouched. Each level quarters the step, and the work is
    /// proportional to the LENGTH of the boundary rather than the area of
    /// the surface.
    ///
    /// A midpoint takes its colour from the field at its own position, which
    /// is what moves the boundary — interpolating the two ends' slots would
    /// reproduce the staircase one level down and, worse, could average two
    /// slots into a third (see `RibbonOut.colour`). Its normal is the
    /// normalised sum of the two ends', so the split changes where the
    /// colour changes and not how the surface is lit.
    public init(_ mesh: SurfaceMesh,
                colourFor: (SIMD3<Float>) -> UInt8) {
        var positions = mesh.positions
        var normals = (0..<positions.count).map {
            $0 < mesh.normals.count ? mesh.normals[$0] : SIMD3<Float>(0, 1, 0)
        }
        var colours = positions.map(colourFor)
        var tris = mesh.indices

        // **THE BOUNDARY IS CUT WHERE IT ACTUALLY IS.**
        //
        // **THIS REPLACED A REFINEMENT PASS THAT QUARTERED BOUNDARY
        // TRIANGLES, AND THE NUMBERS ARE WHY.** That pass cost 82% more
        // triangles and moved the jaggedness index from 0.256 to 0.244,
        // against a staircased control at 0.304 and a smooth one at
        // 0.031 — so it was paying a great deal for almost nothing, and
        // only an invalid metric had ever said otherwise. The reason it
        // could not work is the lattice. Surface Nets puts
        // one vertex per grid cell, so a boundary made of per-vertex
        // labels can only run BETWEEN vertices: a staircase with 0.5 Å
        // treads, about ten pixels at slide zoom. Quartering a triangle
        // quarters the tread and leaves the staircase.
        //
        // So the triangle is cut along the real boundary instead. For
        // each edge whose ends disagree, bisection on `colourFor` finds
        // where the category actually changes — six halvings, a
        // sixty-fourth of an edge — and a vertex goes exactly there.
        // The boundary stops being a choice between lattice points and
        // becomes a polyline on the field itself.
        //
        // **TWO VERTICES AT EACH CUT, one per side.** A single vertex
        // would have to carry one of the two labels, which puts the
        // boundary half an edge off in whichever direction it chose.
        // Duplicating costs two vertices per cut and makes the line
        // exact.
        //
        // Only two-colour triangles are cut. Three colours meet at a
        // point, not along a line, and a straight cut there would state
        // an adjacency the field does not have, so a junction triangle is
        // passed through whole.
        //
        // **THIS SENTENCE USED TO END "they keep the quartered form
        // above", AND THERE HAS BEEN NO QUARTERED FORM SINCE THE CUT
        // REPLACED IT.** The paragraph two up says so itself. What a
        // junction triangle actually keeps is its three original corners
        // and its three different palette slots, which `ribbon_vertex`
        // resolves to RGB per corner — so the colour already crosses it
        // as a three-way blend rather than as a step.
        //
        // **AND THE SEAM BAND DOES REACH IT, measured on 2026-12-16
        // rather than assumed.** The worry was that a junction keeps a
        // knife edge because nothing puts a crossing vertex there. It
        // does not: the band is relaxed outward over the mesh's own
        // edges, and a junction triangle's corners are corners of the cut
        // triangles around it, so the distance arrives from them. 110 of
        // 110 on 4cha, 48 of 48 on 1hho, 16 of 16 on 1bl8 — every one
        // inside the band. `TripleJunctionTests` holds that, and its
        // control is this relaxation: at zero rounds all 158 go hard.
        //
        // They are also rare, which is the other half of "a point, not a
        // line": 0.13% of 4cha's mesh and 0.07% of 1hho's.
        // Hoisted out of the cut below: the seam band needs to know which
        // vertices were put ON the boundary, and that is exactly this.
        var crossings: [UInt64: (UInt32, UInt32)] = [:]
        if colours.count == positions.count {
            var cut: [UInt32] = []
            cut.reserveCapacity(tris.count)

            /// Where along `a`→`b` the field changes, as two new
            /// vertices: the one labelled like `a`, then like `b`.
            func crossing(_ a: UInt32, _ b: UInt32) -> (UInt32, UInt32) {
                let key = a < b ? UInt64(a) << 32 | UInt64(b)
                                : UInt64(b) << 32 | UInt64(a)
                if let hit = crossings[key] {
                    return a < b ? hit : (hit.1, hit.0)
                }
                let pa = positions[Int(a)], pb = positions[Int(b)]
                let ca = colours[Int(a)]
                var lo: Float = 0, hi: Float = 1
                for _ in 0..<6 {
                    let mid = (lo + hi) * 0.5
                    if colourFor(pa + (pb - pa) * mid) == ca {
                        lo = mid
                    } else {
                        hi = mid
                    }
                }
                let t = (lo + hi) * 0.5
                let p = pa + (pb - pa) * t
                var n = normals[Int(a)] + (normals[Int(b)]
                                           - normals[Int(a)]) * t
                let len = simd_length(n)
                n = len > 1e-6 ? n / len : normals[Int(a)]
                positions.append(p); normals.append(n)
                colours.append(colours[Int(a)])
                let onA = UInt32(positions.count - 1)
                positions.append(p); normals.append(n)
                colours.append(colours[Int(b)])
                let onB = UInt32(positions.count - 1)
                let made = a < b ? (onA, onB) : (onB, onA)
                crossings[key] = made
                return (onA, onB)
            }

            var j = 0
            while j + 2 < tris.count {
                let v = (tris[j], tris[j + 1], tris[j + 2])
                j += 3
                let c = (colours[Int(v.0)], colours[Int(v.1)],
                         colours[Int(v.2)])
                if c.0 == c.1, c.1 == c.2 {
                    cut.append(contentsOf: [v.0, v.1, v.2])
                    continue
                }
                if c.0 != c.1, c.1 != c.2, c.0 != c.2 {
                    cut.append(contentsOf: [v.0, v.1, v.2])
                    continue
                }
                // Rotate so the odd corner is first: (odd, same, same).
                let r: (UInt32, UInt32, UInt32)
                if c.1 == c.2 { r = (v.0, v.1, v.2) }
                else if c.0 == c.2 { r = (v.1, v.2, v.0) }
                else { r = (v.2, v.0, v.1) }
                let (p1o, p1s) = crossing(r.0, r.1)
                let (p2o, p2s) = crossing(r.0, r.2)
                // The odd corner's own triangle, then the quad that is
                // left, as two triangles. Winding is preserved.
                cut.append(contentsOf: [r.0, p1o, p2o])
                cut.append(contentsOf: [p1s, r.1, r.2])
                cut.append(contentsOf: [p1s, r.2, p2s])
            }
            tris = cut
        }

        indices = tris

        // **THE SEAM, AND HOW FAR EACH VERTEX IS FROM IT.**
        //
        // The cut above makes the boundary EXACT and, in the same stroke,
        // perfectly hard: two vertices at every crossing, one labelled per
        // side, so every sub-triangle is a single colour. `ribbon_fragment`
        // softens a colour edge by finding a second colour among its
        // triangle's three corners — and after the cut there is never one.
        // The two fixes cancelled. Measured on 1BL8 coloured by chain, the
        // transition across a boundary is ONE pixel: a knife edge.
        //
        // Marc, 2026-12-14: *"the surface should be smoother and I want
        // smoother transitions between colors, and not straight line edge
        // transitions"*.
        //
        // So each vertex carries how far it is from the nearest seam and
        // what colour lies on the other side of it, and the fragment mixes
        // the two over a band. At the seam itself both sides compute the
        // same even mix, which is what makes the blend continuous across
        // it rather than two ramps meeting at a step.
        //
        // **PACKED INTO `normal.w`, because there is no ninth float.** The
        // surface borrows the RIBBON's vertex format and widening one side
        // of a shared buffer reinterprets the other at the wrong offset —
        // geometry that still draws, which is the failure a renderer cannot
        // see. `other + fraction` survives interpolation as long as every
        // corner of a triangle agrees on `other`, which holds here: only
        // two-colour triangles are cut, and a vertex out of range of any
        // seam stores its OWN colour as the other side, which makes the
        // mix a no-op whatever the fraction interpolates to.
        let band = Self.seamBand
        var seamDistance = [Float](repeating: band, count: positions.count)
        var seamOther = colours
        for (key, made) in crossings {
            _ = key
            for (v, partner) in [(made.0, made.1), (made.1, made.0)] {
                seamDistance[Int(v)] = 0
                seamOther[Int(v)] = colours[Int(partner)]
            }
        }
        // Relax outward over the mesh's own edges. Three rounds reach about
        // three vertices, and at 0.5 Å sampling that is past the band — the
        // cap is what stops it, not the round count.
        var edges: [[UInt32]] = Array(repeating: [],
                                      count: positions.count)
        var e = 0
        while e + 2 < tris.count {
            let t = (tris[e], tris[e + 1], tris[e + 2])
            e += 3
            edges[Int(t.0)].append(contentsOf: [t.1, t.2])
            edges[Int(t.1)].append(contentsOf: [t.0, t.2])
            edges[Int(t.2)].append(contentsOf: [t.0, t.1])
        }
        for _ in 0..<3 {
            for v in 0..<positions.count {
                for u in edges[v] {
                    let d = seamDistance[Int(u)]
                        + simd_distance(positions[v], positions[Int(u)])
                    if d < seamDistance[v] {
                        seamDistance[v] = d
                        seamOther[v] = seamOther[Int(u)]
                    }
                }
            }
        }

        // **`other` HAS TO BE CONSTANT ACROSS A TRIANGLE, and sharing
        // vertices is what stops it being.**
        //
        // `other + fraction` is one channel holding two numbers, and the
        // rasteriser interpolates the whole float. That is harmless while
        // every corner agrees on the integer part and nonsense the moment
        // they do not: `floor` then lands on whatever slot lies between
        // them. A triangle with one vertex ON a seam (other = B) and two
        // inland (other = their own A) is exactly that, and it is the
        // commonest triangle in the band.
        //
        // The first version shared vertices and drew a bright yellow fringe
        // along every teal/salmon boundary — two colours that mix to pale
        // green, so the fringe was not a blend at all but a third slot read
        // by accident.
        //
        // So a triangle that touches the band gets its own three vertices,
        // all carrying the `other` of whichever corner is nearest the seam.
        // Only band triangles are unshared, so the cost follows the LENGTH
        // of the boundary, as the cut above does.
        var outPositions = positions
        var outNormals = normals
        var outColours = colours
        // **A MESH WITH NO SEAM WRITES NOTHING, and that is not an
        // optimisation.**
        //
        // `normal.w` is the CARTOON's pick ID, and the vertex shader tells
        // the two apart by a uniform that only the surface layer sets. A
        // draw that renders a surface WITHOUT setting it decodes
        // `colour + 0.999` as `selected = fmod(0.999, 2) = 0.999` — and
        // draws the whole surface as a selected object. That is exactly
        // what happened: `show the protein as surface` on 1UBQ is a single
        // colour with no seam anywhere, and its temporal error doubled,
        // from 1.63 to 3.40, because every frame was drawing a highlight.
        //
        // So a single-colour surface writes the zero it always wrote, and
        // the fragment's own decode refuses a fractional pick ID besides.
        // Two guards, because the channel is shared and the failure is
        // silent.
        // **ZERO IS A VALID SEAM VALUE, WHICH IS WHY NOTHING MAY WRITE
        // IT.** `other + fraction` with both zero reads as "palette slot 0,
        // right on the seam", and the fragment duly mixed half of slot 0
        // into every pixel: a salmon surface came out nearly white. Every
        // vertex names its OWN colour as the other side instead, which
        // makes the mix a no-op wherever there is no seam to cross.
        let hasSeam = !crossings.isEmpty
        var outPacked = positions.indices.map {
            Float(colours[$0]) + 0.999
        }
        var unshared: [UInt32] = []
        unshared.reserveCapacity(indices.count)
        var t = 0
        while t + 2 < indices.count {
            let v = (Int(indices[t]), Int(indices[t + 1]),
                     Int(indices[t + 2]))
            t += 3
            let ds = [seamDistance[v.0], seamDistance[v.1],
                      seamDistance[v.2]]
            guard hasSeam, let near = ds.min(), near < band else {
                unshared.append(contentsOf: [UInt32(v.0), UInt32(v.1),
                                             UInt32(v.2)])
                continue
            }
            let corner = [v.0, v.1, v.2][ds.firstIndex(of: near)!]
            let other = Float(seamOther[corner])
            for (k, idx) in [v.0, v.1, v.2].enumerated() {
                _ = k
                outPositions.append(positions[idx])
                outNormals.append(normals[idx])
                outColours.append(colours[idx])
                // Capped below 1 so `floor` always recovers `other`: at
                // exactly 1.0 it would read the next palette slot.
                //
                // **AND HELD ABOVE 0, WHICH IS THE WHOLE POINT OF THE
                // FLOOR ABOVE.** `seamDistance` is exactly 0 at a crossing
                // vertex, so this wrote `other + 0.0` — a WHOLE NUMBER —
                // for every vertex sitting right on a boundary. The
                // tracer has no uniform telling it whether it holds a
                // cartoon or a surface, and the test it uses instead is
                // that a surface packs a FRACTION here: a whole number is
                // read as a residue's pick id, `id * 2 + selected`, and
                // `fmod(other, 2) > 0.5` lit every odd palette slot as a
                // SELECTED object. That is the white hairline measured
                // down every colour boundary on 2026-12-16 — 2,742 blown
                // pixels on a 4CHA surface coloured by chain, and 0 on the
                // same figure in one colour.
                //
                // The comment forty lines above says it: **zero is a valid
                // seam value, which is why nothing may write it.** It was
                // written about the no-seam case and the band path wrote
                // one anyway. 1/1024 of the band is far below anything the
                // blend can show and is not zero, which is all the floor
                // has to be.
                let f = min(max(seamDistance[idx] / max(band, 1e-6),
                                1.0 / 1024.0), 0.999)
                outPacked.append(other + f)
                unshared.append(UInt32(outPositions.count - 1))
            }
        }
        indices = unshared

        vertices.reserveCapacity(outPositions.count * Self.floatsPerVertex)
        for (i, p) in outPositions.enumerated() {
            let n = outNormals[i]
            vertices.append(contentsOf: [p.x, p.y, p.z, Float(outColours[i]),
                                         n.x, n.y, n.z, outPacked[i]])
        }
    }
}

public enum SurfaceBuilder {

    /// §3's three draggable parameters, with the defaults a structural
    /// biologist expects.
    public struct Parameters: Sendable {
        /// 1.4 Å — the radius of a water molecule, and the reason the
        /// solvent-accessible surface means anything physical.
        public var probeRadius: Float = 1.4
        /// Sample spacing. 0.5 Å resolves a surface finely enough for a
        /// figure; coarser is visibly faceted, finer costs cubically for
        /// detail no journal reproduces.
        public var voxelSize: Float = 0.5
        /// The isolevel. Zero is the surface itself.
        public var contour: Float = 0
        /// Solvent-EXCLUDED (the default, what every viewer draws and what
        /// "show the surface" means) or solvent-ACCESSIBLE (the locus of probe
        /// centres, which is what you want for burial and SASA).
        ///
        /// They differ by more than a constant offset: the excluded surface
        /// bridges clefts narrower than the probe, which is exactly the
        /// difference that matters when a figure makes a claim about a binding
        /// site.
        public var excluded = true

        public init(probeRadius: Float = 1.4, voxelSize: Float = 0.5,
                    contour: Float = 0, excluded: Bool = true) {
            self.probeRadius = probeRadius
            self.voxelSize = voxelSize
            self.contour = contour
            self.excluded = excluded
        }
    }

    /// **THE EXACT NORMAL ON A CONVEX PATCH, WHICH IS MOST OF THE
    /// SURFACE.**
    ///
    /// §4g.3, 2026-12-12: Marc photographed *"triangular facets across
    /// open surface, and dark triangles that look like shading errors"*,
    /// and the spec named the normal as the suspect. It was a theory for
    /// four days. `SurfaceNormalTests` measured it:
    ///
    /// | | share of vertices | mean error | p95 |
    /// |---|---|---|---|
    /// | convex patch | **1CRN 70%, 1UBQ 62%** | **17.2°, 17.4°** | 37.7°, 39.0° |
    /// | re-entrant | 29%, 37% | not scorable by this rule | — |
    ///
    /// Seventeen degrees on two thirds of the surface is faceting you can
    /// see, and it does not shrink with resolution: the drawn field is a
    /// chamfer distance transform, so its gradient carries the grid
    /// whatever the voxel size, which is what the mesher's own comment
    /// above `smoothingNormals` says.
    ///
    /// A CONVEX PATCH IS THE PART WITH NO AMBIGUITY. By definition it is
    /// the set of points at exactly one atom's radius from its centre, so
    /// the normal there is `normalize(p − aᵢ)` — exact, grid-independent,
    /// and needing nothing the field threw away. `SolventExcluded.apply`
    /// keeps no probe centres, so the re-entrant patches have no analytic
    /// normal available here and keep the smoothed gradient they have.
    /// Two thirds exact beats none exact; claiming the other third would
    /// need the probe centres kept, which is a larger change than the
    /// defect warrants.
    ///
    /// Classified by distance to the shell rather than by the field, so
    /// the test and the mesher agree on what "convex" means.
    @discardableResult
    static func analyticNormals(_ mesh: inout SurfaceMesh,
                                positions: [SIMD3<Float>],
                                radii: [Float],
                                parameters: Parameters) -> [Bool] {
        guard !positions.isEmpty,
              mesh.normals.count == mesh.positions.count else { return [] }
        var exact = [Bool](repeating: false, count: mesh.positions.count)
        // The shell a convex patch sits on. An excluded surface touches the
        // van der Waals sphere; an accessible one the probe-expanded one;
        // and `contour` moves either outwards, which is the whole point of
        // keeping it a uniform.
        let extra = parameters.excluded
            ? parameters.contour
            : parameters.probeRadius + parameters.contour
        var maxR: Float = 0
        for r in radii { maxR = max(maxR, r) }
        let reach = maxR + abs(extra) + parameters.voxelSize
        // A uniform grid over the atoms, so this is linear in vertices
        // rather than vertices × atoms. The live viewport rebuilds the
        // surface on every contour drag and §9's budget has no room for
        // thirty thousand × ten thousand.
        let cell = max(reach, parameters.voxelSize)
        func key(_ p: SIMD3<Float>) -> SIMD3<Int32> {
            SIMD3<Int32>((p / cell).rounded(.down))
        }
        var grid: [SIMD3<Int32>: [Int32]] = [:]
        for (i, p) in positions.enumerated() {
            grid[key(p), default: []].append(Int32(i))
        }
        let tol = parameters.voxelSize * 0.15
        for v in 0..<mesh.positions.count {
            let p = mesh.positions[v]
            let k = key(p)
            var best = Float.greatestFiniteMagnitude
            var bi = -1
            var dz: Int32 = -1
            while dz <= 1 {
                var dy: Int32 = -1
                while dy <= 1 {
                    var dx: Int32 = -1
                    while dx <= 1 {
                        if let bucket = grid[k &+ SIMD3(dx, dy, dz)] {
                            for j in bucket {
                                let i = Int(j)
                                let d = simd_length(p - positions[i])
                                    - (radii[i] + extra)
                                if abs(d) < abs(best) { best = d; bi = i }
                            }
                        }
                        dx += 1
                    }
                    dy += 1
                }
                dz += 1
            }
            guard bi >= 0, abs(best) < tol else { continue }
            let n = p - positions[bi]
            let len = simd_length(n)
            guard len > 1e-6 else { continue }
            mesh.normals[v] = n / len
            exact[v] = true
        }
        return exact
    }

    /// **AND THE SEAM, WHICH IS WHERE THE FIRST VERSION OF THIS WENT
    /// WRONG.**
    ///
    /// Giving the convex patches their exact normal drove the measured
    /// error from 17.2° to 0.008° and **made the picture worse**: 1UBQ
    /// came out with dark jagged slivers along every valley between
    /// atoms, where the smooth blob it had been showed none. The number
    /// improved and the deliverable degraded, which is the whole reason
    /// this repository looks at its own output.
    ///
    /// The cause is that a solvent-excluded surface is C1 — its convex
    /// and toroidal patches meet TANGENTIALLY, so at a seam the exact
    /// convex normal and the true re-entrant normal are the same vector.
    /// Before, both sides came from one smoothed grid gradient: both
    /// wrong, and wrong together, so the shading was continuous. Making
    /// one side exact exposed how wrong the other side had always been.
    ///
    /// So the exact normals are PINNED and the rest relax into them —
    /// the same Dirichlet shape as the ribbon's triple-junction
    /// relaxation, and for the same reason: a boundary that is known
    /// should propagate into a region that is not, rather than being
    /// averaged back into it. A convex vertex is never moved, so the
    /// 0.008° stands; a re-entrant vertex a long way from any seam is
    /// barely touched, because it has no exact neighbour to pull it.
    static func relaxNormals(_ mesh: inout SurfaceMesh, pinned: [Bool],
                             rounds: Int = 3) {
        guard rounds > 0, pinned.count == mesh.positions.count,
              !mesh.indices.isEmpty,
              mesh.normals.count == mesh.positions.count else { return }
        var neighbours = [[Int32]](repeating: [], count: mesh.positions.count)
        var i = 0
        while i + 2 < mesh.indices.count {
            let t = [Int(mesh.indices[i]), Int(mesh.indices[i + 1]),
                     Int(mesh.indices[i + 2])]
            for a in t {
                for b in t where b != a { neighbours[a].append(Int32(b)) }
            }
            i += 3
        }
        for _ in 0..<rounds {
            var next = mesh.normals
            for v in 0..<mesh.positions.count where !pinned[v] {
                var sum = mesh.normals[v]
                for n in neighbours[v] { sum += mesh.normals[Int(n)] }
                let len = simd_length(sum)
                if len > 1e-6 { next[v] = sum / len }
            }
            mesh.normals = next
        }
    }

    /// Builds the signed distance field over the given atoms.
    ///
    /// Separated from `mesh` so the two consumers §3 names can share one
    /// computation: the raymarcher (task 4.1, interactive) takes the field,
    /// the mesher (task 4.2, export only) takes the same field. Building it
    /// twice would be the duplication that has cost this project a day.
    /// **THE SPHERES THE FIELD IS MADE OF, in one place.**
    ///
    /// `field` gathered these inline and `analyticNormals` needs exactly
    /// the same list with exactly the same radii — a second copy of the
    /// radius rule would be this repository's commonest defect, and a
    /// normal computed against radii the field did not use is worse than
    /// no normal at all, because it looks right.
    public static func spheres(for structure: Structure, atoms: [Int])
        -> ([SIMD3<Float>], [Float]) {
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        let t = structure.atoms
        for i in atoms where i >= 0 && i < structure.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            radii.append(Element.radius(z: t.elementZ[i]))
        }
        return (positions, radii)
    }

    public static func field(for structure: Structure, atoms: [Int],
                             parameters: Parameters = Parameters())
        -> SparseSDF? {
        guard !atoms.isEmpty else { return nil }
        let (positions, radii) = spheres(for: structure, atoms: atoms)
        guard !positions.isEmpty else { return nil }

        let span = parameters.voxelSize * Float(SDFBrick.dimension)
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        for (i, p) in positions.enumerated() {
            lo = simd_min(lo, p - SIMD3(repeating: radii[i]))
        }
        let origin = lo - SIMD3(repeating: parameters.probeRadius + span)

        var sdf = SparseSDF(voxelSize: parameters.voxelSize, origin: origin)
        sdf.allocate(forAtoms: positions, radii: radii,
                     probeRadius: parameters.probeRadius)

        var maxRadius: Float = 0
        for r in radii { maxRadius = max(maxRadius, r) }
        let reach = maxRadius + parameters.probeRadius
        let cellsOut = max(Int((reach / span).rounded(.up)), 1)
        var buckets: [SIMD3<Int32>: [Int]] = [:]
        for (i, p) in positions.enumerated() {
            buckets[sdf.brickIndex(containing: p), default: []].append(i)
        }
        var nearPositions: [SIMD3<Float>] = []
        var nearRadii: [Float] = []
        var near: [Int] = []
        for index in sdf.bricks.keys {
            near.removeAll(keepingCapacity: true)
            var k = SIMD3<Int32>.zero
            k.z = index.z - Int32(cellsOut)
            while k.z <= index.z + Int32(cellsOut) {
                k.y = index.y - Int32(cellsOut)
                while k.y <= index.y + Int32(cellsOut) {
                    k.x = index.x - Int32(cellsOut)
                    while k.x <= index.x + Int32(cellsOut) {
                        if let b = buckets[k] { near.append(contentsOf: b) }
                        k.x += 1
                    }
                    k.y += 1
                }
                k.z += 1
            }
            guard !near.isEmpty else { continue }
            nearPositions.removeAll(keepingCapacity: true)
            nearRadii.removeAll(keepingCapacity: true)
            for i in near {
                nearPositions.append(positions[i])
                nearRadii.append(radii[i])
            }
            sdf.compute(index, positions: nearPositions, radii: nearRadii,
                        probeRadius: parameters.probeRadius)
        }
        if parameters.excluded {
            guard SolventExcluded.apply(to: &sdf,
                                        probeRadius: parameters.probeRadius)
            else { return nil }
        }
        return sdf
    }

    /// Builds a surface mesh over the given atoms.
    ///
    /// `atoms` is an index list rather than the whole structure, so
    /// `show the protein as surface` surfaces the protein and not the waters
    /// around it — which is the usual request, and surfacing the waters would
    /// bury the molecule in a shell of unrelated blobs.
    /// Clips a mesh to the neighbourhood of a set of points.
    ///
    /// §3's `with 2 Å carve` — *"surface clipped to a selection's
    /// neighbourhood, the most common surface idiom in med-chem figures"*.
    ///
    /// A TRIANGLE survives only if ALL THREE vertices are inside. Keeping a
    /// triangle with one vertex inside would leave a ragged fringe reaching
    /// out of the carved region, which reads as surface that is there — and
    /// the whole point of carving is to say what is near the ligand.
    public static func carve(_ mesh: InterleavedMesh,
                             to points: [SIMD3<Float>],
                             within radius: Float) -> InterleavedMesh {
        guard !points.isEmpty, radius > 0 else { return mesh }
        let r2 = radius * radius
        let stride = InterleavedMesh.floatsPerVertex
        let vertexCount = mesh.vertices.count / stride
        var inside = [Bool](repeating: false, count: vertexCount)
        for v in 0..<vertexCount {
            let o = v * stride
            let p = SIMD3(mesh.vertices[o], mesh.vertices[o + 1],
                          mesh.vertices[o + 2])
            for q in points where simd_length_squared(p - q) <= r2 {
                inside[v] = true
                break
            }
        }
        var out = InterleavedMesh()
        out.vertices = mesh.vertices
        var i = 0
        while i + 2 < mesh.indices.count {
            let a = Int(mesh.indices[i]), b = Int(mesh.indices[i + 1])
            let c = Int(mesh.indices[i + 2])
            i += 3
            guard a < inside.count, b < inside.count, c < inside.count,
                  inside[a], inside[b], inside[c] else { continue }
            out.indices.append(contentsOf: [UInt32(a), UInt32(b), UInt32(c)])
        }
        return out
    }

    /// The colour of the nearest surfaced atom, for a point on the surface.
    ///
    /// **A SURFACE USED TO BE ONE COLOUR, AND THE LEGEND SAID OTHERWISE.**
    /// Both callers passed `colourFor: { _ in surfaceColour }`, so
    /// `colour the protein by hydrophobicity` drew a three-entry legend over
    /// a surface painted entirely in whichever category the first surfaced
    /// atom happened to be. Haemoglobin came out uniformly greasy. That is a
    /// figure making a claim about a protein that is not true, which is the
    /// one failure this tool cannot have, and the shape being right is
    /// exactly why nobody would check it.
    ///
    /// The lookup is a uniform grid over the surfaced atoms. Every vertex of
    /// a solvent-excluded surface lies within `probeRadius + maxRadius` of an
    /// atom by construction, so the first ring that contains any atom
    /// contains the nearest one for any cell at least that wide — and the
    /// search widens anyway rather than trusting that, because a mesh carved
    /// or clipped after the fact can hand us a point the construction never
    /// promised.
    public struct AtomColourField {
        private let cell: Float
        private let buckets: [SIMD3<Int32>: [Int]]
        private let positions: [SIMD3<Float>]
        private let colours: [UInt8]
        private let fallback: UInt8

        public init(positions: [SIMD3<Float>], colours: [UInt8],
                    cell: Float = 6, fallback: UInt8 = 0) {
            precondition(positions.count == colours.count,
                         "one colour per position")
            self.cell = max(cell, 0.5)
            self.positions = positions
            self.colours = colours
            self.fallback = fallback
            var b: [SIMD3<Int32>: [Int]] = [:]
            for (i, p) in positions.enumerated() {
                b[Self.key(p, cell: max(cell, 0.5)), default: []].append(i)
            }
            self.buckets = b
        }

        private static func key(_ p: SIMD3<Float>, cell: Float) -> SIMD3<Int32> {
            SIMD3(Int32((p.x / cell).rounded(.down)),
                  Int32((p.y / cell).rounded(.down)),
                  Int32((p.z / cell).rounded(.down)))
        }

        public func colour(at p: SIMD3<Float>) -> UInt8 {
            guard !positions.isEmpty else { return fallback }
            let centre = Self.key(p, cell: cell)
            var best = -1
            var bestD = Float.greatestFiniteMagnitude
            var ring: Int32 = 0
            // WIDENS UNTIL IT HAS A WINNER AND THEN ONCE MORE. A nearer atom
            // can sit in the next ring out when the found one is near the far
            // face of its cell, so stopping at the first hit returns a colour
            // that is nearly always right, which is the worst kind.
            var ringsAfterHit = 0
            while ring < 16 {
                var k = SIMD3<Int32>.zero
                k.z = centre.z - ring
                while k.z <= centre.z + ring {
                    k.y = centre.y - ring
                    while k.y <= centre.y + ring {
                        k.x = centre.x - ring
                        while k.x <= centre.x + ring {
                            // Only the shell, since the interior was searched
                            // on an earlier pass.
                            let onShell = abs(k.x - centre.x) == ring
                                || abs(k.y - centre.y) == ring
                                || abs(k.z - centre.z) == ring
                            if onShell, let bucket = buckets[k] {
                                for i in bucket {
                                    let d = simd_distance_squared(positions[i], p)
                                    if d < bestD { bestD = d; best = i }
                                }
                            }
                            k.x += 1
                        }
                        k.y += 1
                    }
                    k.z += 1
                }
                if best >= 0 {
                    ringsAfterHit += 1
                    if ringsAfterHit > 1 { break }
                }
                ring += 1
            }
            return best >= 0 ? colours[best] : fallback
        }
    }

    /// How many distinct colour indices a built mesh carries.
    ///
    /// Printed by both callers, because a surface that collapsed to one
    /// colour looked exactly like a surface that was asked for one, and the
    /// difference is the whole correctness of the figure. The number is read
    /// off the mesh itself rather than off the palette: what is reported is
    /// what will be drawn.
    public static func distinctColours(in mesh: InterleavedMesh) -> Int {
        var seen = Set<UInt8>()
        var i = 3
        while i < mesh.vertices.count {
            seen.insert(UInt8(clamping: Int(mesh.vertices[i])))
            i += 8
        }
        return seen.count
    }

    public static func mesh(for structure: Structure,
                            atoms: [Int],
                            parameters: Parameters = Parameters(),
                            /// Measures what a closed surface owes, on the
                            /// mesh before the colour cut. Export only.
                            measuring: Bool = false,
                            colourFor: (SIMD3<Float>) -> UInt8 = { _ in 0 })
        -> InterleavedMesh {
        // Through `field`, so the mesher and the raymarcher cannot disagree
        // about what the surface IS. They disagree only about how it reaches
        // the screen, which is tasks 4.1 and 4.2 respectively.
        guard let sdf = field(for: structure, atoms: atoms,
                              parameters: parameters) else {
            return InterleavedMesh()
        }
        // **AND THE NORMALS ARE QUIETED.** See
        // `SurfaceMesh.smoothingNormals`: the solvent-excluded field is a
        // distance transform on a grid, so its gradient carries the grid's
        // noise however finely it is sampled, and the surface came out
        // mottled inside a single colour. Shading only — the geometry is
        // where the field put it, which a Laplacian pass over the
        // positions would not have left true.
        var mesh = MarchingCubes.mesh(
            sdf, MeshRequest(isoLevel: parameters.contour))
            .smoothingNormals()
        // **AND THEN THE TWO THIRDS OF IT THAT HAVE AN EXACT NORMAL GET
        // THE EXACT ONE.** After the smoothing, not before: smoothing
        // averages a vertex with its neighbours, so an exact normal laid
        // down first would be blurred back into the grid noise it was put
        // there to replace.
        let (sp, sr) = spheres(for: structure, atoms: atoms)
        let exact = analyticNormals(&mesh, positions: sp, radii: sr,
                                    parameters: parameters)
        relaxNormals(&mesh, pinned: exact)
        var out = InterleavedMesh(mesh, colourFor: colourFor)
        if measuring { out.manifoldness = mesh.manifoldness() }
        return out
    }

}

/// **WHAT A CLOSED SURFACE OWES, COUNTED.**
///
/// Every edge of a closed surface has exactly two triangles. One means a
/// boundary — a hole, or a flap with a free edge. More than two means a
/// non-manifold seam: sheets meeting along an edge, which a closed surface
/// cannot have and a marching-cubes mesh produces at its ambiguous cases.
///
/// None of this is visible while a surface is opaque: the extra sheets are
/// inside, behind a wall. Draw the same mesh at 50% and every one of them
/// accumulates, and they read as small hard-edged patches a few shades
/// darker than the surface around them — "blotchy", in the word Marc used
/// for surfaces on 2026-12-12. Proved by deleting exactly the triangles
/// that touch a seam edge and rendering again: the patches were replaced
/// by HOLES of the same shape in the same places.
///
/// Welds by position first. Marching cubes emits a vertex per cell, so a
/// shared edge is two coincident vertices and index adjacency alone calls
/// every triangle its own island — the first version of this measurement
/// did exactly that and reported zero edges.
public struct Manifoldness: Sendable, Equatable {
    /// Connected components, after welding.
    public var components: Int
    /// Edges with one triangle.
    public var boundary: Int
    /// Edges with more than two.
    public var seam: Int
    /// Edges in total, as a denominator for the two above.
    public var edges: Int

    public var isClosedManifold: Bool { boundary == 0 && seam == 0 }
}

extension SurfaceMesh {
    /// Quantised position key. 1/2048 Å is far below any feature and far
    /// above the float error of a coincident vertex.
    private func weldKey(_ v: UInt32) -> SIMD3<Int32> {
        let p = positions[Int(v)]
        return SIMD3<Int32>(Int32((p.x * 2048).rounded()),
                            Int32((p.y * 2048).rounded()),
                            Int32((p.z * 2048).rounded()))
    }

    /// **`weldingByPosition` IS OFF, and that is the whole of the
    /// measurement's accuracy.**
    ///
    /// Classic marching cubes emits a vertex per cell edge, so a shared
    /// edge is two coincident vertices and a measurement that does not
    /// weld calls every triangle its own island. Surface Nets emits one
    /// vertex per CELL and shares it by index, so there is nothing to
    /// weld — and welding actively lies: two cells whose vertices happen
    /// to land on the same quantised point get merged, and the edges
    /// around them come out odd.
    ///
    /// Welded, 1UBQ reported 1,300 edges with one triangle, which is a
    /// surface full of holes. Unwelded it reports 4, and the figure has
    /// no holes in it. The welded number was believed long enough to go
    /// into `BENCHMARKS.md` and to be chased through the mesher.
    public func manifoldness(weldingByPosition: Bool = false)
        -> Manifoldness {
        var at: [SIMD3<Int32>: UInt32] = [:]
        func weld(_ v: UInt32) -> UInt32 {
            guard weldingByPosition else { return v }
            let k = weldKey(v)
            if let j = at[k] { return j }
            at[k] = v
            return v
        }
        var count: [UInt64: Int] = [:]
        var parent: [UInt32: UInt32] = [:]
        func find(_ a: UInt32) -> UInt32 {
            var r = a
            while let p = parent[r], p != r { parent[r] = parent[p] ?? p; r = p }
            return r
        }
        func union(_ a: UInt32, _ b: UInt32) {
            let x = find(a), y = find(b)
            if parent[x] == nil { parent[x] = x }
            if parent[y] == nil { parent[y] = y }
            if x != y { parent[find(x)] = find(y) }
        }
        var i = 0
        while i + 2 < indices.count {
            let t = (weld(indices[i]), weld(indices[i + 1]),
                     weld(indices[i + 2]))
            for v in [t.0, t.1, t.2] where parent[v] == nil { parent[v] = v }
            union(t.0, t.1); union(t.0, t.2)
            for (x, y) in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] where x != y {
                let lo = min(x, y), hi = max(x, y)
                count[UInt64(lo) << 32 | UInt64(hi), default: 0] += 1
            }
            i += 3
        }
        var roots: Set<UInt32> = []
        for v in parent.keys { roots.insert(find(v)) }
        return Manifoldness(
            components: roots.count,
            boundary: count.values.filter { $0 == 1 }.count,
            seam: count.values.filter { $0 > 2 }.count,
            edges: count.count)
    }
}

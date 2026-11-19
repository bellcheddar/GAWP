// From a structure to a drawable solvent surface.
//
// `SparseSDF` could allocate, compute and sample; `SurfaceNets` can
// triangulate. This joins them to a `Structure`, which is the step that makes
// `as surface` a thing the renderer can actually draw rather than a style the
// grammar accepts and the card apologises for.

import Foundation
import GAWPData
import simd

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

    /// Builds a surface mesh over the given atoms.
    ///
    /// `atoms` is an index list rather than the whole structure, so
    /// `show the protein as surface` surfaces the protein and not the waters
    /// around it — which is the usual request, and surfacing the waters would
    /// bury the molecule in a shell of unrelated blobs.
    public static func mesh(for structure: Structure,
                            atoms: [Int],
                            parameters: Parameters = Parameters(),
                            colourFor: (SIMD3<Float>) -> UInt8 = { _ in 0 })
        -> SurfaceNets.Mesh {
        guard !atoms.isEmpty else { return SurfaceNets.Mesh() }
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        positions.reserveCapacity(atoms.count)
        radii.reserveCapacity(atoms.count)
        let t = structure.atoms
        for i in atoms where i >= 0 && i < structure.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            // The SAME Bondi radii the contact tests use. A surface built on
            // one radius table while `touching` used another would make
            // `residues touching the ligand` disagree with the picture of the
            // pocket they are touching.
            radii.append(Element.radius(z: t.elementZ[i]))
        }
        guard !positions.isEmpty else { return SurfaceNets.Mesh() }

        // The origin is placed at the atoms' lower corner, less the probe and
        // one brick of margin. Starting at the world origin instead would make
        // the brick indices depend on where the molecule happens to sit in
        // deposited coordinates, which is arbitrary and can be far away.
        let span = Float(SDFBrick.dimension) * parameters.voxelSize
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        for (i, p) in positions.enumerated() {
            lo = simd_min(lo, p - SIMD3(repeating: radii[i]))
        }
        let origin = lo - SIMD3(repeating: parameters.probeRadius + span)

        var sdf = SparseSDF(voxelSize: parameters.voxelSize, origin: origin)
        sdf.allocate(forAtoms: positions, radii: radii,
                     probeRadius: parameters.probeRadius)

        // ONLY THE ATOMS THAT CAN REACH EACH BRICK.
        //
        // `compute` tests every sample against every atom. For ubiquitin that
        // is 800k cells x 660 atoms = 528 MILLION distance evaluations, and
        // the whole surface took 47 seconds. A sample can only be near the
        // atoms whose probe-expanded sphere reaches its brick, and for a
        // protein that is a few dozen, not all of them.
        //
        // A uniform hash keyed by brick: built once in O(atoms), queried per
        // brick. It makes the cost proportional to the SURFACE rather than to
        // the product of two unrelated sizes, which is what lets this scale
        // past one small protein.
        var maxRadius: Float = 0
        for r in radii { maxRadius = max(maxRadius, r) }
        let reach = maxRadius + parameters.probeRadius
        // Exactly far enough, not one further. A sample anywhere in a brick
        // is within `reach` of an atom only if that atom lies in this brick or
        // within ceil(reach / span) of it. The extra ring this used to add
        // cost 125 buckets per brick where 27 are provably sufficient, and
        // "provably" is the operative word: the vertex counts are IDENTICAL
        // before and after, which is the check that separates an optimisation
        // from an approximation.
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
            // Gathered into reused buffers rather than two `map`s per brick:
            // a protein allocates a few thousand bricks and the arrays were
            // being rebuilt for every one of them.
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
            // Refuses rather than thrashing on a structure too large for the
            // dense scratch grid. A surface that takes a minute and tens of
            // gigabytes is not a feature, and silently falling back to the
            // accessible surface would be the substitution this whole change
            // exists to prevent.
            guard SolventExcluded.apply(to: &sdf,
                                        probeRadius: parameters.probeRadius)
            else { return SurfaceNets.Mesh() }
        }
        return SurfaceNets.build(sdf, isoLevel: parameters.contour,
                                 colourFor: colourFor)
    }
}

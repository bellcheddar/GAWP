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
    public var vertexCount: Int { vertices.count / 8 }
    public var triangleCount: Int { indices.count / 3 }

    public init() {}

    public init(_ mesh: SurfaceMesh, colourFor: (SIMD3<Float>) -> UInt8) {
        indices = mesh.indices
        vertices.reserveCapacity(mesh.positions.count * 8)
        for (i, p) in mesh.positions.enumerated() {
            let n = i < mesh.normals.count ? mesh.normals[i]
                                           : SIMD3<Float>(0, 1, 0)
            vertices.append(contentsOf: [p.x, p.y, p.z, Float(colourFor(p)),
                                         n.x, n.y, n.z, 0])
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

    /// Builds the signed distance field over the given atoms.
    ///
    /// Separated from `mesh` so the two consumers §3 names can share one
    /// computation: the raymarcher (task 4.1, interactive) takes the field,
    /// the mesher (task 4.2, export only) takes the same field. Building it
    /// twice would be the duplication that has cost this project a day.
    public static func field(for structure: Structure, atoms: [Int],
                             parameters: Parameters = Parameters())
        -> SparseSDF? {
        guard !atoms.isEmpty else { return nil }
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        let t = structure.atoms
        for i in atoms where i >= 0 && i < structure.atomCount {
            positions.append(SIMD3(t.x[i], t.y[i], t.z[i]))
            radii.append(Element.radius(z: t.elementZ[i]))
        }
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
        let stride = 8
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

    public static func mesh(for structure: Structure,
                            atoms: [Int],
                            parameters: Parameters = Parameters(),
                            colourFor: (SIMD3<Float>) -> UInt8 = { _ in 0 })
        -> InterleavedMesh {
        // Through `field`, so the mesher and the raymarcher cannot disagree
        // about what the surface IS. They disagree only about how it reaches
        // the screen, which is tasks 4.1 and 4.2 respectively.
        guard let sdf = field(for: structure, atoms: atoms,
                              parameters: parameters) else {
            return InterleavedMesh()
        }
        let mesh = MarchingCubes.mesh(
            sdf, MeshRequest(isoLevel: parameters.contour))
        return InterleavedMesh(mesh, colourFor: colourFor)
    }

}

// MapIsosurface.swift — a density map as a field the mesher can take.
//
// Task 4.3: "Volumes: MRC/CCP4 3D textures, raymarched isosurface, contour as
// uniform". `show the map as mesh` loaded a map, reported its grid and σ, and
// then said v1 draws no isosurface — because `MarchingCubes.mesh` takes a
// `SparseSDF` and nothing turned a `VolumeMap` into one.
//
// They are both sampled scalar fields. The only real difference is the SIGN
// CONVENTION: an SDF is negative inside, while density is HIGH inside. So the
// field stored here is `threshold − density`, which puts the isosurface at
// zero and the dense side on the negative side — the mesher's own convention,
// unchanged.

import Foundation
import simd
import GAWPData

public enum MapIsosurface {

    /// What a contour at a σ level actually resolved to.
    public struct Contour: Sendable {
        public let sigmaLevel: Float
        /// The absolute map value the σ level corresponds to.
        public let absolute: Float
        /// `SYMMETRY_MAPS.md` §2.2 decision 3: **state what σ is computed
        /// over**, because crystallographers think in σ, cryo-EM in
        /// absolute, "and nobody says which they used".
        public let sigmaBasis: String
        public let brickCount: Int
        public let sampledVoxels: Int

        public var describe: String {
            let abs = String(format: "%.3f", absolute)
            return "\(sigmaLevel >= 0 ? "+" : "")\(sigmaLevel)σ = \(abs) "
                 + "absolute (σ over the \(sigmaBasis)), "
                 + "\(brickCount) bricks, \(sampledVoxels) voxels"
        }
    }

    /// Brick a map into a field the mesher can walk.
    ///
    /// `voxelSize` is the SDF's sample spacing, not the map's: a map at 0.3 Å
    /// grid does not need a 0.3 Å mesh, and the mesher's cost is cubic in it.
    ///
    /// Returns nil when the map has no σ (a flat map has no contour) or when
    /// `value(at:)` can sample nothing — a triclinic cell, which the reader
    /// refuses rather than deorthogonalising wrongly.
    public static func field(from map: VolumeMap, sigmaLevel: Float,
                             voxelSize: Float = 0.6)
        -> (sdf: SparseSDF, contour: Contour)? {
        guard map.sigma > 0, voxelSize > 0 else { return nil }
        let threshold = map.absolute(fromSigma: sigmaLevel)

        var sdf = SparseSDF(voxelSize: voxelSize, origin: .zero)
        let d = Float(SDFBrick.dimension)
        let brickSpan = voxelSize * d

        // The cell box. `value(at:)` returns nil outside the sampled region,
        // so bricks that touch nothing are dropped rather than guessed at —
        // the same reason the reader returns nil rather than zero: "no data"
        // must not read as "no density".
        let nx = max(1, Int((map.cellLengths.a / brickSpan).rounded(.up)))
        let ny = max(1, Int((map.cellLengths.b / brickSpan).rounded(.up)))
        let nz = max(1, Int((map.cellLengths.c / brickSpan).rounded(.up)))

        var sampled = 0
        for bz in 0..<nz {
            for by in 0..<ny {
                for bx in 0..<nx {
                    let index = SIMD3<Int32>(Int32(bx), Int32(by), Int32(bz))
                    var brick = SDFBrick(index: index)
                    var any = false
                    let base = SIMD3<Float>(index) * brickSpan
                    for z in 0..<SDFBrick.dimension {
                        for y in 0..<SDFBrick.dimension {
                            for x in 0..<SDFBrick.dimension {
                                let p = base + SIMD3<Float>(
                                    Float(x), Float(y), Float(z)) * voxelSize
                                let i = x + SDFBrick.dimension
                                    * (y + SDFBrick.dimension * z)
                                if let v = map.value(at: p) {
                                    // threshold − density: zero AT the
                                    // contour, negative where density is
                                    // above it.
                                    brick.samples[i] = threshold - v
                                    any = true
                                    sampled += 1
                                } else {
                                    // Far OUTSIDE, not at the surface. A zero
                                    // here would put a contour on the edge of
                                    // every map.
                                    brick.samples[i] = brickSpan
                                }
                            }
                        }
                    }
                    if any { sdf.insert(brick) }
                }
            }
        }
        guard !sdf.bricks.isEmpty else { return nil }
        return (sdf, Contour(sigmaLevel: sigmaLevel, absolute: threshold,
                             sigmaBasis: map.sigmaBasis,
                             brickCount: sdf.brickCount,
                             sampledVoxels: sampled))
    }

    /// The mesh of a map at a σ level.
    public static func mesh(from map: VolumeMap, sigmaLevel: Float,
                            voxelSize: Float = 0.6)
        -> (mesh: SurfaceMesh, contour: Contour)? {
        guard let (sdf, contour) = field(from: map, sigmaLevel: sigmaLevel,
                                          voxelSize: voxelSize)
        else { return nil }
        // isoLevel 0: the field is already `threshold − density`.
        let m = MarchingCubes.mesh(sdf, MeshRequest(isoLevel: 0))
        return (m, contour)
    }
}

public extension MapIsosurface {

    /// A single plane through the volume, coloured by density.
    ///
    /// §2.3's `slice the map through ATP`. My refusal said a slice "is a
    /// different render path from the isosurface", which is true and was
    /// not the same as unreachable: `InterleavedMesh` already carries a
    /// PER-VERTEX colour index, so a fine grid of quads coloured by the
    /// density at each vertex is a slice, drawn by the mesh path that
    /// already works.
    ///
    /// Banded rather than smooth, because the palette is indexed — and for
    /// density that is the more honest picture anyway: a contour level is a
    /// decision, and bands show where the decisions fall.
    ///
    /// `nil` when the plane lies outside the map, rather than a blank quad
    /// that reads as "no density here".
    static func slice(of map: VolumeMap, through point: SIMD3<Float>,
                      normal: SIMD3<Float> = SIMD3<Float>(0, 0, 1),
                      halfWidth: Float = 15,
                      samples n: Int = 64,
                      colourFor: (Float) -> UInt8)
        -> (mesh: InterleavedMesh, note: String)? {
        guard n >= 2, halfWidth > 0, map.sigma > 0 else { return nil }
        // Two axes spanning the plane. Picking the smaller component of the
        // normal to cross against avoids the degenerate case where the
        // chosen axis is parallel to it.
        let nrm = simd_normalize(normal)
        let helper = abs(nrm.x) < 0.9 ? SIMD3<Float>(1, 0, 0)
                                      : SIMD3<Float>(0, 1, 0)
        let u = simd_normalize(simd_cross(nrm, helper))
        let v = simd_cross(nrm, u)

        var mesh = SurfaceMesh()
        var sampled = 0
        let step = 2 * halfWidth / Float(n - 1)
        for j in 0..<n {
            for i in 0..<n {
                let du = -halfWidth + Float(i) * step
                let dv = -halfWidth + Float(j) * step
                let p = point + u * du + v * dv
                mesh.positions.append(p)
                mesh.normals.append(nrm)
                if map.value(at: p) != nil { sampled += 1 }
            }
        }
        guard sampled > 0 else { return nil }
        for j in 0..<(n - 1) {
            for i in 0..<(n - 1) {
                let a = UInt32(j * n + i)
                let b = UInt32(j * n + i + 1)
                let c = UInt32((j + 1) * n + i + 1)
                let d = UInt32((j + 1) * n + i)
                mesh.indices.append(contentsOf: [a, b, c, a, c, d])
            }
        }
        let inter = InterleavedMesh(mesh, colourFor: { p in
            // OUTSIDE THE MAP IS NOT ZERO DENSITY. A point the map does not
            // cover gets the background index, so an unsampled corner does
            // not read as a region of no density — the distinction the
            // reader's own `nil` exists to preserve.
            guard let d = map.value(at: p) else { return 0 }
            return colourFor(map.sigmaValue(fromAbsolute: d))
        })
        let pct = 100 * sampled / (n * n)
        let note = "\(n)×\(n) plane, \(2 * halfWidth) Å across, "
            + "\(pct)% inside the map (σ over the \(map.sigmaBasis))"
        return (inter, note)
    }
}

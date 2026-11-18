// Task 4.1 — sparse bricked SDF surfaces, raymarched. `RENDERER.md` §3.
//
// §3's opening line is the whole design constraint:
//
//     "'Regenerates during drag' is only achievable by never building a
//      display mesh."
//
// So there is no mesh here. A signed distance field is computed on the GPU over
// OCCUPIED SPACE ONLY, VDB-style, and a fragment shader raymarches it. The
// three things a user drags — probe radius, contour level, carve distance —
// become UNIFORMS, which is what makes dragging them free rather than a
// recompute.
//
// Marching cubes exists in this project (task 4.2) but runs only on export,
// when a vector figure needs real geometry. That separation is the reason a
// surface can appear in milliseconds and still be publishable.
//
// The brick structure carries the other two §3 consequences:
//
//   * Coarse bricks raymarch while fine bricks still compute, so the surface
//     appears immediately and sharpens — a progressive result rather than a
//     progress bar.
//   * Hiding waters or changing a selection recomputes ONLY AFFECTED BRICKS,
//     which is only possible because occupancy is tracked per brick rather
//     than as one dense volume.

import Foundation
import simd

/// One brick of the sparse field: a small dense tile of distance samples.
///
/// 8³ samples is the compromise §3 implies rather than states. Smaller bricks
/// track the molecular surface more tightly and waste less memory on empty
/// space, but the per-brick overhead and the number of bricks a ray must step
/// through both grow. 8³ keeps a brick to 512 samples — one 2 KB page at
/// Float32 — so a brick is a natural allocation unit.
public struct SDFBrick: Sendable {
    public static let dimension = 8
    public static let sampleCount = dimension * dimension * dimension

    /// Brick coordinate in the brick grid, not world space.
    public let index: SIMD3<Int32>
    /// Distance samples, row-major x fastest.
    public var samples: [Float]
    /// The level of detail this brick was computed at: 0 is finest.
    public var lod: Int
    /// Set when the brick's contents are stale and must be recomputed.
    public var dirty: Bool

    public init(index: SIMD3<Int32>, lod: Int = 0) {
        self.index = index
        self.samples = [Float](repeating: .greatestFiniteMagnitude,
                               count: SDFBrick.sampleCount)
        self.lod = lod
        self.dirty = true
    }

    /// Whether this brick can contain any part of the surface.
    ///
    /// A brick whose samples are all well outside the probe cannot contribute,
    /// and skipping it is the entire point of a sparse field. The test is on
    /// the EXTREMES: if the whole brick is further from the surface than its
    /// own diagonal, no isosurface crosses it.
    public func mayContainSurface(isoLevel: Float, voxelSize: Float) -> Bool {
        var lo = Float.greatestFiniteMagnitude
        var hi = -Float.greatestFiniteMagnitude
        for s in samples where s != .greatestFiniteMagnitude {
            lo = min(lo, s)
            hi = max(hi, s)
        }
        guard lo <= hi else { return false }
        // The diagonal of a brick bounds how much the field can change across
        // it, so a brick entirely above or below the level cannot cross it.
        let reach = voxelSize * Float(SDFBrick.dimension) * 1.7320508
        return lo - reach <= isoLevel && isoLevel <= hi + reach
    }
}

/// The sparse field: bricks keyed by grid coordinate, with no storage at all
/// for empty space.
public struct SparseSDF: Sendable {
    public private(set) var bricks: [SIMD3<Int32>: SDFBrick] = [:]
    /// World-space size of one sample.
    public let voxelSize: Float
    /// World-space origin of brick (0,0,0).
    public let origin: SIMD3<Float>

    public init(voxelSize: Float = 0.5, origin: SIMD3<Float> = .zero) {
        self.voxelSize = voxelSize
        self.origin = origin
    }

    public var brickCount: Int { bricks.count }
    public var sampleCount: Int { bricks.count * SDFBrick.sampleCount }

    /// Bytes actually stored, against what a dense grid over the same extent
    /// would need. The ratio is the justification for the whole structure.
    public var storedBytes: Int { sampleCount * 4 }

    public func denseBytes() -> Int {
        guard !bricks.isEmpty else { return 0 }
        var lo = SIMD3<Int32>(repeating: .max)
        var hi = SIMD3<Int32>(repeating: .min)
        for k in bricks.keys {
            lo = simd_min(lo, k)
            hi = simd_max(hi, k)
        }
        let span = (hi &- lo) &+ SIMD3<Int32>(repeating: 1)
        let d = Int(span.x) * Int(span.y) * Int(span.z)
        return d * SDFBrick.sampleCount * 4
    }

    /// World position of a brick's origin corner.
    public func worldOrigin(of index: SIMD3<Int32>) -> SIMD3<Float> {
        origin + SIMD3<Float>(index) * voxelSize * Float(SDFBrick.dimension)
    }

    /// The brick containing a world position.
    public func brickIndex(containing p: SIMD3<Float>) -> SIMD3<Int32> {
        let local = (p - origin) / (voxelSize * Float(SDFBrick.dimension))
        return SIMD3<Int32>(local.rounded(.down))
    }

    public mutating func insert(_ brick: SDFBrick) {
        bricks[brick.index] = brick
    }

    public mutating func remove(_ index: SIMD3<Int32>) {
        bricks.removeValue(forKey: index)
    }

    /// Allocates bricks covering the atoms, and NOTHING ELSE.
    ///
    /// This is where the sparsity comes from: a brick exists only if an atom's
    /// probe-expanded sphere reaches it. For a protein, which is mostly a
    /// surface wrapped around not very much, that is a small fraction of the
    /// bounding box.
    public mutating func allocate(forAtoms positions: [SIMD3<Float>],
                                  radii: [Float],
                                  probeRadius: Float) {
        let brickSpan = voxelSize * Float(SDFBrick.dimension)
        for (i, p) in positions.enumerated() {
            let r = (i < radii.count ? radii[i] : 1.7) + probeRadius
            let lo = brickIndex(containing: p - SIMD3<Float>(repeating: r))
            let hi = brickIndex(containing: p + SIMD3<Float>(repeating: r))
            var k = SIMD3<Int32>.zero
            k.z = lo.z
            while k.z <= hi.z {
                k.y = lo.y
                while k.y <= hi.y {
                    k.x = lo.x
                    while k.x <= hi.x {
                        if bricks[k] == nil { bricks[k] = SDFBrick(index: k) }
                        k.x += 1
                    }
                    k.y += 1
                }
                k.z += 1
            }
            _ = brickSpan
        }
    }

    /// Marks only the bricks a changed selection touches.
    ///
    /// §3: "Hiding waters or changing a selection recomputes **only affected
    /// bricks**." Returned rather than applied blindly so a caller can see how
    /// much work a change actually costs — the claim is worth measuring, not
    /// just asserting.
    @discardableResult
    public mutating func invalidate(around positions: [SIMD3<Float>],
                                    radius: Float) -> Int {
        var touched = Set<SIMD3<Int32>>()
        for p in positions {
            let lo = brickIndex(containing: p - SIMD3<Float>(repeating: radius))
            let hi = brickIndex(containing: p + SIMD3<Float>(repeating: radius))
            var k = SIMD3<Int32>.zero
            k.z = lo.z
            while k.z <= hi.z {
                k.y = lo.y
                while k.y <= hi.y {
                    k.x = lo.x
                    while k.x <= hi.x {
                        if bricks[k] != nil { touched.insert(k) }
                        k.x += 1
                    }
                    k.y += 1
                }
                k.z += 1
            }
        }
        for k in touched { bricks[k]?.dirty = true }
        return touched.count
    }

    public var dirtyBricks: [SIMD3<Int32>] {
        bricks.filter { $0.value.dirty }.keys.sorted {
            ($0.z, $0.y, $0.x) < ($1.z, $1.y, $1.x)
        }
    }

    /// Fills one brick from the atoms near it.
    ///
    /// A plain union-of-spheres field: the distance to the nearest
    /// probe-expanded sphere. That is the solvent-accessible surface when the
    /// isolevel is zero, and `carve` and `contour` shift it without recomputing
    /// anything, which is the point of keeping them uniforms.
    public mutating func compute(_ index: SIMD3<Int32>,
                                 positions: [SIMD3<Float>],
                                 radii: [Float],
                                 probeRadius: Float) {
        guard var brick = bricks[index] else { return }
        let base = worldOrigin(of: index)
        for z in 0..<SDFBrick.dimension {
            for y in 0..<SDFBrick.dimension {
                for x in 0..<SDFBrick.dimension {
                    let p = base + SIMD3<Float>(Float(x), Float(y), Float(z))
                                 * voxelSize
                    var best = Float.greatestFiniteMagnitude
                    for (i, a) in positions.enumerated() {
                        let r = (i < radii.count ? radii[i] : 1.7) + probeRadius
                        let d = simd_length(p - a) - r
                        if d < best { best = d }
                    }
                    let o = (z * SDFBrick.dimension + y) * SDFBrick.dimension + x
                    brick.samples[o] = best
                }
            }
        }
        brick.dirty = false
        bricks[index] = brick
    }

    /// Trilinear sample of the field, or nil outside every brick.
    public func sample(at p: SIMD3<Float>) -> Float? {
        let brickSpan = voxelSize * Float(SDFBrick.dimension)
        let k = brickIndex(containing: p)
        guard let brick = bricks[k] else { return nil }
        let local = (p - worldOrigin(of: k)) / voxelSize
        let i = SIMD3<Int>(local.rounded(.down))
        let f = local - SIMD3<Float>(local.rounded(.down))
        func at(_ x: Int, _ y: Int, _ z: Int) -> Float {
            let cx = min(max(x, 0), SDFBrick.dimension - 1)
            let cy = min(max(y, 0), SDFBrick.dimension - 1)
            let cz = min(max(z, 0), SDFBrick.dimension - 1)
            let o = (cz * SDFBrick.dimension + cy) * SDFBrick.dimension + cx
            return brick.samples[o]
        }
        func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
        let c00 = lerp(at(i.x, i.y, i.z), at(i.x + 1, i.y, i.z), f.x)
        let c10 = lerp(at(i.x, i.y + 1, i.z), at(i.x + 1, i.y + 1, i.z), f.x)
        let c01 = lerp(at(i.x, i.y, i.z + 1), at(i.x + 1, i.y, i.z + 1), f.x)
        let c11 = lerp(at(i.x, i.y + 1, i.z + 1),
                       at(i.x + 1, i.y + 1, i.z + 1), f.x)
        _ = brickSpan
        return lerp(lerp(c00, c10, f.y), lerp(c01, c11, f.y), f.z)
    }
}

/// The uniforms a user drags. §3: "Probe radius, contour level and carve
/// distance become **uniforms**."
///
/// Kept as one struct because the claim being made is that changing any of them
/// costs a buffer write and no recomputation — so they must live together, in
/// the uniform block, and not be mixed with anything that would force a rebuild.
public struct SurfaceUniforms: Equatable, Sendable {
    /// Solvent probe. 1.4 Å is water.
    public var probeRadius: Float = 1.4
    /// The isolevel raymarched. Zero is the surface itself.
    public var contourLevel: Float = 0.0
    /// Distance to cut back, for showing a pocket interior.
    public var carveDistance: Float = 0.0
    /// Transparency, which belongs here for the same reason.
    public var opacity: Float = 1.0

    public init() {}

    /// Whether moving from one setting to another needs the field rebuilt.
    ///
    /// Only the PROBE does, because it changes the field itself; contour and
    /// carve are read at raymarch time. Stating it as a function keeps §3's
    /// claim testable instead of aspirational.
    public func requiresRecompute(movingTo other: SurfaceUniforms) -> Bool {
        probeRadius != other.probeRadius
    }
}

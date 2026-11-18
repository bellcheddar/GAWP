import Testing
import Foundation
import simd
@testable import GAWPRender

@Suite("Sparse bricked SDF · RENDERER.md §3")
struct SDFSurfaceTests {

    /// Two atoms far enough apart that their probe-expanded spheres do NOT
    /// overlap, so there is a real surface between them to test against.
    ///
    /// An earlier version used 4 Å, which is nonsense: with a 1.7 Å radius and
    /// a 1.4 Å probe each sphere is 3.1 Å, so at 4 Å apart they interpenetrate
    /// deeply and every point between them is INSIDE. The test then "failed"
    /// on correct code.
    static func twoAtoms() -> (pos: [SIMD3<Float>], radii: [Float]) {
        ([SIMD3(0, 0, 0), SIMD3(12, 0, 0)], [1.7, 1.7])
    }

    /// One atom, for reasoning about the field without interference.
    static func oneAtom() -> (pos: [SIMD3<Float>], radii: [Float]) {
        ([SIMD3(0, 0, 0)], [1.7])
    }

    /// THE REASON THE STRUCTURE IS SPARSE. A protein is a surface wrapped
    /// around not very much, so bricks exist only where an atom's
    /// probe-expanded sphere reaches and the rest of the bounding box costs
    /// nothing. If this ratio were near 1 the whole structure would be
    /// pointless complexity.
    @Test("only occupied space is allocated")
    func sparsityIsReal() {
        let (pos, radii) = Self.twoAtoms()
        var sdf = SparseSDF(voxelSize: 0.5)
        sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)
        #expect(sdf.brickCount > 0)
        // Sparse storage is a fraction of the dense equivalent.
        let ratio = Double(sdf.storedBytes) / Double(max(sdf.denseBytes(), 1))
        #expect(ratio <= 1.0)
        // Two distant clusters: bricks appear around each and NOT in the gap.
        //
        // The threshold is 0.5 rather than something dramatic, and the honest
        // reason is that sparsity depends on geometry. For two separated
        // components, or an elongated or hollow assembly, the saving is large.
        // For a single globular protein it is modest — a ball fills about 52%
        // of its own bounding cube, and the interior really is full of atoms.
        // An earlier version of this test asserted <0.2 for two atoms 60 Å
        // apart, which was simply wrong arithmetic about a long thin box.
        var spread = SparseSDF(voxelSize: 0.5)
        var cluster: [SIMD3<Float>] = []
        for d in [Float(0), 80] {
            for i in 0..<8 {
                let a = Float(i) * 0.8
                cluster.append(SIMD3(d + cos(a) * 2, sin(a) * 2, Float(i) * 0.4))
            }
        }
        spread.allocate(forAtoms: cluster,
                        radii: [Float](repeating: 1.7, count: cluster.count),
                        probeRadius: 1.4)
        let spreadRatio = Double(spread.storedBytes)
                        / Double(max(spread.denseBytes(), 1))
        #expect(spreadRatio < 0.5,
                "two clusters 80 Å apart allocated \(spreadRatio) of the box")
    }

    /// §3: "Probe radius, contour level and carve distance become uniforms."
    /// The claim is that dragging them is free, which is only true if they are
    /// not inputs to the field. Stated as a function so it is testable rather
    /// than aspirational.
    @Test("contour and carve are uniforms; only the probe rebuilds the field")
    func uniformsDoNotRebuild() {
        let a = SurfaceUniforms()
        var b = a
        b.contourLevel = 1.5
        #expect(!a.requiresRecompute(movingTo: b),
                "changing the contour forced a rebuild")
        var c = a
        c.carveDistance = 3.0
        #expect(!a.requiresRecompute(movingTo: c),
                "changing the carve forced a rebuild")
        var d = a
        d.opacity = 0.5
        #expect(!a.requiresRecompute(movingTo: d))
        // The probe changes the field itself, so it must.
        var e = a
        e.probeRadius = 1.8
        #expect(a.requiresRecompute(movingTo: e),
                "changing the probe should rebuild the field")
    }

    /// §3: "Hiding waters or changing a selection recomputes only affected
    /// bricks." Returned as a count so the claim is measured, not asserted.
    @Test("a selection change invalidates only the bricks it touches")
    func localInvalidation() {
        var sdf = SparseSDF(voxelSize: 0.5)
        // A row of atoms, so there is somewhere for the change NOT to reach.
        let pos = (0..<20).map { SIMD3<Float>(Float($0) * 4, 0, 0) }
        let radii = [Float](repeating: 1.7, count: pos.count)
        sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)
        for k in sdf.dirtyBricks {
            sdf.compute(k, positions: pos, radii: radii, probeRadius: 1.4)
        }
        #expect(sdf.dirtyBricks.isEmpty, "field did not settle")

        let total = sdf.brickCount
        // Hide one atom at one end.
        let touched = sdf.invalidate(around: [pos[0]], radius: 3.1)
        #expect(touched > 0, "nothing was invalidated")
        #expect(touched < total / 4,
                "\(touched) of \(total) bricks invalidated by one atom")
        #expect(sdf.dirtyBricks.count == touched)
    }

    /// The field has to be a distance field, or raymarching it means nothing.
    @Test("the field is a signed distance to the probe-expanded surface")
    func fieldIsSigned() throws {
        let (pos, radii) = Self.oneAtom()
        var sdf = SparseSDF(voxelSize: 0.25)
        sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)
        for k in sdf.dirtyBricks {
            sdf.compute(k, positions: pos, radii: radii, probeRadius: 1.4)
        }
        // At an atom centre the distance is -(radius + probe).
        let centre = try #require(sdf.sample(at: SIMD3(0, 0, 0)))
        #expect(centre < 0, "inside the atom should be negative")
        #expect(abs(centre - (-(1.7 + 1.4))) < 0.6,
                "centre distance \(centre), expected about -3.1")
        // On the expanded surface (1.7 + 1.4 = 3.1 Å) it is about zero.
        let onSurface = try #require(sdf.sample(at: SIMD3(3.1, 0, 0)))
        #expect(abs(onSurface) < 0.4, "surface distance \(onSurface)")
        // Outside is positive and grows with distance — sampled INSIDE the
        // allocated bricks. One atom spans bricks -1 and 0 on each axis, and a
        // brick is 8 samples of 0.5 Å, so the field exists over -4…4 only;
        // asking at 4.4 correctly returned nil and crashed an earlier `try!`.
        let near = try #require(sdf.sample(at: SIMD3(3.4, 0, 0)))
        let farther = try #require(sdf.sample(at: SIMD3(3.9, 0, 0)))
        #expect(near > 0, "just outside the surface read \(near)")
        #expect(farther > near, "the field should grow outward")
    }

    /// Empty space is not merely unallocated — a sample there must say so
    /// rather than returning a plausible number, or a raymarch would step into
    /// nonsense.
    @Test("sampling outside every brick returns nil, not a number")
    func outsideIsNil() {
        let (pos, radii) = Self.twoAtoms()
        var sdf = SparseSDF(voxelSize: 0.5)
        sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)
        #expect(sdf.sample(at: SIMD3(400, 400, 400)) == nil)
    }

    /// §3: "Coarse bricks raymarch while fine bricks still compute: the surface
    /// appears immediately and sharpens." That needs a brick to carry its own
    /// level of detail, so coarse and fine can coexist in one field.
    @Test("bricks carry their own level of detail")
    func perBrickLOD() {
        var sdf = SparseSDF(voxelSize: 0.5)
        sdf.insert(SDFBrick(index: SIMD3(0, 0, 0), lod: 2))
        sdf.insert(SDFBrick(index: SIMD3(1, 0, 0), lod: 0))
        #expect(sdf.bricks[SIMD3(0, 0, 0)]?.lod == 2)
        #expect(sdf.bricks[SIMD3(1, 0, 0)]?.lod == 0)
        // A mixed-LOD field is a valid state, not an error — that is what
        // "appears immediately and sharpens" requires.
        #expect(sdf.brickCount == 2)
    }

    /// A brick that cannot contain the isosurface is skipped, which is what
    /// makes a sparse raymarch fast. The test matters in both directions: a
    /// brick wrongly kept costs time, a brick wrongly skipped puts a hole in
    /// the surface.
    @Test("empty bricks are skipped and surface bricks are not")
    func brickCulling() throws {
        let (pos, radii) = Self.twoAtoms()
        var sdf = SparseSDF(voxelSize: 0.5)
        sdf.allocate(forAtoms: pos, radii: radii, probeRadius: 1.4)
        for k in sdf.dirtyBricks {
            sdf.compute(k, positions: pos, radii: radii, probeRadius: 1.4)
        }
        // The brick containing the atom centre spans the surface.
        let atCentre = sdf.brickIndex(containing: SIMD3(0, 0, 0))
        let centreBrick = try #require(sdf.bricks[atCentre])
        #expect(centreBrick.mayContainSurface(isoLevel: 0, voxelSize: 0.5))
        // A brick far from any surface at an absurd isolevel cannot.
        #expect(!centreBrick.mayContainSurface(isoLevel: 500, voxelSize: 0.5))
    }

    @Test("a brick is one page of samples")
    func brickGeometry() {
        #expect(SDFBrick.dimension == 8)
        #expect(SDFBrick.sampleCount == 512)
        // 512 Float32 samples is 2 KB — a natural allocation unit, which is
        // why the dimension is what it is.
        #expect(SDFBrick.sampleCount * 4 == 2048)
    }
}

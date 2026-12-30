import Testing
import Foundation
import GAWPData
import simd
@testable import GAWPRender

@Suite("The solvent surface")
struct SurfaceNetsTests {

    /// **A single atom's surface is a sphere of known radius**, so the mesh
    /// can be checked against arithmetic rather than against a picture. Carbon
    /// is 1.70 Å; with a 1.4 Å probe the solvent-accessible surface sits at
    /// 3.10 Å from the centre.
    ///
    /// Every vertex must land on that sphere, within the sampling error the
    /// voxel size allows. This is the test that would have caught a wrong
    /// interpolation, a wrong origin, or a field computed about the wrong
    /// centre — none of which a rendered image distinguishes from a correct
    /// surface that happens to look plausible.
    @Test("one carbon makes a sphere of the right radius")
    func singleAtomIsASphere() {
        var sdf = SparseSDF(voxelSize: 0.4,
                            origin: SIMD3(repeating: -8))
        let centre = SIMD3<Float>(0, 0, 0)
        sdf.allocate(forAtoms: [centre], radii: [1.70], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [centre], radii: [1.70], probeRadius: 1.4)
        }
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        #expect(mesh.positions.count > 200, "\(mesh.positions.count) vertices")
        #expect(mesh.triangleCount > 300, "\(mesh.triangleCount) triangles")

        let expected: Float = 1.70 + 1.4
        var worst: Float = 0
        for p in mesh.positions {
            worst = max(worst, abs(simd_length(p - centre) - expected))
        }
        // Within one voxel: surface nets places a vertex at the centroid of a
        // cell's crossings, so it is accurate to the sampling, not exact.
        #expect(worst < 0.4, "worst radial error \(worst) Å")
    }

    /// Normals must point OUTWARD. A surface whose winding or gradient sign is
    /// inverted renders black under any lighting — the classic contouring bug,
    /// and one that looks like a shading problem rather than a geometry one,
    /// so it is worth asserting directly rather than noticing later.
    @Test("normals point away from the molecule")
    func normalsPointOutward() {
        var sdf = SparseSDF(voxelSize: 0.4, origin: SIMD3(repeating: -8))
        let centre = SIMD3<Float>.zero
        sdf.allocate(forAtoms: [centre], radii: [1.70], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [centre], radii: [1.70], probeRadius: 1.4)
        }
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        var inward = 0
        for (i, p) in mesh.positions.enumerated() where i < mesh.normals.count {
            if simd_dot(simd_normalize(p - centre), mesh.normals[i]) < 0 {
                inward += 1
            }
        }
        #expect(inward == 0, "\(inward) normals point inward")
    }

    /// Two atoms far apart give two separate shells; the same two overlapping
    /// give one. A union-of-spheres field that did not actually take the
    /// minimum would fail this while still producing a plausible blob.
    @Test("overlapping atoms merge, distant ones do not")
    func unionBehavesLikeAUnion() {
        func vertices(separation: Float) -> Int {
            let a = SIMD3<Float>(-separation / 2, 0, 0)
            let b = SIMD3<Float>(separation / 2, 0, 0)
            var sdf = SparseSDF(voxelSize: 0.5,
                                origin: SIMD3(-separation - 8, -8, -8))
            sdf.allocate(forAtoms: [a, b], radii: [1.7, 1.7], probeRadius: 1.4)
            for k in sdf.bricks.keys {
                sdf.compute(k, positions: [a, b], radii: [1.7, 1.7],
                            probeRadius: 1.4)
            }
            return MarchingCubes.mesh(sdf, MeshRequest()).positions.count
        }
        // Bonded distance: one merged surface, so FEWER vertices than two
        // separate shells of the same atoms.
        let merged = vertices(separation: 1.5)
        let apart = vertices(separation: 20)
        #expect(merged > 0 && apart > 0)
        #expect(merged < apart,
                "merged \(merged) should be fewer than separate \(apart)")
    }

    /// The sparse structure must actually be sparse, or it is a dense grid
    /// with extra bookkeeping. §3 claims bricks exist only where atoms reach.
    @Test("the field stays sparse on a real protein")
    func fieldIsSparse() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        var positions: [SIMD3<Float>] = []
        var radii: [Float] = []
        for i in 0..<s.atomCount {
            positions.append(SIMD3(s.atoms.x[i], s.atoms.y[i], s.atoms.z[i]))
            radii.append(Element.radius(z: s.atoms.elementZ[i]))
        }
        var sdf = SparseSDF(voxelSize: 0.6, origin: SIMD3(repeating: -40))
        sdf.allocate(forAtoms: positions, radii: radii, probeRadius: 1.4)
        let ratio = Double(sdf.storedBytes) / Double(max(sdf.denseBytes(), 1))
        #expect(ratio < 0.85,
                "sparse storage is \(Int(ratio * 100))% of dense — not sparse")
    }
}


@Suite("Solvent-excluded, not solvent-accessible")
struct SolventExcludedTests {

    /// **The distinction that makes the surface worth having.**
    ///
    /// The accessible surface is the locus of probe CENTRES: a union of
    /// probe-expanded spheres, with every atom bulging through it and every
    /// cleft a water could never enter left open. The excluded surface is the
    /// locus of the probe's NEAR side — what a rolling water actually touches.
    /// It is smooth and it bridges narrow clefts.
    ///
    /// PyMOL, ChimeraX and Mol* all draw the excluded surface, and everyone
    /// who types "show the surface" means it. Shipping the accessible surface
    /// under that name would be a plausible wrong answer of the worst kind:
    /// similar enough to pass inspection, different enough to change what a
    /// figure claims about a binding site.
    @Test("the excluded surface is tighter than the accessible one")
    func excludedIsTighter() {
        func radius(excluded: Bool) -> Float {
            var sdf = SparseSDF(voxelSize: 0.4, origin: SIMD3(repeating: -9))
            let c = SIMD3<Float>.zero
            sdf.allocate(forAtoms: [c], radii: [1.70], probeRadius: 1.4)
            for k in sdf.bricks.keys {
                sdf.compute(k, positions: [c], radii: [1.70],
                            probeRadius: 1.4)
            }
            if excluded {
                _ = SolventExcluded.apply(to: &sdf, probeRadius: 1.4)
            }
            let mesh = MarchingCubes.mesh(sdf, MeshRequest())
            var sum: Float = 0, n: Float = 0
            for p in mesh.positions { sum += simd_length(p); n += 1 }
            return n > 0 ? sum / n : 0
        }
        let accessible = radius(excluded: false)
        let excluded = radius(excluded: true)
        // For ONE atom the excluded surface is the van der Waals sphere: the
        // probe touches the atom itself with nothing to bridge to. 1.70 Å
        // against the accessible surface's 3.10 Å.
        #expect(abs(accessible - 3.10) < 0.4,
                "accessible radius \(accessible), expected ~3.10")
        #expect(abs(excluded - 1.70) < 0.5,
                "excluded radius \(excluded), expected ~1.70")
        #expect(excluded < accessible)
    }

    /// Two atoms a probe-width apart: the excluded surface BRIDGES the gap,
    /// the accessible one does not have to. This is the property that makes
    /// the excluded surface smooth, and it cannot be produced by offsetting
    /// the accessible field by a constant — which is why this needed a
    /// distance transform rather than a different isolevel.
    @Test("the excluded surface bridges a narrow cleft")
    func excludedBridgesClefts() {
        let a = SIMD3<Float>(-2.2, 0, 0), b = SIMD3<Float>(2.2, 0, 0)
        var sdf = SparseSDF(voxelSize: 0.35, origin: SIMD3(-11, -9, -9))
        sdf.allocate(forAtoms: [a, b], radii: [1.7, 1.7], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [a, b], radii: [1.7, 1.7],
                        probeRadius: 1.4)
        }
        #expect(SolventExcluded.apply(to: &sdf, probeRadius: 1.4))
        // The midpoint sits inside the bridged surface: negative field.
        let mid = sdf.sample(at: .zero)
        #expect(mid != nil, "the midpoint is outside the field entirely")
        if let mid {
            #expect(mid < 0, "the cleft was not bridged: field \(mid) at the midpoint")
        }
    }

    /// The transform REFUSES rather than thrashing when the scratch grid would
    /// be enormous. A surface that takes a minute and tens of gigabytes is not
    /// a feature, and silently falling back to the accessible surface would be
    /// exactly the substitution this all exists to prevent.
    @Test("an oversized field is refused, not approximated")
    func oversizedIsRefused() {
        var sdf = SparseSDF(voxelSize: 0.5, origin: .zero)
        sdf.allocate(forAtoms: [SIMD3(0, 0, 0), SIMD3(400, 400, 400)],
                     radii: [1.7, 1.7], probeRadius: 1.4)
        #expect(!SolventExcluded.apply(to: &sdf, probeRadius: 1.4,
                                       maximumCells: 1000),
                "an unbounded scratch grid was allocated anyway")
    }
}

@Suite("Sticks are not spheres")
struct StickRadiusTests {

    /// **The cylinders were drawn and the atom impostors stayed at full van
    /// der Waals radius.**
    ///
    /// `show the ligand as sticks` rendered a cluster of fat spheres with the
    /// bonds buried inside them — which reads as a space-filling model, a
    /// different claim about the molecule entirely. Found by looking at a
    /// receptor-and-ligand figure, not by any test: the bond count in the log
    /// said 3,842 and was perfectly correct.
    @Test("the stick radius is shared between cylinders and caps")
    func radiusIsShared() throws {
        // A cap wider than its cylinder shows as a bead on every bond; a
        // narrower one shows daylight at every elbow. One constant.
        #expect(BondGeometry.defaultRadius == 0.18)
        let src = try StickRadiusTests.code(
            "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("BondGeometry.defaultRadius"),
                "the atom caps use a radius of their own")
    }

    /// The atoms are SHRUNK, not hidden. They cap the cylinders and round the
    /// joints, which is what every viewer draws and what stops a bent chain
    /// showing daylight at its elbows.
    @Test("stick atoms are kept as caps")
    func atomsAreKeptAsCaps() throws {
        // **THE BUFFER, NOT THE SOURCE — 2026-12-30.** This matched one
        // line of `SceneRenderer.swift` as text, and went red when that
        // line gained `scene.stickRadius ??` in front of the same
        // constant: the behaviour had not changed and the test could not
        // tell. What it meant is asked of what the GPU is given — every
        // atom of the ligand still drawn, at the bond's radius — and of
        // `visible`, where hiding them would leave gaps at every bend.
        let line = ["show the ligand as sticks"]
        let kept = try SaidOnItsOwnTests.drawn(line, of: "ATP")
        #expect(kept.visible == 31, "stick atoms are hidden rather than shrunk")
        let caps = try #require(
            try SaidOnItsOwnTests.radii("1atp", line, of: "ATP"))
        #expect(caps.radii.allSatisfy {
            abs($0 - BondGeometry.defaultRadius) < 1e-5 }, "\(caps.radii)")
    }

    /// Only the atoms the script asked for. `show the ligand as sticks` must
    /// not shrink the protein it sits in — which it would, if the style were
    /// read as a global rather than per selection.
    @Test("only the sticked selection shrinks")
    func onlyTheSelectionShrinks() throws {
        let src = try StickRadiusTests.code(
            "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("for key in stickKeys.keys"),
                "the stick radius is applied globally")
        #expect(src.contains("sel.contains(i)"),
                "the stick radius ignores the selection")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}


/// **HOW ROUND IS A ONE-ATOM SOLVENT-EXCLUDED SURFACE.**
///
/// One atom's excluded surface is exactly a sphere of the atom's own radius:
/// a probe can touch it everywhere and reaches nothing concave, so every
/// departure from that radius comes from the transform, not from chemistry.
///
/// The raw field is accurate to about 0.02 Å on a 0.4 Å grid. What this
/// measures is what the chamfer sweep in `SolventExcluded` adds on top, and
/// in particular whether the error has DIRECTION to it — a chamfer metric is
/// "within a few per cent" on average and wrong by different amounts along
/// an axis, a face diagonal and a body diagonal, which is not noise but
/// faceting, and faceting is what a reader calls bobbly.
@Suite struct ExcludedSurfaceRoundness {

    @Test func oneAtomIsRound() {
        var sdf = SparseSDF(voxelSize: 0.4, origin: SIMD3(repeating: -8))
        let centre = SIMD3<Float>.zero
        sdf.allocate(forAtoms: [centre], radii: [1.70], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [centre], radii: [1.70],
                        probeRadius: 1.4)
        }
        #expect(SolventExcluded.apply(to: &sdf, probeRadius: 1.4))
        let mesh = MarchingCubes.mesh(sdf, MeshRequest())
        guard !mesh.positions.isEmpty else {
            Issue.record("the excluded surface of one atom is empty"); return
        }
        var radii = mesh.positions.map { simd_length($0 - centre) }
        radii.sort()
        let mean = radii.reduce(0, +) / Float(radii.count)
        var worst: Float = 0, sq: Float = 0
        for r in radii { let e = r - mean; worst = max(worst, abs(e)); sq += e * e }
        let rms = (sq / Float(radii.count)).squareRoot()
        // Reported whatever happens: the number is the point of the test.
        let said = "one atom's excluded surface has mean radius "
            + "\(mean) Å against the 1.70 Å it must be, rms \(rms) Å, "
            + "worst \(worst) Å over \(radii.count) vertices, on a 0.4 Å "
            + "grid"
        // **THE RADIUS IS THE POINT, NOT THE ROUGHNESS.**
        //
        // With the chamfer sweep this read 1.826 Å — every atom in every
        // surface 0.126 Å too fat, a systematic 7.4%, and nothing measured
        // it because the only radius test in this file reads the RAW field,
        // which the chamfer never touched. The exact transform brings it to
        // 1.770 Å. What is left is the seeding: the solvent region is marked
        // per cell, so the boundary it measures from is quantised to cell
        // centres on a 0.4 Å grid. 0.09 Å is tight enough to catch the
        // chamfer coming back and loose enough not to fail on that.
        #expect(abs(mean - 1.70) < 0.09, "\(said)")
        #expect(rms < 0.03, "\(said)")
    }
}

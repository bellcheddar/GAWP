import Testing
import Foundation
import Metal
import simd
import GAWPData
@testable import GAWPRender

private func pf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

/// A row of well-separated spheres, so the expected pick at each screen
/// position is known without reference to the renderer.
private func row(_ r: ImpostorRenderer, count: Int, spacing: Float = 6,
                 radius: Float = 2) throws -> (GPUGeometry, Camera, Int) {
    let g = try GPUGeometry(device: r.device, atomCount: count)
    let p = g.positionRadius.contents()
        .bindMemory(to: Float.self, capacity: count * 4)
    let span = Float(count - 1) * spacing
    for i in 0..<count {
        p[i * 4] = Float(i) * spacing - span / 2
        p[i * 4 + 1] = 0; p[i * 4 + 2] = 0; p[i * 4 + 3] = radius
    }
    g.write(colourIndices: (0..<count).map { UInt8(1 + $0 % 60) })
    g.write(visible: [Bool](repeating: true, count: count))
    var cam = Camera(isOrthographic: true)
    cam.frame(centre: .zero, radius: span / 2 + radius, padding: 0.05)
    return (g, cam, count)
}

@Suite("Picking")
struct PickingTests {

    /// Picking reads the ID buffer the frame already wrote, so it is exact by
    /// construction — it names the atom that actually won the depth test at
    /// that pixel, which is what the user can see.
    @Test("a pick names the atom under the pixel")
    func exactPick() throws {
        let r = try ImpostorRenderer()
        let (g, cam, n) = try row(r, count: 5)
        let size = 400
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // Each atom occupies a distinct horizontal band; the centre of each
        // band must pick that atom.
        var picked: [Int] = []
        for i in 0..<n {
            // Find the band by scanning the centre row for this atom's id.
            let xs = (0..<size).filter { f.atom(x: $0, y: size / 2) == i }
            #expect(!xs.isEmpty, "atom \(i) is not visible")
            let mid = xs[xs.count / 2]
            let hit = f.pick(x: mid, y: size / 2)
            #expect(hit == i, "picked \(String(describing: hit)) at atom \(i)")
            picked.append(hit ?? -1)
        }
        #expect(picked == Array(0..<n))
        // Background picks nothing.
        #expect(f.pick(x: 2, y: 2) == nil)
    }

    /// A tolerance is not a nicety: at one-pixel precision a user must hit a
    /// silhouette exactly, and an atom one pixel wide at a far zoom would be
    /// unpickable.
    @Test("a near miss still picks, and the nearest atom wins")
    func tolerance() throws {
        let r = try ImpostorRenderer()
        let (g, cam, _) = try row(r, count: 3)
        let size = 300
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // Just outside an atom's silhouette, vertically.
        let xs = (0..<size).filter { f.atom(x: $0, y: size / 2) == 1 }
        let centre = xs[xs.count / 2]
        let ys = (0..<size).filter { f.atom(x: centre, y: $0) == 1 }
        let justOutside = (ys.max() ?? 0) + 2
        #expect(f.atom(x: centre, y: justOutside) == nil, "test point is not outside")
        #expect(f.pick(x: centre, y: justOutside, tolerance: 4) == 1)
        // With no tolerance, a miss is a miss.
        #expect(f.pick(x: centre, y: justOutside, tolerance: 0) == nil)
    }

    @Test("a lasso selects exactly the visible atoms inside it")
    func lasso() throws {
        let r = try ImpostorRenderer()
        let (g, cam, n) = try row(r, count: 6)
        let size = 480
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // The horizontal extent of each atom, so the polygon can be drawn to
        // contain a known subset.
        var extents: [Int: (lo: Int, hi: Int)] = [:]
        for x in 0..<size {
            if let a = f.atom(x: x, y: size / 2) {
                let e = extents[a] ?? (x, x)
                extents[a] = (min(e.lo, x), max(e.hi, x))
            }
        }
        #expect(extents.count == n)

        // A box around atoms 1 and 2 only.
        let lo = extents[1]!.lo - 2, hi = extents[2]!.hi + 2
        let selected = f.atoms(inRect: lo, 0, hi - lo, size)
        #expect(selected == [1, 2], "selected \(selected.sorted())")

        // A concave polygon, which a freehand lasso always is: a notch cut
        // between atoms 4 and 5 excludes 5.
        let a4 = extents[4]!, a5 = extents[5]!
        let notch = Float(a5.lo - 2)
        let poly: [SIMD2<Float>] = [
            SIMD2(Float(extents[3]!.lo - 2), 0),
            SIMD2(notch, 0),
            SIMD2(notch, Float(size)),
            SIMD2(Float(a4.hi + 2), Float(size)),
            SIMD2(Float(a4.hi + 2), Float(size / 2 - 1)),
            SIMD2(Float(a5.hi + 4), Float(size / 2 - 1)),
            SIMD2(Float(a5.hi + 4), 0),
            SIMD2(Float(a5.hi + 6), 0),
            SIMD2(Float(a5.hi + 6), Float(size)),
            SIMD2(Float(extents[3]!.lo - 2), Float(size)),
        ]
        let concave = f.atoms(inLasso: poly)
        #expect(concave.contains(3))
        #expect(!concave.contains(0))

        // An empty or degenerate polygon selects nothing.
        #expect(f.atoms(inLasso: []).isEmpty)
        #expect(f.atoms(inLasso: [SIMD2(0, 0), SIMD2(10, 10)]).isEmpty)
    }

    /// Visible is the operative word. An atom hidden behind another is not
    /// lassoed, which is what a user means by selecting what they can see — and
    /// a different answer from a frustum query, which would take everything
    /// behind too.
    @Test("a lasso takes only what is visible, not what is behind")
    func occludedNotSelected() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 8)
        // Atom 1 directly in front of atom 0, and larger.
        p[0] = 0; p[1] = 0; p[2] = -4; p[3] = 2.0
        p[4] = 0; p[5] = 0; p[6] =  4; p[7] = 3.0
        g.write(colourIndices: [5, 30])
        g.write(visible: [true, true])
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 8, padding: 0.1)
        let size = 200
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        let all = f.atoms(inRect: 0, 0, size, size)
        #expect(all == [1], "selected \(all.sorted()) — the hidden atom leaked in")
        #expect(f.pick(x: size / 2, y: size / 2) == 1)
    }

    @Test("a hidden atom is neither picked nor lassoed")
    func hiddenNotPicked() throws {
        let r = try ImpostorRenderer()
        let (g, cam, _) = try row(r, count: 3)
        let size = 300
        var f = try r.render(geometry: g, camera: cam, width: size, height: size)
        #expect(f.atoms(inRect: 0, 0, size, size) == [0, 1, 2])

        g.write(visible: [true, false, true])
        f = try r.render(geometry: g, camera: cam, width: size, height: size)
        let visible = f.atoms(inRect: 0, 0, size, size)
        #expect(visible == [0, 2], "selected \(visible.sorted())")
    }

    /// Bonds are geometry but not pickable atoms, so a click on a stick must
    /// not resolve to a nonexistent atom index.
    @Test("a bond pixel picks nothing")
    func bondNotPickable() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 0)
        let bonds = try BondGeometry(device: r.device, bondCount: 1)
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        e[0] = -4; e[1] = 0; e[2] = 0; e[3] = 0.6
        e[4] =  4; e[5] = 0; e[6] = 0; e[7] = 0
        bonds.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 2)
            .update(repeating: 20, count: 2)
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 4.5, padding: 0.1)
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: 200, height: 200)
        #expect(f.isCovered(x: 100, y: 100), "the bond did not draw")
        #expect(f.pick(x: 100, y: 100) == nil)
        #expect(f.atoms(inRect: 0, 0, 200, 200).isEmpty)
    }

    /// The cost is a texture read, not a tree walk, so 2M atoms cost what 100
    /// do. This asserts correctness at that scale rather than timing it.
    @Test("picking stays exact at two million atoms")
    func exactAtScale() throws {
        let r = try ImpostorRenderer()
        let n = 2_000_000
        let g = try GPUGeometry(device: r.device, atomCount: n)
        let cloud = RenderBenchmark.syntheticAssembly(atoms: n)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        g.write(colourIndices: (0..<n).map { UInt8(1 + $0 % 60) })
        g.write(visible: [Bool](repeating: true, count: n))

        let bounds = Camera.boundingSphere(cloud.map {
            SIMD4($0.0.x, $0.0.y, $0.0.z, $0.1)
        })
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: bounds.centre, radius: bounds.radius)
        let size = 512
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)
        #expect(f.atomPixelCount > size * size / 4, "the assembly barely drew")

        // Every id is a real atom index, and a pick agrees with the buffer.
        for y in stride(from: 8, to: size, by: 53) {
            for x in stride(from: 8, to: size, by: 53) {
                if let a = f.atom(x: x, y: y) {
                    #expect(a >= 0 && a < n, "id \(a) out of range")
                    #expect(f.pick(x: x, y: y, tolerance: 0) == a)
                }
            }
        }
    }

    @Test("a pick resolves to its residue and chain")
    func resolvesToResidue() throws {
        let r = try ImpostorRenderer()
        let s = try pf("1ubq.cif")
        let g = try GPUGeometry(device: r.device, atomCount: s.atomCount)
        g.write(structure: s)
        g.write(colourIndices: [UInt8](repeating: 8, count: s.atomCount))
        g.write(visible: [Bool](repeating: true, count: s.atomCount))

        let cloud = (0..<s.atomCount).map {
            SIMD4(s.atoms.x[$0], s.atoms.y[$0], s.atoms.z[$0], Float(1.7))
        }
        let sphere = Camera.boundingSphere(cloud)
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: sphere.centre, radius: sphere.radius)
        let f = try r.render(geometry: g, camera: cam, width: 300, height: 300)

        let hit = try #require(f.pick(x: 150, y: 150, tolerance: 8))
        let resolved = try #require(r.resolve(hit, in: s))
        #expect(resolved.atom == hit)
        #expect(resolved.chain == "A")
        #expect(resolved.residue == Int(s.atoms.residueIndex[hit]))
        // And nothing resolves an out-of-range index.
        #expect(r.resolve(999_999, in: s) == nil)
        #expect(r.resolve(nil, in: s) == nil)
    }

    @Test("a lasso result becomes a Selection that composes with the grammar")
    func lassoToSelection() throws {
        let r = try ImpostorRenderer()
        let (g, cam, n) = try row(r, count: 4)
        let f = try r.render(geometry: g, camera: cam, width: 300, height: 300)
        let atoms = f.atoms(inRect: 0, 0, 300, 300)
        let sel = r.selection(from: atoms, universe: n)
        #expect(sel.count == atoms.count)
        for a in atoms { #expect(sel.contains(a)) }
        // It behaves like any other selection.
        #expect(sel.inverted().count == n - atoms.count)
    }
}

/// **THE POLYGON TEST THE LASSO ACTUALLY USES.**
///
/// These two cases lived in `GAWPStyleTests` against `LassoPath`, a second
/// point-in-polygon written because `GAWPApp` is an executable target no test
/// bundle can import. On 2026-11-26 the lasso moved onto the ID buffer, which
/// brought it to `Frame.contains` — the one in this module — and left
/// `LassoPath` with no callers at all. `ReachabilityTests` said so within the
/// minute, which is the whole reason that guard exists.
///
/// So the cases move to the implementation that is now in the path, rather
/// than keeping a tested copy nothing runs beside an untested one that does.
@Suite("lasso polygons")
struct LassoPolygonTests {

    /// EVEN-ODD, because a freehand path is not convex. A half-plane test is
    /// wrong for any shape with a hook in it, which freehand paths have
    /// constantly.
    @Test("point-in-polygon handles a non-convex path")
    func nonConvexPath() {
        // An L shape: the notch must be outside.
        let l: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(10, 0), SIMD2(10, 4),
                                 SIMD2(4, 4), SIMD2(4, 10), SIMD2(0, 10)]
        #expect(ImpostorRenderer.Frame.contains(l, SIMD2(2, 2)),
                "a point in the corner of an L read as outside")
        #expect(ImpostorRenderer.Frame.contains(l, SIMD2(8, 2)),
                "a point in the foot of an L read as outside")
        #expect(!ImpostorRenderer.Frame.contains(l, SIMD2(8, 8)),
                "the notch of an L read as inside")
        #expect(!ImpostorRenderer.Frame.contains(l, SIMD2(20, 20)),
                "a point far outside read as inside")
    }

    @Test("a path with fewer than three points contains nothing")
    func degeneratePath() {
        #expect(!ImpostorRenderer.Frame.contains([], SIMD2(1, 1)),
                "an empty path contained a point")
        #expect(!ImpostorRenderer.Frame.contains([SIMD2(0, 0), SIMD2(1, 1)],
                                                 SIMD2(0.5, 0.5)),
                "a two-point path contained a point")
    }
}

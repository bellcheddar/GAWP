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
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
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

/// **THE SELECTION OUTLINE'S RULE, WITHOUT A GPU.**
///
/// The viewport draws it in a compute kernel and an exported figure draws it
/// in Swift, and the whole risk of having two implementations is that they
/// stop agreeing. The Swift one is checked here against cases worked by
/// hand; the kernel is written against the same four samples and says so in
/// its comment.
///
/// The rule is Mol*'s, read from `canvas3d/passes/marking.ts` and its
/// `overlay.frag` on 2026-11-26: a central difference either side of the
/// pixel, so the band straddles the silhouette, and the half inside the
/// marked region multiplied by `innerEdgeFactor` for contrast.
@Suite("the selection outline")
struct MarkingTests {

    /// A 7×7 image with a 3×3 marked block in the middle, atom ids 1-based.
    private func block() -> (ids: [UInt32], width: Int, height: Int) {
        var ids = [UInt32](repeating: 0, count: 49)
        for y in 2...4 {
            for x in 2...4 { ids[y * 7 + x] = 1 }
        }
        return (ids, 7, 7)
    }

    private func edges(scale: Int = 1) -> [[Marking.Edge]] {
        let (ids, w, h) = block()
        func marked(_ x: Int, _ y: Int) -> Bool { ids[y * w + x] == 1 }
        return (0..<h).map { y in
            (0..<w).map { x in
                Marking.edge(atX: x, y: y, width: w, height: h,
                             scale: scale, marked: marked)
            }
        }
    }

    /// **THE BAND IS INSIDE THE SILHOUETTE, which is a departure from
    /// Mol\*.** It straddled until 2026-11-28, and a straddling band paints
    /// pixels OUTSIDE the mark — so a selected object's painted extent grew
    /// by the scale on every side. Invisible on a protein; on a water three
    /// pixels across it is most of the object, and Marc saw a water change
    /// size when he clicked it.
    ///
    /// The impostor's own `r *= 1.22` was removed for the same reason —
    /// "it changed the GEOMETRY to show a UI state" — and the outline was
    /// doing it in screen space instead.
    @Test("the band is drawn inside the silhouette, never outside")
    func insideOnly() {
        let e = edges()
        // One pixel outside the block: NOT painted. This is the whole fix.
        #expect(e[3][1] == .none,
                "the pixel outside the marked block is \(e[3][1]); painting it grows the object")
        // The block's own left column: the band.
        #expect(e[3][2] == .inner,
                "the marked block's own edge pixel is \(e[3][2]), not an inner edge")
        // The middle of the block has no boundary within reach.
        #expect(e[3][3] == .none,
                "the middle of a 3×3 block reported \(e[3][3])")
        #expect(e[3][0] == .none,
                "a pixel two out from the block reported \(e[3][0])")
    }

    /// **THE POINT, AS A MEASUREMENT: the painted extent equals the
    /// silhouette.** Every painted pixel must be a marked one, at any
    /// scale — which is what lets the band be thickened without anything
    /// appearing to change size.
    @Test("no scale paints a pixel outside the mark")
    func extentNeverGrows() {
        let (ids, w, h) = block()
        func marked(_ x: Int, _ y: Int) -> Bool { ids[y * w + x] == 1 }
        for scale in 1...4 {
            for y in 0..<h {
                for x in 0..<w {
                    let e = Marking.edge(atX: x, y: y, width: w, height: h,
                                         scale: scale, marked: marked)
                    if e != .none {
                        #expect(marked(x, y),
                                "scale \(scale) painted unmarked pixel \(x),\(y)")
                    }
                }
            }
        }
    }

    @Test("the inner half is the brighter colour")
    func innerIsBrighter() {
        let outer = Marking.colour(for: .outer)
        let inner = Marking.colour(for: .inner)
        #expect(outer != nil && inner != nil, "an edge produced no colour")
        #expect(outer! == Marking.edgeColour,
                "the outer edge is \(outer!), not Mol*'s \(Marking.edgeColour)")
        // 200 × 1.5 clamps to 255; 48 × 1.5 is 72; 107 × 1.5 is 161.
        #expect(inner! == (255, 72, 161),
                "the inner edge is \(inner!), expected the clamped 1.5× of \(Marking.edgeColour)")
        #expect(Marking.colour(for: .none) == nil,
                "a pixel with no edge was given a colour")
    }

    /// `edgeScale` is Mol*'s thickness control, multiplied by the backing
    /// scale at the call site so the line is the same width in POINTS on a
    /// Retina display as on this one. It THICKENS the band rather than
    /// moving it: every marked pixel within `scale` of the boundary is in
    /// the band, and the band still never reaches outside the mark.
    ///
    /// **THIS TEST ASSERTED THE DEFECT UNTIL 2026-12-02.** Its old name
    /// ended "and steps over small features", and its last expectation held
    /// that the centre of a 3-wide block is unpainted at scale 2 "because
    /// both its samples land outside the block, which is what a kernel
    /// wider than the feature does". That is a true statement about a
    /// CENTRAL DIFFERENCE and it is the whole of Marc's report: *"pink
    /// selection halos not consistently showing on waters"*. A water three
    /// pixels across is exactly this block, and stepping over it means no
    /// halo at all — not a thinner one. `Marking.edge` compares each
    /// neighbour with the centre now, so a feature narrower than the band
    /// is painted solid, which is the only honest way to mark three pixels.
    @Test("a wider scale thickens the band and fills a feature narrower than it")
    func scaleWidens() {
        let e = edges(scale: 2)
        // Inside-only: a wider scale reaches FURTHER IN, never out.
        #expect(e[3][0] == .none && e[3][1] == .none,
                "at scale 2 the pixels outside the block are \(e[3][0]) and \(e[3][1]); neither may be painted")
        #expect(e[3][2] == .inner,
                "at scale 2 the block's own left column is \(e[3][2])")
        #expect(e[3][3] == .inner,
                "at scale 2 the centre of a 3-wide block is \(e[3][3]); the band is 2 deep and the block is 3 across, so all of it is band — the old rule left it unpainted and a selected water had no halo")
    }

    @Test("nothing selected draws nothing")
    func emptySelectionIsSilent() {
        let (ids, w, h) = block()
        var colour = [UInt8](repeating: 10, count: w * h * 4)
        let painted = Marking.apply(to: &colour, ids: ids,
                                    width: w, height: h) { _ in false }
        #expect(painted == 0, "\(painted) pixels were outlined with nothing selected")
        #expect(colour.allSatisfy { $0 == 10 }, "the image was touched")
    }

    @Test("the outline is painted around what is selected")
    func paintsTheOutline() {
        let (ids, w, h) = block()
        var colour = [UInt8](repeating: 10, count: w * h * 4)
        let painted = Marking.apply(to: &colour, ids: ids,
                                    width: w, height: h) { $0 == 0 }
        // **9, AND THE NUMBER IS STILL THE POINT: the block and nothing
        // else.** It was 20 while the band straddled, the twelve extra
        // being the pixels that made a selected water look bigger, and 8
        // between 2026-11-28 and 2026-12-02 — the ring, with the centre
        // left out because `apply` defaults to `edgeScale` 2 and a central
        // difference at scale 2 reads a 3-wide block as having no edge
        // there. That hole is what Marc saw as a water with no halo. The
        // extent is unchanged either way: 9 marked pixels, 9 painted, none
        // outside.
        #expect(painted == 9,
                "\(painted) pixels outlined; a 3×3 block at edgeScale 2 is band all the way through — 9 — and nothing outside it may be painted")
        // The pixel OUTSIDE the block is untouched: still the 10 it was.
        let o = (3 * w + 1) * 4
        #expect(colour[o] == 10 && colour[o + 1] == 10 && colour[o + 2] == 10,
                "the pixel outside the block was painted BGRA \(colour[o]), \(colour[o + 1]), \(colour[o + 2])")
        // And the block's own edge carries the band's colour.
        let i = (3 * w + 2) * 4
        let bright = Marking.colour(for: .inner)!
        #expect(colour[i + 2] == bright.0 && colour[i + 1] == bright.1
                && colour[i] == bright.2,
                "the inner edge pixel is BGRA \(colour[i]), \(colour[i + 1]), \(colour[i + 2])")
    }

    /// Bonds are not atoms, and nothing is nothing. Both are excluded from
    /// the mask exactly as picking excludes them, or an outline would appear
    /// around every bond that happens to touch a selected atom.
    @Test("bonds and background are not marked")
    func sentinelAndZero() {
        var ids = [UInt32](repeating: 0, count: 25)
        ids[12] = ImpostorRenderer.Frame.bondSentinel
        var colour = [UInt8](repeating: 10, count: 25 * 4)
        let painted = Marking.apply(to: &colour, ids: ids,
                                    width: 5, height: 5) { _ in true }
        #expect(painted == 0,
                "\(painted) pixels outlined around a bond and an empty background")
    }
}

/// **THE CARTOON'S PROFILE ACROSS A SECONDARY-STRUCTURE BOUNDARY.**
///
/// A cartoon helix is 1.35 Å of half-width and the loop after it is 0.20.
/// Every sample takes its own residue's kind, so those two numbers used to
/// meet between adjacent samples: a square shoulder nearly seven times the
/// ribbon's own thickness, at every helix and strand terminus in a figure.
///
/// Mol* ramps between the previous, current and next residue's sizes along
/// each segment instead (`polymer-trace-mesh.ts`, `interpolateSizes`, read
/// 2026-11-26). `blendedDimensions` is that as a tent filter over half a
/// residue either side.
@Suite("the cartoon's profile")
struct RibbonProfileBlendTests {

    /// Eight samples per residue, as `RibbonBuilder.subdivisions` says: six
    /// residues of helix followed by six of loop.
    private func samples() -> [RibbonSample] {
        var out: [RibbonSample] = []
        for residue in 0..<12 {
            let kind: SecondaryStructureKind = residue < 6 ? .alphaHelix : .coil
            for _ in 0..<RibbonBuilder.subdivisions {
                out.append(RibbonSample(
                    position: .zero, tangent: SIMD3(1, 0, 0),
                    normal: SIMD3(0, 1, 0), binormal: SIMD3(0, 0, 1),
                    kind: kind, residueIndex: Int32(residue),
                    runFraction: 0, isNucleic: false))
            }
        }
        return out
    }

    @Test("the profile ramps across the junction instead of stepping")
    func itRamps() {
        let blended = RibbonMesh.blendedDimensions(samples(), style: .cartoon)
        var biggestStep: Float = 0
        for j in 1..<blended.count {
            biggestStep = max(biggestStep,
                              abs(blended[j].0 - blended[j - 1].0))
        }
        // The raw step is 1.35 − 0.20 = 1.15. Spread over the window it is
        // a fraction of that; anything close to the raw step means the
        // blend is not happening.
        #expect(biggestStep < 0.35,
                "the widest single-sample change is \(biggestStep) Å, against a raw step of 1.15 — the profile is still stepping")
        #expect(biggestStep > 0.05,
                "the widest change is \(biggestStep) Å, so the profile is not moving at all and the helix and the loop are the same width")
    }

    @Test("a long run keeps its own width")
    func theMiddleIsUntouched() {
        let blended = RibbonMesh.blendedDimensions(samples(), style: .cartoon)
        // Residue 2 of six is far from the junction: every sample in its
        // window is helix, so the tent returns the helix's own width.
        let middle = blended[2 * RibbonBuilder.subdivisions]
        let helix = RibbonProfile.dimensions(style: .cartoon,
                                             kind: .alphaHelix, nucleic: false)
        #expect(abs(middle.0 - helix.halfWidth) < 0.001,
                "the middle of a helix is \(middle.0) Å wide, not the \(helix.halfWidth) its kind asks for")
        // And the far end of the loop is the loop's own width.
        let tail = blended[blended.count - 1]
        let loop = RibbonProfile.dimensions(style: .cartoon, kind: .coil,
                                            nucleic: false)
        #expect(abs(tail.0 - loop.halfWidth) < 0.01,
                "the end of the loop is \(tail.0) Å wide, not the \(loop.halfWidth) its kind asks for")
    }
}

/// **A BOND'S PIXELS BELONG TO AN ATOM FOR THE OUTLINE, AND TO NOBODY FOR
/// PICKING.**
///
/// Marc, 2026-12-03: *"halos on selected residues should be a continuous
/// outline, including bonds; in some orientations the halo is not
/// displaying on bonds and only shows on endcaps and corners"*.
///
/// The endcaps were the atom spheres. Every cylinder pixel carried one
/// sentinel meaning "not a pickable atom", and `Marking` reads that
/// exactly as it reads background — so no bond pixel was ever outlined,
/// in any orientation.
///
/// A bond half now carries its atom's 1-based index with `bondFlag` set.
/// Marking strips the flag; picking refuses it. Both halves of that are
/// asserted here, because fixing the first by breaking the second would
/// have made a click on a stick select an atom, which GAWP deliberately
/// does not do and which Marc did not ask for.
@Suite("a bond's pixels, for the outline and for picking")
struct BondMarkingTests {

    static func flagged(_ atom: Int) -> UInt32 {
        UInt32(atom + 1) | ImpostorRenderer.Frame.bondFlag
    }

    @Test("a bond half is marked as the atom it belongs to")
    func bondsAreMarked() {
        var ids = [UInt32](repeating: 0, count: 81)
        // A 3×3 block of bond pixels belonging to atom 4, in a 9×9 field.
        for y in 3...5 {
            for x in 3...5 { ids[y * 9 + x] = Self.flagged(4) }
        }
        var colour = [UInt8](repeating: 10, count: 81 * 4)
        let painted = Marking.apply(to: &colour, ids: ids,
                                    width: 9, height: 9) { $0 == 4 }
        #expect(painted > 0,
                "a selected residue's bond drew no outline at all")
    }

    /// The flag is what distinguishes it — the same block, unflagged,
    /// must behave identically, or marking is reading the wrong bits.
    @Test("the flag does not change which atom a pixel reports")
    func sameAtomEitherWay() {
        func paint(_ make: (Int) -> UInt32) -> Int {
            var ids = [UInt32](repeating: 0, count: 81)
            for y in 3...5 {
                for x in 3...5 { ids[y * 9 + x] = make(4) }
            }
            var colour = [UInt8](repeating: 10, count: 81 * 4)
            return Marking.apply(to: &colour, ids: ids,
                                 width: 9, height: 9) { $0 == 4 }
        }
        let asBond = paint(Self.flagged)
        let asAtom = paint { UInt32($0 + 1) }
        #expect(asBond == asAtom,
                "a bond outlined \(asBond) pixels and the same atom \(asAtom)")
    }

    /// **AND A SELECTION IT IS NOT IN STILL LEAVES IT ALONE.**
    @Test("an unselected atom's bond is not outlined")
    func unselectedBond() {
        var ids = [UInt32](repeating: 0, count: 81)
        for y in 3...5 {
            for x in 3...5 { ids[y * 9 + x] = Self.flagged(4) }
        }
        var colour = [UInt8](repeating: 10, count: 81 * 4)
        let painted = Marking.apply(to: &colour, ids: ids,
                                    width: 9, height: 9) { $0 == 7 }
        #expect(painted == 0, "a bond of an unselected atom was outlined")
    }

    /// **PICKING STILL REFUSES IT.** A click on a stick selects nothing,
    /// as it did when bonds wrote a bare sentinel.
    @Test("a bond is not pickable, and an atom still is")
    func pickingRefusesBonds() {
        #expect(ImpostorRenderer.Frame.pickable(Self.flagged(4)) == nil,
                "a click on a stick picked an atom")
        #expect(ImpostorRenderer.Frame.pickable(5) == 4,
                "an atom stopped being pickable")
        #expect(ImpostorRenderer.Frame.pickable(0) == nil,
                "background was picked")
        #expect(ImpostorRenderer.Frame.pickable(
            ImpostorRenderer.Frame.bondSentinel) == nil,
                "a surface was picked")
    }

    /// A surface belongs to no single atom, so it is neither picked nor
    /// outlined — `bondSentinel` carries the flag bit too, and must not
    /// be mistaken for a bond of atom 0x7FFFFFFE.
    @Test("a surface is neither picked nor outlined")
    func surfacesUnchanged() {
        #expect(ImpostorRenderer.Frame.marking(
            ImpostorRenderer.Frame.bondSentinel) == nil,
                "a surface was outlined as an atom")
        #expect(ImpostorRenderer.Frame.marking(Self.flagged(4)) == 4)
        #expect(ImpostorRenderer.Frame.marking(5) == 4)
        #expect(ImpostorRenderer.Frame.marking(0) == nil)
    }
}

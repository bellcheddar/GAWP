import Testing
import Foundation
import Metal
import simd
import GAWPData
import GAWPStyle
@testable import GAWPRender

private func mf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Ribbon mesh")
struct RibbonMeshTests {

    /// **A SURFACE APPENDED OVER A CARTOON INDEXED PAST THE END OF THE
    /// BUFFER.**
    ///
    /// `append` merges the incoming mesh with `held` and offsets the new
    /// indices by `vertexCount`. `held` was set only by `upload`, and the
    /// cartoon is built by `build` — so appending a surface onto a cartoon
    /// merged into an EMPTY array while still offsetting by the cartoon's
    /// vertex count. The buffer then held the surface alone and every index
    /// pointed thousands of vertices beyond its end, drawing triangles from
    /// whatever memory followed: spikes radiating out of the figure.
    ///
    /// Marc found it by clicking 1atp and asking for a surface. It is
    /// invisible without a cartoon underneath, because `vertexCount` is then
    /// 0 and `append` takes its `upload` shortcut — which is why a script
    /// that only says `show the protein as surface` looks perfect.
    ///
    /// The invariant: every index must address a vertex that exists.
    @Test("a mesh appended over a built cartoon indexes inside the buffer")
    func appendOverBuiltCartoonStaysInRange() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let mesh = try RibbonMesh(device: device)
        // **THROUGH `build`, WHICH IS THE PATH THE CARTOON ACTUALLY TAKES.**
        //
        // Written first with `upload` for the cartoon, which was a test that
        // could not fail: `upload` is the one path that DID set `held`, so
        // it passed with the defect deliberately put back. The whole bug is
        // that `build` and `upload` disagreed, so a test that never calls
        // `build` cannot see it.
        let s = try mf("1ubq.cif")
        #expect(try mesh.build(RibbonBuilder.build(s), style: .cartoon),
                "the cartoon did not build, so the rest asserts nothing")
        let before = mesh.vertexCount
        #expect(before > 0, "the cartoon built \(before) vertices")
        // Now a surface over it, as `show atoms as surface` does.
        let surfVerts = (0..<3).flatMap { i -> [Float] in
            [0, Float(i), 0, 2, 0, 1, 0, 0]
        }
        let surfIdx: [UInt32] = [0, 1, 2]
        #expect(mesh.append(vertices: surfVerts, indices: surfIdx),
                "the surface did not append")
        #expect(mesh.vertexCount == before + 3,
                "the merged mesh has \(mesh.vertexCount) vertices, wanted \(before + 3)")
        // THE POINT: no index may address a vertex the buffer does not hold.
        let idx = mesh.uploadedIndices
        let worst = idx.max() ?? 0
        #expect(Int(worst) < mesh.vertexCount,
                "an index addresses vertex \(worst) of \(mesh.vertexCount), which is past the end of the buffer")
    }


    /// Where `RibbonMesh.build` breaks its strip: the last sample of an
    /// arrowhead, with a non-sheet sample after it inside the same segment.
    static func strandTips(_ ribbon: RibbonGeometry) -> Int {
        var n = 0
        for segment in ribbon.segments where segment.count >= 2 {
            for i in segment.dropFirst() {
                let p = ribbon.samples[i - 1]
                if p.kind.isSheet, p.arrowTail < 1,
                   !ribbon.samples[i].kind.isSheet { n += 1 }
            }
        }
        return n
    }

    @Test("a cartoon mesh is built with consistent vertex and index counts")
    func builds() throws {
        let s = try mf("1ubq.cif")
        let ribbon = RibbonBuilder.build(s)
        let mesh = try RibbonMesh()
        #expect(try mesh.build(ribbon, style: .cartoon))

        // ONE RING PER SAMPLE, of `defaultSides` points — not four corners.
        // These read `* 4` and `* 8 * 3` while the cross-section was a box.
        let sides = RibbonMesh.defaultSides
        // **PLUS A JUNCTION BAND WHEREVER THE STRIP BREAKS.** The strand
        // and the loop after it are separate surfaces, exactly as PyMOL
        // extrudes each secondary-structure run on its own — and since
        // 2026-12-24 they are joined by a band with its OWN vertices:
        // `sides` at the arrow's tip ring and `sides` at the loop's first.
        // Its own, so the crease survives; see `appendJunctionBand`.
        //
        // It replaced a fan of `sides + 1` vertices and `sides` triangles,
        // which closed the loop's end without reaching the arrow.
        let breaks = RibbonMeshTests.strandTips(ribbon)
        #expect(breaks > 0, "1UBQ has no arrowhead running into a loop")
        #expect(mesh.vertexCount
                == ribbon.samples.count * sides + breaks * sides * 2)
        // Two triangles per quad, one quad per side, between each consecutive
        // pair of rings — and the band puts back exactly the two triangles
        // per side that the break took away, so the total is the same as if
        // the strip had never broken. The vertices differ, not the faces.
        let spans = ribbon.segments.reduce(0) { $0 + max($1.count - 1, 0) }
        #expect(mesh.indexCount == spans * sides * 2 * 3)
        #expect(mesh.vertices != nil)
        #expect(mesh.indices != nil)
        // Small enough to rebuild per style change: a 76-residue chain is tens
        // of kilobytes, against the atom buffer's megabytes.
        #expect(mesh.residentBytes < 2 * 1_048_576)
    }

    @Test("every index is in range")
    func indicesValid() throws {
        let s = try mf("2rh1.cif")
        let mesh = try RibbonMesh()
        #expect(try mesh.build(RibbonBuilder.build(s)))
        let ib = try #require(mesh.indices)
        let p = ib.contents().bindMemory(to: UInt32.self, capacity: mesh.indexCount)
        for i in 0..<mesh.indexCount {
            #expect(p[i] < UInt32(mesh.vertexCount),
                    "index \(p[i]) out of \(mesh.vertexCount) vertices")
        }
    }

    /// Indices must never stitch across a segment boundary, or the ribbon
    /// bridges a gap in triangles even though the spline correctly stopped.
    @Test("triangles never span two segments")
    func noCrossSegmentTriangles() throws {
        // The synthetic two-stretch chain from the spline tests.
        var rows = ""
        var id = 1
        for (block, offset) in [(0, Float(0)), (1, Float(40))] {
            for k in 0..<5 {
                let seq = block * 20 + k + 1
                rows += "ATOM \(id) C CA . ALA A 1 \(seq) ? "
                      + "\(Float(k) * 3.8 + offset) 0.0 0.0 1.00 20.0 \(seq) A 1\n"
                id += 1
            }
        }
        let s = try MMCIFReader().read(text: """
        data_gap
        _entry.id GAP
        loop_
        _entity.id
        _entity.type
        1 polymer
        loop_
        _atom_site.group_PDB
        _atom_site.id
        _atom_site.type_symbol
        _atom_site.label_atom_id
        _atom_site.label_alt_id
        _atom_site.label_comp_id
        _atom_site.label_asym_id
        _atom_site.label_entity_id
        _atom_site.label_seq_id
        _atom_site.pdbx_PDB_ins_code
        _atom_site.Cartn_x
        _atom_site.Cartn_y
        _atom_site.Cartn_z
        _atom_site.occupancy
        _atom_site.B_iso_or_equiv
        _atom_site.auth_seq_id
        _atom_site.auth_asym_id
        _atom_site.pdbx_PDB_model_num
        \(rows)
        """)
        let ribbon = RibbonBuilder.build(s)
        #expect(ribbon.segments.count == 2)
        let mesh = try RibbonMesh()
        #expect(try mesh.build(ribbon))

        // No triangle may have vertices more than 5 Å apart: that is what a
        // gap-bridging triangle would look like.
        let vb = try #require(mesh.vertices)
        let v = vb.contents().bindMemory(to: Float.self,
                                         capacity: mesh.vertexCount * 8)
        let ib = try #require(mesh.indices)
        let idx = ib.contents().bindMemory(to: UInt32.self,
                                           capacity: mesh.indexCount)
        func pos(_ k: UInt32) -> SIMD3<Float> {
            SIMD3(v[Int(k) * 8], v[Int(k) * 8 + 1], v[Int(k) * 8 + 2])
        }
        for t in stride(from: 0, to: mesh.indexCount, by: 3) {
            let a = pos(idx[t]), b = pos(idx[t + 1]), c = pos(idx[t + 2])
            let longest = max(simd_distance(a, b),
                              max(simd_distance(b, c), simd_distance(a, c)))
            #expect(longest < 5, "a triangle spans \(longest) Å — it bridged the gap")
        }
    }

    /// A zero-thickness ribbon disappears edge-on and lights wrongly from
    /// behind, which is exactly why PyMOL's `ribbon` reads as thin and its
    /// `cartoon` does not.
    /// THE CLAIM IS THICKNESS, which is what the function has always been
    /// called. It used to assert exactly two corners above the curve and two
    /// below, because the section was a four-corner box; the section is now a
    /// superellipse ring, so the same claim is that the ring straddles the
    /// curve plane symmetrically.
    ///
    /// The original reason stands and is worth keeping in view: a
    /// zero-thickness ribbon disappears edge-on and lights wrongly from
    /// behind, which is why PyMOL's `ribbon` reads as thin and its `cartoon`
    /// does not.
    @Test("the cross-section has thickness, straddling the curve")
    func hasThickness() throws {
        let s = try mf("1ubq.cif")
        let ribbon = RibbonBuilder.build(s)
        let mesh = try RibbonMesh()
        #expect(try mesh.build(ribbon, style: .cartoon))
        let vb = try #require(mesh.vertices)
        let v = vb.contents().bindMemory(to: Float.self,
                                         capacity: mesh.vertexCount * 8)
        // The first ring must not be coplanar in the thickness direction,
        // and must sit symmetrically about the curve.
        let sample = ribbon.samples[0]
        let sides = RibbonMesh.defaultSides
        var above = 0, below = 0, on = 0
        for k in 0..<sides {
            let p = SIMD3(v[k * 8], v[k * 8 + 1], v[k * 8 + 2])
            let offset = simd_dot(p - sample.position, sample.normal)
            if offset > 1e-3 { above += 1 }
            else if offset < -1e-3 { below += 1 }
            else { on += 1 }
        }
        #expect(above > 0 && below > 0,
                "flat: above \(above) below \(below) on \(on)")
        #expect(above == below,
                "asymmetric about the curve: \(above) vs \(below)")
        // Exactly two points sit at the widest extent, where the ring crosses
        // the curve plane — i = 0 and i = sides/2.
        #expect(on == 2, "\(on) points on the plane, expected 2")
    }

    @Test("a cartoon renders, and a trace renders thinner")
    func renders() throws {
        let r = try ImpostorRenderer()
        let s = try mf("1ubq.cif")
        let ribbon = RibbonBuilder.build(s)
        let empty = try GPUGeometry(device: r.device, atomCount: 0)

        let cas = ribbon.samples.map { SIMD4($0.position.x, $0.position.y,
                                             $0.position.z, Float(1.5)) }
        let sphere = Camera.boundingSphere(cas)
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: sphere.centre, radius: sphere.radius)

        let cartoon = try RibbonMesh(device: r.device)
        #expect(try cartoon.build(ribbon, style: .cartoon,
                                  colourFor: { _ in 20 }))
        let a = try r.render(geometry: empty, bonds: nil, ribbon: cartoon,
                             camera: cam, width: 300, height: 300)

        let trace = try RibbonMesh(device: r.device)
        #expect(try trace.build(ribbon, style: .trace, colourFor: { _ in 20 }))
        let b = try r.render(geometry: empty, bonds: nil, ribbon: trace,
                             camera: cam, width: 300, height: 300)

        // Coverage is measured on colour, because a ribbon writes no atom id.
        func painted(_ f: ImpostorRenderer.Frame) -> Int {
            (0..<(f.width * f.height)).filter { i in
                let p = f.colour[i * 4]
                let q = f.colour[i * 4 + 1]
                let s = f.colour[i * 4 + 2]
                return p > 4 || q > 4 || s > 4
            }.count
        }
        let cartoonPx = painted(a), tracePx = painted(b)
        #expect(cartoonPx > 2000, "cartoon drew \(cartoonPx) px")
        #expect(tracePx > 100, "trace drew \(tracePx) px")
        // A cartoon is broad; a trace is a thin line.
        #expect(cartoonPx > tracePx * 2,
                "cartoon \(cartoonPx) vs trace \(tracePx)")
    }

    /// **THIS TEST ASSERTED NOTHING FOR AS LONG AS IT HAS EXISTED**, in two
    /// independent ways, and both are worth keeping written down.
    ///
    /// It looked for a ring with `runFraction` between 0.82 and 0.9. That
    /// value is assigned per control point as `k / span`, so a five-residue
    /// strand produces 0, 0.25, 0.5, 0.75, 1 and a seven-residue one 0, 1/6,
    /// … 1. **No strand in ubiquitin lands in the window**, `first` returned
    /// nil, and `if let ringIndex` then skipped the only expectation in the
    /// test. Meanwhile the arrow it was meant to measure did not exist: at
    /// `runFraction == 1` the old scale was exactly zero, so a strand ran at
    /// full width and then collapsed to a sliver.
    ///
    /// And its `width` helper indexed `ring * 4 + k`, from the days when a
    /// cross-section was four corners. It has been a 16-sided superellipse
    /// since 2026-11-20, so even had the ring been found, the two "corners"
    /// compared were adjacent points on one edge.
    ///
    /// It now finds the head by the quantity the mesh actually uses, fails
    /// rather than skips when there is none, and reads the ring with the
    /// section's real size.
    /// **A RIBBON THAT CHANGES WIDTH IS LIT BY A NORMAL THAT KNOWS IT.**
    ///
    /// `crossSectionNormals` is built from `s.binormal` and `s.normal` and
    /// has no third term, so every normal it can return is EXACTLY
    /// perpendicular to the tangent. For a tube of constant section that is
    /// right. For a β-strand arrowhead, which tapers 2.10 Å of half-width to
    /// zero over one residue, the side face slopes at 32° and was lit as
    /// though it were parallel to the axis — which is the faceting Marc
    /// photographed on 2026-12-11, in three screenshots that were all
    /// arrowheads.
    ///
    /// Two cases, and the FIRST IS THE CONTROL. A straight tube of constant
    /// radius has no ramp, so the swept normal must agree with the
    /// cross-section normal; if it does not, the sweep itself is wrong and
    /// the second case proves nothing. Two crease metrics died on 2026-12-11
    /// for want of exactly this, both scoring a 4-sided prism the same as a
    /// 48-sided one.
    @Test("a tapering ribbon's normal tilts along the sweep, a straight one's does not")
    func sweptNormalFollowsTheRamp() throws {
        let sides = 16
        func ring(radius: Float, z: Float) -> [SIMD3<Float>] {
            (0..<sides).map { i in
                let th = 2 * Float.pi * Float(i) / Float(sides)
                return SIMD3<Float>(radius * cos(th), radius * sin(th), z)
            }
        }
        func radial(_ r: [SIMD3<Float>]) -> [SIMD3<Float>] {
            r.map { simd_normalize(SIMD3<Float>($0.x, $0.y, 0)) }
        }

        // ① THE CONTROL: constant radius, so there is no ramp to find.
        let step: Float = 0.42
        let straight = (0..<9).map { ring(radius: 1, z: Float($0) * step) }
        let straightN = RibbonMesh.sweptNormals(
            rings: straight, fallback: straight.map(radial))
        for (j, r) in straightN.enumerated() where j > 0 && j < straight.count - 1 {
            for n in r {
                #expect(abs(n.z) < 0.02,
                        "a constant-width tube must not tilt: \(n.z)")
            }
        }

        // ② THE ARROWHEAD, at its real numbers: half-width 2.10 Å falling to
        // zero over one residue of eight samples, 0.42 Å of arc each.
        let head = (0..<9).map { j -> [SIMD3<Float>] in
            ring(radius: 2.10 * (1 - Float(j) / 8), z: Float(j) * step)
        }
        let headN = RibbonMesh.sweptNormals(
            rings: head, fallback: head.map { r in
                // The collapsed last ring has no radial direction of its own.
                r.allSatisfy { simd_length(SIMD3($0.x, $0.y, 0)) < 1e-5 }
                    ? r.map { _ in SIMD3<Float>(1, 0, 0) } : radial(r)
            })
        // dr/dz = −2.10/8 per 0.42 Å, so the surface slopes at
        // atan((2.10/8) / 0.42) = 32.0° and the normal tilts by the same.
        let want = atan((2.10 / 8) / step)
        for j in 1..<(head.count - 2) {
            for n in headN[j] {
                let tilt = asin(max(-1, min(1, n.z)))
                #expect(abs(tilt - want) < 0.09,
                        "ring \(j): tilted \(tilt) rad, the ramp is \(want)")
            }
        }
        // And the thing the old code guaranteed could never happen.
        #expect(headN[4].allSatisfy { $0.z > 0.3 },
                "the taper's normals must lean along the sweep")
    }

    @Test("an arrowhead makes a strand wider than its own body")
    func arrowWidens() throws {
        let s = try mf("1ubq.cif")
        let ribbon = RibbonBuilder.build(s)
        let withArrows = try RibbonMesh()
        let without = try RibbonMesh()
        #expect(try withArrows.build(ribbon, style: .cartoon, options: RibbonOptions(arrows: true)))
        #expect(try without.build(ribbon, style: .cartoon, options: RibbonOptions(arrows: false)))
        // Same topology either way — only the widths differ.
        #expect(withArrows.vertexCount == without.vertexCount)
        #expect(withArrows.indexCount == without.indexCount)

        // One segment covering every sample, so ring index IS sample index.
        // Asserted rather than assumed: a skipped segment would shift every
        // ring and this test would measure the wrong residue in silence.
        #expect(ribbon.segments.count == 1)
        #expect(ribbon.segments.first == 0..<ribbon.samples.count)
        let sides = RibbonMesh.defaultSides
        let breaks = RibbonMeshTests.strandTips(ribbon)
        #expect(withArrows.vertexCount
                == ribbon.samples.count * sides + breaks * sides * 2)

        // **THE EXTENT ALONG THE BINORMAL, NOT THE DISTANCE BETWEEN TWO
        // CHOSEN POINTS.** This read `distance(p(0), p(sides/2))`, which
        // is only the width when the section is a superellipse with point
        // 0 at its widest and point n/2 opposite. A strand is now a true
        // rectangle — four faces of four points, corners duplicated so
        // each carries its own face normal — and on that ring point 0 is
        // a CORNER and point n/2 the corner diagonally opposite, so the
        // old measure returned the diagonal and mixed the thickness into
        // every number. Projecting the whole ring onto the binormal is
        // honest for any section shape, this one included.
        func width(_ m: RibbonMesh, _ ring: Int) -> Float {
            let v = m.vertices!.contents()
                .bindMemory(to: Float.self, capacity: m.vertexCount * 8)
            let b = ribbon.samples[ring].binormal
            var lo = Float.greatestFiniteMagnitude
            var hi = -Float.greatestFiniteMagnitude
            for k in 0..<sides {
                let p = SIMD3(v[(ring * sides + k) * 8],
                              v[(ring * sides + k) * 8 + 1],
                              v[(ring * sides + k) * 8 + 2])
                let d = simd_dot(p - ribbon.samples[ring].position, b)
                lo = min(lo, d); hi = max(hi, d)
            }
            return hi - lo
        }

        // The head is every sample inside a strand's last residue. Both
        // meshes use the same blended dimensions at a given ring, so the
        // ratio between them IS `widthScale` and nothing else.
        let head = ribbon.samples.indices.filter {
            ribbon.samples[$0].kind == .betaStrand
                && ribbon.samples[$0].arrowTail < 1
        }
        #expect(!head.isEmpty, "no strand in 1UBQ has an arrowhead at all")
        // The widest sample sits ONE SUBDIVISION short of the tip, so the
        // flare it reaches is 1.5 * (1 - 1/8) = 1.3125 rather than the 1.5
        // of the base itself, which falls between two samples.
        let shoulder = 1.5 * (1 - 1 / Float(RibbonBuilder.subdivisions))
        let widest = head.map { width(withArrows, $0) / width(without, $0) }
            .max()!
        #expect(abs(widest - shoulder) < 0.02, "widest ring is \(widest)x")
        // And none of them is NARROWER than the body, which is what the
        // whole head was before: a collapse rather than an arrow.
        #expect(head.contains { width(withArrows, $0) > width(without, $0) })

        // **AND THE TIP IS A POINT.**
        //
        // `s0[2] * (1.5 * ((N-1) - a) / sampling)` is exactly zero at the
        // last sample of the head, and `ExtrudeCGOSurfaceStrand` has no
        // special case to stop it. The ribbon ARRIVES at a point.
        //
        // This asserted the tip was a point until 2026-12-13, then the
        // loop's own section until today, and is PyMOL's again. The reason
        // it was changed was real — a zero-width tip beside a 0.2 Å tube
        // flares straight back out, and that flare reads as a second,
        // smaller arrowhead. The reason it is changed back is that PyMOL
        // never joins them: `CheckExtrudeContigFlags` raises `extrudeFlag`
        // wherever the cartoon type changes, so the head and the loop are
        // separate surfaces and there is no band between them to flare.
        // `RibbonMesh.build` now breaks its strip at the tip for the same
        // reason, and caps the cut. Giving the tip the loop's section
        // instead removed the flare by removing the arrowhead — a leaf,
        // which is the softness Marc objected to four times.
        let tips = ribbon.samples.indices.filter {
            ribbon.samples[$0].kind == .betaStrand
                && ribbon.samples[$0].arrowTail == 0
                && ribbon.samples[$0].arrowIntoLoop
        }
        #expect(tips.count >= 5, "found \(tips.count) strand tips")
        for ring in tips {
            let w = width(withArrows, ring)
            #expect(w < 0.02,
                    "ring \(ring) tip is \(w) Å across, PyMOL's is 0")
        }
        // **AND THE CUT IS CLOSED.** A point that opened onto nothing
        // would be a hole; each break contributes one fan.
        #expect(breaks >= tips.count - 1,
                "\(tips.count) tips but only \(breaks) capped breaks")
    }

    @Test("an empty ribbon builds nothing rather than an empty buffer")
    func emptyRibbon() throws {
        let mesh = try RibbonMesh()
        let built = try mesh.build(RibbonGeometry(samples: [], segments: []))
        #expect(!built)
        #expect(mesh.vertexCount == 0)
        #expect(mesh.vertices == nil)
        // And rendering with it is a no-op rather than a crash.
        let r = try ImpostorRenderer()
        let empty = try GPUGeometry(device: r.device, atomCount: 0)
        let f = try r.render(geometry: empty, bonds: nil, ribbon: mesh,
                             camera: Camera(), width: 32, height: 32)
        #expect(f.atomPixelCount == 0)
    }
}

/// **A MESH THAT IS NOTHING BUT LINES.**
///
/// `appendLines` routed through `upload`, which returns false on an empty
/// index list — right for a cartoon, wrong for a wireframe layer, which has
/// no triangles by design. Every caller wrote `if appendLines(…) { … }`, so
/// a mesh that had not had a cartoon uploaded into it first failed
/// silently: two composites in the CLI's figure path drew nothing at all
/// and printed nothing either. Found by measuring an export that should
/// have changed and had not — 0 of 1,687,500 pixels.
@Suite("a mesh may be nothing but lines")
struct LinesOnlyMeshTests {
    @Test("twelve edges and no triangles still build")
    func linesWithoutTriangles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let m = try RibbonMesh(device: device)
        var verts: [Float] = []
        for i in 0..<8 {
            verts.append(contentsOf: [Float(i), 0, 0, 0, 0, 0, 1, 0])
        }
        let idx: [UInt32] = (0..<12).flatMap { [UInt32($0 % 8),
                                                UInt32(($0 + 1) % 8)] }
        #expect(m.appendLines(vertices: verts, lines: idx),
                "a lines-only mesh must build; this returned false and every caller's `if` swallowed it")
        #expect(m.lineIndexCount == 24)
        #expect(m.vertexCount == 8)
        // AND THE TRIANGLE DRAW MUST STAY OFF, or the renderer indexes a
        // buffer that was never made.
        #expect(m.indexCount == 0)
        #expect(m.indices == nil)
        #expect(m.vertices != nil)
    }

    @Test("a cartoon keeps its triangles when lines are added")
    func linesBesideTriangles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let m = try RibbonMesh(device: device)
        var verts: [Float] = []
        for i in 0..<3 {
            verts.append(contentsOf: [Float(i), 0, 0, 0, 0, 0, 1, 0])
        }
        #expect(m.upload(vertices: verts, indices: [0, 1, 2]))
        #expect(m.appendLines(vertices: verts, lines: [0, 1]))
        #expect(m.indexCount == 3, "the cartoon must survive the wireframe")
        #expect(m.lineIndexCount == 2)
        // The appended vertices are rebased past the first block.
        #expect(m.vertexCount == 6)
    }
}

import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender

/// Places atoms directly into the shared buffer, which is also a small proof
/// that writing through the CPU pointer is all an upload consists of.
private func put(_ g: GPUGeometry, _ atoms: [(SIMD3<Float>, Float)]) {
    let p = g.positionRadius.contents()
        .bindMemory(to: Float.self, capacity: g.atomCount * 4)
    for (i, a) in atoms.enumerated() where i < g.atomCount {
        p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
        p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
    }
    g.write(colourIndices: [UInt8](repeating: 10, count: atoms.count))
    g.write(visible: [Bool](repeating: true, count: atoms.count))
}

@Suite("Impostor pipeline")
struct ImpostorTests {

    /// The acceptance criterion for task 2.2, measured rather than eyeballed:
    /// the rendered silhouette must be a circle. Every row's covered span is
    /// compared against the exact chord 2·√(R² − y²) of the circle it should be.
    /// A tessellated sphere fails this at low tessellation and at high zoom; an
    /// analytic one cannot fail it, because there is no geometry to facet.
    @Test("a sphere's silhouette is an exact circle, row by row")
    func circularSilhouette() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        put(g, [(SIMD3(0, 0, 0), 2.0)])

        var cam = Camera(target: .zero, distance: 20, isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.2)
        let size = 256
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // Total coverage matches πR² for the projected radius.
        let halfExtent = cam.distance * tan(cam.fieldOfView * .pi / 360)
        let pixelRadius = 2.0 / halfExtent * Float(size / 2)
        let expectedArea = Float.pi * pixelRadius * pixelRadius
        let area = Float(f.atomPixelCount)
        #expect(abs(area - expectedArea) / expectedArea < 0.01,
                "area \(area) vs πR² \(expectedArea)")

        // And the shape: each row's span must equal the circle's chord.
        var rowsChecked = 0
        for y in 0..<size {
            let xs = (0..<size).filter { f.isCovered(x: $0, y: y) }
            guard let lo = xs.first, let hi = xs.last else { continue }
            // No gaps inside a row — a faceted or cracked silhouette shows here.
            #expect(xs.count == hi - lo + 1, "row \(y) has a gap")
            let dy = Float(y) + 0.5 - Float(size) / 2
            guard abs(dy) < pixelRadius - 1.5 else { continue }
            let chord = 2 * (pixelRadius * pixelRadius - dy * dy).squareRoot()
            #expect(abs(Float(xs.count) - chord) < 2.5,
                    "row \(y): span \(xs.count) vs chord \(chord)")
            rowsChecked += 1
        }
        #expect(rowsChecked > 80, "only \(rowsChecked) rows checked")
    }

    /// "Perfect spheres at 1000× zoom; no tessellation artifacts." Zoomed until
    /// one atom covers the viewport, the silhouette is still a circle to within
    /// a pixel. This is the property that pays for the whole impostor approach.
    @Test("no tessellation artifacts at extreme zoom")
    func extremeZoom() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        put(g, [(SIMD3(0, 0, 0), 2.0)])

        let size = 256
        var cam = Camera(target: .zero, distance: 20, isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.2)

        // Zoom by narrowing the field of view, NOT by reducing distance.
        // Reducing distance would put the eye inside a 2 Å sphere, and the
        // near intersection root would then be behind the camera.
        cam.fieldOfView /= 1000

        // Clip planes are bracketed tightly around the sphere's near surface.
        // This is a float32 necessity, not a convenience: across the ~0.0024 Å
        // patch now visible, the surface departs from flat by only ~1.4e-6 Å,
        // which over a 14 Å depth range is below what a 32-bit depth buffer can
        // represent. Tight planes are also why Camera.frame sets them from the
        // framed extent rather than leaving defaults.
        cam.nearPlane = cam.distance - 2 - 0.001
        cam.farPlane = cam.distance - 2 + 0.001

        let f = try r.render(geometry: g, camera: cam, width: size, height: size)
        // At this zoom the surface covers everything.
        #expect(f.atomPixelCount == size * size,
                "covered \(f.atomPixelCount) of \(size * size) at 1000x")
        // Every row is a full, unbroken span — a facet edge would appear as a
        // straight chord or a gap.
        for y in stride(from: 0, to: size, by: 16) {
            let xs = (0..<size).filter { f.isCovered(x: $0, y: y) }
            #expect(xs.count == size, "row \(y) not fully covered at 1000x")
        }
        // The surface is still genuinely curved, not piecewise flat: depth
        // rises monotonically from the centre outwards. A tessellated sphere
        // at this zoom would show one flat facet with constant depth.
        let mid = f.depth(x: size / 2, y: size / 2)
        let edge = f.depth(x: size / 2, y: 4)
        #expect(edge > mid, "depth did not increase outwards: \(mid) → \(edge)")

        // Monotonic non-decreasing from the apex outwards. Strict increase at
        // every step is NOT asserted: depth over a sphere varies as the square
        // of the offset, so steps near the apex are genuinely flat to float32
        // and counting them would make the test depend on sample spacing
        // rather than on the geometry.
        var previous = mid
        for dy in stride(from: 8, to: size / 2 - 4, by: 8) {
            let d = f.depth(x: size / 2, y: size / 2 - dy)
            #expect(d >= previous - 1e-7, "depth dipped at dy=\(dy)")
            previous = d
        }
        // The span must be well clear of float32's quantum near 0.5 (~6e-8),
        // or "it varies" would be indistinguishable from rounding noise.
        #expect(previous - mid > 1e-5,
                "depth span \(previous - mid) is too small to be meaningful")
    }

    /// Impostors must write the real surface depth, not the quad's, or they
    /// cannot intersect anything correctly.
    @Test("depth is a hemisphere: nearest at the centre")
    func hemisphericalDepth() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        put(g, [(SIMD3(0, 0, 0), 2.0)])
        var cam = Camera(target: .zero, distance: 20, isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.2)
        let size = 128
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        let centre = f.depth(x: size / 2, y: size / 2)
        // Walk out from the centre: depth must increase monotonically, because
        // the surface curves away from the viewer.
        var previous = centre
        var samples = 0
        for dx in stride(from: 2, to: size / 2 - 6, by: 4) {
            let x = size / 2 + dx
            guard f.isCovered(x: x, y: size / 2) else { break }
            let d = f.depth(x: x, y: size / 2)
            #expect(d >= previous - 1e-6,
                    "depth decreased moving outwards at dx=\(dx)")
            previous = d
            samples += 1
        }
        #expect(samples > 8)
        // And the near point is genuinely nearer than the rim.
        #expect(centre < previous)
        // A flat quad would give one constant depth across the whole disc.
        #expect(previous - centre > 1e-4, "depth was effectively flat")
    }

    @Test("a nearer sphere occludes a farther one")
    func occlusion() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        // Same screen position, different depths. Atom 0 is farther.
        put(g, [(SIMD3(0, 0, -6), 2.0), (SIMD3(0, 0, 6), 2.0)])
        var cam = Camera(target: .zero, distance: 40, isOrthographic: true)
        cam.frame(centre: .zero, radius: 8, padding: 0.1)
        let f = try r.render(geometry: g, camera: cam, width: 128, height: 128)
        // The centre pixel must belong to atom 1 (+1 = 2), the nearer one.
        #expect(f.id(x: 64, y: 64) == 2,
                "centre belongs to id \(f.id(x: 64, y: 64)), expected the near sphere")
    }

    /// `hide` costs one bit per atom and no buffer rebuild.
    @Test("a hidden atom draws nothing")
    func hidden() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        put(g, [(SIMD3(-3, 0, 0), 1.5), (SIMD3(3, 0, 0), 1.5)])
        var cam = Camera(target: .zero, distance: 40, isOrthographic: true)
        cam.frame(centre: .zero, radius: 6, padding: 0.1)

        let both = try r.render(geometry: g, camera: cam, width: 128, height: 128)
        #expect(both.atomPixelCount > 100)
        let ids = Set(both.ids.filter { $0 != 0 })
        #expect(ids == [1, 2])

        g.write(visible: [true, false])
        let one = try r.render(geometry: g, camera: cam, width: 128, height: 128)
        #expect(one.atomPixelCount < both.atomPixelCount)
        #expect(Set(one.ids.filter { $0 != 0 }) == [1])
    }

    /// Task 2.7's foundation: an exact pick from the ID buffer, no ray casting.
    @Test("the ID buffer identifies the atom under a pixel")
    func idBuffer() throws {
        let r = try ImpostorRenderer()
        let n = 5
        let g = try GPUGeometry(device: r.device, atomCount: n)
        put(g, (0..<n).map { (SIMD3(Float($0) * 5 - 10, 0, 0), 1.5) })
        var cam = Camera(target: .zero, distance: 60, isOrthographic: true)
        cam.frame(centre: .zero, radius: 13, padding: 0.05)
        let size = 256
        let f = try r.render(geometry: g, camera: cam, width: size, height: size)

        // Every atom appears exactly once, and 0 means "nothing".
        let present = Set(f.ids.filter { $0 != 0 })
        #expect(present == Set((1...UInt32(n))))
        // Background is zero, so the buffer can be cleared to zero.
        #expect(f.id(x: 1, y: 1) == 0)
        // The atoms appear left to right in the order they were placed.
        let row = (0..<size).map { f.id(x: $0, y: size / 2) }.filter { $0 != 0 }
        var order: [UInt32] = []
        for v in row where order.last != v { order.append(v) }
        #expect(order == Array(1...UInt32(n)))
    }

    @Test("perspective and orthographic both render, and differ")
    func bothProjections() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        // One near, one far, side by side.
        put(g, [(SIMD3(-3, 0, 8), 1.5), (SIMD3(3, 0, -8), 1.5)])

        var ortho = Camera(target: .zero, distance: 40, isOrthographic: true)
        ortho.frame(centre: .zero, radius: 10, padding: 0.1)
        var persp = ortho
        persp.isOrthographic = false

        let o = try r.render(geometry: g, camera: ortho, width: 160, height: 160)
        let p = try r.render(geometry: g, camera: persp, width: 160, height: 160)
        #expect(o.atomPixelCount > 100)
        #expect(p.atomPixelCount > 100)
        // Under perspective the near sphere is larger; under orthographic the
        // two are the same size. That difference is the test.
        func area(_ f: ImpostorRenderer.Frame, id: UInt32) -> Int {
            f.ids.lazy.filter { $0 == id }.count
        }
        let oNear = area(o, id: 1), oFar = area(o, id: 2)
        let pNear = area(p, id: 1), pFar = area(p, id: 2)
        #expect(abs(oNear - oFar) < max(oNear, oFar) / 10,
                "orthographic sizes differ: \(oNear) vs \(oFar)")
        #expect(pNear > pFar, "perspective near sphere should be larger")
    }

    @Test("the palette index selects the colour")
    func colouring() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        put(g, [(SIMD3(0, 0, 0), 2.0)])
        var cam = Camera(target: .zero, distance: 20, isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.2)

        // Index 1 is the first palette entry: pale red.
        g.write(colourIndices: [1])
        let a = try r.render(geometry: g, camera: cam, width: 64, height: 64)
        // A different index must give a different pixel.
        g.write(colourIndices: [30])
        let b = try r.render(geometry: g, camera: cam, width: 64, height: 64)
        let pa = a.rgb(x: 32, y: 32), pb = b.rgb(x: 32, y: 32)
        #expect(pa != pb, "colour index had no effect: \(pa) vs \(pb)")
        // Lighting is applied, so the lit pixel is not the flat palette colour.
        #expect(pa.r > 0 || pa.g > 0 || pa.b > 0)
    }

    @Test("an empty scene renders an empty frame rather than failing")
    func emptyScene() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 0)
        let cam = Camera()
        let f = try r.render(geometry: g, camera: cam, width: 32, height: 32)
        #expect(f.atomPixelCount == 0)
        #expect(f.ids.allSatisfy { $0 == 0 })
    }
}

@Suite("Camera")
struct CameraTests {

    /// Both projection matrices must put a point at −near on NDC z = 0 and a
    /// point at −far on NDC z = 1. Getting the sign wrong does not fail to
    /// compile — it renders an empty frame, which is what the first version did.
    @Test("projection maps the clip planes to Metal's 0 and 1")
    func clipRange() {
        for ortho in [true, false] {
            var c = Camera(target: .zero, distance: 10, isOrthographic: ortho)
            c.nearPlane = 1
            c.farPlane = 100
            let p = c.projectionMatrix(aspect: 1)
            for (zView, expected) in [(Float(-1), Float(0)), (-100, 1)] {
                let clip = p * SIMD4<Float>(0, 0, zView, 1)
                let ndc = clip.z / clip.w
                #expect(abs(ndc - expected) < 1e-4,
                        "\(ortho ? "ortho" : "persp") z=\(zView) → \(ndc), want \(expected)")
            }
        }
    }

    @Test("the eye is derived from target, distance and orientation")
    func eyeDerivation() {
        var c = Camera(target: SIMD3(1, 2, 3), distance: 10)
        #expect(simd_length(c.eye - SIMD3(1, 2, 13)) < 1e-4)
        #expect(simd_length(c.forward - SIMD3(0, 0, -1)) < 1e-4)
        // Distance is preserved under orbit; only the direction changes.
        c.orbit(dx: 0.7, dy: 0.3)
        #expect(abs(simd_length(c.eye - c.target) - 10) < 1e-3)
    }

    @Test("zoom is multiplicative, so it feels the same at every scale")
    func zoom() {
        var c = Camera(distance: 100)
        c.zoom(factor: 0.5)
        #expect(abs(c.distance - 50) < 1e-4)
        c.zoom(factor: 0.5)
        #expect(abs(c.distance - 25) < 1e-4)
        // It cannot reach or pass zero.
        for _ in 0..<200 { c.zoom(factor: 0.5) }
        #expect(c.distance > 0)
    }

    @Test("framing fits the bounding sphere and sets useful clip planes")
    func framing() {
        var c = Camera()
        c.frame(centre: SIMD3(5, 0, 0), radius: 20)
        #expect(c.target == SIMD3(5, 0, 0))
        // The whole sphere is between the planes.
        let nearest = c.distance - 20
        let farthest = c.distance + 20
        #expect(c.nearPlane < nearest)
        #expect(c.farPlane > farthest)
        // And the planes are tight enough not to waste the depth buffer: a
        // near plane of 0.1 against a 500 Å scene makes surfaces z-fight.
        #expect(c.farPlane / c.nearPlane < 1000)
    }

    @Test("the bounding sphere includes each atom's own radius")
    func boundingSphere() {
        let pts = [SIMD4<Float>(0, 0, 0, 2), SIMD4<Float>(10, 0, 0, 3)]
        let (centre, radius) = Camera.boundingSphere(pts)
        // Extent runs from -2 to 13, so the centre is 5.5 and the radius 7.5.
        #expect(abs(centre.x - 5.5) < 1e-4)
        #expect(radius >= 7.5 - 1e-4)
        // An outermost atom is enclosed, not clipped.
        #expect(simd_length(SIMD3(10, 0, 0) - centre) + 3 <= radius + 1e-4)
        #expect(Camera.boundingSphere([]).radius > 0)
    }

    /// A Swift/Metal struct mismatch does not fail to compile — it draws
    /// garbage, or silently reads the wrong field. This test exists to catch a
    /// field being added on one side only, and it has already done so once:
    /// adding `instancing` for task 2.5 broke it immediately.
    @Test("the uniform struct matches what the shaders declare")
    func uniformLayout() throws {
        // viewProjection, view, projection (3 × float4x4 = 192)
        // + eye, viewport, depthParams, instancing, material, lighting,
        // seam (7 × float4 = 112).
        let matrices = 3 * 64, vectors = 7 * 16
        #expect(MemoryLayout<CameraUniforms>.size == matrices + vectors)
        #expect(MemoryLayout<CameraUniforms>.size == 304)
        #expect(MemoryLayout<CameraUniforms>.stride % 16 == 0)

        // EVERY FIELD, IN EVERY SOURCE — not just the newest one.
        //
        // This checked only `instancing`, the field whose addition broke it
        // in task 2.5. So when I added `material` for §6's materials, the
        // test passed while `RibbonShaders` declared a struct one float4
        // short: the ribbon read a truncated struct, and it was harmless
        // ONLY because the new field sits last. A field added anywhere else
        // would have shifted every matrix after it and drawn garbage.
        //
        // Checking the whole field list is barely more code and does not
        // need updating per field — which is the point, since the version
        // that needed updating was the version that silently stopped
        // guarding.
        // READ FROM THE SWIFT STRUCT, not typed out.
        //
        // The list was hand-maintained, so adding `lighting` meant editing
        // it — and the version before that, which checked only
        // `instancing`, had silently stopped guarding. Deriving it from
        // `Camera.swift`'s own `public var` declarations makes the Swift
        // struct the single source: a field added there is checked in all
        // three Metal copies without anybody remembering to add it here.
        let cameraSource = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPRender/Camera.swift"),
            encoding: .utf8)
        var fields: [String] = []
        var inUniforms = false
        for line in cameraSource.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("public struct CameraUniforms") { inUniforms = true }
            else if inUniforms, t.hasPrefix("public init") { break }
            else if inUniforms, t.hasPrefix("public var "),
                    let name = t.dropFirst("public var ".count)
                        .split(separator: ":").first {
                fields.append(String(name))
            }
        }
        #expect(fields.count == 7 + 3,
                "parsed \(fields.count) fields from CameraUniforms: \(fields)")
        // **THE ORDER, NOT THE PRESENCE.** The check this replaces asked
        // `source.contains(name)` for each field, which two things defeat.
        // `view` is a substring of `viewProjection`, so the view matrix —
        // whose absence misaligns every field after it — was satisfied by
        // a copy that never declared it. And a field named only in a
        // COMMENT passed: this very file's copies discuss `material` and
        // `seam` in prose above the struct.
        //
        // The layout is positional, so the test has to be too.
        func metalFields(_ source: String, of name: String) -> [String] {
            var out: [String] = []
            var inside = false
            for line in source.split(separator: "\n") {
                var t = line.trimmingCharacters(in: .whitespaces)
                if let c = t.range(of: "//") { t = String(t[..<c.lowerBound]) }
                t = t.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("struct \(name)") { inside = true; continue }
                guard inside else { continue }
                if t.hasPrefix("}") { break }
                guard t.hasSuffix(";"),
                      let field = t.dropLast().split(separator: " ").last
                else { continue }
                out.append(String(field))
            }
            return out
        }
        for (name, source) in [("ImpostorShaders", ImpostorShaders.source),
                               ("CylinderShaders", CylinderShaders.source),
                               ("RibbonShaders", RibbonShaders.source)] {
            let got = metalFields(source, of: "CameraUniforms")
            #expect(got == fields,
                    "\(name)'s copy of CameraUniforms is \(got), and the Swift struct is \(fields). The layout is positional: a field missing, renamed or out of order reinterprets every matrix after it, and the geometry still draws.")
        }
    }
}

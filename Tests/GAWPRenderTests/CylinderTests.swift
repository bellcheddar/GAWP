import Testing
import Foundation
import Metal
import simd
import GAWPData
@testable import GAWPRender

private func cf(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

@Suite("Cylinder impostors")
struct CylinderTests {

    /// A cylinder seen side-on must render as a rectangle of exactly the right
    /// width: 2r in world units, projected. A tessellated cylinder is a polygon
    /// and measures narrower than its true radius by cos(π/sides).
    @Test("a cylinder's silhouette has exactly the right width")
    func width() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 0)
        let bonds = try BondGeometry(device: r.device, bondCount: 1)

        let radius: Float = 0.5, halfLength: Float = 6
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        // Horizontal, centred, perpendicular to the view direction.
        e[0] = -halfLength; e[1] = 0; e[2] = 0; e[3] = radius
        e[4] =  halfLength; e[5] = 0; e[6] = 0; e[7] = 0
        bonds.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 2)
            .update(repeating: 20, count: 2)

        var cam = Camera(target: .zero, distance: 40, isOrthographic: true)
        cam.frame(centre: .zero, radius: halfLength, padding: 0.1)
        let size = 256
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: size, height: size)
        #expect(f.atomPixelCount > 100, "nothing drawn")

        let halfExtent = cam.distance * tan(cam.fieldOfView * .pi / 360)
        let pxPerUnit = Float(size / 2) / halfExtent

        // Measure the width at the middle column: it must be 2r.
        let column = size / 2
        let covered = (0..<size).filter { f.isCovered(x: column, y: $0) }
        #expect(!covered.isEmpty)
        let measured = Float(covered.count)
        let expected = 2 * radius * pxPerUnit
        #expect(abs(measured - expected) < 2.5,
                "width \(measured) px vs expected \(expected)")

        // And the length: 2 * halfLength along the axis.
        let row = size / 2
        let spanned = (0..<size).filter { f.isCovered(x: $0, y: row) }
        let lengthPx = Float(spanned.count)
        #expect(abs(lengthPx - 2 * halfLength * pxPerUnit) < 3,
                "length \(lengthPx) px")
    }

    /// Open-ended, because a sphere of the same radius sits at every atom and
    /// covers the joint. A cap would be invisible geometry.
    @Test("the cylinder is open: nothing is drawn past its endpoints")
    func openEnded() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 0)
        let bonds = try BondGeometry(device: r.device, bondCount: 1)
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        e[0] = -3; e[1] = 0; e[2] = 0; e[3] = 0.5
        e[4] =  3; e[5] = 0; e[6] = 0; e[7] = 0
        bonds.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 2)
            .update(repeating: 20, count: 2)

        var cam = Camera(target: .zero, distance: 40, isOrthographic: true)
        // Frame wider than the cylinder so there is empty space beyond its ends.
        cam.frame(centre: .zero, radius: 8, padding: 0.1)
        let size = 256
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: size, height: size)

        let halfExtent = cam.distance * tan(cam.fieldOfView * .pi / 360)
        let pxPerUnit = Float(size / 2) / halfExtent
        let endPx = Int(3 * pxPerUnit) + size / 2
        // Just beyond the end, along the axis, nothing is drawn.
        #expect(!f.isCovered(x: min(endPx + 4, size - 1), y: size / 2))
        // Just inside it, something is.
        #expect(f.isCovered(x: endPx - 4, y: size / 2))
    }

    /// A bond coloured by only one of its atoms is the PyMOL default and it
    /// misreads: a C–N bond in a carbon-coloured selection looks as though it
    /// belongs entirely to the carbon.
    @Test("each half of a bond takes its own atom's colour")
    func splitColour() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 0)
        let bonds = try BondGeometry(device: r.device, bondCount: 1)
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        e[0] = -5; e[1] = 0; e[2] = 0; e[3] = 0.6
        e[4] =  5; e[5] = 0; e[6] = 0; e[7] = 0
        let c = bonds.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 2)
        c[0] = 1; c[1] = 40            // two very different palette entries

        var cam = Camera(target: .zero, distance: 40, isOrthographic: true)
        cam.frame(centre: .zero, radius: 5.5, padding: 0.1)
        let size = 256
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: size, height: size)
        let left = f.rgb(x: size / 4, y: size / 2)
        let right = f.rgb(x: 3 * size / 4, y: size / 2)
        #expect(f.isCovered(x: size / 4, y: size / 2))
        #expect(f.isCovered(x: 3 * size / 4, y: size / 2))
        #expect(left != right, "both halves are \(left)")
    }

    /// Bonds and atoms share one render pass and one depth buffer, so a stick
    /// genuinely intersects the sphere it joins instead of being composited
    /// over it.
    @Test("atoms and bonds intersect through a shared depth buffer")
    func sharedDepth() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 1)
        let p = atoms.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        // A big sphere at the origin.
        p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 2.0
        atoms.write(colourIndices: [5])
        atoms.write(visible: [true])

        let bonds = try BondGeometry(device: r.device, bondCount: 1)
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        // A thin bond running through the sphere, BEHIND its near surface.
        e[0] = -8; e[1] = 0; e[2] = -1.0; e[3] = 0.3
        e[4] =  8; e[5] = 0; e[6] = -1.0; e[7] = 0
        bonds.colourIndex.contents().bindMemory(to: UInt8.self, capacity: 2)
            .update(repeating: 40, count: 2)

        var cam = Camera(target: .zero, distance: 50, isOrthographic: true)
        cam.frame(centre: .zero, radius: 8.5, padding: 0.1)
        let size = 256
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: size, height: size)

        // At the centre the sphere is in front, so the pixel belongs to the atom.
        #expect(f.atom(x: size / 2, y: size / 2) == 0,
                "the bond punched through the sphere")
        // Out along the axis, past the sphere, the bond is visible — and its
        // fragments carry no atom id.
        let halfExtent = cam.distance * tan(cam.fieldOfView * .pi / 360)
        let pxPerUnit = Float(size / 2) / halfExtent
        let outside = size / 2 + Int(4.0 * pxPerUnit)
        #expect(f.isCovered(x: outside, y: size / 2))
        // **A BOND PIXEL IS GEOMETRY BUT NOT A PICKABLE ATOM**, which is
        // unchanged. What changed on 2026-12-03 is what it carries: it
        // wrote one sentinel, which `Marking` reads exactly as it reads
        // background — so a selected residue's halo stopped at its
        // endcaps. It now carries its own atom, flagged.
        #expect(f.atom(x: outside, y: size / 2) == nil,
                "a click on a stick picked an atom")
        let id = f.id(x: outside, y: size / 2)
        #expect(id & ImpostorRenderer.Frame.bondFlag != 0,
                "a bond pixel is not flagged as bond geometry")
        // This bond's endpoints were poked in directly, without
        // `BondGeometry.write`, so its atom indices were never filled.
        // That must read as "belongs to no atom" and NOT as atom -1,
        // which is a subscript waiting to happen — see `Frame.marking`.
        // `BondMarkingTests` covers the half-by-half case on real data.
        #expect(ImpostorRenderer.Frame.marking(id) == nil,
                "an unwritten bond reported atom \(String(describing: ImpostorRenderer.Frame.marking(id)))")
    }

    @Test("a real structure's bonds render")
    func realStructure() throws {
        let r = try ImpostorRenderer()
        let s = try cf("1ubq.cif")
        let table = s.inferBonds()
        #expect(table.count > 500)

        let atoms = try GPUGeometry(device: r.device, atomCount: s.atomCount)
        atoms.write(structure: s, radiusScale: 0.28)       // ball and stick
        atoms.write(colourIndices: [UInt8](repeating: 8, count: s.atomCount))
        atoms.write(visible: [Bool](repeating: true, count: s.atomCount))

        let bonds = try BondGeometry(device: r.device, bondCount: table.count)
        bonds.write(structure: s, bonds: table, radius: 0.12,
                    colourIndices: [UInt8](repeating: 8, count: s.atomCount))

        let cloud = (0..<s.atomCount).map {
            SIMD4(s.atoms.x[$0], s.atoms.y[$0], s.atoms.z[$0], Float(1.7))
        }
        let sphere = Camera.boundingSphere(cloud)
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: sphere.centre, radius: sphere.radius)

        let bondsOnly = try r.render(geometry: try GPUGeometry(
            device: r.device, atomCount: 0), bonds: bonds, camera: cam,
            width: 400, height: 400)
        #expect(bondsOnly.atomPixelCount > 2000, "bonds drew \(bondsOnly.atomPixelCount) px")

        let both = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                                width: 400, height: 400)
        #expect(both.atomPixelCount >= bondsOnly.atomPixelCount)
    }

    @Test("bond geometry footprint is small and zero-copy")
    func footprint() throws {
        let b = try BondGeometry(bondCount: 1000)
        // Two float4, two colour bytes, and two atom indices.
        //
        // **THE 8 BYTES ARE THE HALO.** Marc, 2026-12-03: the selection
        // outline must run along bonds. A bond half has to say which atom
        // it belongs to for that, and 32 bits per half is the smallest
        // thing that can say it for a structure with more than 65k atoms.
        // 34 → 42 bytes per bond, and `projectedBytes` below still holds
        // two million bonds inside the same budget.
        #expect(abs(b.bytesPerBond - 42.0) < 0.01,
                "\(b.bytesPerBond) bytes per bond")
        #expect(b.endpoints.storageMode == .shared)
        #expect(b.colourIndex.storageMode == .shared)
        #expect(b.atomIndex.storageMode == .shared,
                "the atom index is copied rather than shared")
        #expect(BondGeometry.projectedBytes(bonds: 2_000_000) < 70 * 1_048_576)
    }

    @Test("a degenerate bond draws nothing rather than dividing by zero")
    func degenerate() throws {
        let r = try ImpostorRenderer()
        let atoms = try GPUGeometry(device: r.device, atomCount: 0)
        let bonds = try BondGeometry(device: r.device, bondCount: 1)
        let e = bonds.endpoints.contents().bindMemory(to: Float.self, capacity: 8)
        // Both endpoints coincident: zero length.
        e[0] = 0; e[1] = 0; e[2] = 0; e[3] = 0.5
        e[4] = 0; e[5] = 0; e[6] = 0; e[7] = 0
        var cam = Camera(target: .zero, distance: 20, isOrthographic: true)
        cam.frame(centre: .zero, radius: 2, padding: 0.1)
        let f = try r.render(geometry: atoms, bonds: bonds, camera: cam,
                             width: 64, height: 64)
        #expect(f.atomPixelCount == 0)
    }
}

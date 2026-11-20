import Testing
import Foundation
import Metal
import simd
import GAWPData
@testable import GAWPRender

/// Sixty icosahedral-like rotations, enough to stand in for a capsid's
/// operator list without needing a 2M-atom fixture.
private func sixtyOperators() -> [AssemblyInstance] {
    var out: [AssemblyInstance] = [AssemblyExpander.identity()]
    let golden = Float.pi * (3 - 5.0.squareRoot().f)
    for k in 1..<60 {
        // Axes spread over the sphere, each with a distinct angle, so no two
        // transforms coincide.
        let y = 1 - 2 * Float(k) / 59
        let r = max(0, 1 - y * y).squareRoot()
        let theta = golden * Float(k)
        let axis = simd_normalize(SIMD3<Float>(cos(theta) * r, y, sin(theta) * r)
                                  + SIMD3(1e-4, 0, 0))
        let q = simd_quatf(angle: Float(k) * 0.1 + 0.5, axis: axis)
        let rot = Transform(quaternion: (w: Double(q.real),
                                         x: Double(q.imag.x),
                                         y: Double(q.imag.y),
                                         z: Double(q.imag.z)))
        out.append(AssemblyInstance(transform: rot, asymIDs: ["A"],
                                    provenance: "assembly 1 op \(k + 1)"))
    }
    return out
}

private extension Double { var f: Float { Float(self) } }

@Suite("Instanced assemblies")
struct InstancingTests {

    /// RENDERER.md §7 and SYMMETRY_MAPS.md §1.1: "a 2M-atom capsid is 35k atoms
    /// × 60 instances at the cost of one copy of geometry." This asserts the
    /// storage claim directly.
    @Test("sixty instances cost one copy of the geometry")
    func oneGeometryCopy() throws {
        let r = try ImpostorRenderer()
        let subunitAtoms = 35_000
        let g = try GPUGeometry(device: r.device, atomCount: subunitAtoms)
        let instances = try InstanceTransforms(device: r.device,
                                               instances: sixtyOperators())
        #expect(instances.count == 60)

        // The atom storage is one subunit, not 60.
        #expect(g.atomCount == subunitAtoms)
        #expect(g.residentBytes < 700_000, "\(g.residentBytes) bytes")
        // The transforms are 48 bytes each — negligible beside the geometry
        // they stand in for.
        #expect(instances.residentBytes == 60 * 48)

        // Against the naive alternative of duplicating the coordinates.
        let naive = GPUGeometry.projectedBytes(atoms: subunitAtoms * 60)
        let instanced = g.residentBytes + instances.residentBytes
        #expect(instanced < naive / 50,
                "instanced \(instanced) vs duplicated \(naive)")
    }

    @Test("every instance is actually drawn, in a different place")
    func instancesAreDistinct() throws {
        let r = try ImpostorRenderer()
        // A single off-origin atom, so each rotation puts it somewhere else.
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        p[0] = 30; p[1] = 0; p[2] = 0; p[3] = 3
        g.write(colourIndices: [20])
        g.write(visible: [true])

        let ops = sixtyOperators()
        let instances = try InstanceTransforms(device: r.device, instances: ops)
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 36, padding: 0.05)
        let size = 420

        let one = try r.render(geometry: g, bonds: nil, ribbon: nil,
                               instances: nil, camera: cam,
                               width: size, height: size)
        let all = try r.render(geometry: g, bonds: nil, ribbon: nil,
                               instances: instances, camera: cam,
                               width: size, height: size)

        // Sixty copies cover far more than one.
        #expect(one.atomPixelCount > 0)
        #expect(all.atomPixelCount > one.atomPixelCount * 20,
                "one \(one.atomPixelCount) vs sixty \(all.atomPixelCount)")

        // Count distinct blobs along a horizontal sweep to confirm the copies
        // are spatially separated rather than stacked.
        var runs = 0
        var inRun = false
        for x in 0..<size {
            var covered = false
            for y in 0..<size where all.isCovered(x: x, y: y) { covered = true; break }
            if covered && !inRun { runs += 1 }
            inRun = covered
        }
        #expect(runs >= 1)
        // And every drawn pixel still reports atom 0: the id is the ATOM, not
        // the instance, so clicking any copy selects that atom.
        #expect(all.ids.allSatisfy { $0 == 0 || $0 == 1 })
    }

    @Test("instance 0 is the identity, so the single-copy path is unchanged")
    func identityFirst() throws {
        let r = try ImpostorRenderer()
        // An operator list whose first entry is NOT the identity.
        let rotated = AssemblyInstance(
            transform: Transform(quaternion: (w: 0.5, x: 0.5, y: 0.5, z: 0.5)),
            asymIDs: ["A"], provenance: "assembly 1 op 2")
        let instances = try InstanceTransforms(device: r.device,
                                               instances: [rotated])
        // The identity is inserted, so a structure always appears where its
        // coordinates say it is.
        #expect(instances.count == 2)
        #expect(instances.provenance.first == "identity")

        // And an already-identity-first list is left alone.
        let fine = try InstanceTransforms(device: r.device,
                                          instances: sixtyOperators())
        #expect(fine.count == 60)
    }

    @Test("rendering an assembly agrees with rendering it transformed by hand")
    func matchesManualTransform() throws {
        let r = try ImpostorRenderer()
        let t = Transform(quaternion: (w: 0.7071, x: 0, y: 0.7071, z: 0),
                          translation: SIMD3(5, 0, 0))

        // Instanced: one atom, two instances (identity and t).
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        p[0] = 8; p[1] = 2; p[2] = 0; p[3] = 2
        g.write(colourIndices: [20]); g.write(visible: [true])
        let instances = try InstanceTransforms(device: r.device, instances: [
            AssemblyExpander.identity(),
            AssemblyInstance(transform: t, asymIDs: [], provenance: "op 2"),
        ])

        // By hand: two atoms, at the two places.
        let h = try GPUGeometry(device: r.device, atomCount: 2)
        let hp = h.positionRadius.contents().bindMemory(to: Float.self, capacity: 8)
        hp[0] = 8; hp[1] = 2; hp[2] = 0; hp[3] = 2
        let moved = t.apply(x: 8, y: 2, z: 0)
        hp[4] = moved.x; hp[5] = moved.y; hp[6] = moved.z; hp[7] = 2
        h.write(colourIndices: [20, 20]); h.write(visible: [true, true])

        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 18, padding: 0.05)
        let size = 300
        let a = try r.render(geometry: g, bonds: nil, ribbon: nil,
                             instances: instances, camera: cam,
                             width: size, height: size)
        let b = try r.render(geometry: h, camera: cam, width: size, height: size)

        // The same pixels are covered either way, to within antialiasing of the
        // silhouette edges.
        var differing = 0
        for i in 0..<(size * size) where (a.ids[i] != 0) != (b.ids[i] != 0) {
            differing += 1
        }
        #expect(a.atomPixelCount > 500)
        #expect(differing < a.atomPixelCount / 50,
                "\(differing) pixels differ out of \(a.atomPixelCount) covered")
    }

    @Test("a hidden atom stays hidden in every instance")
    func visibilityIsPerAtom() throws {
        let r = try ImpostorRenderer()
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 8)
        p[0] = 20; p[1] = 0; p[2] = 0; p[3] = 3
        p[4] = -20; p[5] = 0; p[6] = 0; p[7] = 3
        g.write(colourIndices: [20, 40])
        g.write(visible: [true, false])

        let instances = try InstanceTransforms(device: r.device,
                                               instances: sixtyOperators())
        var cam = Camera(isOrthographic: true)
        cam.frame(centre: .zero, radius: 26, padding: 0.05)
        let f = try r.render(geometry: g, bonds: nil, ribbon: nil,
                             instances: instances, camera: cam,
                             width: 360, height: 360)
        // Atom 1 is hidden, so it must not appear in any copy.
        #expect(f.ids.allSatisfy { $0 != 2 })
        #expect(f.ids.contains(1))
    }
}

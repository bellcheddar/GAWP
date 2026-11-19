import Testing
import Foundation
import GAWPData
import Metal
import simd
@testable import GAWPRender

@Suite("Biological assemblies reach the renderer")
struct AssemblyRenderTests {

    /// **`GRAMMAR.md` §14: "Default view on load is biological assembly 1."**
    ///
    /// `AssemblyExpander.instances` has been able to produce the transforms
    /// since Phase 1 and **nothing called it**, so every structure opened as
    /// its asymmetric unit. Every committed fixture is a monomer whose
    /// assembly is the identity, which is exactly why nobody noticed: for
    /// these files the two are the same picture.
    ///
    /// A structure that declares a dimer must open as a dimer. Showing one
    /// chain of a two-chain biological unit is a **claim about the molecule**,
    /// not a display preference, and it is the claim most likely to be wrong.
    @Test("the scene builds instance transforms when the file declares them")
    func sceneBuildsInstances() throws {
        let src = try AssemblyRenderTests.code(
            "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("AssemblyExpander.instances(of: structure)"),
                "the scene never reads the file's assembly")
        #expect(src.contains("InstanceTransforms(device: device"),
                "assembly transforms never reach the GPU")
        // Only when there is something beyond the identity: building a
        // one-copy instance buffer for every monomer would be a buffer and a
        // branch for no change in the picture.
        #expect(src.contains("list.contains(where: { !$0.isIdentity })"),
                "a monomer pays for an instance buffer it does not need")
    }

    /// Both front ends must pass them, or a figure drawn in the app differs
    /// from the file the CLI writes — which this project has already paid for
    /// once with surface colour.
    @Test("both front ends hand instances to the renderer")
    func frontEndsPassInstances() throws {
        let app = try AssemblyRenderTests.code("Sources/GAWPApp/GAWPApp.swift")
        let cli = try AssemblyRenderTests.code(
            "Sources/gawp-cli/ExecuteScript.swift")
        #expect(app.contains("instances: engine.instances"),
                "the app draws the asymmetric unit")
        #expect(cli.contains("instances: state.instances"),
                "the CLI exports the asymmetric unit")
    }

    /// The transforms themselves, against arithmetic rather than a picture: a
    /// two-fold about z maps (x, y, z) to (−x, −y, z).
    @Test("an instance buffer carries the operations it was given")
    func transformsAreCarried() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var twoFold = Transform.identity
        // Row-major 3x3: a two-fold about z maps (x, y, z) to (-x, -y, z).
        twoFold.rotation = [-1, 0, 0, 0, -1, 0, 0, 0, 1]
        let instances = [
            AssemblyExpander.identity(),
            AssemblyInstance(transform: twoFold, asymIDs: ["A"],
                             provenance: "2-fold about z"),
        ]
        let buffer = try InstanceTransforms(device: device,
                                            instances: instances)
        #expect(buffer.count == 2, "\(buffer.count) instances")
        #expect(buffer.provenance.contains("2-fold about z"),
                "the operation lost its provenance: \(buffer.provenance)")

        // Row-major 3x4, twelve floats per instance.
        let rows = buffer.buffer.contents()
            .bindMemory(to: Float.self, capacity: buffer.count * 12)
        // The identity is first, always — inserted if the file's list does
        // not start with it, so the original coordinates are never dropped.
        #expect(rows[0] == 1 && rows[5] == 1 && rows[10] == 1,
                "the first instance is not the identity")
        // And the second is the two-fold.
        #expect(rows[12] == -1, "\(rows[12])")
        #expect(rows[17] == -1, "\(rows[17])")
    }

    /// The identity is always present, so a file whose assembly list omits it
    /// cannot make the deposited coordinates disappear.
    @Test("the identity is never dropped")
    func identityAlwaysPresent() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        var shifted = Transform.identity
        shifted.translation = SIMD3(10, 0, 0)
        let only = [AssemblyInstance(transform: shifted, asymIDs: ["A"],
                                     provenance: "translation")]
        let buffer = try InstanceTransforms(device: device, instances: only)
        #expect(buffer.count == 2,
                "the identity was dropped: \(buffer.count) instances")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

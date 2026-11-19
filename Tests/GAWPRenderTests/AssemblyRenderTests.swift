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

@Suite("Every pass honours the assembly")
struct AssemblyInstancingTests {

    /// **The impostor pass was instanced and the ribbon was not.**
    ///
    /// Haemoglobin's tetramer rendered as the αβ dimer: the assembly was
    /// detected, the transforms reached the GPU, and the cartoon ignored
    /// them. A figure showing half a molecule is the worst kind of wrong,
    /// because nothing about it looks broken — it is a perfectly good picture
    /// of the wrong thing.
    @Test("the ribbon and the bonds are instanced too")
    func allPassesInstanced() throws {
        let renderer = try AssemblyInstancingTests.code(
            "Sources/GAWPRender/ImpostorRenderer.swift")
        // Ribbon: drawIndexedPrimitives must carry an instanceCount.
        #expect(renderer.contains("indexBufferOffset: 0,\n"
                                  + "                                      "
                                  + "instanceCount: instanceCount)"),
                "the cartoon draws one copy of an assembly")
        // Bonds: bondCount × copies, not bondCount alone.
        #expect(renderer.contains("instanceCount: bonds.bondCount * instanceCount"),
                "sticks draw one copy of an assembly")

        let mesh = try AssemblyInstancingTests.code(
            "Sources/GAWPRender/RibbonMesh.swift")
        #expect(mesh.contains("[[instance_id]]"),
                "the ribbon shader cannot tell its copies apart")
    }

    /// **The normal takes the ROTATION only.** Including the translation
    /// would send every normal off towards the operator's origin, and the
    /// copy would shade as though lit from somewhere else entirely — which
    /// reads as a lighting bug and is a transform bug.
    @Test("instanced normals are rotated, not translated")
    func normalsRotateOnly() throws {
        let mesh = try AssemblyInstancingTests.code(
            "Sources/GAWPRender/RibbonMesh.swift")
        // The position picks up the translation terms (3, 7, 11); the normal
        // must not.
        let normalBlock = mesh.components(separatedBy: "float3 tn = float3(")
        #expect(normalBlock.count == 2, "the normal transform is missing")
        let body = normalBlock[1].prefix(400)
        #expect(!body.contains("instances[base + 3]"),
                "the normal picks up a translation")
        #expect(!body.contains("instances[base + 7]"))
        #expect(!body.contains("instances[base + 11]"))
    }

    /// A structure with no assembly must take the SAME path, so the common
    /// case is not a separate branch that can rot. The identity is supplied
    /// as a uniform instead.
    @Test("a monomer takes the instanced path with the identity")
    func monomerUsesIdentity() throws {
        let renderer = try AssemblyInstancingTests.code(
            "Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(renderer.contains("var identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]"),
                "a structure with no assembly has no transform to use")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

@Suite("Haemoglobin, a real multimeric assembly")
struct HaemoglobinAssemblyTests {

    /// **No committed fixture was multimeric**, so assemblies could only be
    /// tested synthetically and the gap that hid them could not be caught.
    /// 1HHO's assembly 1 generates the α₂β₂ tetramer from the αβ dimer by a
    /// two-fold — the smallest real file that exercises a non-identity
    /// operator.
    @Test("1HHO declares a two-operator assembly")
    func haemoglobinHasAnAssembly() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let structure = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1hho.cif"))
        let instances = try AssemblyExpander.instances(of: structure)
        #expect(instances.count == 2,
                "\(instances.count) instances, expected 2")
        let why = "every operator is the identity — this fixture cannot "
                + "exercise an assembly"
        #expect(instances.contains { !$0.isIdentity }, "\(why)")
    }
}

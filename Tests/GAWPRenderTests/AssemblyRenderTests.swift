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
        // The app has two of these now: the viewport draws
        // `engine.instances`, and ⌘E builds its own scene with `.mesh`
        // surfaces and falls back to the engine's — see the note at that
        // call. Both must pass instances or a biological assembly exports
        // as one copy.
        #expect(app.contains("instances: engine.selfInstances ?? engine.instances"),
                "the app draws the asymmetric unit")
        #expect(app.contains("instances: forExport?.instances"),
                "the app EXPORTS the asymmetric unit")
        #expect(cli.contains("instances: state.instances"),
                "the CLI exports the asymmetric unit")
    }

    /// The transforms themselves, against arithmetic rather than a picture: a
    /// two-fold about z maps (x, y, z) to (−x, −y, z).
    @Test("an instance buffer carries the operations it was given")
    func transformsAreCarried() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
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
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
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

@Suite("Nucleic acid cartoons, and which way the camera looks")
struct NucleicCartoonTests {

    /// **Consecutive phosphorus atoms in B-DNA are about 7 Å apart**, against
    /// 3.8 Å for Cα–Cα. Judged by the peptide threshold every nucleotide step
    /// looked like a chain break, every run came out one residue long, the
    /// `count >= 3` filter dropped them all, and `as cartoon` on DNA built an
    /// empty mesh that fell back to spheres without a word.
    ///
    /// A geometric constant right for one polymer and silently wrong for
    /// another is the kind of thing only a second polymer in the fixture set
    /// can expose.
    @Test("a DNA duplex builds two backbone ribbons")
    func dnaBuildsRibbons() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let dna = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1bna.cif"))
        let geo = RibbonBuilder.build(dna)
        #expect(geo.samples.count > 100,
                "\(geo.samples.count) samples — the backbone was not traced")
        // Two strands, so two segments: one continuous ribbon would mean the
        // duplex was joined into a single chain.
        #expect(geo.segments.count == 2,
                "\(geo.segments.count) segments, expected 2 strands")
    }

    /// The thresholds must stay apart, or the fix is one edit from being
    /// undone by someone tidying two constants into one.
    @Test("the two break thresholds differ")
    func thresholdsDiffer() {
        #expect(RibbonBuilder.maximumCALeap == 5.0)
        #expect(RibbonBuilder.maximumPLeap > RibbonBuilder.maximumCALeap,
                "a nucleic backbone cannot use the peptide threshold")
    }

    /// **`frame` centres and scales and never rotates**, so the view was
    /// whatever orientation the coordinates were deposited in. For the
    /// Drew–Dickerson dodecamer that put the camera straight down the helix
    /// axis, and a B-DNA duplex rendered as two concentric circles: the
    /// geometry was right and the figure was unreadable.
    @Test("orienting changes the view, framing alone does not")
    func orientRotates() {
        // A deliberately anisotropic cloud: long in z, thin in x.
        var points: [SIMD3<Float>] = []
        for i in 0..<60 {
            let t = Float(i) * 0.5
            points.append(SIMD3(0.1 * sin(t), 2 * cos(t), t))
        }
        var plain = Camera(isOrthographic: true)
        plain.frame(centre: .zero, radius: 15)
        var oriented = plain
        oriented.orient(points)
        #expect(oriented.orientation != plain.orientation,
                "orient did not rotate the camera")
        // And the basis stays orthonormal: a drifting Jacobi sweep would
        // shear the whole scene rather than turn it.
        let m = simd_float3x3(oriented.orientation)
        for column in [m.columns.0, m.columns.1, m.columns.2] {
            #expect(abs(simd_length(column) - 1) < 1e-3,
                    "the orientation basis is not unit length")
        }
        #expect(abs(simd_dot(m.columns.0, m.columns.1)) < 1e-3,
                "the orientation basis is not orthogonal")
    }

    /// Too few points to have principal axes must leave the camera alone
    /// rather than produce a degenerate rotation.
    @Test("orienting a degenerate cloud is a no-op")
    func degenerateOrientIsSafe() {
        var camera = Camera(isOrthographic: true)
        let before = camera.orientation
        camera.orient([SIMD3(0, 0, 0), SIMD3(1, 0, 0)])
        #expect(camera.orientation == before,
                "two points produced an orientation")
    }
}



@Suite("Chain breaks")
struct ChainBreakTests {

    /// **A cartoon drawn through a disordered loop asserts connectivity that
    /// was never observed**, which is the kind of claim a figure should never
    /// make silently. The ribbon guards it two ways: a jump in sequence
    /// numbering, and — independently — a Ca-Ca distance beyond 5 A.
    ///
    /// The second matters because the first can be defeated by numbering
    /// conventions. I suspected 1ATP was being bridged, because a column scan
    /// of its `label_seq_id` showed two internal gaps in chain A. **Both
    /// measures said otherwise**: zero sequence jumps among polymer residues
    /// and a maximum consecutive Ca separation of 4.0 A, which is ordinary
    /// peptide spacing. The structure has no spatial break and the two
    /// segments are its two chains.
    ///
    /// The numbering gap was real and the chain break was not. Checking with
    /// a second, geometric measure is what stopped me from "fixing" working
    /// code.
    @Test("a continuous chain is not broken")
    func continuousChainStaysWhole() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1atp.cif"))
        var cas: [(Int, SIMD3<Float>)] = []
        for r in s.residues where r.isObserved
            && Aligner.oneLetter(r.compID) != nil {
            for a in r.atoms where s.atomName(a) == "CA" {
                cas.append((r.chainIndex,
                            SIMD3(s.atoms.x[a], s.atoms.y[a], s.atoms.z[a])))
                break
            }
        }
        var maxLeap: Float = 0
        for i in 1..<cas.count where cas[i].0 == cas[i - 1].0 {
            maxLeap = max(maxLeap, simd_distance(cas[i].1, cas[i - 1].1))
        }
        #expect(maxLeap < 5,
                "a Ca leap of \(maxLeap) A — this structure does have a break")
        let geo = RibbonBuilder.build(s)
        #expect(geo.segments.count == 2,
                "\(geo.segments.count) segments for two unbroken chains")
    }

    /// The geometric backstop exists and is independent of numbering, which
    /// is the whole reason it is there: a file can renumber its residues and
    /// cannot move its atoms.
    @Test("the Ca leap test is a numbering-independent backstop")
    func leapTestIsIndependent() throws {
        let src = try ChainBreakTests.code("Sources/GAWPRender/Ribbon.swift")
        #expect(src.contains("maximumCALeap"))
        #expect(src.contains("simd_distance(last.ca, caPos)"),
                "the break test relies on numbering alone")
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

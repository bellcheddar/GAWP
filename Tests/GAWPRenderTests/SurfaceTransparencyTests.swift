import Testing
import Foundation
import Metal
import GAWPData
import GAWPGrammar
import GAWPStyle
@testable import GAWPRender

/// **THE SURFACE THAT WAS ASKED FOR AT 50% AND CAME OUT SOLID.**
///
/// `TransparencyPass` implements weighted blended OIT and was constructed
/// in NOTHING but its own tests — the math was right, tested, and wired to
/// no renderer, so `show the protein as surface, 50% transparent` drew an
/// opaque surface and task 2.13's criterion, "50% surface over cartoon
/// correct, not approximate", was unmet by the only pass written for it.
/// Photographed in the running app on 2026-12-13: an opaque blob, with
/// "in force: the protein as surface" in the panel beside it.
///
/// Two things had to change. The surface is no longer appended to the
/// polymer style's mesh, because that mesh is the opaque pass; and the
/// atoms underneath are no longer handed back their visibility by the
/// loop that exists to keep sidechain sticks visible beside a cartoon.
@Suite("a transparent surface is drawn as one, over what it covers")
struct SurfaceTransparencyTests {
    private func structure(_ name: String) throws -> Structure {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        return try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    private func build(_ lines: [String]) throws -> SceneGPUState? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure("1crn")
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        return try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
    }

    private static let clear = ["show the protein as cartoon",
                                "show the protein as surface, 50% transparent"]
    private static let solid = ["show the protein as cartoon",
                                "show the protein as surface"]

    @Test("the surface is held out of the opaque mesh and given an alpha")
    func heldApart() throws {
        guard let st = try build(Self.clear) else { return }
        #expect(st.transparentSurface != nil,
                "a surface asked for at 50% has nowhere to be drawn from")
        #expect(st.surfaceAlpha == 0.5,
                "50% transparent is alpha 0.5, measured \(st.surfaceAlpha)")
        #expect(st.surfaceInRibbon == false,
                "the transparent surface went into the OPAQUE mesh, which is exactly what made it come out solid")
    }

    /// The control that keeps the fix honest: an OPAQUE surface still goes
    /// in the ribbon, one buffer and one draw, as it always did.
    @Test("an opaque surface still rides in the polymer mesh")
    func solidRidesAlong() throws {
        guard let st = try build(Self.solid) else { return }
        #expect(st.transparentSurface == nil,
                "an opaque surface has no business on the accumulation pass")
        #expect(st.surfaceInRibbon == true,
                "the opaque path stopped working")
    }

    /// **AND THE CARTOON IS STILL THERE TO BE SEEN THROUGH IT.** A surface
    /// with nothing under it is not a test of transparency.
    @Test("the cartoon under the surface is built")
    func cartoonSurvives() throws {
        guard let st = try build(Self.clear) else { return }
        #expect((st.ribbonGeometry?.samples.count ?? 0) > 0,
                "there is nothing to see through the surface")
    }
}

/// **THE SPHERES INSIDE THE SURFACE.**
///
/// A fix for §12.1 — `show the protein as cartoon` then `show sidechains
/// within 4.5 Å of ATP as sticks`, which drew the cartoon and none of the
/// sidechains — hands visibility back to every non-polymer style's atoms.
/// A surface is a non-polymer style, so the atoms the surface branch had
/// just hidden were handed straight back, and every surface-over-cartoon
/// figure drew the whole molecule in spheres INSIDE the surface.
///
/// It cost nothing to look at while surfaces were opaque: the spheres were
/// behind a wall. The first transparent surface that actually worked
/// showed them.
@Suite("a surface's own atoms stay hidden under it")
struct SurfacedAtomVisibilityTests {
    private func visibleAtoms(_ lines: [String]) throws -> Int? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent(); url.deleteLastPathComponent()
        url.deleteLastPathComponent()
        let s = try MMCIFReader().read(
            contentsOf: url.appendingPathComponent("fixtures/cif/1crn.cif"))
        var scene = SceneState()
        for l in lines { _ = scene.apply(try Canon.parse(l)) }
        let st = try SceneRenderer.build(
            scene: scene, structure: s, device: device, surfaces: .mesh,
            notify: { _ in })
        // **THE DRAW LIST, NOT `visiblePoints`.** The latter is built
        // from `inFigure` and deliberately keeps the atoms under a
        // surface so a click can resolve to one; measuring it here
        // measured nothing and the first version of this test failed
        // against a correct fix.
        return st.drawnAtoms
    }

    @Test("a surface over a cartoon shows no atoms")
    func noSpheresUnderTheSurface() throws {
        guard let n = try visibleAtoms([
            "show the protein as cartoon",
            "show the protein as surface, 50% transparent"]) else { return }
        #expect(n == 0,
                "\(n) atoms are drawn inside the surface that represents them")
    }

    /// **THE POSITIVE CONTROL, and the reason the loop exists.** Sticks are
    /// not a surface: their atoms must still come back, or the fix for the
    /// binding-site figure is undone by the fix for this one.
    @Test("sticks beside a cartoon are still visible")
    func sticksStillShow() throws {
        guard let n = try visibleAtoms([
            "show the protein as cartoon",
            "show residues 1 to 10 as sticks"]) else { return }
        #expect(n > 0,
                "the sidechain fix was undone: a stick style beside a cartoon drew no atoms, which is the §12.1 binding-site defect back")
    }
}

/// **AND THE GEOMETRY PATH IS ORDER-INDEPENDENT, which is the whole
/// criterion.**
///
/// The existing suite proves this for screen-filling layers, which is what
/// `accumulate(_:)` draws and the only thing it could draw. A surface is
/// triangles, so the property has to be shown for triangles: the same mesh
/// with its triangles submitted in a different order must resolve to the
/// same pixels. Sorted alpha blending fails this by construction, which is
/// why the spec's own note says sorting "cannot be made to work by trying
/// harder".
@Suite("the mesh accumulation does not care what order triangles arrive in")
struct MeshOITOrderTests {
    /// Two overlapping triangles at different depths, as one mesh.
    private func mesh(_ device: MTLDevice, reversed: Bool) throws
        -> RibbonMesh? {
        let m = try RibbonMesh(device: device)
        // x, y, z, palette slot, then four unused.
        var v: [Float] = []
        func vert(_ x: Float, _ y: Float, _ z: Float, _ slot: Float) {
            v.append(contentsOf: [x, y, z, slot, 0, 0, 1, 0])
        }
        vert(-1, -1, 0.2, 4); vert(1, -1, 0.2, 4); vert(0, 1, 0.2, 4)
        vert(-1, -1, 0.6, 9); vert(1, -1, 0.6, 9); vert(0, 1, 0.6, 9)
        let front: [UInt32] = [0, 1, 2]
        let back: [UInt32] = [3, 4, 5]
        let idx = reversed ? back + front : front + back
        guard m.upload(vertices: v, indices: idx) else { return nil }
        return m
    }

    @Test("the same triangles in either order resolve to the same pixels")
    func orderDoesNotMatter() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let pass = try? TransparencyPass(device: device) else { return }
        let w = 32, h = 32
        func resolved(reversed: Bool) throws -> [UInt8]? {
            guard let m = try mesh(device, reversed: reversed) else {
                return nil
            }
            let targets = try pass.makeTargets(width: w, height: h)
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .depth32Float, width: w, height: h,
                mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            guard let depth = device.makeTexture(descriptor: d),
                  let palette = try? PaletteTexture.make(device: device),
                  let out = device.makeTexture(descriptor: {
                      let o = MTLTextureDescriptor.texture2DDescriptor(
                          pixelFormat: .rgba8Unorm, width: w, height: h,
                          mipmapped: false)
                      o.usage = [.renderTarget, .shaderRead]
                      o.storageMode = .shared
                      return o
                  }()) else { return nil }
            // A camera looking straight down at the two triangles.
            // Only the projection matters: both lie in the x–y plane.
            var u = CameraUniforms(camera: Camera(distance: 5),
                                   width: w, height: h)
            guard try pass.accumulate(
                mesh: m, alpha: 0.5, uniforms: &u, palette: palette,
                instances: nil, instanceCount: 1, depth: depth,
                into: targets) else { return nil }
            try pass.resolve(accumulation: targets.accumulation,
                             revealage: targets.revealage, into: out)
            var px = [UInt8](repeating: 0, count: w * h * 4)
            px.withUnsafeMutableBytes {
                out.getBytes($0.baseAddress!, bytesPerRow: w * 4,
                             from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            }
            return px
        }
        guard let a = try resolved(reversed: false),
              let b = try resolved(reversed: true) else { return }
        let differing = zip(a, b).filter { $0 != $1 }.count
        #expect(differing == 0,
                "\(differing) bytes of \(a.count) changed when the SAME triangles were submitted back-to-front — the pass is order-dependent, which is the one thing it exists not to be")
        // The positive control: it drew something at all. A pass that
        // writes nothing is trivially order-independent.
        #expect(a.contains { $0 != 0 },
                "nothing was drawn, so the comparison above proves nothing")
    }
}

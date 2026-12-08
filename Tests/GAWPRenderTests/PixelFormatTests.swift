// PixelFormatTests.swift — the magenta flash, twice.
import Testing
import Foundation
import Metal
@testable import GAWPRender

@Suite("a pipeline matches the thing it renders into")
struct PixelFormatTests {

    static func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// **THE SCENE RENDERS INTO TWO DIFFERENT FORMATS.**
    ///
    /// The drawable is `bgra8Unorm`; the accumulation target is
    /// `rgba16Float`, used whenever the camera is still. Every scene
    /// pipeline was built for the drawable's format alone, which Metal's
    /// validation layer reports as:
    ///
    ///     For color attachment 0, the render pipeline's pixelFormat
    ///     (MTLPixelFormatBGRA8Unorm) does not match the framebuffer's
    ///     pixelFormat (MTLPixelFormatRGBA16Float).
    ///
    /// Without the layer that is undefined behaviour, and what it looked
    /// like was the screen flashing magenta after a rotation — because
    /// accumulation begins when the rotation stops.
    @Test("the two colour formats genuinely differ")
    func formatsDiffer() {
        #expect(ImpostorRenderer.colourFormat != AccumulationPass.format,
                "the two targets share a format, so this guard is vacuous")
        #expect(ImpostorRenderer.colourFormat == .bgra8Unorm)
        #expect(AccumulationPass.format == .rgba16Float)
    }

    /// So the scene must be encoded with pipelines chosen for the target
    /// it is actually rendering into, not for one of the two.
    @Test("the scene is encoded for the target's format")
    func encodedForTheTarget() throws {
        let src = try Self.source("Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(src.contains("private func pipelines(for format: MTLPixelFormat)"),
                "there is no way to get a pipeline for a given format")
        #expect(src.contains("format: sceneTarget.pixelFormat"),
                "the live pass does not pass its target's format")
        // And nothing in the scene path reaches for a fixed pipeline.
        guard let r = src.range(of: "private func encodeScene(") else {
            Issue.record("encodeScene is gone")
            return
        }
        let after = src[r.upperBound...]
        let end = after.range(of: "\n    private func ")?.lowerBound
            ?? after.endIndex
        let body = String(after[..<end])
        for fixed in ["setRenderPipelineState(pipeline)",
                      "setRenderPipelineState(cylinderPipeline)",
                      "setRenderPipelineState(ribbonPipeline)"] {
            #expect(!body.contains(fixed),
                    "the scene uses a fixed pipeline: \(fixed)")
        }
    }

    /// **AND A BLIT CANNOT CONVERT A FORMAT.**
    ///
    /// The accumulated frame reached the drawable through `blit.copy`,
    /// justified in a comment as "the formats differ but the dimensions
    /// match, and a blit costs no pipeline state". Metal:
    ///
    ///     [sourceTexture pixelFormat](MTLPixelFormatRGBA16Float) must
    ///     equal [destinationTexture pixelFormat](MTLPixelFormatBGRA8Unorm)
    ///
    /// It is a full-screen pass now, which is the conversion a blit cannot
    /// do.
    @Test("the accumulated frame reaches the drawable through a pass")
    func resolveIsAPass() throws {
        let src = try Self.source("Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(src.contains("accumulation.resolve(mean, onto: drawable.texture"),
                "the accumulated frame no longer goes through a render pass")
        // **THE RULE IS STRUCTURAL NOW, not a sentence about the code.**
        //
        // Two proxies for this defect have been tried and both were wrong
        // in the same way. First `blit.copy(from: mean` was forbidden
        // outright, which failed the live denoiser's legal copy of the mean
        // into a same-format scratch texture. Then the DESTINATION was
        // forbidden — `to: drawable.texture, destinationSlice` — and on
        // 2026-12-07 that failed a copy of one `bgra8Unorm` texture to
        // another, which is exactly what a blit is for. The second comment
        // had written down why the first was wrong and then made the same
        // mistake: *"a proxy that fails on a correct use teaches people to
        // edit the test"*.
        //
        // So the hazard is designed out instead of described. Every copy in
        // the file goes through `copyTexture`, which cannot carry a pair of
        // formats a blit would refuse because it checks them. What is
        // asserted is that arrangement: one copy site, and the guard above
        // it. Both are properties of the code, and a new raw blit — the
        // thing that would reintroduce the defect — is what breaks them.
        let copies = src.components(separatedBy: "blit.copy(").count - 1
        #expect(copies == 1,
                "\(copies) copy sites in ImpostorRenderer, not 1: a blit that does not go through copyTexture can be handed two formats Metal will refuse, which is how the accumulated mean once reached the drawable")
        #expect(src.contains("guard src.pixelFormat == dst.pixelFormat"),
                "copyTexture no longer refuses a pair of formats a blit cannot carry, so the one copy site is unguarded")
        let acc = try Self.source("Sources/GAWPRender/AccumulationPass.swift")
        #expect(acc.contains("resolve_fragment"),
                "the resolve shader is gone")
        #expect(acc.contains("d.colorAttachments[0].pixelFormat = target.pixelFormat"),
                "the resolve pipeline is not built for its destination")
    }
}

@Suite("the surface pass matches its target too")
struct SurfaceFormatTests {

    /// **THE SURFACE HAD BOTH FAULTS AND A THIRD OF ITS OWN.** Swept with
    /// Metal's validation layer after the live path was fixed:
    ///
    ///     For color attachment 0 … (BGRA8Unorm) does not match … (RGBA16Float)
    ///     For color attachment 1 … (MTLPixelFormatInvalid) does not match … (R32Uint)
    ///
    /// The second one matters beyond the flash: the live pass binds an ID
    /// texture to attachment 1 and the surface pipeline did not declare
    /// it, so the ID buffer's surface fragments were UNDEFINED. Picking
    /// reads that buffer, so clicking a surface could return whatever was
    /// in memory — a random atom, confidently. R2's exact failure.
    @Test("the surface declares both attachments and takes a format")
    func surfaceDeclaresBoth() throws {
        let src = try PixelFormatTests
            .source("Sources/GAWPRender/SurfaceRaymarch.swift")
        #expect(src.contains("d.colorAttachments[1].pixelFormat = ImpostorRenderer.idFormat"),
                "the surface pipeline does not declare the ID attachment")
        #expect(src.contains("uint atomID [[color(1)]];"),
                "the surface shader writes no ID, leaving it undefined")
        #expect(src.contains("func pipeline(for format: MTLPixelFormat)"),
                "the surface has one pipeline for two target formats")
        // And the live pass hands it the target's format.
        let imp = try PixelFormatTests
            .source("Sources/GAWPRender/ImpostorRenderer.swift")
        #expect(imp.contains("uniforms: surfaceUniforms,"),
                "the live surface call has changed shape")
        guard let r = imp.range(of: "surface?.encode(into: enc") else {
            Issue.record("the live surface encode is gone")
            return
        }
        let call = String(imp[r.lowerBound...].prefix(400))
        #expect(call.contains("format: sceneTarget.pixelFormat"),
                "the live surface does not use its target's format")
    }

    /// A surface fragment reports the sentinel, so clicking one selects
    /// nothing — deterministically, rather than from undefined memory.
    @Test("a surface fragment is not a selectable atom")
    func surfaceIsNotAnAtom() throws {
        let src = try PixelFormatTests
            .source("Sources/GAWPRender/SurfaceRaymarch.swift")
        #expect(src.contains("out.atomID = 0xFFFFFFFFu"),
                "the surface writes something other than the sentinel")
        // 0xFFFFFFFF is `Frame.bondSentinel`, which `pickLive` skips.
        #expect(ImpostorRenderer.Frame.bondSentinel == 0xFFFF_FFFF)
    }
}

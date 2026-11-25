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
        #expect(!src.contains("blit.copy(from: mean"),
                "the blit that cannot convert formats is back")
        let acc = try Self.source("Sources/GAWPRender/AccumulationPass.swift")
        #expect(acc.contains("resolve_fragment"),
                "the resolve shader is gone")
        #expect(acc.contains("d.colorAttachments[0].pixelFormat = target.pixelFormat"),
                "the resolve pipeline is not built for its destination")
    }
}

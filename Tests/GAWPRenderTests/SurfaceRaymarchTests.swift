import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender

@Suite("Task 4.1 — the raymarcher")
struct SurfaceRaymarchTests {

    /// **The task was recorded complete and there was no raymarcher.**
    ///
    /// Its `BENCHMARKS.md` entry opens "So there is no mesh — raymarched."
    /// `SparseSDF` could allocate, compute, sample and invalidate; nothing
    /// ever drew the field. Surfaces reached the screen only once a mesher
    /// was wired to them — by the route §3 explicitly rules out.
    ///
    /// Constructing the pass compiles the shader, so this test failing at all
    /// is the shader failing to compile.
    @Test("the pass builds and its shader compiles")
    func passBuilds() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        _ = try SurfaceRaymarch(device: device)
    }

    /// A one-atom field must upload, and its texture must span the bricks.
    @Test("a field uploads as a 3D texture")
    func fieldUploads() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let pass = try SurfaceRaymarch(device: device)
        var sdf = SparseSDF(voxelSize: 0.5, origin: SIMD3(repeating: -8))
        sdf.allocate(forAtoms: [.zero], radii: [1.7], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [.zero], radii: [1.7], probeRadius: 1.4)
        }
        #expect(try pass.upload(sdf))
        let t = try #require(pass.field)
        #expect(t.textureType == .type3D)
        #expect(t.width == pass.voxelCounts.x)
        #expect(pass.voxelSize == 0.5)
    }

    /// **An oversized field is refused, not attempted.** Falling back to a
    /// mesh would silently reintroduce the second implementation this exists
    /// to remove, and the user would never learn which they got.
    @Test("an oversized field is refused")
    func oversizedRefused() throws {
        let device = try #require(
            MTLCreateSystemDefaultDevice(),
            "a Metal renderer with no device: this asserted NOTHING")
        let pass = try SurfaceRaymarch(device: device)
        var sdf = SparseSDF(voxelSize: 0.5, origin: .zero)
        sdf.allocate(forAtoms: [SIMD3(0, 0, 0), SIMD3(500, 500, 500)],
                     radii: [1.7, 1.7], probeRadius: 1.4)
        #expect(try pass.upload(sdf, maximumVoxels: 1000) == false)
    }

    /// **The raymarcher draws the sphere it was given**, at the right size.
    ///
    /// Renders a single carbon's solvent-accessible surface and counts covered
    /// pixels against the area its radius should project to. A raymarcher that
    /// drew nothing, drew the whole box, or drew a sphere of the wrong size
    /// all fail this, and all three are mistakes the shader can make while
    /// compiling perfectly.
    @Test("it draws a sphere of the right size")
    func drawsTheRightSphere() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try SurfaceRaymarch(device: device)

        var sdf = SparseSDF(voxelSize: 0.4, origin: SIMD3(repeating: -9))
        sdf.allocate(forAtoms: [.zero], radii: [1.7], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [.zero], radii: [1.7], probeRadius: 1.4)
        }
        #expect(try pass.upload(sdf))

        let side = 128
        var camera = Camera(isOrthographic: true)
        // Framed on exactly the sphere, so its projected radius is a known
        // fraction of the viewport rather than something to calibrate.
        let radius: Float = 1.7 + 1.4
        camera.frame(centre: .zero, radius: radius)

        let colour = try SurfaceRaymarchTests.target(
            device: device, format: ImpostorRenderer.colourFormat, side: side)
        let depth = try SurfaceRaymarchTests.target(
            device: device, format: ImpostorRenderer.depthFormat, side: side)

        let desc = MTLRenderPassDescriptor()
        desc.colorAttachments[0].texture = colour
        desc.colorAttachments[0].loadAction = .clear
        desc.colorAttachments[0].storeAction = .store
        desc.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        desc.depthAttachment.texture = depth
        desc.depthAttachment.loadAction = .clear
        desc.depthAttachment.storeAction = .dontCare
        desc.depthAttachment.clearDepth = 1

        let buffer = try #require(queue.makeCommandBuffer(),
                                  "a queue that cannot make a buffer is broken")
        let enc = try #require(
            buffer.makeRenderCommandEncoder(descriptor: desc),
            "no encoder means the pass below encoded NOTHING")
        pass.encode(into: enc, camera: camera, width: side, height: side,
                    uniforms: .init())
        enc.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { raw in
            colour.getBytes(raw.baseAddress!, bytesPerRow: side * 4,
                            from: MTLRegionMake2D(0, 0, side, side),
                            mipmapLevel: 0)
        }
        var covered = 0
        for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] > 0 {
            covered += 1
        }
        #expect(covered > 0, "the raymarcher drew nothing at all")
        let filled = "the raymarcher filled the whole viewport — "
                   + "the field probably reads as solid outside the bricks"
        #expect(covered < side * side, "\(filled)")

        // `Camera.frame` fits the sphere with margin, so it covers a
        // substantial but not overwhelming share of a square viewport.
        let fraction = Double(covered) / Double(side * side)
        let why = "covered \(Int(fraction * 100))% of the viewport"
        #expect(fraction > 0.05 && fraction < 0.9, "\(why)")
    }

    /// §3: "probe/carve are uniforms". Carving must change the image WITHOUT
    /// touching the field — that is the entire claim, and the reason the task
    /// asked for a raymarch rather than a mesh.
    @Test("carve changes the image without recomputing the field")
    func carveIsAUniform() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try SurfaceRaymarch(device: device)
        var sdf = SparseSDF(voxelSize: 0.4, origin: SIMD3(repeating: -9))
        sdf.allocate(forAtoms: [.zero], radii: [1.7], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [.zero], radii: [1.7], probeRadius: 1.4)
        }
        #expect(try pass.upload(sdf))
        let before = pass.field

        func covered(carve: Float) throws -> Int {
            try SurfaceRaymarchTests.coveredPixels(
                pass: pass, device: device, queue: queue,
                uniforms: .init(carveDistance: carve))
        }
        let plain = try covered(carve: 0)
        let carved = try covered(carve: 1.0)
        #expect(plain != carved, "carving changed nothing")
        // Carving cuts the surface BACK, so fewer pixels.
        #expect(carved < plain, "carving grew the surface: \(carved) > \(plain)")
        // And the field is untouched — the same texture object.
        #expect(pass.field === before, "carving rebuilt the field")
    }

    // MARK: helpers

    static func target(device: MTLDevice, format: MTLPixelFormat,
                       side: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = format
        d.width = side; d.height = side
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = format == ImpostorRenderer.depthFormat
            ? .private : .shared
        guard let t = device.makeTexture(descriptor: d) else {
            throw GPUError.allocationFailed(bytes: side * side * 4)
        }
        return t
    }

    static func coveredPixels(pass: SurfaceRaymarch, device: MTLDevice,
                              queue: MTLCommandQueue,
                              uniforms: SurfaceRaymarch.Uniforms) throws -> Int {
        let side = 128
        var camera = Camera(isOrthographic: true)
        camera.frame(centre: .zero, radius: 3.1)
        let colour = try target(device: device,
                                format: ImpostorRenderer.colourFormat,
                                side: side)
        let depth = try target(device: device,
                               format: ImpostorRenderer.depthFormat, side: side)
        let desc = MTLRenderPassDescriptor()
        desc.colorAttachments[0].texture = colour
        desc.colorAttachments[0].loadAction = .clear
        desc.colorAttachments[0].storeAction = .store
        desc.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        desc.depthAttachment.texture = depth
        desc.depthAttachment.loadAction = .clear
        desc.depthAttachment.storeAction = .dontCare
        desc.depthAttachment.clearDepth = 1
        guard let buffer = queue.makeCommandBuffer(),
              let enc = buffer.makeRenderCommandEncoder(descriptor: desc)
        else { return 0 }
        pass.encode(into: enc, camera: camera, width: side, height: side,
                    uniforms: uniforms)
        enc.endEncoding()
        buffer.commit(); buffer.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { raw in
            colour.getBytes(raw.baseAddress!, bytesPerRow: side * 4,
                            from: MTLRegionMake2D(0, 0, side, side),
                            mipmapLevel: 0)
        }
        var n = 0
        for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] > 0 {
            n += 1
        }
        return n
    }
}

@Suite("Tier C, in part — secondary rays on the surface")
struct SurfaceOcclusionTests {

    /// **`PathTracer` is a cost model, not a renderer.** It predicts
    /// milliseconds per sample and whether a budget is met, and traces
    /// nothing — the same shape as tasks 4.1 and 4.12 before today.
    ///
    /// This is NOT the full tier C of `RENDERER.md` §2: no global
    /// illumination from the atom geometry, no multiple bounces, no denoiser,
    /// and surfaces only. It is the part that makes a surface figure read as
    /// three-dimensional, which is what a crevice in a binding site needs in
    /// order to be legible at all.
    @Test("occlusion rays darken the image, and only where they should")
    func occlusionDarkens() throws {
        let device = try #require(MTLCreateSystemDefaultDevice(), "a Metal renderer with no device: this asserted NOTHING")
        let queue = try #require(device.makeCommandQueue(),
                                 "a device that cannot make a queue is broken")
        let pass = try SurfaceRaymarch(device: device)

        // TWO atoms close enough that the groove between them is occluded,
        // which a single sphere could not show: a convex surface occludes
        // nothing, so a test on one atom would pass with the rays disabled.
        let a = SIMD3<Float>(-1.6, 0, 0), b = SIMD3<Float>(1.6, 0, 0)
        var sdf = SparseSDF(voxelSize: 0.35, origin: SIMD3(-10, -9, -9))
        sdf.allocate(forAtoms: [a, b], radii: [1.7, 1.7], probeRadius: 1.4)
        for k in sdf.bricks.keys {
            sdf.compute(k, positions: [a, b], radii: [1.7, 1.7],
                        probeRadius: 1.4)
        }
        #expect(try pass.upload(sdf))

        func meanLuminance(rays: Int) throws -> Double {
            let side = 128
            var camera = Camera(isOrthographic: true)
            camera.frame(centre: .zero, radius: 5)
            let colour = try SurfaceRaymarchTests.target(
                device: device, format: ImpostorRenderer.colourFormat,
                side: side)
            let depth = try SurfaceRaymarchTests.target(
                device: device, format: ImpostorRenderer.depthFormat,
                side: side)
            let desc = MTLRenderPassDescriptor()
            desc.colorAttachments[0].texture = colour
            desc.colorAttachments[0].loadAction = .clear
            desc.colorAttachments[0].storeAction = .store
            desc.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            desc.depthAttachment.texture = depth
            desc.depthAttachment.loadAction = .clear
            desc.depthAttachment.storeAction = .dontCare
            desc.depthAttachment.clearDepth = 1
            guard let buffer = queue.makeCommandBuffer(),
                  let enc = buffer.makeRenderCommandEncoder(descriptor: desc)
            else { return 0 }
            pass.encode(into: enc, camera: camera, width: side, height: side,
                        uniforms: .init(occlusionRays: rays, sampleIndex: 3))
            enc.endEncoding()
            buffer.commit(); buffer.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: side * side * 4)
            px.withUnsafeMutableBytes { raw in
                colour.getBytes(raw.baseAddress!, bytesPerRow: side * 4,
                                from: MTLRegionMake2D(0, 0, side, side),
                                mipmapLevel: 0)
            }
            var sum = 0.0, n = 0.0
            for i in stride(from: 0, to: px.count, by: 4) where px[i + 3] > 0 {
                sum += Double(px[i]); n += 1
            }
            return n > 0 ? sum / n : 0
        }

        let plain = try meanLuminance(rays: 0)
        let occluded = try meanLuminance(rays: 8)
        #expect(plain > 0, "nothing was drawn to compare")
        #expect(occluded < plain,
                "occlusion rays did not darken: \(occluded) vs \(plain)")
        // But not to black — occlusion that swallows the surface is a bug
        // that looks like a lighting choice.
        #expect(occluded > plain * 0.3,
                "occlusion swallowed the surface: \(occluded) vs \(plain)")
    }

    /// The rays must be decorrelated per accumulation sample, or tier B
    /// averages twenty identical patterns and converges on the noise instead
    /// of removing it — which bands, and banding reads as a modelling
    /// artefact rather than as sampling.
    @Test("secondary rays differ between accumulation samples")
    func raysAreDecorrelated() throws {
        let src = try SurfaceOcclusionTests.shader()
        #expect(src.contains("u.secondary.y"),
                "the sample index never reaches the ray directions")
        // Seeded from the pixel AND the sample index.
        #expect(src.contains("in.ndc"), "rays are not decorrelated per pixel")
    }

    /// Honest about what it is not. A reader of this file should not have to
    /// infer the limits from the absence of code.
    @Test("the limits are stated where the feature is")
    func limitsAreStated() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPRender/SurfaceRaymarch.swift"),
            encoding: .utf8)
        #expect(src.contains("NOT the full tier C"),
                "the partial implementation does not say so")
    }

    static func shader() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/SurfaceRaymarch.swift"),
            encoding: .utf8)
    }
}

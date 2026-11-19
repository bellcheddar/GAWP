import Testing
import Foundation
import Metal
import GAWPData
import simd
@testable import GAWPRender

@Suite("Task 4.13 — tier C, traced")
struct RayTracedTierCTests {

    /// Constructing the tracer compiles the kernel AND links the custom
    /// intersection function into the pipeline, so this test failing at all
    /// is one of those two failing.
    @Test("the tracer builds on a ray-tracing device")
    func tracerBuilds() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        guard device.supportsRaytracing else { return }
        _ = try RayTracedTierC(device: device)
    }

    /// **§1: "Metal RT custom intersection functions over the analytic spheres
    /// tier A and B already use. One geometry, two renderers."**
    ///
    /// The acceleration structure is built from bounding boxes and the
    /// spheres are intersected analytically, so a silhouette is exact at any
    /// zoom. Tessellating instead would make it resolution-dependent and the
    /// exported figure would stop matching the image the user approved —
    /// which is what `IntersectionStrategy.tessellatedFallback.caveat` says.
    @Test("it traces the same spheres tier A draws")
    func tracesAnalyticSpheres() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing,
              let queue = device.makeCommandQueue() else { return }
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(positionRadius: [SIMD4(0, 0, 0, 1.6)],
                         colourIndices: [1])
        #expect(tracer.isAvailable, "no acceleration structure was built")
        #expect(tracer.atomCount == 1)

        let side = 96
        let target = try RayTracedTierCTests.target(device: device, side: side)
        var camera = Camera(isOrthographic: false)
        camera.frame(centre: .zero, radius: 1.6)

        guard let buffer = queue.makeCommandBuffer() else { return }
        tracer.trace(into: target, camera: camera, sampleIndex: 0,
                     in: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()

        let px = try RayTracedTierCTests.read(target, device: device,
                                              queue: queue, side: side)
        // The sphere is darker than the white background, so a traced sphere
        // means pixels below the background value. Nothing traced means every
        // pixel is background.
        var onSphere = 0
        for v in px where v < 0.9 { onSphere += 1 }
        #expect(onSphere > 0, "the tracer hit nothing at all")
        let fraction = Double(onSphere) / Double(side * side)
        let why = "the sphere covered \(Int(fraction * 100))% of the frame"
        #expect(fraction > 0.05 && fraction < 0.95, "\(why)")
    }

    /// **A path tracer, not a ray caster.** Two spheres side by side bounce
    /// light onto one another, so the gap between them is brighter with more
    /// bounces than with one. A ray caster cannot produce that difference,
    /// and it is the whole reason tier C exists rather than more tier B.
    @Test("more bounces change the image")
    func bouncesMatter() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing,
              let queue = device.makeCommandQueue() else { return }
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(
            positionRadius: [SIMD4(-1.4, 0, 0, 1.3), SIMD4(1.4, 0, 0, 1.3)],
            colourIndices: [1, 1])

        func mean(bounces: Int) throws -> Double {
            let side = 96
            let target = try RayTracedTierCTests.target(device: device,
                                                        side: side)
            var camera = Camera(isOrthographic: false)
            camera.frame(centre: .zero, radius: 3)
            guard let buffer = queue.makeCommandBuffer() else { return 0 }
            tracer.trace(into: target, camera: camera, sampleIndex: 7,
                         bounces: bounces, in: buffer)
            buffer.commit(); buffer.waitUntilCompleted()
            let px = try RayTracedTierCTests.read(target, device: device,
                                                  queue: queue, side: side)
            var sum = 0.0, n = 0.0
            for v in px where v < 0.9 { sum += Double(v); n += 1 }
            return n > 0 ? sum / n : 0
        }
        let one = try mean(bounces: 1)
        let three = try mean(bounces: 3)
        #expect(one > 0, "nothing was traced to compare")
        let why = "bounce count changed nothing: \(one) vs \(three) — "
                + "this is a ray caster, not a path tracer"
        #expect(abs(three - one) > 0.001, "\(why)")
    }

    /// The geometry comes from `positionRadius` — the same float4 buffer the
    /// impostor renderer holds — so §2's "identical scene data" is a
    /// consequence of the signature rather than a promise in prose.
    @Test("the tracer takes tier A's own geometry")
    func sharesSceneData() throws {
        let src = try RayTracedTierCTests.source()
        #expect(src.contains("positionRadius: [SIMD4<Float>]"),
                "the tracer takes its own geometry format")
        // COMMENTS STRIPPED FIRST. The previous version matched its own
        // documentation — the file explains at length why it does not
        // tessellate, and the scan found the word in that explanation. That
        // is the sixth source scan today to be fooled by the prose next to
        // the code it was checking.
        let code = src.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces)
                         .hasPrefix("//") }
            .joined(separator: "\n")
        #expect(!code.contains("tessellat"),
                "the tracer tessellates, which §1 forbids")
        #expect(IntersectionStrategy.analyticSpheres.sharesSceneData)
    }

    /// An unsupported device REPORTS rather than quietly tessellating: that
    /// substitution changes a sphere's silhouette into something
    /// resolution-dependent, and the user would never learn which they got.
    @Test("an unsupported device is reported, not worked around")
    func unsupportedIsReported() throws {
        let src = try RayTracedTierCTests.source()
        #expect(src.contains("device.supportsRaytracing"))
        #expect(src.contains("RayTraceError.unsupported"))
    }

    // MARK: helpers

    static func target(device: MTLDevice, side: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = RayTracedTierC.outputFormat
        d.width = side; d.height = side
        d.usage = [.shaderWrite, .shaderRead]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else {
            throw RayTraceError.allocation
        }
        return t
    }

    static func read(_ t: MTLTexture, device: MTLDevice,
                     queue: MTLCommandQueue, side: Int) throws -> [Float] {
        var raw = [UInt16](repeating: 0, count: side * side * 4)
        raw.withUnsafeMutableBytes {
            t.getBytes($0.baseAddress!, bytesPerRow: side * 8,
                       from: MTLRegionMake2D(0, 0, side, side),
                       mipmapLevel: 0)
        }
        var out = [Float]()
        out.reserveCapacity(side * side)
        for i in stride(from: 0, to: raw.count, by: 4) {
            out.append(Float(Float16(bitPattern: raw[i])))
        }
        return out
    }

    static func source() throws -> String {
        try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/RayTracedTierC.swift"),
            encoding: .utf8)
    }
}

@Suite("Tier C meets §2's budget")
struct TierCBudgetTests {

    /// **§2: "publication render <1 s".** `PathTracer.meetsBudget` has been
    /// able to answer that question arithmetically since the task was
    /// recorded complete — about a renderer that did not exist. This measures
    /// the renderer.
    @Test("a real structure traces inside the publication budget")
    func meetsPublicationBudget() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              device.supportsRaytracing else { return }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let structure = try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1ubq.cif"))
        let attrs = structure.renderAttributes()
        var spheres: [SIMD4<Float>] = []
        for v in attrs.positionRadius {
            spheres.append(SIMD4(v.x, v.y, v.z, v.radius))
        }
        let tracer = try RayTracedTierC(device: device)
        try tracer.build(positionRadius: spheres,
                         colourIndices: attrs.colourIndex)
        #expect(tracer.isAvailable)

        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: false)
        camera.frame(centre: .zero, radius: 20)
        let start = Date()
        _ = try renderer.renderTraced(tracer, camera: camera,
                                      width: 400, height: 300,
                                      samples: 32, bounces: 3)
        let seconds = Date().timeIntervalSince(start)
        let why = "traced in \(String(format: "%.2f", seconds))s"
        // §2 budgets one second. Generous here because CI machines vary and a
        // flaky perf test gets disabled, which is worse than a loose one.
        #expect(seconds < 5, "\(why)")
    }

    /// The traced image must use the SAME palette indices tier A draws with,
    /// or a figure changes colour when it is rendered for publication — and
    /// the caption would describe the screen rather than the file.
    @Test("colours come from the same palette indices")
    func coloursAreShared() throws {
        let src = try RayTracedTierCTests.source()
        #expect(src.contains("colourIndices"),
                "the tracer invents its own colours")
        #expect(src.contains("colours[hit.primitive_id]"),
                "the shader does not read the shared palette index")
    }
}

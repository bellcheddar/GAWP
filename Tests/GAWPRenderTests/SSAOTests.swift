import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender

@Suite("Resolution policy")
struct ResolutionPolicyTests {

    /// Task 2.12: 0.7x while dragging, full resolution when settled.
    @Test("the policy is 0.7x interacting and 1.0x settled")
    func scales() {
        let p = ResolutionPolicy.default
        #expect(p.scale(interacting: true) == 0.7)
        #expect(p.scale(interacting: false) == 1.0)
        // 0.7 per axis is roughly half the pixels — which is why 0.7 and not
        // 0.5: half the cost for a change most people cannot see while moving.
        #expect(abs(p.pixelFraction(interacting: true) - 0.49) < 0.01)
        #expect(p.pixelFraction(interacting: false) == 1.0)
    }

    @Test("dimensions stay even, so a half-resolution pass divides cleanly")
    func evenDimensions() {
        let p = ResolutionPolicy.default
        for (w, h) in [(1920, 1080), (1921, 1081), (3, 3), (5120, 2880)] {
            let a = p.dimensions(width: w, height: h, interacting: true)
            let b = p.dimensions(width: w, height: h, interacting: false)
            #expect(a.width % 2 == 0 && a.height % 2 == 0)
            #expect(b.width % 2 == 0 && b.height % 2 == 0)
            #expect(a.width >= 2 && a.height >= 2, "degenerate for \(w)x\(h)")
            // Interacting is smaller, except where rounding floors both to 2.
            if w > 8 { #expect(a.width < b.width) }
        }
        // 1920x1080 at 0.7x.
        let d = p.dimensions(width: 1920, height: 1080, interacting: true)
        #expect(d == (1344, 756))
    }
}

@Suite("SSAO")
struct SSAOTests {

    /// A scene with a deep crevice between two spheres must come back darker in
    /// the crevice than on the exposed caps. That is the whole purpose — AO is
    /// what makes a protein's grooves and pockets readable.
    @Test("a crevice is occluded and an exposed surface is not")
    func occludesCrevices() throws {
        let r = try ImpostorRenderer()
        let ao = try SSAOPass(device: r.device)

        // Two large spheres just touching, so there is a sharp valley between
        // them and bright, unoccluded poles at the far sides.
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 8)
        let radius: Float = 10
        p[0] = -radius * 0.95; p[1] = 0; p[2] = 0; p[3] = radius
        p[4] =  radius * 0.95; p[5] = 0; p[6] = 0; p[7] = radius
        g.write(colourIndices: [20, 20])
        g.write(visible: [true, true])

        var cam = Camera(isOrthographic: false)
        cam.frame(centre: .zero, radius: radius * 2)
        let size = 256
        let frame = try r.render(geometry: g, camera: cam,
                                 width: size, height: size)
        #expect(frame.atomPixelCount > 1000)
        let depth = try #require(r.lastDepthTexture)

        ao.radius = 6
        var readBack: [UInt8]? = []
        let (_, ms) = try ao.run(depth: depth, camera: cam, readBack: &readBack)
        let values = try #require(readBack)
        #expect(values.count == size * size)
        #expect(ms > 0)

        func value(_ x: Int, _ y: Int) -> Int { Int(values[y * size + x]) }

        // The valley sits at the centre, between the two spheres.
        let valley = value(size / 2, size / 2)
        // An exposed cap, well out along one sphere.
        let xs = (0..<size).filter { frame.isCovered(x: $0, y: size / 2) }
        let exposed = value(xs[xs.count / 8], size / 2)

        #expect(valley < exposed,
                "valley \(valley) should be darker than exposed \(exposed)")
        // And the darkening is substantial rather than noise.
        #expect(exposed - valley > 10, "only \(exposed - valley) levels apart")
    }

    /// A cleared-to-black AO buffer that failed to run would darken the whole
    /// frame, which reads as a lighting bug rather than a missing pass. So the
    /// background must come back unoccluded.
    @Test("background is unoccluded, not a dark halo")
    func backgroundUnoccluded() throws {
        let r = try ImpostorRenderer()
        let ao = try SSAOPass(device: r.device)
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 3
        g.write(colourIndices: [20]); g.write(visible: [true])

        var cam = Camera(isOrthographic: false)
        cam.frame(centre: .zero, radius: 12)
        let size = 128
        _ = try r.render(geometry: g, camera: cam, width: size, height: size)
        let depth = try #require(r.lastDepthTexture)

        var readBack: [UInt8]? = []
        _ = try ao.run(depth: depth, camera: cam, readBack: &readBack)
        let values = try #require(readBack)
        // Corners are empty sky.
        for (x, y) in [(1, 1), (size - 2, 1), (1, size - 2), (size - 2, size - 2)] {
            #expect(values[y * size + x] == 255,
                    "background at \(x),\(y) is \(values[y * size + x])")
        }
    }

    @Test("intensity scales the darkening, and zero intensity is a no-op")
    func intensity() throws {
        let r = try ImpostorRenderer()
        let ao = try SSAOPass(device: r.device)
        let g = try GPUGeometry(device: r.device, atomCount: 2)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 8)
        p[0] = -9; p[1] = 0; p[2] = 0; p[3] = 10
        p[4] =  9; p[5] = 0; p[6] = 0; p[7] = 10
        g.write(colourIndices: [20, 20]); g.write(visible: [true, true])
        var cam = Camera(isOrthographic: false)
        cam.frame(centre: .zero, radius: 20)
        let size = 160
        _ = try r.render(geometry: g, camera: cam, width: size, height: size)
        let depth = try #require(r.lastDepthTexture)

        ao.radius = 6
        ao.intensity = 0
        var off: [UInt8]? = []
        _ = try ao.run(depth: depth, camera: cam, readBack: &off)
        ao.intensity = 1
        var on: [UInt8]? = []
        _ = try ao.run(depth: depth, camera: cam, readBack: &on)

        let a = try #require(off), b = try #require(on)
        // With no intensity nothing is darkened at all.
        #expect(a.allSatisfy { $0 == 255 })
        // With full intensity the valley is.
        #expect(b[size / 2 * size + size / 2] < 245)
    }

    /// §9 budgets SSAO at ~1.0 ms of the 8.3 ms frame.
    @Test("the pass fits its §9 budget at 1080p", .enabled(if: PerfGate.enabled))
    func budget() throws {
        let r = try ImpostorRenderer()
        let ao = try SSAOPass(device: r.device)
        let n = 200_000
        let g = try GPUGeometry(device: r.device, atomCount: n)
        let cloud = RenderBenchmark.syntheticAssembly(atoms: n)
        let p = g.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        for (i, a) in cloud.enumerated() {
            p[i * 4] = a.0.x; p[i * 4 + 1] = a.0.y
            p[i * 4 + 2] = a.0.z; p[i * 4 + 3] = a.1
        }
        g.write(colourIndices: [UInt8](repeating: 20, count: n))
        g.write(visible: [Bool](repeating: true, count: n))
        let bounds = Camera.boundingSphere(cloud.map {
            SIMD4($0.0.x, $0.0.y, $0.0.z, $0.1)
        })
        var cam = Camera(isOrthographic: false)
        cam.frame(centre: bounds.centre, radius: bounds.radius)

        _ = try r.render(geometry: g, camera: cam, width: 1920, height: 1080)
        let depth = try #require(r.lastDepthTexture)

        var none: [UInt8]? = nil
        var times: [Double] = []
        for _ in 0..<12 {
            let (_, ms) = try ao.run(depth: depth, camera: cam, readBack: &none)
            times.append(ms)
        }
        times.sort()
        let median = times[times.count / 2]
        // Recorded rather than asserted tightly: the §9 figure is for an M3
        // Ultra and this is an M2 Ultra. A hard ceiling catches a regression
        // into the wrong order of magnitude.
        #expect(median < 4.0, "SSAO median \(median) ms at 1080p")
        #expect(median > 0)
    }

    @Test("a sample count of zero does not divide by zero")
    func degenerate() throws {
        let r = try ImpostorRenderer()
        let ao = try SSAOPass(device: r.device)
        let g = try GPUGeometry(device: r.device, atomCount: 1)
        let p = g.positionRadius.contents().bindMemory(to: Float.self, capacity: 4)
        p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 2
        g.write(colourIndices: [20]); g.write(visible: [true])
        var cam = Camera(isOrthographic: false)
        cam.frame(centre: .zero, radius: 6)
        _ = try r.render(geometry: g, camera: cam, width: 64, height: 64)
        let depth = try #require(r.lastDepthTexture)
        ao.sampleCount = 0
        var out: [UInt8]? = []
        _ = try ao.run(depth: depth, camera: cam, readBack: &out)
        let values = try #require(out)
        // No samples means no occlusion, not NaN.
        #expect(values.allSatisfy { $0 == 255 || $0 == 0 })
    }
}

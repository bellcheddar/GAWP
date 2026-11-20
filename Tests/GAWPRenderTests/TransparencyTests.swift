import Testing
import Foundation
import Metal
import simd
@testable import GAWPRender

@Suite("Order-independent transparency")
struct TransparencyTests {

    private func makeTarget(_ device: MTLDevice, _ size: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = ImpostorRenderer.colourFormat
        d.width = size; d.height = size
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        return try #require(device.makeTexture(descriptor: d))
    }

    private func readPixel(_ t: MTLTexture, _ size: Int)
        -> (b: UInt8, g: UInt8, r: UInt8, a: UInt8) {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        bytes.withUnsafeMutableBytes {
            t.getBytes($0.baseAddress!, bytesPerRow: size * 4,
                       from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        let i = (size / 2 * size + size / 2) * 4
        return (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3])
    }

    /// The acceptance criterion's substance. Sorted alpha blending gives a
    /// different answer for every permutation; order-independent blending must
    /// give exactly one answer. This is the test that distinguishes them.
    @Test("the same layers in any order resolve to identical pixels")
    func orderIndependent() throws {
        let t = try TransparencyPass()
        let size = 64
        let layers = [
            TransparencyPass.Layer(colour: SIMD3(1, 0, 0), alpha: 0.5,
                                   viewDepth: -10),
            TransparencyPass.Layer(colour: SIMD3(0, 1, 0), alpha: 0.5,
                                   viewDepth: -20),
            TransparencyPass.Layer(colour: SIMD3(0, 0, 1), alpha: 0.5,
                                   viewDepth: -30),
        ]
        // Every permutation of three layers.
        var results: [(UInt8, UInt8, UInt8, UInt8)] = []
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2],
                      [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            let targets = try t.makeTargets(width: size, height: size)
            let out = try makeTarget(t.device, size)
            try t.accumulate(order.map { layers[$0] }, into: targets)
            _ = try t.resolve(accumulation: targets.accumulation,
                              revealage: targets.revealage, into: out)
            let p = readPixel(out, size)
            results.append((p.b, p.g, p.r, p.a))
        }
        // All six permutations agree, to within the 8-bit output's own rounding.
        for r in results.dropFirst() {
            #expect(abs(Int(r.0) - Int(results[0].0)) <= 1,
                    "blue differs: \(results.map { $0.0 })")
            #expect(abs(Int(r.1) - Int(results[0].1)) <= 1,
                    "green differs: \(results.map { $0.1 })")
            #expect(abs(Int(r.2) - Int(results[0].2)) <= 1,
                    "red differs: \(results.map { $0.2 })")
        }
        // And the result is an actual blend, not a single layer or black.
        let p = results[0]
        #expect(Int(p.0) + Int(p.1) + Int(p.2) > 30, "the layers did not blend")
    }

    /// Revealage counts how much background still shows, so it starts at ONE
    /// and is multiplied down. Starting it at zero makes every pixel opaque
    /// black, which is the single easiest way to get this method wrong.
    @Test("revealage clears to one, so an empty frame shows the background")
    func revealageClear() throws {
        #expect(TransparencyPass.revealageClear.red == 1)
        #expect(TransparencyPass.accumulationClear.red == 0)

        let t = try TransparencyPass()
        let size = 32
        let targets = try t.makeTargets(width: size, height: size)
        let out = try makeTarget(t.device, size)

        // Paint the opaque target a known colour, then resolve with NO
        // transparent layers. The opaque colour must survive untouched.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = out
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.25, 0.5, 0.75, 1)
        let q = try #require(t.device.makeCommandQueue())
        let cmd = try #require(q.makeCommandBuffer())
        let enc = try #require(cmd.makeRenderCommandEncoder(descriptor: pass))
        enc.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()

        try t.accumulate([], into: targets)
        _ = try t.resolve(accumulation: targets.accumulation,
                          revealage: targets.revealage, into: out)
        let p = readPixel(out, size)
        // BGRA: blue 0.75, green 0.5, red 0.25.
        #expect(abs(Int(p.b) - 191) <= 2, "blue \(p.b)")
        #expect(abs(Int(p.g) - 128) <= 2, "green \(p.g)")
        #expect(abs(Int(p.r) - 64) <= 2, "red \(p.r)")
    }

    /// A 50% layer over an opaque background must land halfway between them,
    /// which is the criterion's "50% surface over cartoon correct".
    @Test("a 50% layer over an opaque colour lands between the two")
    func fiftyPercentOverOpaque() throws {
        let t = try TransparencyPass()
        let size = 32
        let out = try makeTarget(t.device, size)
        // Opaque black underneath.
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = out
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        let q = try #require(t.device.makeCommandQueue())
        let cmd = try #require(q.makeCommandBuffer())
        let enc = try #require(cmd.makeRenderCommandEncoder(descriptor: pass))
        enc.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()

        let targets = try t.makeTargets(width: size, height: size)
        try t.accumulate([TransparencyPass.Layer(colour: SIMD3(1, 1, 1),
                                                  alpha: 0.5, viewDepth: -10)],
                         into: targets)
        _ = try t.resolve(accumulation: targets.accumulation,
                          revealage: targets.revealage, into: out)
        let p = readPixel(out, size)
        // Half of white over black is mid-grey, within 8-bit rounding —
        // which is ±1, not the ±12 this asserted. MEASURED: the blend comes
        // out exactly 128/128/128, so the tolerance was twelve times looser
        // than its own stated reason and would have passed a blend anywhere
        // from 117 to 139.
        //
        // ±2 rather than exact equality because this is a Metal render and a
        // half-ULP difference on another GPU could move the rounding by one.
        #expect(abs(Int(p.r) - 128) <= 2, "red \(p.r)")
        #expect(abs(Int(p.g) - 128) <= 2, "green \(p.g)")
        #expect(abs(Int(p.b) - 128) <= 2, "blue \(p.b)")
    }

    @Test("more opaque layers reveal less of the background")
    func alphaMonotonic() throws {
        let t = try TransparencyPass()
        let size = 32
        var greys: [Int] = []
        for alpha in [Float(0.1), 0.3, 0.6, 0.9] {
            let out = try makeTarget(t.device, size)
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = out
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
            let q = try #require(t.device.makeCommandQueue())
            let cmd = try #require(q.makeCommandBuffer())
            let enc = try #require(cmd.makeRenderCommandEncoder(descriptor: pass))
            enc.endEncoding(); cmd.commit(); cmd.waitUntilCompleted()

            let targets = try t.makeTargets(width: size, height: size)
            try t.accumulate([TransparencyPass.Layer(colour: SIMD3(1, 1, 1),
                                                      alpha: alpha,
                                                      viewDepth: -10)],
                             into: targets)
            _ = try t.resolve(accumulation: targets.accumulation,
                              revealage: targets.revealage, into: out)
            greys.append(Int(readPixel(out, size).r))
        }
        // A more opaque white layer over black gets brighter, monotonically.
        for i in 1..<greys.count {
            #expect(greys[i] > greys[i - 1], "not monotonic: \(greys)")
        }
    }

    /// Depth weighting is what makes nearer layers dominate WITHOUT needing
    /// them to be drawn first. That is the property that replaces sorting.
    @Test("a nearer layer is weighted more heavily than a far one")
    func depthWeighting() throws {
        let near = TransparencyPass.weight(alpha: 0.5, viewDepth: -5)
        let mid = TransparencyPass.weight(alpha: 0.5, viewDepth: -100)
        let far = TransparencyPass.weight(alpha: 0.5, viewDepth: -400)
        #expect(near > mid)
        #expect(mid > far)
        #expect(far > 0, "a far layer must still contribute something")
        // Alpha also raises the weight, so a more opaque layer dominates.
        #expect(TransparencyPass.weight(alpha: 0.9, viewDepth: -50)
                > TransparencyPass.weight(alpha: 0.1, viewDepth: -50))
        // And it never returns zero, which would divide by zero in the resolve.
        #expect(TransparencyPass.weight(alpha: 0, viewDepth: 0) > 0)
    }

    /// The nearer of two layers should visibly dominate the blend, which is
    /// the practical consequence of depth weighting.
    @Test("a near layer dominates a far one regardless of draw order")
    func nearDominates() throws {
        let t = try TransparencyPass()
        let size = 48
        func blend(_ order: [TransparencyPass.Layer]) throws -> (UInt8, UInt8, UInt8) {
            let targets = try t.makeTargets(width: size, height: size)
            let out = try makeTarget(t.device, size)
            try t.accumulate(order, into: targets)
            _ = try t.resolve(accumulation: targets.accumulation,
                              revealage: targets.revealage, into: out)
            let p = readPixel(out, size)
            return (p.r, p.g, p.b)
        }
        // Red near, blue far.
        let nearRed = TransparencyPass.Layer(colour: SIMD3(1, 0, 0), alpha: 0.5,
                                             viewDepth: -5)
        let farBlue = TransparencyPass.Layer(colour: SIMD3(0, 0, 1), alpha: 0.5,
                                             viewDepth: -300)
        let a = try blend([nearRed, farBlue])
        let b = try blend([farBlue, nearRed])
        // Same answer either way…
        #expect(abs(Int(a.0) - Int(b.0)) <= 1)
        #expect(abs(Int(a.2) - Int(b.2)) <= 1)
        // …and red wins, because it is nearer.
        #expect(a.0 > a.2, "near red \(a.0) should beat far blue \(a.2)")
    }

    /// §9 budgets the whole transparent-surface term at ~2.5 ms. The resolve
    /// is the fixed cost of the method, independent of how many layers landed.
    @Test("the resolve pass is cheap at 1080p", .enabled(if: PerfGate.enabled))
    func resolveCost() throws {
        let t = try TransparencyPass()
        let targets = try t.makeTargets(width: 1920, height: 1080)
        let out = try makeTarget(t.device, 1920)
        try t.accumulate((0..<8).map {
            TransparencyPass.Layer(colour: SIMD3(1, 1, 1), alpha: 0.3,
                                   viewDepth: -10 - Float($0) * 5)
        }, into: targets)
        var times: [Double] = []
        for _ in 0..<10 {
            times.append(try t.resolve(accumulation: targets.accumulation,
                                       revealage: targets.revealage, into: out))
        }
        times.sort()
        #expect(times[times.count / 2] < 2.0,
                "resolve median \(times[times.count / 2]) ms")
    }
}

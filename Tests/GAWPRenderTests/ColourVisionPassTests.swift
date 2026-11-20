import Testing
import Foundation
import Metal
@testable import GAWPRender
@testable import GAWPStyle

/// THE LIVE PASS AGREES WITH THE CLI CHECK.
///
/// `STYLE.md` §9's toggle and `gawp-cli --simulate` must show the same thing.
/// If they disagreed, an author would tune their colours against the viewport
/// and have the submission check tell them something else — and neither would
/// be obviously wrong, which is the worst way for a tool to fail.
///
/// Both read `ColourVision.projection`, so the constants cannot drift. This
/// asserts the whole pipeline agrees, not just the matrix: the shader does its
/// own sRGB conversion and its own matrix multiply, and either could be wrong
/// while the shared constants are right.
@Suite("The viewport simulation matches the file one")
struct ColourVisionPassTests {

    /// Runs the shader over a one-pixel texture and reads the result back.
    static func throughShader(_ kind: ColourVision,
                              _ rgb: (Float, Float, Float)) -> (Float, Float, Float)? {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let pass = try? ColourVisionPass(device: device) else {
            return nil
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = [.shaderRead, .shaderWrite]
        guard let tex = device.makeTexture(descriptor: d),
              let cmd = queue.makeCommandBuffer() else { return nil }
        var px: [UInt8] = [UInt8(rgb.0 * 255), UInt8(rgb.1 * 255),
                           UInt8(rgb.2 * 255), 255]
        tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                    withBytes: &px, bytesPerRow: 4)
        pass.apply(kind, to: tex, in: cmd)
        cmd.commit()
        cmd.waitUntilCompleted()
        var out = [UInt8](repeating: 0, count: 4)
        tex.getBytes(&out, bytesPerRow: 4,
                     from: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0)
        return (Float(out[0]) / 255, Float(out[1]) / 255, Float(out[2]) / 255)
    }

    /// A SATURATED GREEN, through both paths, must land in the same place.
    ///
    /// Green is the test colour because it is what deuteranopia acts on most;
    /// a transform that did nothing would pass a grey test and fail here.
    @Test("the shader and the CPU transform agree")
    func shaderMatchesCPU() throws {
        let green: (Float, Float, Float) = (0.15, 0.70, 0.25)
        for kind in ColourVision.allCases {
            guard let gpu = Self.throughShader(kind, green) else {
                // No Metal device in this environment — a skip, said out
                // loud rather than a silent pass.
                Issue.record("no Metal device; the pass could not be checked")
                return
            }
            let cpu = kind.simulate(r: green.0, g: green.1, b: green.2)
            // 8-bit storage, so a count or two of difference is quantisation
            // and not disagreement.
            let tol: Float = 3.0 / 255
            #expect(abs(gpu.0 - cpu.r) < tol,
                    "\(kind) red: shader \(gpu.0) vs CPU \(cpu.r)")
            #expect(abs(gpu.1 - cpu.g) < tol,
                    "\(kind) green: shader \(gpu.1) vs CPU \(cpu.g)")
            #expect(abs(gpu.2 - cpu.b) < tol,
                    "\(kind) blue: shader \(gpu.2) vs CPU \(cpu.b)")
        }
    }

    /// And the pass does something: green must not come back unchanged.
    ///
    /// A shader that wrote its input back would satisfy the agreement test
    /// only if the CPU transform were also a no-op, which it is not — but
    /// stating it separately means a future change that broke both at once
    /// still fails here.
    @Test("the pass actually changes a red-green colour")
    func passIsNotIdentity() throws {
        let green: (Float, Float, Float) = (0.15, 0.70, 0.25)
        guard let gpu = Self.throughShader(.deuteranopia, green) else {
            Issue.record("no Metal device; the pass could not be checked")
            return
        }
        let moved = abs(gpu.0 - green.0) + abs(gpu.1 - green.1)
            + abs(gpu.2 - green.2)
        #expect(moved > 0.05,
                "deuteranopia left a saturated green unchanged (\(moved))")
    }
}

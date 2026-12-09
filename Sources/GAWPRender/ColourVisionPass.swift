import Foundation
import Metal
import simd
import GAWPStyle

/// THE LIVE COLOUR-BLINDNESS CHECK. `STYLE.md` §9's toggle.
///
/// > *"a `simulate deuteranopia` toggle (and protanopia/tritanopia) — **one
/// > shader pass**, and it would be used constantly once it exists."*
///
/// The CLI's `--simulate` catches a bad figure before submission. This is the
/// half that catches it while you are still making it, which is when it is
/// cheap to fix: an author who sees their red/green figure collapse as they
/// build it chooses different colours, where one who finds out at submission
/// has to redo the figure.
///
/// A VIEW, NOT A FIGURE. The simulation never touches an export and writes no
/// script line, for the same reason orbiting the camera writes none: it does
/// not change what the figure contains, only how this viewer is looking at
/// it. §1 governs state changes to the figure, and a lens over the viewport
/// is not one — but an exported file that had been quietly simulated would
/// be, which is why the pass exists only on the drawable path.
/// INTERNAL. The renderer applies this itself; nothing outside `GAWPRender`
/// needs to name it, and `every public type is reachable from outside its
/// module` is right to object to one that does not. The app chooses *whether*
/// to simulate by passing a `ColourVision` to `draw`; it does not need the
/// pass that implements it.
final class ColourVisionPass {
    private let pipeline: MTLComputePipelineState

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "simulate_cvd") else {
            throw RenderError.shaderCompilation("simulate_cvd missing")
        }
        pipeline = try device.makeComputePipelineState(function: fn)
    }

    /// Rewrites `target` in place as the chosen dichromat sees it.
    func apply(_ kind: ColourVision, to target: MTLTexture,
                      in buffer: MTLCommandBuffer) {
        guard let enc = (PassTimer.current.map { buffer.makeComputeCommandEncoder(descriptor: $0.computePass("colour vision")) } ?? buffer.makeComputeCommandEncoder()) else { return }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(target, index: 0)
        // The projection that collapses the missing cone, as three rows. The
        // matrix comes from `ColourVision` rather than being restated here:
        // two copies of Viénot–Brettel–Mollon's constants would drift, and
        // the viewport and the exported check would then disagree about what
        // a deuteranope sees — which is the one thing this tool must not do.
        var m = kind.projection
        enc.setBytes(&m, length: MemoryLayout<simd_float3x3>.stride, index: 0)
        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        enc.endEncoding()
    }

    /// One pass: sRGB → linear → LMS → collapse → back.
    ///
    /// THE TRANSFORM IS LINEAR-LIGHT. Applying it to gamma-encoded values is
    /// the common mistake and produces colours too dark and too saturated —
    /// plausible enough to ship, wrong enough to mislead the author about how
    /// bad their figure actually is.
    static let shader = #"""
    #include <metal_stdlib>
    using namespace metal;

    constant float3x3 rgbToLMS = float3x3(
        float3(0.31399022, 0.15537241, 0.01775239),
        float3(0.63951294, 0.75789446, 0.10944209),
        float3(0.04649755, 0.08670142, 0.87256922));
    constant float3x3 lmsToRGB = float3x3(
        float3(5.47221206, -1.12524190, 0.02980165),
        float3(-4.64196010, 2.29317094, -0.19318073),
        float3(0.16963708, -0.16789520, 1.16364789));

    inline float toLinear(float c) {
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
    }
    inline float toSRGB(float c) {
        float v = clamp(c, 0.0, 1.0);
        return v <= 0.0031308 ? v * 12.92
                              : 1.055 * pow(v, 1.0 / 2.4) - 0.055;
    }

    kernel void simulate_cvd(texture2d<float, access::read_write> tex
                                 [[texture(0)]],
                             constant float3x3 &projection [[buffer(0)]],
                             uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= tex.get_width() || gid.y >= tex.get_height()) { return; }
        float4 c = tex.read(gid);
        float3 lin = float3(toLinear(c.r), toLinear(c.g), toLinear(c.b));
        float3 lms = rgbToLMS * lin;
        float3 seen = lmsToRGB * (projection * lms);
        tex.write(float4(toSRGB(seen.r), toSRGB(seen.g), toSRGB(seen.b), c.a),
                  gid);
    }
    """#
}

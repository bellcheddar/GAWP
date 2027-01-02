// The impostor pipeline, and an offscreen path for testing it.
//
// Rendering to a texture rather than to a window is not a compromise here: the
// properties task 2.2 has to prove — a circular silhouette at any zoom, true
// per-fragment depth, no tessellation artifacts — are all properties of the
// pixels, so reading the pixels back is the test. It also means the renderer is
// exercised in CI with no display attached.

import Foundation
import Metal
import QuartzCore
import simd
import GAWPData
import GAWPStyle

/// Instance transforms for an assembly, as 3 float4 rows each.
///
/// Instance 0 is forced to the identity so the single-copy case reads no
/// transform in the shader — which is every structure that is not a capsid or
/// a crystallographic expansion.
public final class InstanceTransforms {
    public let count: Int
    public let buffer: MTLBuffer
    public private(set) var provenance: [String]
    /// **THE TRANSFORMS THEMSELVES**, kept rather than only uploaded.
    ///
    /// The buffer is for the GPU and cannot be read back usefully, so a
    /// caller that needs to know WHERE the copies are — the camera, which
    /// has to frame them — had nothing to ask. Framing on the asymmetric
    /// unit alone is why the first crystal-packing figure ran off all four
    /// edges, and why a biological dimer framed one monomer.
    public private(set) var transforms: [Transform]

    public var residentBytes: Int { count * 48 }

    public init(device: MTLDevice, instances: [AssemblyInstance]) throws {
        // Always at least the identity.
        var list = instances.isEmpty ? [AssemblyExpander.identity()] : instances
        if let first = list.first, !first.isIdentity {
            list.insert(AssemblyExpander.identity(), at: 0)
        }
        count = list.count
        provenance = list.map(\.provenance)
        transforms = list.map(\.transform)
        var rows = [Float]()
        rows.reserveCapacity(count * 12)
        for i in list {
            rows.append(contentsOf: i.transform.matrix12)
        }
        guard let b = device.makeBuffer(bytes: rows, length: rows.count * 4,
                                        options: .storageModeShared) else {
            throw GPUError.allocationFailed(bytes: rows.count * 4)
        }
        buffer = b
    }
}

public final class ImpostorRenderer {
    /// Receives each presented frame's GPU duration in seconds.
    ///
    /// A global rather than an instance property because the measurement is a
    /// property of the PROCESS — the app builds its renderer deep inside a
    /// SwiftUI view and a harness has no handle on it. Nil in normal use, so
    /// no completion handler is attached and no cost is paid.
    /// **THE TIME, AND WHAT IT BOUGHT.**
    ///
    /// The second number is how many samples the frame carried, so a
    /// reader of this can work out what ONE sample costs. `traceBatch`
    /// chooses the batch from exactly that, and a sink that reported only
    /// the frame's total would be feeding the decision its own output.
    nonisolated(unsafe) public static var gpuTimeSink:
        (@Sendable (Double, Int) -> Void)?

    /// **EVERY PASS OF THE FRAME, AND WHAT IS LEFT OVER.**
    ///
    /// Non-nil turns `PassTimer` on for the traced path: each pass carries
    /// two GPU timestamps and this is handed the spans once the frame has
    /// completed, with the frame's whole GPU time beside them. The
    /// difference between the two is the part no pass claimed — blits,
    /// which this hardware cannot time, plus any encoder that forgot to
    /// attach — and reporting it is what keeps a static `PassTimer.current`
    /// honest.
    ///
    /// Why it exists at all: a frame's cost was knowable only as a total,
    /// so attribution meant deleting a pass and running again. On 6VXX that
    /// named the pick-id raster as the press hitch and then named the
    /// denoiser as the same 17 ms, because the frame carries three costs
    /// and removing any one drops it to the next-worst frame. The release
    /// hitch survived three such experiments. An instrument was the only
    /// honest next step.
    nonisolated(unsafe) public static var passTimingSink:
        (@Sendable ([PassTimer.Span], Double) -> Void)?

    /// **CPU TIME ON THE CALLING ACTOR, which is the one thing a GPU
    /// instrument cannot see.**
    ///
    /// Six explanations of 6VXX's 82 ms release interval have now failed,
    /// and the main actor is measurably blocked for 78 ms across it while
    /// the gesture's own work costs 0.3 ms. Whatever holds it is inside
    /// this renderer, called from the draw, and is not a pass: the passes
    /// are timed and inside their budgets.
    ///
    /// Nil in normal use. Labelled rather than numbered because the
    /// candidates — allocating a full-resolution target when the drag's
    /// 0.7× ends, building the denoiser's guides, waiting on a drawable —
    /// are different defects with the same symptom.
    nonisolated(unsafe) public static var cpuTimeSink:
        (@Sendable (String, Double) -> Void)?

    /// Time a piece of CPU work on whatever actor called it.
    @inline(__always)
    static func cpuTimed<T>(_ label: String, _ body: () throws -> T) rethrows -> T {
        guard let sink = cpuTimeSink else { return try body() }
        let t0 = CACurrentMediaTime()
        defer { sink(label, (CACurrentMediaTime() - t0) * 1000) }
        return try body()
    }

    public let device: MTLDevice
    /// Made on the first frame that asks for per-pass timing and reused;
    /// see `passTimingSink`. Nil when nothing asked, and nil on hardware
    /// without timestamp counters.
    private var passTimer: PassTimer?
    /// Reused across frames; see `tracedTarget`.
    private var liveTracedTarget: MTLTexture?
    /// The denoiser's guides and scratch, reused like `liveTracedTarget`.
    ///
    /// A moving camera cannot accumulate: averaging across views smears one
    /// figure into another, so every frame of a drag or a spin is a ONE
    /// sample path trace, which is salt-and-pepper noise. That is what
    /// "trace while rotating" looks like without this.
    ///
    /// `Denoiser` is edge-aware à-trous guided by the first hit's normal and
    /// albedo, both noise-free by construction. Its own note says MPSSVGF
    /// would want motion vectors and a history, and that "the spatial half
    /// is the whole of what applies" — which is as true of a moving frame as
    /// a still one, because the filter never looks at another frame.
    private var liveTemporal: TemporalReuse?
    private var liveMoving: MovingFrame?
    private var liveSeed = 0
    /// **ONE ESTIMATE FROM THE FIRST FRAME OF A DRAG TO THE CONVERGED
    /// PICTURE, rather than two with a hand-over between them.** See
    /// `tracedLiveFrame`. `false` is the settle as it was: the moving
    /// composite for sixteen samples, a crossfade to the accumulator's
    /// mean, and that mean filtered whole at each doubling. Kept, as
    /// `split` and `temporal` are, because the test of one is the
    /// difference from the other.
    var unifiedSettle = true
    /// **AN EDGE PIXEL IS SHOWN AS WHAT THE EDGE COVERS OF IT.** See
    /// `RayTracedTierC.coverage`. `false` is the dragged frame 1.75
    /// showed: one ray through each pixel's centre and the stairs blended
    /// by `MovingFrame` alone. Kept because the test of one is the
    /// difference from the other.
    var coverageAA = true
    /// **A DRAGGED FRAME'S HISTORY IS LOOKED UP ALONG THE PIXEL'S OWN
    /// RAY.** See `TemporalReuse.blend(alongRay:)`. `false` is the lookup
    /// every build to 1.76 made, which finds the world point on the line
    /// from the eye: right for a perspective camera and wrong for an
    /// orthographic one, which is the camera the app has. Kept because
    /// the test of one is the difference from the other.
    var rayReprojection = true
    /// **A COLOUR BOUNDARY IS ONE LINE IN BOTH TIERS, AND A PIXEL SOFT.**
    /// See `ColourBoundary`. `false` is every build to 1.76: the tracer's
    /// largest-weight sawtooth and the rasteriser's nearest colour, hard.
    /// Handed to the tracer on every frame this renderer asks it for.
    /// Kept because the test of one is the difference from the other.
    var boundaryAA = true
    /// **HALF THE WIDTH OF THE COLOUR BLEND ACROSS A SURFACE SEAM, IN Å.**
    ///
    /// Zero everywhere but the surface layer, because the channel it turns
    /// on — `normal.w` — is the cartoon's pick ID. Set around the one draw
    /// that wants it, which is the idiom `boundaryAA` beside it already
    /// uses. See `CameraUniforms.seam`.
    public var seamBand: Float = 0

    /// **HOW WIDE THE MAP'S LINES ARE, IN PIXELS OF THIS FRAME.** 1 is
    /// a line primitive as Metal draws it, and what every figure before
    /// 2027-01-01 had. Set by whoever knows what a point is on the page
    /// being drawn: `show atoms with mesh width 0.5` is in points.
    public var lineWidthPixels: Float = 1
    /// What `coverage` wrote for the guides now in `liveAlbedo`, or nil
    /// when those guides are not the ones it was traced from.
    private var liveCoverage: RayTracedTierC.Coverage?
    private var liveCoverageCodes: MTLTexture?
    /// The two halves the last live frame was put together from, and the
    /// bounced half after the filter: what `SmoothTracingTests` takes a
    /// frame apart with. References to textures the frame already made.
    private(set) var liveParts: (direct: MTLTexture, history: MTLTexture,
                                 smooth: MTLTexture, guide: MTLTexture)?
    /// Whether `liveNormal` and `liveAlbedo` hold the guides of a sample
    /// traced through the centre of every pixel, which is what a still
    /// view keeps. See `RayTracedTierC.trace(keepGuides:)`.
    private var liveGuidesCentred = false
    /// `Denoiser.live`'s own textures: two for the shadow's share to take
    /// turns in, and the direct light with the smoothed share multiplied
    /// back into it.
    private var liveShadowScratch: MTLTexture?
    private var liveShadowSecond: MTLTexture?
    private var liveShownDirect: MTLTexture?

    private func liveShadowTextures(width: Int, height: Int) throws
        -> (scratch: MTLTexture, second: MTLTexture, shown: MTLTexture) {
        if let a = liveShadowScratch, let b = liveShadowSecond,
           let c = liveShownDirect, a.width == width, a.height == height {
            return (a, b, c)
        }
        let a = try texture(.r16Float, width, height,
                            usage: [.shaderWrite, .shaderRead])
        let b = try texture(.r16Float, width, height,
                            usage: [.shaderWrite, .shaderRead])
        let c = try texture(RayTracedTierC.outputFormat, width, height,
                            usage: [.shaderWrite, .shaderRead])
        liveShadowScratch = a; liveShadowSecond = b; liveShownDirect = c
        return (a, b, c)
    }
    /// What the history was lit with. A change of lighting or of ground
    /// with the camera still is a different picture of the same view, and
    /// a history that outlives it is the old one showing through.
    private var liveLook: (Lighting, SIMD3<Float>, Int)?
    /// Which pixel of each 2x2 block traces its second bounce, while the
    /// view moves. Turns once a frame; -1 is passed at rest, which traces
    /// every one. See the kernel in `RayTracedTierC`.
    private var indirectPhase: Int32 = 0
    private var liveDirect: MTLTexture?
    private var liveNormal: MTLTexture?
    private var liveAlbedo: MTLTexture?
    private var liveScratch: MTLTexture?
    /// The denoiser ping-pongs between the texture it is GIVEN and its
    /// scratch, so it needs a copy of the mean to chew on. Filtering the
    /// accumulator's own texture in place destroys the running mean, and the
    /// next frame then accumulates onto its own filtered output: a feedback
    /// loop that renders as saturated red, green and blue blocks on black.
    /// Measured by looking at the figure, which had vanished.
    private var liveFiltered: MTLTexture?
    private var liveDenoiser: Denoiser?
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let cylinderPipeline: MTLRenderPipelineState
    private let ribbonPipeline: MTLRenderPipelineState
    /// The map's wireframe. Unlit, and drawn with `.line`;
    /// see `mesh_vertex` for why it is not the ribbon's.
    private let meshPipeline: MTLRenderPipelineState

    /// **THE SAME PIPELINES, BUILT FOR THE OTHER COLOUR FORMAT.**
    ///
    /// Marc: "screen still flashes magenta after rotation". The scene
    /// renders into the DRAWABLE (`bgra8Unorm`) when there is no
    /// accumulation, and into an `rgba16Float` target when there is — and
    /// every pipeline above was built for `bgra8Unorm` only. Metal's
    /// validation layer says it exactly:
    ///
    ///     For color attachment 0, the render pipeline's pixelFormat
    ///     (MTLPixelFormatBGRA8Unorm) does not match the framebuffer's
    ///     pixelFormat (MTLPixelFormatRGBA16Float).
    ///
    /// Without the validation layer that is not an error, it is undefined
    /// behaviour, and what it looked like was a magenta flash. It appeared
    /// AFTER a rotation because accumulation starts when the camera stops
    /// — which is why fixing the pick race last time did not fix this.
    ///
    /// Built on first use and kept, because a pipeline is expensive to
    /// make and there are only ever two formats.
    private var hdrPipelines: (impostor: MTLRenderPipelineState,
                               cylinder: MTLRenderPipelineState,
                               ribbon: MTLRenderPipelineState,
                               mesh: MTLRenderPipelineState)?
    /// The descriptors, kept so the second set can be built from them.
    private let pipelineDescriptors: [MTLRenderPipelineDescriptor]
    private let depthState: MTLDepthStencilState
    private let palette: MTLTexture

    /// The ramp currently written into the palette's scale block, so
    /// an unchanged figure does not rewrite 64 texels every frame.
    private var scaleWritten: Ramp?

    /// **PUT THIS FIGURE'S RAMP IN THE PALETTE.**
    ///
    /// `ColourScheme` emits indices into a 64-slot block that holds
    /// whichever ramp the figure uses, which is what replaced nine
    /// `nearestPaletteIndex` approximations — 1UBQ by B-factor drew
    /// 6 distinct colours over 602 atoms, one of them a magenta
    /// viridis does not contain. Those indices mean nothing until
    /// the block holds the right ramp, so this is the other half of
    /// that change and not an optimisation.
    ///
    /// Nil leaves the block alone: a figure with no continuous scale
    /// has no indices pointing into it, and clearing it would only
    /// cost an upload.
    public func useScale(_ ramp: Ramp?) {
        guard let ramp, ramp != scaleWritten else { return }
        PaletteTexture.write(scale: ramp, into: palette)
        scaleWritten = ramp
    }

    public static let colourFormat = MTLPixelFormat.bgra8Unorm
    public static let idFormat = MTLPixelFormat.r32Uint
    public static let depthFormat = MTLPixelFormat.depth32Float

    public init(device: MTLDevice? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            throw RenderError.noCommandQueue
        }
        self.queue = queue

        let library: MTLLibrary
        do {
            library = try device.makeLibrary(source: ImpostorShaders.source,
                                             options: nil)
        } catch {
            // A shader compile error is a programming error, and the compiler's
            // message is the only useful thing to report, so it is carried
            // verbatim rather than summarised.
            throw RenderError.shaderCompilation(
                "ImpostorShaders: "
                + (error as NSError).localizedDescription)
        }
        guard let vfn = library.makeFunction(name: "impostor_vertex"),
              let ffn = library.makeFunction(name: "impostor_fragment") else {
            throw RenderError.missingShaderFunction
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vfn
        desc.fragmentFunction = ffn
        desc.colorAttachments[0].pixelFormat = Self.colourFormat
        desc.colorAttachments[1].pixelFormat = Self.idFormat
        desc.depthAttachmentPixelFormat = Self.depthFormat
        pipeline = try device.makeRenderPipelineState(descriptor: desc)

        // Bonds share the render pass and the depth buffer with atoms, so a
        // stick genuinely intersects the sphere it joins rather than being
        // composited over it.
        let cylLib: MTLLibrary
        do {
            cylLib = try device.makeLibrary(source: CylinderShaders.source, options: nil)
        } catch {
            throw RenderError.shaderCompilation(
                "ImpostorShaders: "
                + (error as NSError).localizedDescription)
        }
        guard let cvf = cylLib.makeFunction(name: "cylinder_vertex"),
              let cff = cylLib.makeFunction(name: "cylinder_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let cdesc = MTLRenderPipelineDescriptor()
        cdesc.vertexFunction = cvf
        cdesc.fragmentFunction = cff
        cdesc.colorAttachments[0].pixelFormat = Self.colourFormat
        cdesc.colorAttachments[1].pixelFormat = Self.idFormat
        cdesc.depthAttachmentPixelFormat = Self.depthFormat
        cylinderPipeline = try device.makeRenderPipelineState(descriptor: cdesc)

        let ribLib: MTLLibrary
        do {
            ribLib = try device.makeLibrary(source: RibbonShaders.source, options: nil)
        } catch {
            throw RenderError.shaderCompilation(
                "RibbonShaders: \((error as NSError).localizedDescription)")
        }
        guard let rvf = ribLib.makeFunction(name: "ribbon_vertex"),
              let rff = ribLib.makeFunction(name: "ribbon_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let rdesc = MTLRenderPipelineDescriptor()
        rdesc.vertexFunction = rvf
        rdesc.fragmentFunction = rff
        rdesc.colorAttachments[0].pixelFormat = Self.colourFormat
        rdesc.colorAttachments[1].pixelFormat = Self.idFormat
        rdesc.depthAttachmentPixelFormat = Self.depthFormat
        ribbonPipeline = try device.makeRenderPipelineState(descriptor: rdesc)
        guard let mvf = ribLib.makeFunction(name: "mesh_vertex"),
              let mff = ribLib.makeFunction(name: "mesh_fragment") else {
            throw RenderError.missingShaderFunction
        }
        let mdesc = MTLRenderPipelineDescriptor()
        mdesc.vertexFunction = mvf
        mdesc.fragmentFunction = mff
        mdesc.colorAttachments[0].pixelFormat = Self.colourFormat
        mdesc.colorAttachments[1].pixelFormat = Self.idFormat
        mdesc.depthAttachmentPixelFormat = Self.depthFormat
        // Blended, for a line lighter than a pixel (`MeshStroke`). At
        // full weight the alpha is 1 and this is the write it was.
        mdesc.colorAttachments[0].isBlendingEnabled = true
        mdesc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        mdesc.colorAttachments[0].destinationRGBBlendFactor =
            .oneMinusSourceAlpha
        mdesc.colorAttachments[0].sourceAlphaBlendFactor = .one
        mdesc.colorAttachments[0].destinationAlphaBlendFactor =
            .oneMinusSourceAlpha
        meshPipeline = try device.makeRenderPipelineState(descriptor: mdesc)
        // Kept so the same three can be rebuilt for the accumulation
        // target's format the first time a frame needs it.
        pipelineDescriptors = [desc, cdesc, rdesc, mdesc]

        let dd = MTLDepthStencilDescriptor()
        // Impostors write their own depth, so the test must be less-than and
        // writes must be enabled, or spheres do not occlude each other.
        dd.depthCompareFunction = .less
        dd.isDepthWriteEnabled = true
        guard let ds = device.makeDepthStencilState(descriptor: dd) else {
            throw RenderError.noDepthState
        }
        depthState = ds
        palette = try PaletteTexture.make(device: device)
    }

    /// The ID buffer the live pass wrote, kept at the drawable's size.
    /// See the note where it is bound.
    /// Internal rather than private so a test can put a known ID buffer in
    /// front of `pickLive` and ask it about pixels OUTSIDE it. There was no
    /// behavioural test of `pickLive` at all — only a source-text check
    /// that the function still exists — and the out-of-range crash below
    /// lived behind that for as long as the function has.
    var liveIDTexture: MTLTexture?

    /// The same buffer, for the polygon query in `Picking.swift`. The
    /// storage stays private; this is its one reader outside this file, and
    /// it exists so a lasso and a click cannot consult different pictures.
    var liveIDPickTexture: MTLTexture? { liveIDTexture }

    /// **HOW BIG THE PICK BUFFER IS**, for the interaction harness.
    ///
    /// A pick outside the texture clamps to an empty region and returns nil,
    /// which from outside is indistinguishable from pointing at the
    /// background — so the harness prints the buffer's own size next to the
    /// coordinate it asked about.
    public var liveIDBufferSize: (width: Int, height: Int)? {
        guard let t = liveIDTexture else { return nil }
        return (t.width, t.height)
    }

    /// **PICK FROM THE FRAME ON SCREEN**, without drawing another one.
    ///
    /// Reads back only the neighbourhood of the click — `tolerance` pixels
    /// either way — rather than the whole buffer, so the cost does not grow
    /// with the window. Returns nil when no frame has been drawn yet, which
    /// is the same answer as clicking the background.
    public func pickLive(x: Int, y: Int, tolerance: Int = 4) -> Int? {
        guard let tex = liveIDTexture else { return nil }
        let x0 = max(0, x - tolerance), y0 = max(0, y - tolerance)
        let x1 = min(tex.width - 1, x + tolerance)
        let y1 = min(tex.height - 1, y + tolerance)
        guard x0 <= x1, y0 <= y1 else { return nil }
        let w = x1 - x0 + 1, h = y1 - y0 + 1
        var ids = [UInt32](repeating: 0, count: w * h)
        ids.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 4,
                         from: MTLRegionMake2D(x0, y0, w, h), mipmapLevel: 0)
        }
        func at(_ px: Int, _ py: Int) -> Int? {
            // **INSIDE THE REGION THAT WAS READ BACK, or this traps.**
            //
            // The region is CLAMPED to the texture and the asked-for pixel
            // is not. A pick at x == tex.width — which is exactly what a
            // click on the viewport's right-hand edge produces, since the
            // point is multiplied by the backing scale and the texture is
            // that many pixels WIDE — leaves `x0 <= x1` satisfied with a
            // region four pixels across, and `at(x, y)` then indexes four
            // past its start. "Index out of range", and the app is gone.
            //
            // `Picking.swift` has always said a pick outside the texture
            // "is clamped to nothing and returns nil". It did not; the ring
            // search below carried the only bounds check, and the direct
            // hit above it had none. Found 2026-12-11 by a harness that
            // searched the whole viewport instead of 240 pt of it.
            guard px >= x0, px <= x1, py >= y0, py <= y1 else { return nil }
            let v = ids[(py - y0) * w + (px - x0)]
            // 0 is "nothing here", and anything carrying `bondFlag` is
            // geometry rather than a pickable atom — a bond or a surface.
            // The same exclusions `Frame.atom(x:y:)` makes.
            return Frame.pickable(v)
        }
        if let hit = at(x, y) { return hit }
        guard tolerance > 0 else { return nil }
        // Nearest first, the same ring search `Frame.pick` does.
        for radius in 1...tolerance {
            var best: (atom: Int, d2: Int)?
            for dy in -radius...radius {
                for dx in -radius...radius {
                    guard max(abs(dx), abs(dy)) == radius else { continue }
                    let px = x + dx, py = y + dy
                    guard px >= x0, px <= x1, py >= y0, py <= y1 else { continue }
                    guard let a = at(px, py) else { continue }
                    let d2 = dx * dx + dy * dy
                    if best == nil || d2 < best!.d2 { best = (a, d2) }
                }
            }
            if let best { return best.atom }
        }
        return nil
    }

    /// One rendered frame, read back.
    public struct Frame: Sendable {
        public let width: Int, height: Int
        /// BGRA, 4 bytes per pixel.
        public let colour: [UInt8]
        /// Atom index + 1, or 0 where nothing was drawn.
        public let ids: [UInt32]
        /// Normalised device depth in [0, 1]; 1 where nothing was drawn.
        public let depth: [Float]

        /// Blends a TRANSPARENT layer over an opaque base.
        ///
        /// `alpha` is the layer's opacity: `60% transparent` is alpha 0.4.
        ///
        /// Correct for ONE transparent layer over opaque geometry, which is
        /// what §12.1 asks for — the standard back-to-front composite with a
        /// single transparent surface. **Two overlapping transparent
        /// selections would need true order-independent blending**, which is
        /// what `TransparencyPass` implements and this does not; stated here
        /// rather than discovered by someone whose figure has two.
        ///
        /// Where the layer is BEHIND the opaque base it does not show at all,
        /// which is why the depth test stays: a transparent cartoon behind a
        /// solid ligand is still behind it.
        /// Returns the blended frame AND how many pixels it touched.
        ///
        /// The count was a static `var` at first. swift-testing runs tests in
        /// parallel, so one test's write raced another's read — and a global
        /// mutable counter is shared state in a library besides. Returned,
        /// it belongs to the call that produced it.
        public static func blended(_ base: Frame, with layer: Frame,
                                   alpha: Float)
            -> (frame: Frame, pixels: Int) {
            guard base.width == layer.width, base.height == layer.height,
                  base.depth.count == layer.depth.count else {
                return (base, 0)
            }
            var colour = base.colour
            var ids = base.ids
            var depth = base.depth
            let a = min(max(alpha, 0), 1)
            var touched = 0
            for i in 0..<depth.count {
                guard layer.depth[i] < base.depth[i] else { continue }
                touched += 1
                let o = i * 4
                for k in 0..<4 {
                    let src = Float(layer.colour[o + k])
                    let dst = Float(colour[o + k])
                    colour[o + k] = UInt8(max(0, min(255,
                        (src * a + dst * (1 - a)).rounded())))
                }
                // The ID and depth take the layer's only where it is nearly
                // opaque: a 40%-opaque cartoon should not claim the pixel for
                // picking, and a later layer must still be able to blend
                // against what is behind it.
                if a > 0.5 { ids[i] = layer.ids[i]; depth[i] = layer.depth[i] }
            }
            return (Frame(width: base.width, height: base.height,
                          colour: colour, ids: ids, depth: depth), touched)
        }

        /// Merges two independently rendered frames by taking the NEARER
        /// fragment at each pixel.
        ///
        /// Exactly correct for opaque geometry: two opaque layers composited
        /// by depth give the same image a single pass would produce. It is
        /// how a multi-structure figure is drawn without teaching the whole
        /// pipeline about multiple structures.
        ///
        /// **Transparency would need more than this** — a transparent layer
        /// has to blend in depth order rather than replace — and §12.2's
        /// `70% transparent` is exactly that case. Stated here rather than
        /// discovered later: this composites opaque layers correctly and
        /// transparent ones approximately, by letting the nearer one win.
        public static func composited(_ a: Frame, over b: Frame,
                                      ground: Float) -> Frame {
            guard a.width == b.width, a.height == b.height,
                  a.depth.count == b.depth.count else { return a }
            var colour = a.colour
            var ids = a.ids
            var depth = a.depth
            for i in 0..<depth.count {
                // A pixel no geometry touched keeps the far plane, so an
                // untouched pixel in `a` loses to any real fragment in `b`
                // without a separate coverage test.
                if b.depth[i] < a.depth[i] {
                    depth[i] = b.depth[i]
                    ids[i] = b.ids[i]
                    let o = i * 4
                    for k in 0..<4 { colour[o + k] = b.colour[o + k] }
                }
            }
            _ = ground
            return Frame(width: a.width, height: a.height, colour: colour,
                         ids: ids, depth: depth)
        }

        /// The value the ID buffer carries where a bond was drawn. Bonds are
        /// geometry but not pickable atoms, and they must not share the
        /// "nothing here" value — using 0 made every bond pixel read as
        /// background to every coverage query.
        public static let bondSentinel: UInt32 = 0xFFFF_FFFF

        /// **THE HIGH BIT SAYS "GEOMETRY THAT BELONGS TO THIS ATOM BUT IS
        /// NOT THE ATOM".**
        ///
        /// Marc, 2026-12-03: the selection halo must run along bonds, not
        /// stop at the endcaps. A bond wrote `bondSentinel` for every
        /// pixel, which `Marking` reads exactly as it reads background —
        /// so no bond pixel was ever outlined.
        ///
        /// It writes its atom's 1-based index with this bit set instead.
        /// **MARKING STRIPS IT; PICKING REFUSES IT.** That keeps the one
        /// thing the sentinel was protecting — a click on a stick must
        /// not select an atom, which is GAWP's deliberate choice and not
        /// something this fix was asked to change — while letting the
        /// outline see which residue the stick belongs to.
        public static let bondFlag: UInt32 = 0x8000_0000

        /// The atom an id refers to, or nil when it refers to none: 0 is
        /// nothing drawn, and anything carrying `bondFlag` is geometry
        /// rather than a pickable atom. `bondSentinel` has the bit set,
        /// so surfaces are excluded by the same test.
        public static func pickable(_ v: UInt32) -> Int? {
            guard v != 0, v & bondFlag == 0 else { return nil }
            return Int(v) - 1
        }

        /// The atom an id's PIXEL belongs to, for the selection outline:
        /// a bond's half counts as its atom. Still nil for background and
        /// for a surface, which belongs to no single atom.
        public static func marking(_ v: UInt32) -> Int? {
            guard v != 0, v != bondSentinel else { return nil }
            // **AN UNWRITTEN ATOM INDEX IS NOT ATOM -1.**
            //
            // The flag can be set with the index still zero, because the
            // index buffer is filled by `BondGeometry.write` and geometry
            // can be built without it — a test does exactly that, and the
            // first version of this returned -1, which is a subscript
            // waiting to happen. Zero means the same here as it means in
            // the texture: nothing drawn that belongs to an atom.
            let atom = v & ~bondFlag
            guard atom != 0 else { return nil }
            return Int(atom) - 1
        }

        public func id(x: Int, y: Int) -> UInt32 { ids[y * width + x] }
        /// The atom under a pixel, or nil for background or for a bond.
        public func atom(x: Int, y: Int) -> Int? {
            let v = ids[y * width + x]
            return Self.pickable(v)
        }
        public func depth(x: Int, y: Int) -> Float { depth[y * width + x] }
        public func isCovered(x: Int, y: Int) -> Bool { ids[y * width + x] != 0 }
        /// Pixels carrying an ATOM id — impostor spheres and sticks only.
        ///
        /// **Zero does not mean nothing was drawn.** A cartoon suppresses
        /// atom impostors and is drawn by the ribbon pipeline, which writes
        /// no atom ids — so a correct, full cartoon reports zero here. The
        /// name says `atom` now because "0 pixels covered" beside a figure
        /// that is plainly covered is the same false reading as "0 rays"
        /// beside a surface marched from 630,000 of them.
        public var atomPixelCount: Int { ids.lazy.filter { $0 != 0 }.count }

        @available(*, deprecated, renamed: "atomPixelCount")
        public var coveredCount: Int { atomPixelCount }
        public var bondPixelCount: Int {
            ids.lazy.filter { $0 == Self.bondSentinel }.count
        }
        public func rgb(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            let i = (y * width + x) * 4
            return (colour[i + 2], colour[i + 1], colour[i])   // BGRA
        }
    }

    public func render(geometry: GPUGeometry, camera: Camera,
                       width: Int, height: Int) throws -> Frame {
        try render(geometry: geometry, bonds: nil, camera: camera,
                   width: width, height: height)
    }

    public func render(geometry: GPUGeometry, bonds: BondGeometry?,
                       camera: Camera, width: Int, height: Int) throws -> Frame {
        try render(geometry: geometry, bonds: bonds, ribbon: nil, camera: camera,
                   width: width, height: height)
    }

    public func render(geometry: GPUGeometry, bonds: BondGeometry?,
                       ribbon: RibbonMesh?, camera: Camera,
                       width: Int, height: Int) throws -> Frame {
        try render(geometry: geometry, bonds: bonds, ribbon: ribbon,
                   instances: nil, camera: camera, width: width, height: height)
    }

    /// Path traces `samples` frames and averages them.
    ///
    /// The averaging is the same arithmetic tier B settles with — a mean, so
    /// every intermediate frame is a valid image at a lower sample count —
    /// and the tracer contributes one sample per call so it needs no
    /// convergence policy of its own.
    public func renderTraced(_ tracer: RayTracedTierC, camera: Camera,
                             width: Int, height: Int, samples: Int,
                             bounces: Int, denoise: Bool = false,
                             lighting: Lighting = .threePoint,
                             background: SIMD3<Float> = SIMD3(1, 1, 1),
                             sampler: RayTracedTierC.Sampler = .stratified)
        throws -> Frame {
        let d = MTLTextureDescriptor()
        d.pixelFormat = RayTracedTierC.outputFormat
        d.width = width; d.height = height
        d.usage = [.shaderWrite, .shaderRead]
        d.storageMode = .shared
        guard let target = device.makeTexture(descriptor: d) else {
            throw RenderError.noCommandQueue
        }
        func aux() throws -> MTLTexture {
            guard let t = device.makeTexture(descriptor: d) else {
                throw RenderError.noCommandQueue
            }
            return t
        }
        let normalTex = try aux(), albedoTex = try aux()

        var sum = [Float](repeating: 0, count: width * height * 4)
        for i in 0..<max(samples, 1) {
            guard let cmd = queue.makeCommandBuffer() else { break }
            // Guides are written on every sample but are identical each time
            // — they come from the first hit, which has no random choices
            // before it. Writing them once would need a separate code path
            // for sample zero, and the cost here is one texture write.
            tracer.boundaryAA = boundaryAA
            tracer.trace(into: target, camera: camera, sampleIndex: i,
                         bounces: bounces, sampler: sampler,
                         lighting: lighting, background: background,
                         guides: (normalTex, albedoTex),
                         seamBand: seamBand, in: cmd)
            cmd.commit()
            cmd.waitUntilCompleted()
            var raw = [UInt16](repeating: 0, count: width * height * 4)
            raw.withUnsafeMutableBytes {
                target.getBytes($0.baseAddress!, bytesPerRow: width * 8,
                                from: MTLRegionMake2D(0, 0, width, height),
                                mipmapLevel: 0)
            }
            for k in 0..<sum.count {
                sum[k] += Float(Float16(bitPattern: raw[k]))
            }
        }
        let n = Float(max(samples, 1))

        // **ONLY WHILE IT IS NOISY.** The export asked for this on its
        // 64-sample mean, and against a 512-sample reference the filter
        // left that mean a fifth to a third FURTHER from the truth than it
        // found it (1UBQ: spheres 0.40 → 0.48, surface 0.33 → 0.45 of 255):
        // at that count there is less noise left than the detail a filter
        // costs. Below `denoiseBelow` it wins, above it the frame goes
        // through untouched — the same threshold the viewport uses, so the
        // exported figure is the settled one.
        if denoise, samples < Self.denoiseBelow,
           let denoiser = try? Denoiser(device: device) {
            // The ACCUMULATED mean is what gets denoised, not a single noisy
            // sample: filtering each sample and averaging would blur the
            // detail n times over while removing the noise only once.
            var mean = [Float16](repeating: 0, count: sum.count)
            for k in 0..<sum.count { mean[k] = Float16(sum[k] / n) }
            mean.withUnsafeBytes { raw in
                target.replace(region: MTLRegionMake2D(0, 0, width, height),
                               mipmapLevel: 0, withBytes: raw.baseAddress!,
                               bytesPerRow: width * 8)
            }
            let scratch = try aux()
            if let cmd = queue.makeCommandBuffer() {
                let out = denoiser.denoise(target, scratch: scratch,
                                           normal: normalTex,
                                           albedo: albedoTex,
                                           samples: max(samples, 1), in: cmd)
                cmd.commit()
                cmd.waitUntilCompleted()
                var raw = [UInt16](repeating: 0, count: sum.count)
                raw.withUnsafeMutableBytes {
                    out.getBytes($0.baseAddress!, bytesPerRow: width * 8,
                                 from: MTLRegionMake2D(0, 0, width, height),
                                 mipmapLevel: 0)
                }
                for k in 0..<sum.count {
                    sum[k] = Float(Float16(bitPattern: raw[k])) * n
                }
            }
        }
        var colour = [UInt8](repeating: 0, count: sum.count)
        for k in stride(from: 0, to: sum.count, by: 4) {
            // BGRA on the way out, matching what the PNG writer expects —
            // the channel order that already cost this project a red ligand
            // rendered blue.
            let r = sum[k] / n, g = sum[k + 1] / n, b = sum[k + 2] / n
            colour[k] = UInt8(max(0, min(255, b * 255)))
            colour[k + 1] = UInt8(max(0, min(255, g * 255)))
            colour[k + 2] = UInt8(max(0, min(255, r * 255)))
            colour[k + 3] = 255
        }
        return Frame(width: width, height: height, colour: colour,
                     ids: [], depth: [])
    }

    /// Renders a raymarched surface offscreen, averaging `samples` frames.
    ///
    /// Exists so task 4.1's interactive path can be LOOKED AT and not only
    /// measured — every real bug found today was found by looking, including
    /// the one in this very shader that drew nothing while compiling
    /// perfectly.
    public func renderSurface(_ surface: SurfaceRaymarch, camera: Camera,
                              width: Int, height: Int,
                              occlusionRays: Int = 0,
                              samples: Int = 1,
                              isDensity: Bool = false,
                              isoLevel: Float = 0,
                              signed: DifferenceContours? = nil,
                              sigma: Float = 1,
                              material: Material = .matte,
                              /// §6's lighting preset; three point is its own
                              /// default.
                              lighting: Lighting = .threePoint,
                              tint: SIMD3<Float> = SIMD3(0.72, 0.74, 0.78))
        throws -> Frame {
        var sum = [Float](repeating: 0, count: width * height * 4)
        for i in 0..<max(samples, 1) {
            let colourTex = try texture(Self.colourFormat, width, height,
                                        usage: [.renderTarget, .shaderRead])
            let depthTex = try texture(Self.depthFormat, width, height,
                                       usage: [.renderTarget])
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = colourTex
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 1, 1, 1)
            pass.depthAttachment.texture = depthTex
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .dontCare
            pass.depthAttachment.clearDepth = 1
            PassTimer.current?.attach("surface raster", to: pass)
            guard let cmd = queue.makeCommandBuffer(),
                  let enc = cmd.makeRenderCommandEncoder(descriptor: pass)
            else { throw RenderError.noCommandQueue }
            if let signed {
                // BOTH LOBES, in one frame and one depth buffer. §2.2 is
                // explicit that positive and negative must be comparable at
                // a glance, and comparing them IS the task — two separate
                // images could not be compared at all.
                //
                // Green for unmodelled density, red for density the model
                // does not account for: the convention every crystallographer
                // reads without a caption.
                let green = SIMD3<Float>(0.18, 0.78, 0.33)
                let red = SIMD3<Float>(0.88, 0.22, 0.22)
                surface.encode(into: enc, camera: camera, width: width,
                               height: height,
                               uniforms: .init(
                                isoLevel: signed.positive.sigmaLevel * sigma,
                                occlusionRays: occlusionRays, sampleIndex: i,
                                isDensity: true, colour: green))
                surface.encode(into: enc, camera: camera, width: width,
                               height: height,
                               uniforms: .init(
                                isoLevel: abs(signed.negative.sigmaLevel)
                                          * sigma,
                                occlusionRays: occlusionRays, sampleIndex: i,
                                isDensity: true, colour: red, negate: true))
            } else {
                surface.encode(into: enc, camera: camera, width: width,
                               height: height,
                               uniforms: .init(isoLevel: isoLevel,
                                               occlusionRays: occlusionRays,
                                               sampleIndex: i,
                                               isDensity: isDensity,
                                               colour: tint,
                                               material: material,
                                               lighting: lighting))
            }
            enc.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
            var px = [UInt8](repeating: 0, count: width * height * 4)
            px.withUnsafeMutableBytes {
                colourTex.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                                   from: MTLRegionMake2D(0, 0, width, height),
                                   mipmapLevel: 0)
            }
            for k in 0..<sum.count { sum[k] += Float(px[k]) }
        }
        let n = Float(max(samples, 1))
        var colour = [UInt8](repeating: 0, count: sum.count)
        for k in 0..<sum.count {
            colour[k] = UInt8(max(0, min(255, (sum[k] / n).rounded())))
        }
        return Frame(width: width, height: height, colour: colour,
                     ids: [], depth: [])
    }

    /// Renders `samples` jittered frames and averages them.
    ///
    /// Tier B for the EXPORT path. A still figure is the case that benefits
    /// most — it is looked at for longer than any viewport frame, printed at
    /// 300 dpi, and the aliasing on a ribbon edge survives into the PDF — and
    /// it is the case where spending twenty frames costs nothing a user
    /// notices, because they already pressed export.
    ///
    /// Averaged on the CPU because this path reads pixels back anyway; the
    /// on-screen path accumulates on the GPU, where a readback per frame would
    /// spend the whole 8.3 ms budget moving pixels the GPU already had.
    public func render(geometry: GPUGeometry, bonds: BondGeometry?,
                       ribbon: RibbonMesh?, instances: InstanceTransforms?,
                       camera: Camera, width: Int, height: Int,
                       clear: MTLClearColor = MTLClearColorMake(0, 0, 0, 1),
                       samples: Int,
                       /// Forwarded to every accumulated sample, or the
                       /// material would apply to none of them — this
                       /// overload is the one every figure export uses.
                       material: Material = .matte,
                       lighting: Lighting = .threePoint,
                       /// Passed straight through to the single-sample
                       /// render, once per sample: the OIT pass runs
                       /// inside each one, so the surface is antialiased
                       /// with everything else rather than composited
                       /// over an averaged frame.
                       transparent: (RibbonMesh, Float)? = nil)
        throws -> Frame {
        guard samples > 1 else {
            return try render(geometry: geometry, bonds: bonds, ribbon: ribbon,
                              instances: instances, camera: camera,
                              width: width, height: height, clear: clear,
                              material: material, lighting: lighting,
                              transparent: transparent)
        }
        var sum = [Float](repeating: 0, count: width * height * 4)
        var first: Frame?
        for i in 0..<samples {
            let j = AccumulationPass.jitter(i)
                * SIMD2(2 / Float(width), 2 / Float(height))
            let f = try render(geometry: geometry, bonds: bonds,
                               ribbon: ribbon, instances: instances,
                               camera: camera, width: width, height: height,
                               clear: clear, jitter: j, material: material,
                               lighting: lighting, transparent: transparent)
            for k in 0..<min(sum.count, f.colour.count) {
                sum[k] += Float(f.colour[k])
            }
            if first == nil { first = f }
        }
        let n = Float(samples)
        var colour = [UInt8](repeating: 0, count: sum.count)
        for k in 0..<sum.count {
            colour[k] = UInt8(max(0, min(255, (sum[k] / n).rounded())))
        }
        // IDs and depth come from the FIRST sample, not an average. Averaging
        // an object id gives the id of an object that is not there, and
        // averaging depth across a silhouette gives a depth in front of
        // nothing — both are picked against, so both must stay exact.
        return Frame(width: width, height: height, colour: colour,
                     ids: first?.ids ?? [], depth: first?.depth ?? [])
    }

    public func render(geometry: GPUGeometry, bonds: BondGeometry?,
                       ribbon: RibbonMesh?, instances: InstanceTransforms?,
                       camera: Camera, width: Int, height: Int,
                       clear: MTLClearColor = MTLClearColorMake(0, 0, 0, 1),
                       jitter: SIMD2<Float> = .zero,
                       /// §6's named material, tier-A approximated.
                       ///
                       /// Defaults to `matte`, which is §6's own default and
                       /// carries 0.05 specular — so a caller that says
                       /// nothing gets the figure it got before, give or take
                       /// a highlight too faint to see.
                       material: Material = .matte,
                       /// §6's named light rig. `three point` is §6's own
                       /// default, so a caller that says nothing gets what
                       /// the spec says it should.
                       lighting: Lighting = .threePoint,
                       /// **A SURFACE TO DRAW TRANSPARENTLY, and the alpha
                       /// to draw it at.**
                       ///
                       /// Kept OUT of `ribbon`, because that mesh is the
                       /// opaque pass: a surface appended there is drawn
                       /// solid over the cartoon it is supposed to reveal,
                       /// which is what `show the protein as surface, 50%
                       /// transparent` produced in the viewport until
                       /// 2026-12-13.
                       transparent: (RibbonMesh, Float)? = nil)
        throws -> Frame {
        let appearance = TierAAppearance(approximating: material)
        let colourTex = try texture(Self.colourFormat, width, height,
                                    usage: [.renderTarget, .shaderRead])
        let idTex = try texture(Self.idFormat, width, height,
                                usage: [.renderTarget, .shaderRead])
        // The depth texture is shader-readable because the SSAO pass
        // reconstructs position and normal from it rather than from a G-buffer.
        let depthTex = try texture(Self.depthFormat, width, height,
                                   usage: [.renderTarget, .shaderRead])

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colourTex
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        // THE FIGURE OWNS ITS BACKGROUND (`STYLE.md` §7), so the clear colour
        // is a parameter rather than a constant. It defaulted to black and the
        // export path inherited that — G4's side-by-side against PyMOL is what
        // made it visible: GAWP produced a Nature-column figure on a BLACK
        // ground, which §7 exists to prevent and which `FigureAppearance`
        // already modelled correctly. The model was right and the renderer
        // never asked it.
        //
        // Black stays the DEFAULT because picking and the tests want a
        // deterministic ground that cannot be confused with geometry; export
        // passes the figure's own.
        pass.colorAttachments[0].clearColor = clear
        pass.colorAttachments[1].texture = idTex
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].storeAction = .store
        pass.colorAttachments[1].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depthTex
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1.0

        let instanceCount = instances?.count ?? 1
        var uniforms = CameraUniforms(camera: camera, width: width, height: height,
                                      atomCount: geometry.atomCount,
                                      instanceCount: instanceCount,
                                      jitter: jitter,
                                      material: appearance,
                                      lighting: lighting,
                                      boundaryAA: boundaryAA,
                                      seamBand: seamBand)

        PassTimer.current?.attach("id+colour raster", to: pass)
        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        encodeScene(into: enc, geometry: geometry, bonds: bonds,
                    ribbon: ribbon, instances: instances,
                    uniforms: &uniforms, instanceCount: instanceCount,
                    format: Self.colourFormat)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }

        // **THE TRANSPARENT SURFACE, BETWEEN THE OPAQUE PASS AND THE
        // READBACK.**
        //
        // This is the only point that owns both textures: `resolve`
        // composites into a colour TARGET, and a `Frame` is CPU arrays, so
        // after the lines below there is nothing left to resolve into. The
        // opaque depth buffer goes in read-only, which is what stops a
        // transparent surface showing through the cartoon in front of it.
        //
        // Nothing happens unless a caller passes a mesh, so every existing
        // path renders exactly what it rendered before.
        if let (mesh, alpha) = transparent, alpha > 0, alpha < 1,
           let pass = try? transparencyPass() {
            let targets = try pass.makeTargets(width: width, height: height)
            if try pass.accumulate(
                mesh: mesh, alpha: alpha, uniforms: &uniforms,
                palette: palette, instances: instances?.buffer,
                instanceCount: instanceCount, depth: depthTex,
                into: targets) {
                try pass.resolve(accumulation: targets.accumulation,
                                 revealage: targets.revealage,
                                 into: colourTex)
            }
        }

        var colour = [UInt8](repeating: 0, count: width * height * 4)
        var ids = [UInt32](repeating: 0, count: width * height)
        var depth = [Float](repeating: 0, count: width * height)
        let region = MTLRegionMake2D(0, 0, width, height)
        colour.withUnsafeMutableBytes {
            colourTex.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                               from: region, mipmapLevel: 0)
        }
        ids.withUnsafeMutableBytes {
            idTex.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                           from: region, mipmapLevel: 0)
        }
        depth.withUnsafeMutableBytes {
            depthTex.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                              from: region, mipmapLevel: 0)
        }
        lastDepthTexture = depthTex
        // **THE SELECTION OUTLINE, ON THE EXPORTED FRAME TOO.**
        //
        // The same rule as the viewport's compute kernel, over the same two
        // things — the ID buffer this render just wrote and the selection
        // bitmask the vertex stage was given. A figure that showed one
        // outline on screen and another in the file would be the parity
        // defect `ci.sh` has a whole stage for; the CLI and the app both
        // come through here, so they cannot differ either.
        if let bits = markingSelection {
            let count = bits.length
            let raw = bits.contents().bindMemory(to: UInt8.self,
                                                 capacity: count)
            var any = false
            for i in 0..<count where raw[i] != 0 { any = true; break }
            if any {
                Marking.apply(to: &colour, ids: ids,
                              width: width, height: height) { atom in
                    let byte = atom >> 3
                    guard atom >= 0, byte < count else { return false }
                    return raw[byte] & UInt8(1 << (atom & 7)) != 0
                }
            }
        }
        return Frame(width: width, height: height, colour: colour,
                     ids: ids, depth: depth)
    }

    /// The depth attachment from the most recent `render`, so a post-process
    /// pass can read it without the caller re-plumbing the render pass.
    public private(set) var lastDepthTexture: MTLTexture?

    /// Renders without reading the pixels back, and returns the GPU time for
    /// the pass in milliseconds. The readback is excluded deliberately: it is a
    /// test convenience, not part of a frame, and on a 1920x1080 target it
    /// costs more than the raster it would be measuring.
    func renderTimed(geometry: GPUGeometry, camera: Camera,
                     width: Int, height: Int) throws -> Double {
        try renderTimed(geometry: geometry, bonds: nil, ribbon: nil,
                        instances: nil, camera: camera,
                        width: width, height: height)
    }

    func renderTimed(geometry: GPUGeometry, bonds: BondGeometry?,
                     ribbon: RibbonMesh?, instances: InstanceTransforms?,
                     camera: Camera, width: Int, height: Int) throws -> Double {
        let colourTex = try texture(Self.colourFormat, width, height,
                                    usage: [.renderTarget])
        let idTex = try texture(Self.idFormat, width, height, usage: [.renderTarget])
        let depthTex = try texture(Self.depthFormat, width, height,
                                   usage: [.renderTarget])
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colourTex
        pass.colorAttachments[0].loadAction = .clear
        // `dontCare` so the measurement is the raster, not a store of 8 MB of
        // pixels nothing will read.
        pass.colorAttachments[0].storeAction = .dontCare
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        pass.colorAttachments[1].texture = idTex
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].storeAction = .dontCare
        pass.depthAttachment.texture = depthTex
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1.0

        let instanceCount = instances?.count ?? 1
        var uniforms = CameraUniforms(camera: camera, width: width,
                                      height: height,
                                      atomCount: geometry.atomCount,
                                      instanceCount: instanceCount,
                                      boundaryAA: boundaryAA,
                                      seamBand: seamBand)
        PassTimer.current?.attach("raster (timed)", to: pass)
        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(depthState)
        enc.setVertexBuffer(geometry.positionRadius, offset: 0, index: 0)
        enc.setVertexBuffer(geometry.colourIndex, offset: 0, index: 1)
        enc.setVertexBuffer(geometry.visibility, offset: 0, index: 2)
        // BUFFER 6 — the selection bitmask. The vertex stage grows a selected
        // atom's radius and the fragment stage paints the difference as a rim,
        // so this must be bound on every path that draws impostors or the
        // shader reads past the end of nothing.
        enc.setVertexBuffer(geometry.selection, offset: 0, index: 6)
        // The marking pass needs the same buffer after this encoder ends.
        markingSelection = geometry.selection
        enc.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride,
                           index: 3)
        enc.setFragmentBuffer(geometry.colourIndex, offset: 0, index: 1)
        // §7's honesty texture. Bound at every site the colour buffer is,
        // because a fragment shader that reads an unbound buffer does not
        // fail — it reads whatever was last there, and the flags would be
        // someone else's bytes.
        enc.setFragmentBuffer(geometry.honesty, offset: 0, index: 5)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride,
                             index: 3)
        enc.setFragmentTexture(palette, index: 0)
        if let instances {
            enc.setVertexBuffer(instances.buffer, offset: 0, index: 4)
        } else {
            var identity = Transform.identity.matrix12
            enc.setVertexBytes(&identity, length: 48, index: 4)
        }
        if geometry.atomCount > 0 {
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                               vertexCount: 4,
                               instanceCount: geometry.atomCount * instanceCount)
        }
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if let e = cmd.error { throw RenderError.gpu(String(describing: e)) }
        return (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
    }

    /// **THE OIT PASS, BUILT ONCE AND KEPT.**
    ///
    /// Its pipelines compile a shader library, which is not something to
    /// do per frame; and most renders have no transparent surface, which
    /// is why it is not built in `init`.
    private var oit: TransparencyPass?

    /// The accumulation targets, kept between frames at the viewport's
    /// size. Two full-resolution float textures sixty times a second is
    /// not a thing to allocate per frame, and the size changes only when
    /// the window does.
    private var oitPair: (accumulation: MTLTexture, revealage: MTLTexture)?

    private func oitTargets(width: Int, height: Int, pass: TransparencyPass)
        throws -> (accumulation: MTLTexture, revealage: MTLTexture) {
        if let oitPair, oitPair.accumulation.width == width,
           oitPair.accumulation.height == height {
            return oitPair
        }
        let made = try pass.makeTargets(width: width, height: height,
                                        storage: .private)
        oitPair = made
        return made
    }

    private func transparencyPass() throws -> TransparencyPass {
        if let oit { return oit }
        let p = try TransparencyPass(device: device)
        oit = p
        return p
    }

    /// The tracer's scratch target, kept between frames.
    ///
    /// Allocated per frame it would be a full-resolution rgba16Float texture
    /// sixty times a second for an image that is the SAME image refining —
    /// and reallocating it would also throw away the accumulator's agreement
    /// with it on size, which is what `ensureTarget` is checking.
    /// Sample count below which a live traced frame is filtered.
    ///
    /// A moving frame is always 1 sample, so it is always filtered; a settle
    /// stops being filtered once it is clean enough that the filter would
    /// cost more detail than it removes noise.
    ///
    /// **EIGHT, NOT SIXTEEN**, since the filter was measured against a
    /// converged image rather than against its own smoothness. With the
    /// colour stop narrowing as 1/√N the filtered frame is nearer the
    /// reference than the raw one up to four samples and level with it at
    /// eight; past that the stop is so narrow the pass does nothing but
    /// cost a frame's worth of texture reads.
    static let denoiseBelow = 8

    /// **AND THE SAMPLE COUNT BELOW WHICH A FRAME THAT IS BEING SHOWN IS
    /// FILTERED, which is a different question and has a different
    /// answer.**
    ///
    /// Marc, 2026-12-08: *"I am still seeing some after stopping the
    /// rotation; I want no speckling or shimmer to be visible at all."*
    ///
    /// `denoiseBelow` is eight because the filter was measured AGAINST A
    /// CONVERGED REFERENCE: past eight samples the filtered frame is no
    /// nearer the truth than the raw one, so filtering costs detail and
    /// buys nothing. That is the right answer to "is this frame more
    /// accurate". It is the wrong answer to "is this frame visibly
    /// grainy", and the second is what Marc is asking.
    ///
    /// Measured on 1UBQ, grain as the mean difference between a pixel and
    /// its eight neighbours over the molecule — a number that works on a
    /// STILL image, which the frame-to-frame measurement that found the
    /// crawl cannot:
    ///
    ///     a shown step at ~16 samples      6.90
    ///     a shown step at ~32 samples      5.28
    ///     a shown step at ~64 samples      4.22
    ///     the converged picture           3.91
    ///
    /// So the steps are up to **1.77× as grainy as the final picture**,
    /// and holding each one still — which is what stopped the crawl —
    /// gives the eye longer to see it.
    ///
    /// **THE COST IS ALMOST NOTHING NOW.** Filtering every frame to 256
    /// samples would be two hundred filter passes; since `RefinementSteps`
    /// put the image on screen only when its sample count doubles, it is
    /// about nine. A frame nobody sees does not need to be smooth.
    static let denoiseShownBelow = 256

    /// Whether this frame's mean goes through the filter.
    ///
    /// Two thresholds and not one, because "is it more accurate" and "is
    /// it visibly grainy" are different questions. A frame on its way to
    /// the screen is judged by the second.
    static func shouldFilter(sampleIndex: Int, shown: Bool) -> Bool {
        // **THE CEILING STAYS, AND THE STEP ACROSS IT IS NOT A DEFECT.**
        //
        // I removed this ceiling once, because the filter takes 1UBQ from
        // 3.42 grain to 3.00 at natural strength and I read that as the
        // filtered image being better. The comment on `denoiseBelow`,
        // eight lines up, had already answered that: the filter was
        // measured AGAINST A CONVERGED REFERENCE, and past eight samples
        // it is no nearer the truth — it costs detail. 3.00 is smoother
        // than 3.42 and further from the structure.
        //
        // So the converged picture is shown unfiltered, and the rise in
        // grain when it appears is smoothing being taken away rather than
        // noise being added. What Marc sees is real all the same: it
        // arrives in one instant swap. That is fixed where every other
        // visible step is fixed — by fading between shown images — not by
        // leaving a blur on the final figure.
        if shown { return sampleIndex + 1 < denoiseShownBelow }
        return sampleIndex < denoiseBelow
    }

    /// **ONE PLACE WHERE A TEXTURE IS COPIED, AND IT REFUSES A FORMAT IT
    /// CANNOT COPY.**
    ///
    /// A Metal blit converts nothing: `rgba16Float` to `bgra8Unorm` is
    /// not a copy, it is a conversion, and the API says so by failing —
    ///
    ///     [sourceTexture pixelFormat](MTLPixelFormatRGBA16Float) must
    ///     equal [destinationTexture pixelFormat](MTLPixelFormatBGRA8Unorm)
    ///
    /// — which is how the accumulated mean once reached the drawable.
    /// `PixelFormatTests` used to forbid the DESTINATION as a proxy for
    /// that, and on 2026-12-07 the proxy failed a copy that was correct:
    /// one `bgra8Unorm` texture to another, which is exactly what a blit
    /// is for. Its own comment had predicted it — *"a proxy that fails on
    /// a correct use teaches people to edit the test"*.
    ///
    /// So the rule is structural now rather than textual. Every blit in
    /// this file goes through here, and here cannot copy between formats
    /// because it checks. A test can ask that there is one `blit.copy` in
    /// the file and that this guard stands above it, which is a property
    /// of the code rather than a sentence about it.
    @discardableResult
    func copyTexture(_ src: MTLTexture, to dst: MTLTexture,
                     in cmd: MTLCommandBuffer) -> Bool {
        guard src.pixelFormat == dst.pixelFormat,
              src.width == dst.width, src.height == dst.height,
              let blit = cmd.makeBlitCommandEncoder() else { return false }
        blit.copy(from: src, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: src.width, height: src.height,
                                      depth: 1),
                  to: dst, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        return true
    }

    /// The last composed traced frame, kept so the frames between two
    /// doublings can show it again rather than a slightly different mean.
    /// See the note in `drawTraced`: this is what makes a settling image
    /// hold still without disturbing the drawable pool.
    /// **HOW LONG A NEWLY REFINED PICTURE TAKES TO ARRIVE.**
    ///
    /// Marc, of build 69: *"still flickers and jumps after rotation
    /// stops"*. `RefinementSteps` puts a frame on screen when its sample
    /// count doubles, and each one replaced the screen in a single swap:
    /// on 6VXX that is four instant changes over the four seconds after
    /// the hand comes off, and the last of them is the converged picture
    /// arriving with its smoothing taken away (see `shouldFilter`).
    ///
    /// Every one of those changes is an improvement, and none of them
    /// needs to be seen happening. A fifth of a second is long enough that
    /// the eye reads it as the picture resolving rather than as a jump,
    /// and short enough that it is over before the next doubling is ready
    /// — so no fade is ever interrupted by the one after it, which is what
    /// lets `fadeFrom` hold a mean rather than a part-finished blend.
    public static let fadeSeconds: Double = 0.2

    /// What the screen held when the current fade started. Nil when
    /// nothing has been shown yet, which is the first frame after a load.
    private var fadeFrom: MTLTexture?
    /// **AND WHAT IT IS FADING TO, SNAPSHOT AT THE START.**
    ///
    /// The first version blended towards the live mean, which is a
    /// different picture every frame because samples keep landing in it.
    /// That is not a fade between two images, it is ninety presents of a
    /// changing one — a crawl, which `--dragtest` caught and named. A fade
    /// has to interpolate two FIXED pictures: fixed start, fixed end, no
    /// new noise anywhere in between.
    private var fadeTo: MTLTexture?
    private var fadeStartedAt: CFTimeInterval = 0
    private var lastPresentedSamples = -1
    /// **WHETHER THOSE TWO TEXTURES HOLD A PICTURE YET.**
    ///
    /// A freshly made `MTLTexture` holds whatever was in that memory, and
    /// blending from one puts it on screen. Measured: a single reading of
    /// **12.97 grain** on 1UBQ in a series otherwise sitting at 2.8 —
    /// one frame of somebody else's memory, at the drawable size change
    /// that forced both textures to be remade. The same class of defect
    /// `accumulate`'s first-sample `.clear` exists to prevent, and it is
    /// in its comment: *"how accumulation picks up whatever was in GPU
    /// memory, which shows as a faint ghost of the previous structure"*.
    private var fadeFromHoldsPicture = false
    private var fadeToHoldsPicture = false

    /// Whether a fade is still running, so the caller keeps presenting
    /// frames it would otherwise withhold. Without this the fade would
    /// advance only when the next refinement happened to be ready, which
    /// is exactly the swap it exists to avoid.
    public var isFading: Bool {
        fadeFrom != nil
            && CACurrentMediaTime() - fadeStartedAt < Self.fadeSeconds
    }

    private var shownTraced: MTLTexture?

    /// The command buffer still copying into `shownTraced`, if any.
    ///
    /// **A `.shared` TEXTURE IS NOT A SYNCHRONISED ONE.** `shownGrain`
    /// read it with `getBytes` and no wait at all, which was safe only
    /// because the probe fired about nine times in a settle — once per
    /// refinement, seconds after the blit that filled it. Fading between
    /// refinements made it fire about ninety times, many of them in the
    /// same millisecond as a present, and torn reads appeared at once:
    /// single readings of **30.29 and 23.19 grain on 6VXX** in a series
    /// otherwise sitting between 8 and 9, which is half of one picture
    /// against half of another. Nothing was wrong with the frame on
    /// screen; the instrument had started measuring the copy.
    private var shownTracedWriter: MTLCommandBuffer?

    /// A copy of `mean` kept so the next refinement has something to fade
    /// from. Same format and size as the texture it copies.
    private func fadeTexture(like mean: MTLTexture,
                             _ existing: MTLTexture?) -> MTLTexture? {
        if existing?.width == mean.width,
           existing?.height == mean.height,
           existing?.pixelFormat == mean.pixelFormat {
            return existing
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: mean.pixelFormat,
            width: mean.width, height: mean.height, mipmapped: false)
        d.usage = [.shaderRead, .renderTarget]
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    /// Draw the fade's current state, or the settled picture once it has
    /// finished. `fallback` is used when there is no fade to draw, which
    /// is every frame outside the fifth of a second after a refinement.
    private func presentFade(onto drawable: CAMetalDrawable,
                             fallback mean: MTLTexture,
                             in cmd: MTLCommandBuffer,
                             through accumulation: AccumulationPass) throws {
        let elapsed = CACurrentMediaTime() - fadeStartedAt
        let t = Float(min(1.0, max(0.0, elapsed / Self.fadeSeconds)))
        if t < 1, let from = fadeFrom, let to = fadeTo,
           fadeFromHoldsPicture, fadeToHoldsPicture {
            try accumulation.resolveBlend(to, from: from, t: t,
                                          onto: drawable.texture, in: cmd)
        } else if let to = fadeTo, fadeToHoldsPicture {
            try accumulation.resolve(to, onto: drawable.texture, in: cmd)
        } else {
            try accumulation.resolve(mean, onto: drawable.texture, in: cmd)
        }
    }

    /// Begin a fade from whatever is on screen to this picture, which is
    /// copied so that later samples landing in the mean do not change it.
    private func beginFade(to mean: MTLTexture, in cmd: MTLCommandBuffer) {
        let newFrom = fadeTexture(like: mean, fadeFrom)
        let newTo = fadeTexture(like: mean, fadeTo)
        if newFrom !== fadeFrom { fadeFromHoldsPicture = false }
        if newTo !== fadeTo { fadeToHoldsPicture = false }
        fadeFrom = newFrom
        fadeTo = newTo
        // The picture the fade is leaving is the one it last arrived at —
        // and only if that one is a picture. Otherwise there is nothing to
        // fade from and the new one is simply drawn, which is the old
        // behaviour for exactly one frame.
        if let from = fadeFrom, let to = fadeTo, fadeToHoldsPicture {
            fadeFromHoldsPicture = copyTexture(to, to: from, in: cmd)
        } else {
            fadeFromHoldsPicture = false
        }
        if let to = fadeTo {
            fadeToHoldsPicture = copyTexture(mean, to: to, in: cmd)
        }
        fadeStartedAt = CACurrentMediaTime()
    }

    /// **FRESH FRAME OR HELD FRAME.**
    ///
    /// Everything that feeds the trace is now measured as identical
    /// across the clipped figure's two renders: the slab uniform, the cut
    /// plane, the surface mesh, the ribbon mesh, the hash seed, the
    /// traced path. Identical inputs cannot give two pictures, so the two
    /// states are not two traces — they are two FRAMES.
    ///
    /// The clean reading's grain is exactly 1.87 every time, which is
    /// what a single held frame re-presented would give, and the speckled
    /// one never repeats a value, which is what live integration gives.
    /// `copyShownTraced` is the one path that re-presents. So count it.
    static func countRepeat(_ reused: Bool) -> Bool {
        if reused { framesRepeated += 1 }
        return !reused
    }

    nonisolated(unsafe) public static var framesFresh = 0
    nonisolated(unsafe) public static var framesRepeated = 0

    private func keepShownTraced(_ drawable: CAMetalDrawable,
                                 in cmd: MTLCommandBuffer) {
        let w = drawable.texture.width, h = drawable.texture.height
        if shownTraced?.width != w || shownTraced?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: drawable.texture.pixelFormat,
                width: w, height: h, mipmapped: false)
            d.usage = [.shaderRead, .renderTarget]
            // **`.shared` SO `shownGrain()` CAN READ IT.** On this
            // architecture the memory is unified, so a shared texture the
            // GPU writes by blit costs nothing to keep readable — and the
            // alternative was a second texture existing only to be
            // measured, which is a copy of the picture rather than the
            // picture.
            d.storageMode = .shared
            shownTraced = device.makeTexture(descriptor: d)
        }
        guard let kept = shownTraced else { return }
        _ = copyTexture(drawable.texture, to: kept, in: cmd)
        // **AND WHO IS STILL WRITING IT**, so a reader can wait.
        shownTracedWriter = cmd
    }

    /// False when there is nothing kept at this size, so the caller
    /// composes a fresh frame instead.
    private func copyShownTraced(onto drawable: CAMetalDrawable,
                                 in cmd: MTLCommandBuffer) -> Bool {
        let w = drawable.texture.width, h = drawable.texture.height
        guard let kept = shownTraced, kept.width == w, kept.height == h
        else { return false }
        return copyTexture(kept, to: drawable.texture, in: cmd)
    }

    /// **HOW GRAINY THE PICTURE ON SCREEN IS**, over a square in the
    /// middle of it.
    ///
    /// Marc, 2026-12-08: *"I want no speckling or shimmer to be visible at
    /// all."* Two requirements, and the frame-to-frame measurement that
    /// found the crawl can only see the second: **a still picture full of
    /// speckle has a frame-to-frame difference of exactly zero.** So this
    /// measures the grain of one picture — the mean absolute difference
    /// between a pixel and the mean of its eight neighbours, over pixels
    /// that are not flat background.
    ///
    /// A converged trace has some of this legitimately, in edges and
    /// texture, so the number means nothing on its own. What means
    /// something is a settling frame's value AGAINST THE CONVERGED ONE'S:
    /// at or below it, nothing grainy is visible that is not in the
    /// finished picture.
    ///
    /// It reads `shownTraced`, which is the frame that was last PUT ON
    /// SCREEN rather than the mean the accumulator currently holds —
    /// between doublings those are different pictures, and the one the eye
    /// has is this.
    ///
    /// One readback of a square of the window: an instrument, never called
    /// by the app.
    /// **THE FRAME THE USER SAW, WRITTEN OUT.**
    ///
    /// `shownGrain` reduces the picture to one number, and one number
    /// cannot tell Monte-Carlo speckle from real ambient-occlusion detail:
    /// both raise the local variation it measures. Marc's complaint is
    /// about what the picture LOOKS like, so this writes the picture.
    ///
    /// Instrumentation. Nothing calls it unless a harness asks, and it
    /// stalls the GPU to read the texture back, which is why it must not
    /// be on a frame path.
    public func saveShownTraced(to path: String) -> Bool {
        shownTracedWriter?.waitUntilCompleted()
        shownTracedWriter = nil
        guard let tex = shownTraced, tex.width > 0, tex.height > 0
        else { return false }
        let w = tex.width, h = tex.height
        var bgra = [UInt8](repeating: 0, count: w * h * 4)
        bgra.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 4,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        // `RasterExport` takes the byte order rather than a swizzled
        // copy, so the texture's own bgra goes straight out.
        return (try? RasterExport.writePNG(
            rgba: bgra, width: w, height: h, dpi: 72, order: .bgra,
            to: path)) != nil
    }

    public func shownGrain(window: Int = 400) -> Double? {
        // The copy has to have landed before the bytes mean anything.
        // This is instrumentation, so a wait here costs a measurement and
        // never a frame.
        shownTracedWriter?.waitUntilCompleted()
        shownTracedWriter = nil
        guard let tex = shownTraced, tex.width > 2, tex.height > 2
        else { return nil }
        let side = min(window, min(tex.width, tex.height))
        let x0 = (tex.width - side) / 2, y0 = (tex.height - side) / 2
        var raw = [UInt8](repeating: 0, count: side * side * 4)
        raw.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: side * 4,
                         from: MTLRegionMake2D(x0, y0, side, side),
                         mipmapLevel: 0)
        }
        // bgra8Unorm, so the luminance weights are read in that order.
        func lum(_ x: Int, _ y: Int) -> Double {
            let i = (y * side + x) * 4
            return (Double(raw[i + 2]) * 299 + Double(raw[i + 1]) * 587
                    + Double(raw[i]) * 114) / 1000
        }
        var total = 0.0, n = 0
        for y in 1..<(side - 1) {
            for x in 1..<(side - 1) {
                let c = lum(x, y)
                var ring = 0.0, peak = c
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let v = lum(x + dx, y + dy)
                        ring += v
                        peak = max(peak, v)
                    }
                }
                // Flat background carries no grain and would only dilute
                // the number with pixels nobody is looking at.
                guard peak >= 12 else { continue }
                total += abs(c - ring / 8)
                n += 1
            }
        }
        Self.lastGrainPixels = n
        Self.lastGrainWindow = side
        return n > 0 ? total / Double(n) : nil
    }

    /// How many pixels the last `shownGrain` actually measured, and over
    /// what square. A grain figure taken from a handful of pixels is not a
    /// measurement, and this is how that is noticed rather than trusted.
    nonisolated(unsafe) public static var lastGrainPixels = 0
    nonisolated(unsafe) public static var lastGrainWindow = 0

    /// **FIREFLIES PER THOUSAND PIXELS, which `shownGrain` cannot count.**
    ///
    /// `shownGrain` is the mean distance of a pixel from the average of
    /// its eight neighbours. An EDGE moves that number as surely as
    /// speckle does, and the comment beside its only caller has said so
    /// for weeks: *"One grain number cannot separate speckle from ambient
    /// occlusion."* Measured, on 1ATP surfaced and clipped to 6 Å: the
    /// build full of speckle read 1.50 and the build that paints its cut
    /// faces flat read 2.74 — the right answer scored WORSE, because a
    /// flat cut face meets its neighbour at a hard edge while a field of
    /// noise is a soft mush. A check built on it would have been a check
    /// that fights the fix.
    ///
    /// A firefly has a shape a grain figure does not see: it is a STRICT
    /// LOCAL EXTREMUM. One Monte Carlo sample found a path the pixels
    /// either side of it did not, so the pixel is brighter (or darker)
    /// than ALL EIGHT of its neighbours, by a lot. An edge never is:
    /// along the edge a pixel has neighbours of its own brightness, so at
    /// most it ties with them. A corner can be, which is why this counts
    /// them rather than taking a maximum — a figure has a few hundred
    /// corners and a speckled one has tens of thousands of fireflies.
    ///
    /// `margin` is in luminance of 255. 8 is about 3%, well above the
    /// dither and the 16-bit-to-8-bit rounding and well below anything a
    /// reader would call a dot.
    public func shownSpeckle(window: Int = 0,
                             margin: Double = 8) -> Double? {
        shownTracedWriter?.waitUntilCompleted()
        shownTracedWriter = nil
        guard let tex = shownTraced, tex.width > 2, tex.height > 2
        else { return nil }
        // **THE WHOLE FRAME, 2026-12-28.**
        //
        // This read a 600 px square at the centre, and on a clipped 1ATP
        // framed on the whole protein it reported 0.4 fireflies per 1000
        // px for a picture with a dense field of them across the exposed
        // cartoon — which is in the upper left, outside the window. A
        // check whose instrument cannot see the defect it is named for
        // is worse than no check: it says the thing is fixed.
        //
        // `window` is kept for a caller that genuinely wants a region;
        // 0 means all of it, which is the default because the figure can
        // be anywhere in the viewport.
        let side = window > 0
            ? min(window, min(tex.width, tex.height))
            : min(tex.width, tex.height)
        let wide = window > 0 ? side : tex.width
        let tall = window > 0 ? side : tex.height
        let x0 = (tex.width - wide) / 2, y0 = (tex.height - tall) / 2
        var raw = [UInt8](repeating: 0, count: wide * tall * 4)
        raw.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: wide * 4,
                         from: MTLRegionMake2D(x0, y0, wide, tall),
                         mipmapLevel: 0)
        }
        func lum(_ x: Int, _ y: Int) -> Double {
            let i = (y * wide + x) * 4
            return (Double(raw[i + 2]) * 299 + Double(raw[i + 1]) * 587
                    + Double(raw[i]) * 114) / 1000
        }
        var fireflies = 0, n = 0
        for y in 1..<(tall - 1) {
            for x in 1..<(wide - 1) {
                let c = lum(x, y)
                var high = -1.0, low = 256.0
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let v = lum(x + dx, y + dy)
                        high = max(high, v)
                        low = min(low, v)
                    }
                }
                // The background is flat and carries neither fireflies
                // nor edges; counting it would only dilute the rate.
                // Same test `shownGrain` applies, same reason.
                guard max(c, high) >= 12 else { continue }
                n += 1
                if c > high + margin || c < low - margin { fireflies += 1 }
            }
        }
        Self.lastSpecklePixels = n
        return n > 0 ? Double(fireflies) * 1000 / Double(n) : nil
    }

    /// How many pixels the last `shownSpeckle` measured over.
    nonisolated(unsafe) public static var lastSpecklePixels = 0

    func tracedTarget(width: Int, height: Int) throws -> MTLTexture {
        if let t = liveTracedTarget, t.width == width, t.height == height {
            return t
        }
        let t = try texture(RayTracedTierC.outputFormat, width, height,
                            usage: [.shaderWrite, .shaderRead])
        liveTracedTarget = t
        return t
    }

    func liveDirectTarget(width: Int, height: Int) throws -> MTLTexture {
        if let t = liveDirect, t.width == width, t.height == height {
            return t
        }
        let t = try texture(RayTracedTierC.outputFormat, width, height,
                            usage: [.shaderWrite, .shaderRead])
        liveDirect = t
        return t
    }

    /// **WHERE THE TRACED FRAME SAYS THE FIGURE IS**, as a fraction of the
    /// frame: the average position of every pixel whose first ray met a
    /// surface, with the count behind it.
    ///
    /// For `--dragtest`. `liveAtomCentroid` reads ids only the rasteriser
    /// writes, and a traced drag rasters nothing, so while the figure is
    /// being turned that buffer is a picture of where it was. This is the
    /// tracer's own first-hit guide for the frame just drawn. A fraction and
    /// not pixels, because the frame's resolution changes under a drag and
    /// the question is where the figure is on the glass.
    ///
    /// One readback of a float texture the size of the window: an
    /// instrument, and never called by the app.
    public func liveTracedCentroid() -> (x: Double, y: Double, count: Int)? {
        guard let tex = liveAlbedo, tex.width > 0, tex.height > 0
        else { return nil }
        let w = tex.width, h = tex.height
        var raw = [UInt16](repeating: 0, count: w * h * 4)
        raw.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 8,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        var sx = 0.0, sy = 0.0, n = 0
        for y in 0..<h {
            for x in 0..<w {
                // The guide's w is the first hit's distance, negative where
                // the ray met nothing.
                guard Float16(bitPattern: raw[(y * w + x) * 4 + 3]) >= 0
                else { continue }
                sx += Double(x) + 0.5; sy += Double(y) + 0.5; n += 1
            }
        }
        guard n > 0 else { return nil }
        return (sx / Double(n) / Double(w), sy / Double(n) / Double(h), n)
    }

    /// **WHERE THE FIGURE REACHES, in the same 0…1 space as the centroid.**
    ///
    /// The centroid answers "is the subject roughly middled", which is a
    /// proxy, and on an asymmetric subject it is a poor one: the pixel mass
    /// of a spike trimer sits 79 pt from the middle of the canvas and moves
    /// 50 pt through a turn without one pixel leaving the frame. Marc's
    /// ruling of 2026-12-10 is about CLIPPING — frame so that no rotation
    /// can cut the figure — and that is a question about the edges, not the
    /// middle. This answers it directly.
    ///
    /// `nil` where nothing is traced, which is the same "not measured" the
    /// centroid reports and must not read as "nothing is clipped".
    public func liveTracedBounds()
        -> (minX: Double, minY: Double, maxX: Double, maxY: Double)? {
        guard let tex = liveAlbedo, tex.width > 0, tex.height > 0
        else { return nil }
        let w = tex.width, h = tex.height
        var raw = [UInt16](repeating: 0, count: w * h * 4)
        raw.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 8,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        var lox = w, loy = h, hix = -1, hiy = -1
        for y in 0..<h {
            for x in 0..<w {
                guard Float16(bitPattern: raw[(y * w + x) * 4 + 3]) >= 0
                else { continue }
                if x < lox { lox = x }
                if x > hix { hix = x }
                if y < loy { loy = y }
                if y > hiy { hiy = y }
            }
        }
        guard hix >= 0 else { return nil }
        return (Double(lox) / Double(w), Double(loy) / Double(h),
                Double(hix + 1) / Double(w), Double(hiy + 1) / Double(h))
    }

    /// **WHAT COLOUR THE GROUND IS IN THE FRAME JUST TRACED.**
    ///
    /// The trace kernel writes `gAlbedo = (ground, -1)` for a first ray
    /// that met nothing, so a corner of the albedo guide is the ground the
    /// picture on screen was made against — not the ground the app would
    /// use if it traced again, which is the distinction the check needs.
    ///
    /// For `--interactiontest`. The accumulator's own target is
    /// `.private` and cannot be read back at all; this guide is the same
    /// shared texture `liveTracedCentroid` reads.
    public func liveGroundCorner() -> (r: Double, g: Double, b: Double)? {
        guard let tex = liveAlbedo, tex.width >= 64, tex.height >= 64
        else { return nil }
        // **PIXELS THE TRACER ITSELF CALLED GROUND**, not pixels in a
        // corner.
        //
        // This read the top-left 16×16 and trusted it, "because the
        // figure is framed in the middle of the visible canvas". That is
        // true on load and says nothing about where the camera is by the
        // eighteenth check: the zoom check before it leaves the figure
        // magnified, and a kinase that now loads N-lobe up starts from a
        // different distance, so the same zoom ended with the molecule
        // over the corner. The check then compared the molecule with
        // itself, found it unchanged, and reported that the canvas had
        // not repainted — a true statement about the wrong pixels.
        //
        // `gAlbedo.w` is -1 where the first ray met nothing and the hit
        // distance where it met something, so the ground is not a guess.
        // **AND THE GROUND IS WHEREVER THE GROUND IS.**
        //
        // The paragraph above moved this off "a corner" and onto "pixels
        // the tracer called ground", and then read those pixels out of
        // the top-left 64 × 64 anyway. On 2026-12-07 the figure covered
        // that block by the eighteenth check and the whole thing returned
        // nil, which the harness reports as *"nothing is accumulated, so
        // there is no settled image to read"* — an accusation about the
        // accumulator, which was fine, caused by where the molecule
        // happened to sit. A message that names the wrong cause is worse
        // than no message: it sends the next reader to the wrong file,
        // and it sent me there for twenty minutes.
        //
        // So the whole frame is scanned and every ground pixel in it is
        // averaged. There is no position a figure can take that makes
        // this read the wrong pixels, and nil now means what it says:
        // the frame is ALL figure, or there is no frame.
        let w = tex.width, h = tex.height
        var raw = [UInt16](repeating: 0, count: w * h * 4)
        raw.withUnsafeMutableBytes {
            tex.getBytes($0.baseAddress!, bytesPerRow: w * 8,
                         from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        var r = 0.0, g = 0.0, b = 0.0, count = 0.0
        for i in 0..<(w * h) {
            guard Float(Float16(bitPattern: raw[i * 4 + 3])) < 0 else {
                continue
            }
            r += Double(Float16(bitPattern: raw[i * 4]))
            g += Double(Float16(bitPattern: raw[i * 4 + 1]))
            b += Double(Float16(bitPattern: raw[i * 4 + 2]))
            count += 1
        }
        // Nothing in the whole frame is ground. Nil, which the caller
        // reports as INCONCLUSIVE — the one answer that is neither a
        // false pass nor a false failure.
        guard count >= 64 else { return nil }
        return (r / count, g / count, b / count)
    }

    /// The three textures the live denoiser needs, at the drawable's size.
    private func liveGuides(width: Int, height: Int) throws
        -> (normal: MTLTexture, albedo: MTLTexture, scratch: MTLTexture) {
        if let n = liveNormal, let a = liveAlbedo, let s = liveScratch,
           liveFiltered?.width == width,
           n.width == width, n.height == height {
            return (n, a, s)
        }
        let f = RayTracedTierC.outputFormat
        let n = try texture(f, width, height, usage: [.shaderWrite, .shaderRead])
        let a = try texture(f, width, height, usage: [.shaderWrite, .shaderRead])
        let s = try texture(f, width, height, usage: [.shaderWrite, .shaderRead])
        liveNormal = n; liveAlbedo = a; liveScratch = s
        liveGuidesCentred = false
        liveFiltered = try texture(f, width, height,
                                   usage: [.shaderWrite, .shaderRead])
        return (n, a, s)
    }

    private func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int,
                         usage: MTLTextureUsage) throws -> MTLTexture {
        let d = MTLTextureDescriptor()
        d.pixelFormat = format
        d.width = w
        d.height = h
        d.usage = usage
        // Shared so the CPU can read the pixels back without a blit, same
        // unified-memory argument as the geometry buffers.
        d.storageMode = .shared
        // **TIMED, BECAUSE A RESOLUTION CHANGE ALLOCATES HERE** — on the
        // actor that draws. A `.shared` 2880x1800 target is 83 MB and this
        // path makes several.
        //
        // **IT IS NO LONGER A DRAG THAT CAUSES ONE.** This said "a drag
        // renders at 0.7x and a still frame at full, so the frame the hand
        // lets go on asks for new textures at the new size", and that
        // stopped being true when the tiers gave up trading pixels:
        // `RenderTier.resolutionScale` is 1.0 for interactive, settled and
        // publication alike, and `MetalLayerHost.resolutionScale` only
        // changes when `--dragtest`'s `holdScale` changes it on purpose.
        // So the release does NOT pay for a reallocation, and the 48 ms the
        // main actor spends not waking after one is still unexplained — but
        // it is not this, and this comment said it was.
        return try ImpostorRenderer.cpuTimed("texture \(w)x\(h)") {
            guard let t = device.makeTexture(descriptor: d) else {
                throw GPUError.allocationFailed(bytes: w * h * 4)
            }
            return t
        }
    }
    /// The draw sequence, extracted so the offscreen path and the on-screen
    /// path share ONE copy of it.
    ///
    /// Two copies would be two places to get the pipeline order, the buffer
    /// indices or the instance arithmetic wrong — and the on-screen one is the
    /// copy nobody would notice was wrong, because no test reads a window.
    /// The three scene pipelines for `format`, building them the first
    /// time a frame needs that format.
    ///
    /// Not a dictionary: there are exactly two formats, the drawable's and
    /// the accumulation target's, and naming them is clearer than a lookup
    /// that can miss.
    private func pipelines(for format: MTLPixelFormat) throws
        -> (impostor: MTLRenderPipelineState,
            cylinder: MTLRenderPipelineState,
            ribbon: MTLRenderPipelineState,
            mesh: MTLRenderPipelineState) {
        if format == Self.colourFormat {
            return (pipeline, cylinderPipeline, ribbonPipeline, meshPipeline)
        }
        if let built = hdrPipelines { return built }
        var made: [MTLRenderPipelineState] = []
        for d in pipelineDescriptors {
            d.colorAttachments[0].pixelFormat = format
            made.append(try device.makeRenderPipelineState(descriptor: d))
        }
        // Put the descriptors back, so a later build for the drawable's
        // format is not quietly given the accumulation target's.
        for d in pipelineDescriptors {
            d.colorAttachments[0].pixelFormat = Self.colourFormat
        }
        let built = (made[0], made[1], made[2], made[3])
        hdrPipelines = built
        return built
    }

    private func encodeScene(into enc: MTLRenderCommandEncoder,
                             geometry: GPUGeometry, bonds: BondGeometry?,
                             ribbon: RibbonMesh?,
                             instances: InstanceTransforms?,
                             uniforms: inout CameraUniforms,
                             instanceCount: Int,
                             // The format of the thing being rendered INTO,
                             // which is the drawable's or the accumulation
                             // target's. A pipeline built for the wrong one
                             // is undefined behaviour, and looked like a
                             // magenta flash.
                             format: MTLPixelFormat) {
        guard let pipes = try? pipelines(for: format) else { return }
        enc.setRenderPipelineState(pipes.impostor)
        enc.setDepthStencilState(depthState)
        enc.setVertexBuffer(geometry.positionRadius, offset: 0, index: 0)
        enc.setVertexBuffer(geometry.colourIndex, offset: 0, index: 1)
        enc.setVertexBuffer(geometry.visibility, offset: 0, index: 2)
        // BUFFER 6 — the selection bitmask. The vertex stage grows a selected
        // atom's radius and the fragment stage paints the difference as a rim,
        // so this must be bound on every path that draws impostors or the
        // shader reads past the end of nothing.
        enc.setVertexBuffer(geometry.selection, offset: 0, index: 6)
        // The marking pass needs the same buffer after this encoder ends.
        markingSelection = geometry.selection
        enc.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride,
                           index: 3)
        enc.setFragmentBuffer(geometry.colourIndex, offset: 0, index: 1)
        // §7's honesty texture. Bound at every site the colour buffer is,
        // because a fragment shader that reads an unbound buffer does not
        // fail — it reads whatever was last there, and the flags would be
        // someone else's bytes.
        enc.setFragmentBuffer(geometry.honesty, offset: 0, index: 5)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride,
                             index: 3)
        enc.setFragmentTexture(palette, index: 0)
        if let instances {
            enc.setVertexBuffer(instances.buffer, offset: 0, index: 4)
        } else {
            // A one-element identity, so the shader's buffer binding is always
            // valid without a branch in the pipeline.
            var identity = Transform.identity.matrix12
            enc.setVertexBytes(&identity, length: 48, index: 4)
        }
        if geometry.atomCount > 0 {
            // Four vertices per atom per instance. No index buffer, no geometry
            // upload, and one copy of the atom data however many times the
            // assembly repeats it.
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                               vertexCount: 4,
                               instanceCount: geometry.atomCount * instanceCount)
        }
        if let bonds, bonds.bondCount > 0 {
            enc.setRenderPipelineState(pipes.cylinder)
            enc.setVertexBuffer(bonds.endpoints, offset: 0, index: 0)
            enc.setVertexBytes(&uniforms,
                               length: MemoryLayout<CameraUniforms>.stride, index: 3)
            enc.setFragmentBuffer(bonds.colourIndex, offset: 0, index: 1)
            // **AND WHICH ATOM EACH HALF IS**, so the selection outline
            // runs along a bond. Without it the fragment wrote one
            // sentinel and `MarkingPass` read every bond as background.
            enc.setFragmentBuffer(bonds.atomIndex, offset: 0, index: 2)
            enc.setFragmentBytes(&uniforms,
                                 length: MemoryLayout<CameraUniforms>.stride, index: 3)
            enc.setFragmentTexture(palette, index: 0)
            // Bonds × assembly copies, for the same reason the ribbon needs
            // it: a sticks view of a tetramer was showing one copy's bonds.
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0,
                               vertexCount: 4,
                               instanceCount: bonds.bondCount * instanceCount)
        }
        if let ribbon, let vb = ribbon.vertices, let ib = ribbon.indices,
           ribbon.indexCount > 0 {
            enc.setRenderPipelineState(pipes.ribbon)
            // Bound to the FRAGMENT stage as well: the material is read
            // where the shading happens.
            enc.setFragmentBytes(&uniforms,
                                 length: MemoryLayout<CameraUniforms>.stride,
                                 index: 1)
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            enc.setVertexBytes(&uniforms,
                               length: MemoryLayout<CameraUniforms>.stride, index: 3)
            if let instances {
                enc.setVertexBuffer(instances.buffer, offset: 0, index: 4)
            } else {
                // The identity, so the shader needs no branch and a
                // single-copy structure takes the same path as an assembly.
                var identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
                enc.setVertexBytes(&identity, length: 48, index: 4)
            }
            // THE VERTEX STAGE NEEDS IT TOO, because the ribbon and the
            // surface look their colour up per vertex and interpolate the
            // COLOUR across the triangle. Interpolating the palette index
            // instead reads unrelated slots between the two ends; see
            // `RibbonOut.colour`.
            enc.setVertexTexture(palette, index: 0)
            enc.setFragmentTexture(palette, index: 0)
            // AND THE MESH ITSELF, to the fragment stage. It reads the three
            // vertex colours of the triangle it is shading and draws one
            // of them rather than a blend across the triangle, so a boundary
            // between two categories invents no third colour.
            // `RibbonOut.colour` has the whole argument, and
            // `ColourBoundary` which one and where.
            enc.setFragmentBuffer(ib, offset: 0, index: 5)
            enc.setFragmentBuffer(vb, offset: 0, index: 6)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: ribbon.indexCount,
                                      indexType: .uint32, indexBuffer: ib,
                                      indexBufferOffset: 0,
                                      instanceCount: instanceCount)
        }
        // **THE MAP, AS LINES, AFTER THE SOLID GEOMETRY.**
        //
        // Marc, 2026-12-13: *"The electron density should be a fine mesh,
        // not a surface, use pymol like defaults."*
        //
        // Same vertex buffer as the ribbon — the map's vertices were
        // appended into it — and a second index buffer that joins them
        // as edges instead of triangles. Its own pipeline because a map
        // is unlit and must not be picked; see `mesh_vertex`.
        //
        // Drawn LAST, and depth-tested like everything else, so a line
        // behind an atom is hidden by it. Drawing the map first would
        // work equally well on depth, but the order is what decides the
        // pixel where a line and a surface land on the same depth, and
        // a map line over the model is what a crystallographer expects
        // to see.
        if let ribbon, let vb = ribbon.vertices,
           let lb = ribbon.lineIndices, ribbon.lineIndexCount > 0 {
            enc.setRenderPipelineState(pipes.mesh)
            enc.setVertexBuffer(vb, offset: 0, index: 0)
            enc.setVertexBytes(&uniforms,
                               length: MemoryLayout<CameraUniforms>.stride,
                               index: 3)
            if let instances {
                enc.setVertexBuffer(instances.buffer, offset: 0, index: 4)
            } else {
                var identity: [Float] = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]
                enc.setVertexBytes(&identity, length: 48, index: 4)
            }
            enc.setVertexTexture(palette, index: 0)
            for pass in MeshStroke.passes(widthPixels: lineWidthPixels) {
                // Pixels to clip space: the viewport is two units wide.
                var stroke = MeshStroke.Uniform(
                    offset: SIMD2(pass.offset.x * 2 * uniforms.viewport.z,
                                  pass.offset.y * 2 * uniforms.viewport.w),
                    alpha: pass.alpha, pad: 0)
                enc.setVertexBytes(&stroke,
                                   length: MemoryLayout<MeshStroke.Uniform>
                                       .stride, index: 5)
                enc.drawIndexedPrimitives(type: .line,
                                          indexCount: ribbon.lineIndexCount,
                                          indexType: .uint32,
                                          indexBuffer: lb,
                                          indexBufferOffset: 0,
                                          instanceCount: instanceCount)
            }
        }
    }

    /// Draws the scene straight into a drawable, with NO READBACK.
    ///
    /// `render(...)` returns a `Frame` of CPU arrays, which is what picking and
    /// the tests need and exactly what a viewport must not do: a `getBytes`
    /// round trip per frame would spend the entire 8.3 ms tier A budget moving
    /// pixels the GPU already had. So the on-screen path binds the drawable's
    /// own texture as the colour attachment and never touches the CPU.
    ///
    /// This is the bridge the app needed and the reason it belongs here rather
    /// than in a view: a view reaching into the render graph would become a
    /// second place deciding what gets drawn, and the first thing it would get
    /// wrong is the depth state that keeps early-Z alive.
    /// Built once on first use.
    ///
    /// `nonisolated(unsafe)` for the same reason `gpuTimeSink` is: the
    /// drawable path runs on the display link's thread and there is exactly
    /// one of it. A lock here would serialise a frame against nothing.
    nonisolated(unsafe) static var colourVisionPass: ColourVisionPass?
    nonisolated(unsafe) static var markingPass: MarkingGPUPass?
    nonisolated(unsafe) static var markingPassRefused = false

    /// The selection bitmask the marking pass reads, kept here because the
    /// pass runs after the scene's encoders have gone out of scope. Set
    /// wherever the geometry is bound, so it is the same buffer the vertex
    /// stage was given and cannot be a frame behind it.
    var markingSelection: MTLBuffer?

    public func draw(into drawable: CAMetalDrawable,
                     geometry: GPUGeometry, bonds: BondGeometry? = nil,
                     ribbon: RibbonMesh? = nil,
                     instances: InstanceTransforms? = nil,
                     camera: Camera, clear: MTLClearColor,
                     accumulation: AccumulationPass? = nil,
                     sampleIndex: Int = 0,
                     surface: SurfaceRaymarch? = nil,
                     surfaceUniforms: SurfaceRaymarch.Uniforms = .init(),
                     /// Shows the viewport as a colour-blind reader sees it.
                     /// A LENS, not a change to the figure — see the pass.
                     colourVision: ColourVision? = nil,
                     /// **§6's named material and light rig, on the LIVE path.**
                     ///
                     /// The offscreen `render` has taken both since task 4.14
                     /// and this one took neither, so the eight materials and
                     /// the light rigs worked in `gawp-cli` and did nothing in
                     /// the viewport: `use the Glass style` parsed, round
                     /// tripped, wrote a card, and the picture on screen was
                     /// matte with a three-point rig whatever anyone asked.
                     ///
                     /// §7's promise is "what you compose is what exports",
                     /// and it was false for every material in the language:
                     /// the export honoured them and the screen did not.
                     material: Material = .matte,
                     lighting: Lighting = .threePoint,
                     /// A surface to draw transparently, and its alpha.
                     /// Kept out of `ribbon` for the same reason as in
                     /// `render`: that mesh is the opaque pass.
                     transparent: (RibbonMesh, Float)? = nil,
                     /// **THE OTHER STRUCTURES, drawn into the SAME pass.**
                     ///
                     /// `gawp-cli` composites multi-structure figures by
                     /// rendering each member to its own frame and merging
                     /// by depth on the CPU, which is exact and costs a full
                     /// frame per member. The live viewport cannot pay that
                     /// sixty times a second — and does not need to: the
                     /// depth buffer merges opaque geometry in hardware, so
                     /// the peers are encoded after the current member in
                     /// one pass and the result is the image the CPU merge
                     /// would have produced.
                     ///
                     /// Each carries its own instance transform, which is
                     /// where an alignment rides. Nothing mutates a
                     /// structure, so `unalign` stays a deletion.
                     peers: [(geometry: GPUGeometry, bonds: BondGeometry?,
                              ribbon: RibbonMesh?,
                              instances: InstanceTransforms?)] = [],
                     /// **FALSE WHEN THE FRAME IS ONLY WANTED FOR ITS IDS.**
                     ///
                     /// Picking reads the id buffer this pass writes and a
                     /// traced frame writes none, so a traced viewport has to
                     /// raster now and then. Presenting that frame showed one
                     /// rastered picture in the middle of a run of traced
                     /// ones, a flash at every settle. Unpresented, the pass
                     /// leaves its ids behind and the traced frame encoded
                     /// after it covers the same drawable before it is shown.
                     present: Bool = true)
        throws {
        let width = drawable.texture.width, height = drawable.texture.height
        let instanceCount = instances?.count ?? 1

        // TIER B. When an accumulation pass is supplied the scene is rendered
        // into an offscreen float target, mixed into the running mean, and the
        // mean is blitted to the drawable. §2: "the image visibly settles over
        // ~20 frames rather than showing a preview-quality placeholder."
        //
        // Without one, nothing changes: tier A still draws straight into the
        // drawable, which is what the 8.3 ms budget is measured against and
        // what a drag must never pay extra for.
        let jitter = accumulation == nil ? SIMD2<Float>.zero
            : AccumulationPass.jitter(sampleIndex) * SIMD2(2 / Float(width),
                                                           2 / Float(height))

        // A fresh depth texture per drawable size. The drawable supplies colour
        // only; depth is ours, and it must match the drawable's dimensions or
        // the pass is invalid.
        let depthTex = try texture(Self.depthFormat, width, height,
                                   usage: [.renderTarget])

        let sceneTarget: MTLTexture = accumulation == nil
            ? drawable.texture
            : try texture(AccumulationPass.format, width, height,
                          usage: [.renderTarget, .shaderRead])

        // **THE LIVE PASS WRITES THE ID BUFFER TOO.**
        //
        // `Picking.swift` opens by stating the design: "Picking reads the ID
        // buffer the frame already wrote. That is the whole design." The
        // offscreen path did that. The live viewport never did — it bound
        // attachment 0 alone — so a click could read nothing, and the app
        // compensated by rendering the ENTIRE SCENE a second time, at full
        // resolution, to find one pixel.
        //
        // That second render shares this renderer and its command queue with
        // the frame already in flight, which is what Marc reported: "the
        // canvas flashes magenta... when I click on a residue or water". It
        // is also why clicking a large structure hitches.
        //
        // One attachment, reused across frames at the drawable's size, and
        // picking becomes the texture read it was always documented to be.
        if liveIDTexture?.width != width || liveIDTexture?.height != height {
            liveIDTexture = try texture(Self.idFormat, width, height,
                                        usage: [.renderTarget, .shaderRead])
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = sceneTarget
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = clear
        pass.colorAttachments[1].texture = liveIDTexture
        pass.colorAttachments[1].loadAction = .clear
        pass.colorAttachments[1].storeAction = .store
        pass.colorAttachments[1].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depthTex
        pass.depthAttachment.loadAction = .clear
        // **STORED WHEN SOMETHING READS IT AFTER THIS PASS.**
        //
        // `dontCare` leaves the contents undefined once the encoder ends,
        // and the accumulation pass that follows never looked at depth.
        // The transparency pass does: it tests transparent fragments
        // against the opaque depth so a surface cannot show through the
        // cartoon in front of it. Reading an undefined buffer rejected
        // every fragment, so the viewport drew no surface at all while
        // the exports drew it correctly — with the mesh, the alpha, both
        // pipelines and both attachment formats all verified present and
        // right first. Measured from the app's own log, not reasoned out.
        pass.depthAttachment.storeAction =
            transparent == nil ? .dontCare : .store
        pass.depthAttachment.clearDepth = 1.0

        var uniforms = CameraUniforms(camera: camera, width: width,
                                      height: height,
                                      atomCount: geometry.atomCount,
                                      instanceCount: instanceCount,
                                      jitter: jitter,
                                      material: TierAAppearance(
                                          approximating: material),
                                      lighting: lighting,
                                      boundaryAA: boundaryAA,
                                      seamBand: seamBand)

        PassTimer.current?.attach("raster present", to: pass)
        guard let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else {
            throw RenderError.noCommandQueue
        }
        encodeScene(into: enc, geometry: geometry, bonds: bonds,
                    ribbon: ribbon, instances: instances,
                    uniforms: &uniforms, instanceCount: instanceCount,
                    format: sceneTarget.pixelFormat)
        // **THE OTHER STRUCTURES, into the SAME pass.**
        //
        // Sharing the depth buffer is what makes this correct: each peer is
        // opaque, so the nearer fragment wins per pixel and the result is
        // the image the CLI's CPU merge produces a frame at a time. An
        // aligned member brings its own instance transform, which is where
        // the superposition lives — no coordinate is moved.
        for peer in peers {
            encodeScene(into: enc, geometry: peer.geometry,
                        bonds: peer.bonds, ribbon: peer.ribbon,
                        instances: peer.instances, uniforms: &uniforms,
                        instanceCount: peer.instances?.count ?? 1,
                        format: sceneTarget.pixelFormat)
        }
        // AFTER the atoms, into the same pass, sharing the same depth buffer.
        // A separate pass would need the depth texture carried across and
        // would lose the one guarantee that matters here: a ligand inside a
        // pocket is occluded by the surface around it, and the surface is
        // occluded by anything in front of it, because both wrote depth.
        surface?.encode(into: enc, camera: camera, width: width,
                        height: height, uniforms: surfaceUniforms,
                        // The live pass renders into the drawable or the
                        // accumulation target, and the surface pipeline
                        // must match whichever it is.
                        format: sceneTarget.pixelFormat)
        enc.endEncoding()

        // **AND THE TRANSPARENT SURFACE, IN THE VIEWPORT TOO.**
        //
        // Before the accumulation pass, which averages samples of a
        // finished frame: the surface belongs IN the frame, not over its
        // average. Encoded into `cmd`, so it costs one more pass and not
        // two blocking submissions — the viewport has 16.7 ms.
        //
        // This is the path the defect was photographed on: the app showed
        // `show the protein as surface, 50% transparent` as a solid blob
        // with "in force: the protein as surface" in the panel beside it.
        // Wiring only the export paths would have left the picture on
        // screen disagreeing with the file written from it, which is the
        // failure this repository makes most often.
        if let (clear, alpha) = transparent, alpha > 0, alpha < 1,
           let pass = try? transparencyPass() {
            let targets = try oitTargets(width: sceneTarget.width,
                                         height: sceneTarget.height,
                                         pass: pass)
            if try pass.accumulate(
                mesh: clear, alpha: alpha, uniforms: &uniforms,
                palette: palette, instances: instances?.buffer,
                instanceCount: instances?.count ?? 1, depth: depthTex,
                into: targets, in: cmd) {
                try pass.resolve(accumulation: targets.accumulation,
                                 revealage: targets.revealage,
                                 into: sceneTarget, in: cmd)
            }
        }

        if let accumulation {
            let mean = try accumulation.accumulate(sceneTarget, in: cmd)
            // **A FULL-SCREEN PASS, NOT A BLIT.**
            //
            // This was `blit.copy`, justified in a comment as "the formats
            // differ but the dimensions match, and a blit costs no
            // pipeline state". A Metal blit REQUIRES matching pixel
            // formats and does not convert — the accumulation target is
            // `rgba16Float` and the drawable is `bgra8Unorm`. The
            // validation layer says so in one line, and without it the
            // behaviour is undefined: the screen flashed magenta after a
            // rotation, because accumulation starts when the camera stops.
            try accumulation.resolve(mean, onto: drawable.texture, in: cmd)
        }
        // Presented on the command buffer, not after waiting for it: waiting
        // would serialise the CPU against the GPU and give up the triple
        // buffering task 2.1 exists for.
        // GPU TIME, not frame rate.
        //
        // A 60 Hz display makes every workload that fits report 60 fps, so
        // "2M atoms at 60 fps" says only that the frame cost under 16.6 ms —
        // it cannot confirm or refute §2's 8.3 ms budget. The command
        // buffer's own GPU timestamps can, and they cost nothing when nobody
        // is listening.
        // THE COLOUR-BLINDNESS CHECK, ON THE DRAWABLE ONLY.
        //
        // `STYLE.md` §9's toggle: one shader pass, applied after everything
        // else so it sees exactly what the viewer sees. It is deliberately
        // on this path and no other — an exported file that had been quietly
        // simulated would carry colours nobody chose, which is far worse
        // than having no check at all.
        // **THE SELECTION OUTLINE**, over everything and before the
        // colour-blindness check, so a dichromat sees exactly what a viewer
        // sees. See `MarkingPass.swift` for the rule and where it came from.
        //
        // The ID buffer this reads is the one the live pass has just
        // written, which is also the one a click and a lasso read — so what
        // is outlined and what is picked cannot disagree.
        if let idTex = liveIDTexture, let selection = markingSelection {
            if Self.markingPass == nil, !Self.markingPassRefused {
                // **NOT `try?`.** A pass that fails to compile and says
                // nothing is this project's commonest defect wearing a
                // different hat: the selection would simply never be
                // outlined, with no error anywhere. Once, loudly, then the
                // frame carries on without it.
                do {
                    Self.markingPass = try MarkingGPUPass(device: device)
                } catch {
                    Self.markingPassRefused = true
                    FileHandle.standardError.write(Data(
                        "marking  the selection outline did not compile: \(error)\n".utf8))
                }
            }
            Self.markingPass?.apply(
                to: drawable.texture, ids: idTex, selection: selection,
                scale: Marking.edgeScale
                    * max(1, Int(drawable.texture.width / max(width, 1))),
                in: cmd)
        }
        if let kind = colourVision {
            if Self.colourVisionPass == nil {
                Self.colourVisionPass = try? ColourVisionPass(device: device)
            }
            Self.colourVisionPass?.apply(kind, to: drawable.texture, in: cmd)
        }
        if let sink = Self.gpuTimeSink, present {
            cmd.addCompletedHandler { buffer in
                sink(buffer.gpuEndTime - buffer.gpuStartTime, 0)  // shows the mean; traces nothing
            }
        }
        if present { cmd.present(drawable) }
        cmd.commit()
    }

}

public enum RenderError: Error, CustomStringConvertible, Equatable {
    case noCommandQueue
    case shaderCompilation(String)
    case missingShaderFunction
    case noDepthState
    case noSharedEvent
    case gpu(String)

    public var description: String {
        switch self {
        case .noCommandQueue: "could not create a Metal command queue"
        // WHICH LIBRARY, AND THE COMPILER'S OWN WORDS.
        //
        // This said "the impostor shaders did not compile" for all three
        // libraries, and `String(describing:)` on the NSError Metal returns
        // prints almost nothing — so a ribbon-shader typo reported itself as
        // an impostor failure with no message. I spent two builds looking in
        // the wrong file.
        case .shaderCompilation(let m): "a Metal shader did not compile:\n\(m)"
        case .missingShaderFunction:
            "the shader library has no impostor_vertex/impostor_fragment"
        case .noDepthState: "could not create a depth-stencil state"
        case .noSharedEvent: "could not create an MTLSharedEvent for queue sync"
        case .gpu(let m): "the GPU reported an error: \(m)"
        }
    }

}

public extension ImpostorRenderer {

    /// **Path tracing in the LIVE viewport, progressively.**
    ///
    /// `RenderTier` says tier C is "on export, <1 s, path traced", and that
    /// is where it stayed: `with shadows` traced a figure when you exported
    /// one and the thing on screen was raster the whole time. Marc asked for
    /// live ray tracing, and the machinery for it was already here —
    /// `RayTracedTierC.trace` does ONE SAMPLE PER CALL precisely so "tier
    /// B's accumulator owns the convergence", and tier B is the settled
    /// tier that already runs when the camera stops.
    ///
    /// So this is the settled tier with a different sample source. Dragging
    /// still rasters against §2's 8.3 ms budget, because a traced sample
    /// cannot be produced in 8.3 ms and a viewer you cannot turn around is
    /// not a viewer. Stop moving and the same image refines by tracing.
    ///
    /// The accumulator is SHARED with the raster path rather than a second
    /// one: `reset()` on camera movement is the one rule that must not have
    /// two implementations, or a traced image would keep averaging frames
    /// from a camera that has moved — which looks like smearing, and reads
    /// as a renderer bug rather than a stale accumulator.
    /// **SHOWS THE SETTLED TRACED IMAGE AGAIN, tracing nothing.**
    ///
    /// The live view traced only while the figure was still settling, and the
    /// frame after it settled fell through to the rasteriser — so the traced
    /// picture appeared, finished, and was immediately replaced by a rastered
    /// one. Every load behaved that way once `with shadows` became the
    /// default, which is what "ray tracing isn't working" looked like from
    /// outside: it worked, for twenty frames, and then was painted over.
    ///
    /// Keeping it on screen must not cost a sample a frame, or a settled
    /// figure would path-trace forever at 60 fps for an image that cannot
    /// improve. This resolves what `AccumulationPass` already holds.
    ///
    /// Returns false when there is nothing accumulated to show, so the caller
    /// can fall back rather than present an empty drawable.
    @discardableResult
    func presentTraced(into drawable: CAMetalDrawable,
                       accumulation: AccumulationPass,
                       outline: Bool = false,
                       colourVision: ColourVision? = nil) throws -> Bool {
        guard let mean = accumulation.settledImage,
              drawable.texture.width > 0, drawable.texture.height > 0,
              mean.width == drawable.texture.width,
              mean.height == drawable.texture.height else { return false }
        guard let cmd = queue.makeCommandBuffer() else {
            throw RenderError.noCommandQueue
        }
        // **AND IT FINISHES A FADE THAT IS STILL RUNNING.**
        //
        // Tracing stops at `denoiseShownBelow` samples, so the LAST
        // change a reader sees — the converged picture, with its
        // smoothing taken away — starts its fade on the final traced
        // frame and then has no traced frame left to finish on. Every
        // frame after it arrives here. Without this the screen would hold
        // whatever part-finished blend the fade had reached and stay
        // there, which is a worse artefact than the swap: a permanently
        // half-faded figure that no sample count explains.
        try presentFade(onto: drawable, fallback: mean,
                        in: cmd, through: accumulation)
        finishTraced(drawable, outline: outline, colourVision: colourVision,
                     in: cmd)
        // **A HELD FRAME REPORTS ITS COST TOO, which is almost none.**
        //
        // Only `draw` and `drawTraced` reported, so once a figure had
        // settled and was being re-presented — minutes at a time, the
        // commonest state the app is in — no new sample reached
        // `FrameCounter`. Its rolling median therefore kept the last
        // thirty TRACED frames for ever, and the GPU meter in the margin
        // sat at the cost of work that had stopped happening. Marc: "GPU
        // meter stays filled all the time, only labels change."
        //
        // A meter that cannot fall is not a meter. Re-presenting costs a
        // resolve and nothing else, so reporting it is what makes the
        // bar drop when the figure is done.
        if let sink = Self.gpuTimeSink {
            cmd.addCompletedHandler { buffer in
                sink(buffer.gpuEndTime - buffer.gpuStartTime, 0)  // shows the mean; traces nothing
            }
        }
        cmd.present(drawable)
        cmd.commit()
        return true
    }

    /// **WHAT THE RASTERISER PUTS ON TOP OF A LIVE FRAME, on a traced one.**
    ///
    /// The selection outline and the colour-vision check are applied to the
    /// drawable at the end of the raster `draw`, and only there. A traced
    /// frame went to the screen without either: no pink outline round the
    /// selection (Marc, 2026-12-01: *"the pink selection halo is
    /// missing"*), and a colour-vision simulation that was switched on and
    /// showed the figure unchanged. Both were invisible while tracing was
    /// opt-in and became every frame when it became the default — the same
    /// way the pick buffer and the bonds were found.
    ///
    /// `outline` is the CALLER'S statement that the id buffer describes
    /// this view. The outline is drawn from ids only the rasteriser writes,
    /// refreshed on the first still frame of a view, so while the camera is
    /// moving they are a picture of where the molecule was: the outline is
    /// left off for those frames rather than drawn in the wrong place, and
    /// comes back when the figure stops.
    func finishTraced(_ drawable: CAMetalDrawable, outline: Bool,
                      colourVision: ColourVision?,
                      in cmd: MTLCommandBuffer) {
        if outline, let idTex = liveIDTexture,
           let selection = markingSelection {
            if Self.markingPass == nil, !Self.markingPassRefused {
                do {
                    Self.markingPass = try MarkingGPUPass(device: device)
                } catch {
                    Self.markingPassRefused = true
                    FileHandle.standardError.write(Data(
                        "marking  the selection outline did not compile: \(error)\n".utf8))
                }
            }
            Self.markingPass?.apply(
                to: drawable.texture, ids: idTex, selection: selection,
                scale: Marking.edgeScale
                    * max(1, Int(drawable.texture.width
                                 / max(idTex.width, 1))),
                in: cmd)
        }
        if let kind = colourVision {
            if Self.colourVisionPass == nil {
                Self.colourVisionPass = try? ColourVisionPass(device: device)
            }
            Self.colourVisionPass?.apply(kind, to: drawable.texture, in: cmd)
        }
    }

    /// **ONE LIVE TRACED FRAME, as a texture**: trace a sample, accumulate
    /// it, and while the picture is still noisy reuse the last frame's and
    /// filter the result.
    ///
    /// Apart from `drawTraced` so that it can be measured. `drawTraced`
    /// needs a `CAMetalDrawable`, which only a window has, so nothing about
    /// what a moving frame LOOKS like could be asserted outside the app —
    /// and the filter's first test passed for a year on a filter that left
    /// frames further from the truth than it found them. `width` and
    /// `height` are the accumulator's size.
    ///
    /// `temporal: false` is the frame as it was before 2026-12-01, kept as
    /// a parameter because the test of the reuse is the difference.
    func tracedLiveFrame(tracer: RayTracedTierC,
                         camera: Camera,
                         accumulation: AccumulationPass,
                         sampleIndex: Int,
                         background: SIMD3<Float>,
                         bounces: Int = 2,
                         lighting: Lighting = .threePoint,
                         temporal: Bool = true,
                         /// The view is being turned, dragged or zoomed, so
                         /// this frame is one of a stream rather than a step
                         /// towards a converged picture. Only such a frame
                         /// subsamples its indirect light.
                         moving: Bool = false,
                         /// **THE DIRECT LIGHT EXACT AND UNFILTERED, the
                         /// bounced light carried and filtered.** `false` is
                         /// the frame 1.55 showed, kept for the same reason
                         /// as `temporal`: `MotionFlickerTests` is the
                         /// difference between the two.
                         split: Bool = true,
                         /// **WHETHER THIS FRAME REACHES THE SCREEN.**
                         /// A frame nobody sees does not need to be
                         /// smooth, and one that is held on screen for a
                         /// few hundred milliseconds does. See
                         /// `denoiseShownBelow`.
                         shown: Bool = false,
                         width: Int, height: Int,
                         in cmd: MTLCommandBuffer) throws -> MTLTexture {
        let target = try tracedTarget(width: width, height: height)
        // **DENOISE WHILE IT IS STILL NOISY, and not after.**
        //
        // Noise falls as 1/√N, so the first few samples are where a filter
        // earns its cost and a converged image is where it only costs
        // detail. Below the threshold the guides are written and the mean is
        // filtered; above it the picture is already clean and goes through
        // untouched.
        // The history is shown until the accumulator's own mean has as many
        // samples behind it as the history can hold; the guides are written
        // for as long as either the history or the filter wants them.
        // **AND, UNIFIED, FOR THE WHOLE OF THE SETTLE.** The two halves
        // go on being kept apart at rest, each as a running mean, so the
        // picture a drag was showing becomes the settled one sample by
        // sample and is never exchanged for another. See `unifiedSettle`.
        let unified = unifiedSettle && split && temporal
        let carried = split && temporal
            && (unified || sampleIndex + 1 < TemporalReuse.maxHistory)
        // **AND FOR A FRAME THAT IS BEING SHOWN**, which is the thing
        // the filter could not see.
        //
        // The denoiser is edge-stopped on normals and albedo, so with no
        // guides it cannot run at all — `tracedLiveFrame` returns the raw
        // mean before reaching it. Traced on 1UBQ: *"sample 17: guides
        // nil"*, and from there to convergence every shown step went
        // through untouched. That is why filtering them changed the grain
        // by nothing, twice: first with the true sample count, then with
        // the stop forced to its widest. Neither reached the filter.
        //
        // The guides cost a tracer output, which is why they stop at
        // eight. Nine extra frames carry them now — the ones
        // `RefinementSteps` puts on screen — and nothing else does.
        let noisy = sampleIndex < Self.denoiseBelow || carried
        let wanted = noisy || Self.shouldFilter(sampleIndex: sampleIndex,
                                                shown: shown)
        let guides = wanted ? try? liveGuides(width: width, height: height)
                            : nil
        // **A NEW SEED EVERY FRAME, not the accumulator's index.** The
        // sampler was seeded with `sampleIndex`, which is the accumulator's
        // count — and a moving frame resets the accumulator, so every frame
        // of a drag was sample zero and drew THE SAME random numbers at the
        // same pixels: a fixed pattern on the glass with the molecule
        // turning behind it, and consecutive frames whose noise was not
        // independent, which is what `TemporalReuse` needs it to be.
        //
        // What it is worth, measured with the seed put back to the index:
        // the last frame of a 0.5°/frame turn of 1UBQ as spheres is 1.51
        // from the converged image instead of 1.39, a cartoon 0.63 instead
        // of 0.60, a pan 1.17 instead of 1.13. Real and small: a moving
        // image slides under the fixed pattern and decorrelates most of it
        // without help.
        liveSeed &+= 1
        // **THE PHASE TURNS ONCE A FRAME, so a pixel that skipped its
        // bounce this frame traces it the next.** Four frames at 60 Hz is
        // 67 ms, well inside the sixteen frames of history the indirect is
        // carried for. At rest it is -1 and every pixel bounces.
        if moving { indirectPhase = (indirectPhase + 1) & 3 }
        let direct = guides != nil && temporal
            ? try? liveDirectTarget(width: width, height: height) : nil
        let centred = split && sampleIndex == 0
        // A still view filters and accumulates by its FIRST sample's
        // guides, which went through the centre of every pixel.
        let keepGuides = unified && sampleIndex > 0 && liveGuidesCentred
            && guides != nil
        if guides != nil, !keepGuides { liveGuidesCentred = centred }
        if let look = liveLook,
           look.0 != lighting || look.1 != background || look.2 != bounces {
            liveTemporal?.reset()
        }
        liveLook = (lighting, background, bounces)
        tracer.boundaryAA = boundaryAA
        tracer.trace(into: target, camera: camera, sampleIndex: sampleIndex,
                     bounces: bounces, seed: liveSeed,
                     // The first sample of a view, which is every frame of
                     // a moving one. See `trace(centred:)`.
                     centred: centred,
                     // A moving frame's shadows are the settled one's:
                     // spread over the lamp, and smoothed below.
                     softLamp: unified,
                     // Quarter-rate indirect, and only while moving: a
                     // settling or converged frame must trace what it
                     // always traced, or the picture Marc stops on is not
                     // the picture the references were taken from.
                     indirectPhase: moving ? indirectPhase : -1,
                     lighting: lighting,
                     background: background,
                     guides: guides.map { ($0.normal, $0.albedo) },
                     keepGuides: keepGuides,
                     direct: direct, seamBand: seamBand, in: cmd)
        // **AND WHAT EACH EDGE PIXEL REALLY HOLDS**, for the one sample
        // that goes through every pixel's centre. A still view keeps it
        // with the guides it was traced from, and lets go of it as its
        // own jittered samples take over.
        if let g = guides, !keepGuides {
            liveCoverage = nil
            if coverageAA, unified, centred {
                if liveCoverageCodes?.width != width
                    || liveCoverageCodes?.height != height {
                    liveCoverageCodes = try? texture(
                        RayTracedTierC.coverageFormat, width, height,
                        usage: [.shaderWrite, .shaderRead])
                }
                if let codes = liveCoverageCodes {
                    liveCoverage = tracer.coverage(
                        normal: g.normal, albedo: g.albedo, into: codes,
                        camera: camera, in: cmd)
                }
            }
        }
        var mean = try accumulation.accumulate(target, in: cmd)
        guard let g = guides, let copy = liveFiltered else { return mean }
        if liveDenoiser == nil { liveDenoiser = try? Denoiser(device: device) }
        // **ON A COPY, NEVER ON THE ACCUMULATOR.** `accumulate` returns its
        // own persistent target — the running mean — and the denoiser
        // ping-pongs into whatever it is handed. See `liveFiltered`. The
        // same holds for the temporal history.
        func filtered(_ source: MTLTexture, perPixel: Bool) -> MTLTexture {
            guard let d = liveDenoiser else { return source }
            // Through `copyTexture`, which refuses a pair of formats a
            // blit cannot carry — the hazard this file once shipped.
            guard copyTexture(source, to: copy, in: cmd) else { return source }
            // THE ACCUMULATED MEAN, not the raw sample: the export's own
            // reason, that filtering each sample and averaging blurs the
            // detail n times while removing the noise once.
            // **THE STOP IS SIZED FOR THE GRAIN, NOT FOR THE COUNT, on a
            // frame that is being shown.**
            //
            // The denoiser narrows its colour stop as 1/√N, so by thirty
            // samples it passes the picture through all but untouched —
            // which is what `denoiseBelow = 8` records: *"past that the
            // stop is so narrow the pass does nothing but cost a frame's
            // worth of texture reads."* Filtering the shown frames with
            // their true count therefore changed nothing, measured: grain
            // 6.95, 6.15, 5.31, 4.25 before and after, to three figures.
            //
            // A frame held on screen is judged by eye, so it is filtered
            // as hard as the frame at `denoiseBelow` is — the widest stop
            // this filter was ever measured to be an improvement at.
            // **AND THEN IT LETS GO GRADUALLY, because switching a
            // filter off is something the eye sees.**
            //
            // Marc, of build 69: *"still flickers and jumps after rotation
            // stops"*. This line was the jump. A shown frame was filtered
            // at `denoiseBelow`'s strength for its whole life — the stop
            // never narrowed, however many samples were behind it — and
            // then at `denoiseShownBelow` the filter stopped running at
            // all. Measured on 1UBQ as grain: 3.64 at one sample, 3.19,
            // 3.16, 3.14, 3.07 as it settled, and **3.43 when it
            // finished**. The last thing a reader saw was the picture
            // getting worse, in one step, at the moment it was done.
            //
            // So the stop narrows towards the frame's true sample count
            // over the second half of the settle, and by the time the
            // filter is switched off it is already doing nothing. Squared,
            // so it stays wide for most of the way and gives up late: the
            // early steps are what `denoiseShownBelow` was raised for, and
            // they are unchanged.
            let forStop: Int
            if shown {
                let n = sampleIndex + 1
                // **AND THE TAPER HAS TO FINISH AT THE LAST STEP ANYONE
                // SEES, which is not where the filter stops running.**
                //
                // The first attempt at this faded from 64 to
                // `denoiseShownBelow`, squared so it gave up late. It
                // failed its own check — *"the image got WORSE as it
                // settled: 7.69 at 129 samples became 7.87 at 257"* — for
                // a reason the schedule makes obvious the moment it is
                // written down: `RefinementSteps` puts a frame on screen
                // when its sample count DOUBLES, so the steps are 65, 129,
                // 257, and the last one before the cutoff is 129. A taper
                // still doing real work at 129 has its whole remaining
                // strength removed in one visible step.
                //
                // So it finishes at 128. Past there the stop is the one
                // the sample count warrants, the extra strength is gone,
                // and switching the filter off at 256 removes something
                // that was already doing almost nothing.
                //
                // Below 64 nothing changes: that is the range the anti-
                // speckle work raised `denoiseBelow` for.
                let holdTo = Self.denoiseBelow * 8        // 64
                let fadedBy = Self.denoiseBelow * 16      // 128
                if n <= holdTo {
                    forStop = min(n, Self.denoiseBelow)
                } else if n >= fadedBy {
                    forStop = n
                } else {
                    let t = Double(n - holdTo) / Double(fadedBy - holdTo)
                    let widened = Double(Self.denoiseBelow)
                        + t * (Double(n) - Double(Self.denoiseBelow))
                    forStop = max(Self.denoiseBelow, Int(widened.rounded()))
                }
            } else {
                forStop = sampleIndex + 1
            }
            return d.denoise(copy, scratch: g.scratch,
                             normal: g.normal, albedo: g.albedo,
                             samples: forStop,
                             perPixelSamples: perPixel, in: cmd)
        }
        // **THE LAST FRAME'S PICTURE, WHERE IT IS STILL A PICTURE OF
        // THIS.** See `TemporalReuse`. It runs on every noisy frame so its
        // history never has a gap in it, and its result is SHOWN until the
        // accumulator's own mean has as many samples behind it as the
        // history can hold — which is every moving frame, since a moving
        // frame's mean is one sample, and the first few after the camera
        // stops. The hand-over is then between two images of about the same
        // quality rather than a drop back to one sample at the moment the
        // mouse is released.
        var blended: (picture: MTLTexture, indirect: MTLTexture,
                      direct: MTLTexture, shadow: MTLTexture)?
        if temporal, let direct {
            if liveTemporal == nil {
                liveTemporal = try? TemporalReuse(device: device,
                                                  precise: unified)
            }
            blended = liveTemporal?.blend(
                sample: target, direct: direct, guide: g.albedo,
                camera: camera, tracer: tracer, split: split,
                unified: unified, first: sampleIndex == 0,
                alongRay: rayReprojection, in: cmd)
        }
        if split {
            // **ONLY THE BOUNCED LIGHT IS FILTERED.** See `MovingFrame`:
            // the direct light is exact, and filtering it with the noise
            // is what made a moving figure flat.
            // **A SAMPLE NOBODY WILL SEE IS NOT FILTERED OR COMPOSED.**
            // It has gone into both histories above, which is all it was
            // for; `RefinementSteps` puts a settling picture up when its
            // count doubles and the caller says which those are. The first
            // sixteen are composed regardless, as they always were.
            if unified, blended != nil, !shown,
               sampleIndex + 1 >= TemporalReuse.maxHistory {
                return mean
            }
            if carried, let blended {
                if liveMoving == nil {
                    liveMoving = try? MovingFrame(device: device)
                }
                if unified, let d = liveDenoiser, let direct,
                   let s = try? liveShadowTextures(width: width,
                                                   height: height) {
                    // **THE SAME PICTURE, WITH MORE BEHIND IT.** The
                    // direct light is a running mean of exact samples and
                    // only its SHADOW is smoothed; the bounced light is a
                    // running mean too, filtered by a stop that narrows as
                    // each pixel's own count grows. Nothing is handed
                    // over, so there is no frame on which the picture is
                    // exchanged for a noisier one. The stair-blending lets
                    // go over the first sixteen samples, by which time the
                    // edges are the mean of sixteen jittered rays.
                    let out = d.live(
                        indirect: blended.indirect, scratch: g.scratch,
                        second: copy, normal: g.normal, albedo: g.albedo,
                        shadow: blended.shadow, shadowScratch: s.scratch,
                        shadowSecond: s.second, direct: blended.direct,
                        unshadowed: direct, shownDirect: s.shown,
                        view: Denoiser.View(camera: camera, height: height),
                        in: cmd)
                    let shownDirect = out.direct ?? blended.direct
                    liveParts = (shownDirect, blended.indirect, out.indirect,
                                 g.albedo)
                    let span = Float(TemporalReuse.maxHistory - 1)
                    if let whole = liveMoving?.compose(
                        direct: shownDirect, indirect: out.indirect,
                        edgeWeight: 1 - Float(sampleIndex) / span,
                        coverage: coverageAA ? liveCoverage : nil,
                        ground: background,
                        in: cmd) {
                        return whole
                    }
                }
                let smooth = filtered(blended.indirect, perPixel: true)
                liveParts = (blended.direct, blended.indirect, smooth, g.albedo)
                // **HAND OVER TO THE MEAN ACROSS THE WHOLE WINDOW, not on
                // one frame at the end of it.** 0 at the first sample of a
                // view — which is every frame of a drag — and 1 at the
                // last the history is carried for, so the frame after this
                // branch stops running shows the mean it had already very
                // nearly become. See `MovingFrame.compose`.
                let span = Float(TemporalReuse.maxHistory - 1)
                if let whole = liveMoving?.compose(
                    direct: blended.direct, indirect: smooth,
                    settled: mean, blend: Float(sampleIndex) / span,
                    in: cmd) {
                    return whole
                }
            }
            // The history is full, or could not be had: the mean, filtered
            // while it is still noisy enough for a filter to help.
            if Self.shouldFilter(sampleIndex: sampleIndex, shown: shown) {
                mean = filtered(mean, perPixel: false)
            }
            return mean
        }
        // THE FRAME AS 1.55 SHOWED IT: the whole picture through the filter.
        if let blended, sampleIndex + 1 < TemporalReuse.legacyHistory {
            return filtered(blended.picture, perPixel: true)
        }
        return Self.shouldFilter(sampleIndex: sampleIndex, shown: shown)
            ? filtered(mean, perPixel: false) : mean
    }

    func drawTraced(into drawable: CAMetalDrawable,
                    tracer: RayTracedTierC,
                    camera: Camera,
                    accumulation: AccumulationPass,
                    sampleIndex: Int,
                    background: SIMD3<Float>,
                    bounces: Int = 2,
                    lighting: Lighting = .threePoint,
                    outline: Bool = false,
                    colourVision: ColourVision? = nil,
                    /// **HOW MANY SAMPLES THIS FRAME CARRIES.**
                    ///
                    /// One is right while the camera is moving: the frame
                    /// has to land inside a display interval and a moving
                    /// camera resets the accumulator anyway. It is wrong
                    /// once the hand comes off. Measured on 1ATP, release
                    /// to convergence at one sample a frame took **3.70 s**
                    /// for 256 samples, and the denoiser stops at eight —
                    /// so about three and a half seconds of raw Monte
                    /// Carlo refining in full view, which is Marc's
                    /// "shimmers/speckles after movement is stopped".
                    ///
                    /// Several samples in one command buffer cost one
                    /// resolve and one present between them instead of
                    /// one each, and the viewport is idle while it
                    /// happens.
                    samplesThisFrame: Int = 1,
                    /// **WHETHER THIS FRAME GOES ON SCREEN.**
                    ///
                    /// A settling image shown every frame is a few percent
                    /// of pixels changing every frame, which is what reads
                    /// as crawling — measured on 1UBQ after a real
                    /// release, 6% of a patch still changing a second
                    /// afterwards. The samples are taken at the same rate
                    /// either way; what changes is that the drawable is
                    /// presented at doublings. See
                    /// `RefinementSteps.shows(from:to:)`, which the caller
                    /// asks. False leaves the previously presented frame
                    /// up, which is the whole point of it.
                    present: Bool = true,
                    /// **TRUE ONLY WHERE A FADE SHOULD START.**
                    ///
                    /// `RefinementSteps` says a visibly better picture
                    /// exists; `present` is also true on the frames that
                    /// merely carry a fade along. Keyed on the sample
                    /// count instead of this, the fade restarted every
                    /// frame — every traced frame changes the count — and
                    /// kept re-aiming at the newest unfiltered mean, which
                    /// put 6.73 grain on screen between two pictures that
                    /// measured 2.93 and 3.14.
                    newPicture: Bool = true) throws {
        let width = drawable.texture.width
        let height = drawable.texture.height
        guard width > 0, height > 0 else { return }
        guard let cmd = queue.makeCommandBuffer() else {
            throw RenderError.noCommandQueue
        }
        // **PER-PASS TIMING, FOR THIS FRAME ONLY.** Armed before the first
        // encoder and disarmed after the commit, so a frame rendered by
        // another path cannot attach to a timer it did not arm. The
        // instance is kept and reused: a counter sample buffer is a GPU
        // allocation and making one per frame would be its own cost.
        if Self.passTimingSink != nil {
            if passTimer == nil { passTimer = PassTimer(device: device) }
            passTimer?.beginFrame()
            PassTimer.current = passTimer
        }
        defer { PassTimer.current = nil }
        // **ONLY THE LAST SAMPLE OF THE BATCH IS THE ONE SHOWN.** The
        // earlier ones are intermediate states nobody sees, so they are
        // not worth filtering — see the loop below, which already resolves
        // only the last.
        var mean = try tracedLiveFrame(
            tracer: tracer, camera: camera, accumulation: accumulation,
            sampleIndex: sampleIndex, background: background,
            bounces: bounces, lighting: lighting,
            // **A MOVING FRAME, INFERRED RATHER THAN DECLARED.** The app
            // knows perfectly well whether the hand is on the figure, and
            // the honest signature takes it — but `GAWPApp`'s traced branch
            // sits inside a view body the type-checker already budgets to
            // the edge, and one more argument there made it give up on an
            // unrelated expression forty lines away. Twice, in two
            // different places.
            //
            // These two numbers say it anyway. A frame at sample 0 asking
            // for ONE sample is a frame of a stream: the accumulator was
            // reset because the camera moved, and `traceBatch` returns 1
            // only while the view is being turned or within a quarter
            // second of it stopping. The first frame after the hand lets go
            // matches too, and subsamples its indirect once out of the 256
            // samples that make the converged picture — which it then takes
            // from a history of the same geometry, so the picture Marc
            // stops on is the picture the references were taken from.
            moving: sampleIndex == 0 && samplesThisFrame == 1,
            shown: present && samplesThisFrame == 1,
            width: width, height: height, in: cmd)
        // The rest of this frame's batch, each one a further sample into
        // the same accumulator. Only the last mean is resolved, because
        // the earlier ones are intermediate states nobody sees.
        if samplesThisFrame > 1 {
            for extra in 1..<samplesThisFrame {
                mean = try tracedLiveFrame(
                    tracer: tracer, camera: camera,
                    accumulation: accumulation,
                    sampleIndex: sampleIndex + extra, background: background,
                    bounces: bounces, lighting: lighting,
                    shown: present && extra == samplesThisFrame - 1,
                    width: width, height: height, in: cmd)
            }
        }
        // **THE SAME FORMAT MISMATCH AS THE LIVE PATH HAD.** The ray
        // tracer accumulates into `rgba16Float` and the drawable is
        // `bgra8Unorm`, and a Metal blit does not convert. Found by the
        // test written for the live path, which read the whole file.
        // **EVERY FRAME IS PRESENTED. ONLY THE PICTURE HOLDS STILL.**
        //
        // The first form of this skipped `present` between doublings, and
        // it cost the heaviest case a fifth of its frame rate: 1UBQ's
        // surface fell from 59.1 to 54.6 frames a second with a 336 ms
        // worst frame, where it had been 33 ms. A drawable is taken from
        // the layer's pool of three whether or not it is presented, and an
        // unpresented one is only returned when the frame completes, so
        // the pool runs dry and `nextDrawable` waits — on the one scene
        // already spending 22 ms a frame, which is where starvation shows
        // first.
        //
        // So the drawable cycle is left exactly as it was and the IMAGE is
        // what repeats: the composed frame is kept, and between doublings
        // it is copied forward instead of a newer mean being resolved.
        // Same number of presents, same pacing, and the screen holds the
        // picture it was given until there is a visibly better one.
        if present {
            // **A NEW PICTURE ARRIVES OVER A FIFTH OF A SECOND, not in
            // one frame.** See `fadeSeconds`.
            //
            // A fade starts when the sample count behind the image
            // changes, which is what makes it a different picture. Frames
            // presented during a fade carry the same count and only move
            // `t` along, so re-presenting does not restart it.
            if newPicture {
                let first = lastPresentedSamples < 0
                lastPresentedSamples = sampleIndex + samplesThisFrame
                beginFade(to: mean, in: cmd)
                // Nothing to fade from on the first frame after a load:
                // the alternative is fading up from an undefined texture,
                // which is how a ghost of the previous structure gets on
                // screen.
                if first { fadeStartedAt -= Self.fadeSeconds }
            }
            try presentFade(onto: drawable, fallback: mean,
                            in: cmd, through: accumulation)
            // **THE TRACED FRAME'S GPU TIME, which nothing was measuring.**
            // The sink was attached to the raster pass alone, so
            // `--frametest` on a traced figure reported the median of the
            // one or two RASTER frames in the run and called it the
            // frame's cost. The 11 to 13 ms quoted against §2's budget in
            // 1.50 was that, and not a trace at all.
            finishTraced(drawable, outline: outline,
                         colourVision: colourVision, in: cmd)
            // **AND NOT WHILE THE CAMERA IS MOVING.** A moving camera
            // resets the accumulator every frame, so `sampleIndex` is 0
            // and a copy kept here could never be shown again — it would
            // be a full-screen blit per frame for nothing. Measured: with
            // the copy running on dragged frames too, 1UBQ's surface held
            // 55.9 fps with a 31.6 ms p95 against 59.1 and 16.9 without
            // it. The one scene already spending 22 ms a frame is where
            // an extra 41 MB of copy shows.
            if sampleIndex > 0 { keepShownTraced(drawable, in: cmd) }
            Self.framesFresh += 1
        } else if Self.countRepeat(copyShownTraced(onto: drawable, in: cmd)) {
            // Nothing kept yet — the first frame after a reset. It shows,
            // whatever the rule said, because the alternative is leaving
            // the view the camera has already left on screen.
            try accumulation.resolve(mean, onto: drawable.texture, in: cmd)
            finishTraced(drawable, outline: outline,
                         colourVision: colourVision, in: cmd)
            keepShownTraced(drawable, in: cmd)
        }
        if let sink = Self.gpuTimeSink {
            cmd.addCompletedHandler { buffer in
                sink(buffer.gpuEndTime - buffer.gpuStartTime, samplesThisFrame)
            }
        }
        // **THE FRAME IS CLOSED BEFORE THE COMMIT, and the handler reads
        // that frame and not whichever one is being encoded when it
        // fires.** The first version read the timer's current state from
        // inside the handler, by which time the next frame had already
        // claimed it.
        if let sink = Self.passTimingSink, let timer = passTimer,
           let timed = timer.closeFrame() {
            cmd.addCompletedHandler { buffer in
                sink(timer.spans(of: timed, since: buffer.gpuStartTime),
                     (buffer.gpuEndTime - buffer.gpuStartTime) * 1000)
            }
        }
        cmd.present(drawable)
        cmd.commit()
    }
}

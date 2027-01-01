// Task 4.13 — tier C, as `RENDERER.md` §1 and §2 specify it.
//
// §1: "Metal RT custom intersection functions over the analytic spheres tier A
// and B already use. One geometry, two renderers." That phrase is the whole
// design: the path tracer must not get its own tessellated copy of the
// molecule, because a tessellated sphere's silhouette is resolution-dependent
// and the exported figure would then differ from the settled image the user
// approved.
//
// So the acceleration structure is built from AXIS-ALIGNED BOUNDING BOXES, one
// per atom, and a custom intersection function does the ray-sphere algebra
// analytically. The spheres are perfect at any zoom, exactly as tier A's
// impostors are, and `IntersectionStrategy.analyticSpheres.sharesSceneData` is
// true because it genuinely does share the scene data.
//
// WHAT WAS HERE BEFORE: `PathTracer` is a cost model. It predicts milliseconds
// per sample and whether a budget is met, and traces nothing. The tier existed
// as arithmetic about a renderer that did not exist.

import Foundation
import Metal
import simd
import GAWPStyle

public final class RayTracedTierC {
    public static let outputFormat: MTLPixelFormat = .rgba16Float

    /// **WHERE TWO COLOURS MEET ON ONE SURFACE, THE LINE IS THE
    /// RASTERISER'S AND IS A PIXEL SOFT.** See `ColourBoundary`. `false`
    /// is the choice every build to 1.76 made: the corner with the largest
    /// weight, which on a triangle with two corners of one colour is not
    /// the rasteriser's line and draws a sawtooth a third of a mesh step
    /// deep. Kept because the test of one is the difference from the other.
    var boundaryAA = true

    private struct Uniforms {
        var inverseViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var params: SIMD4<Float>   // atomCount, sampleIndex, bounces, boundaryAA
        var light: SIMD4<Float>    // key: xyz WORLD direction, w softness
        var fill: SIMD4<Float>     // centred, indirect phase, soft lamp, sampler
        var rig: SIMD4<Float>      // key share, unused, rim, floor
        // **THE RIM LIGHT THE TRACER THREW AWAY.** `rig.z` carried the
        // intensity and NOTHING READ IT, while the raymarch path has a
        // third directional light and applies it. So every figure lost
        // its separation light the moment the camera settled and the
        // trace replaced the raster frame. xyz is a world direction, w
        // its share of the rig's budget.
        var rimLight: SIMD4<Float>
        var ground: SIMD4<Float>   // background rgb, w exposure
        var sky: SIMD4<Float>      // what a bounce that escapes collects
        /// **THE SOFT COLOUR BOUNDARY, x its width and y whether it is on.**
        ///
        /// The same pair `CameraUniforms.seam` carries, because the two
        /// tiers must switch it on together or they draw different
        /// pictures of the same figure — which is what
        /// `ColourBoundaryTests` exists to catch, and did.
        ///
        /// LAST in the struct, as the raster copy's is.
        var seam: SIMD4<Float> = .zero

        /// **WHETHER A SLAB IS CUTTING THE FIGURE OPEN, x = 1 or 0.**
        ///
        /// The kernel cannot work this out for itself. Its camera ray
        /// starts at the near plane — `inverseViewProjection` with z = 0 —
        /// so a slab is already baked into the origin and there is nothing
        /// left in the matrix that says a cut happened. What the kernel
        /// needs it for is the one test it must not get wrong by accident:
        /// a first hit whose facet faces AWAY from the eye is a cut face
        /// when the camera is inside the molecule, and the other side of a
        /// two-sided ribbon when it is not. Asking the camera is exact;
        /// inferring it from the geometry is a guess that would re-shade
        /// every strand's underside the day a mesh came out open.
        ///
        /// `ByteExactRenderTests` holds the other half of that: with no
        /// slab this is zero and the branch below is unreachable, so an
        /// unclipped figure renders byte for byte as it did.
        var slab: SIMD4<Float> = .zero

        /// **THE SLAB'S FRONT PLANE: xyz the view direction, w how far
        /// along it the plane sits from the eye.**
        ///
        /// A shadow ray needs it. See the kernel: the material the slab
        /// took OUT OF THE PICTURE was still stopping the light, so a
        /// cavity opened by `clip the view to 6 angstroms` was lit by
        /// nothing at all and came back black with fireflies on it —
        /// which is the speckle Marc photographed on 2026-12-28, and the
        /// half of it that painting the cut face flat did not touch.
        ///
        /// Zero with no slab, and every use of it is gated on `slab.x`,
        /// so an unclipped figure cannot move.
        var slabPlane: SIMD4<Float> = .zero
    }

    /// **THE RIG IS FIXED TO THE CAMERA, as the rasteriser's is.**
    ///
    /// The key is a VIEW-space direction, over the viewer's right shoulder
    /// like the one `RibbonMesh` and the impostor shader light with, and
    /// `trace` carries it into world space through the camera's orientation
    /// on every call.
    ///
    /// Until 2026-12-01 `trace` took `light: SIMD3(0.4, 0.8, 0.45)` and used
    /// it as a WORLD direction. The raster path lights in view space, so the
    /// two tiers disagreed about where the light was: turning a traced
    /// figure turned it under a lamp bolted to the coordinate frame, and any
    /// face pointing away from that lamp fell to the 12% floor. Marc:
    /// *"lighting seems to change on rotation, light in some orientations
    /// and darker looking in others"*. Measured on 1ATP as a cartoon on the
    /// dark ground, the same script at four quarter turns about y: the mean
    /// luma of the chain's pixels ran from 22.7 to 49.2 of 255, a factor of
    /// 2.2 between orientations. With the rig on the camera it is 110.8 to
    /// 118.4.
    /// Where a sample's random numbers come from.
    public enum Sampler: Sendable {
        /// A hash of the pixel and the sample index: white noise. What the
        /// tracer did until 2026-12-01, kept because the test of the other
        /// is the difference between them.
        case white
        /// A six-dimensional low-discrepancy sequence, rotated per pixel,
        /// for the pixel jitter, the shadow ray and the first bounce; white
        /// noise after that. Successive samples at a pixel then fill the
        /// lens, the light and the hemisphere evenly instead of clumping,
        /// so N of them are worth more than N independent ones — whether
        /// they are the accumulator's or six frames of a drag's history.
        case stratified
    }

    /// How much of a surface's colour a bounce carries on. The shader's
    /// `throughput *= albedo * 0.55` is this number.
    static let bounceAlbedo: Float = 0.55

    ///
    /// **THE KEY RAKES.** It stood at the rasteriser's (0.3, 0.5, 1.0), 30°
    /// off the line of sight, and a light that close to the eye hides its
    /// own shadows behind the things that cast them. A rasteriser has no
    /// shadows to hide, so the direction costs it nothing; a tracer gave
    /// away the one thing it is for. This is the same side — over the
    /// viewer's right shoulder — at 53°. The two tiers therefore differ in
    /// how steeply the key falls, and agree about where it comes from and
    /// that it turns with the camera.
    public static let keyDirection =
        simd_normalize(SIMD3<Float>(0.5, 0.7, 0.65))

    /// How bright an open surface facing the key is, as a multiple of the
    /// rig's budget of one. Chosen by looking at 1ATP as a cartoon and as a
    /// surface at 1.0, 1.35 and 1.6: at 1.0 the figure is muddy (mean luma
    /// 69 to 74 of a possible 153 for that chain's colour), at 1.6 the
    /// faces start to bleach, and 1.45 puts the 95th percentile at the
    /// colour's own brightness.
    static let exposure: Float = 1.45

    /// The part of the sky's share that reaches every hit regardless.
    static let floorShare: Float = 0.12

    /// A view-space direction, in the world the geometry is in.
    public static func worldDirection(_ viewSpace: SIMD3<Float>,
                                      camera: Camera) -> SIMD3<Float> {
        simd_normalize(simd_act(camera.orientation, viewSpace))
    }

    /// How many times `build` has run. A rebuilt tracer holds a different
    /// figure, and anything kept from frames of the old one — the temporal
    /// history — is not a picture of this one.
    public private(set) var buildCount = 0

    /// **HOW MANY TIMES THIS TYPE HAS COMPILED ITS SHADER.**
    ///
    /// `buildCount` counts geometry rebuilds, which are cheap and must
    /// happen on every figure-changing statement. This counts Metal
    /// LIBRARY COMPILES — ~1,200 lines of source and four compute
    /// pipelines, two with linked intersection functions — which must
    /// happen about once per device. Until 2026-12-28 every
    /// figure-changing statement did one, on the main thread, inside the
    /// draw loop: the beachball Marc reported that morning. A counter
    /// rather than a comment, because the difference between the two
    /// builds is invisible in a screenshot and a frame report shows only
    /// the total.
    nonisolated(unsafe) public static var librariesCompiled = 0

    /// How many traced frames carried a slab, and how many did not.
    ///
    /// **A CLIPPED FIGURE COMES OUT TWO WAYS, 2026-12-28.** On 1UBQ, one
    /// binary and one script give either grain 1.87 and no speckle, or
    /// grain ~4.5 with a field of red and blue fireflies over the cartoon
    /// inside the cut — the picture Marc sent. Both are path-traced to
    /// ~256 samples, so it is not a choice of renderer, and the kernel
    /// paints a cut face flat only when `u.slab.x > 0.5`.
    ///
    /// So the question is whether the frames in a bad run carried the
    /// slab at all. Counting is the way to find out; every guess before
    /// this one was wrong, including a confident one about the
    /// accumulator, which does reset because `Camera`'s own equality
    /// covers the slab.
    nonisolated(unsafe) public static var framesWithSlab = 0
    nonisolated(unsafe) public static var framesWithoutSlab = 0

    static func countSlab(_ has: Bool) -> Bool {
        if has { framesWithSlab += 1 } else { framesWithoutSlab += 1 }
        return has
    }

    /// **THE COMPILED HALF, KEPT; THE SCENE'S HALF, NEVER.**
    ///
    /// The first attempt at this kept the whole `RayTracedTierC` alive
    /// across statements, and `--interactiontest` caught it in one run:
    /// the clipped-surface check went from 0.4 fireflies per 1000 px to
    /// 5.0 while the unclipped figure was unchanged, so something this
    /// object carries and `build` does not reset was still describing the
    /// previous scene. (`functionTable.setBuffer` at index 1 is one
    /// candidate — it is written only inside the bond branch — but the
    /// measurement is the finding and the cause is not yet named.)
    ///
    /// So the object is still rebuilt per statement and every buffer,
    /// acceleration structure and function table in it is new. Only the
    /// library and the four pipelines are shared, and those are immutable
    /// once compiled: there is no scene state in them to carry over, so
    /// the pixels cannot move. That is the whole of the cost Fable's read
    /// of the stall paths put at 50–400 ms a statement.
    ///
    /// Keyed by device, because a pipeline belongs to the device that
    /// made it. Built on the main thread, in the draw loop, like
    /// everything else on this path.
    private struct Compiled {
        let library: MTLLibrary
        let pipeline: MTLComputePipelineState
        let coveragePipeline: MTLComputePipelineState
        let coverageFindPipeline: MTLComputePipelineState
        let coverageCountPipeline: MTLComputePipelineState
        let sphereFn: MTLFunction
        let cylinderFn: MTLFunction
    }
    nonisolated(unsafe)
    private static var compiled: [ObjectIdentifier: Compiled] = [:]
    /// **THE CACHE IS SHARED AND WAS NOT GUARDED.** Two tracers made at
    /// the same moment both found it empty, both compiled, and both wrote
    /// the dictionary: *-[NSTaggedPointerString count]: unrecognized
    /// selector*, an uncaught exception from inside `programs(for:)`.
    /// The app makes its tracers on one thread, so it showed only when
    /// three tests that trace the same scene started together
    /// (`OrthographicViewTests`, 2026-12-31). Held across the compile, so
    /// the second caller waits and takes the first one's programs.
    private static let compiledLock = NSLock()

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let functionTable: MTLIntersectionFunctionTable
    /// `coverage`'s own pipeline and table: a function table belongs to
    /// the pipeline that made it.
    private let coveragePipeline: MTLComputePipelineState
    private let coverageFindPipeline: MTLComputePipelineState
    private let coverageCountPipeline: MTLComputePipelineState
    private let coverageTable: MTLIntersectionFunctionTable
    private var structure: MTLAccelerationStructure?
    private var spheres: MTLBuffer?
    private var colours: MTLBuffer?
    private var paletteBuffer: MTLBuffer?

    /// **HOW MANY SAMPLES CAME BACK WITH A RADIANCE THAT IS NOT A NUMBER.**
    ///
    /// Four words, written by the kernel with atomics: total non-finite
    /// samples, and one each for the red, green and blue channel. A
    /// firefly is a large number and averages out; a NaN or an infinity
    /// does NOT — it poisons its pixel in the accumulator for every
    /// sample that follows, which is exactly what a speckle that 2048
    /// samples cannot remove looks like.
    private var faultBuffer: MTLBuffer?

    /// The four counts, read back from `faultBuffer`. Shared storage, so
    /// this is a frame or two behind: it is an instrument, not a gate.
    public var faultCounts: (total: Int, r: Int, g: Int, b: Int) {
        guard let f = faultBuffer else { return (0, 0, 0, 0) }
        let p = f.contents().bindMemory(to: UInt32.self, capacity: 8)
        return (Int(p[0]), Int(p[1]), Int(p[2]), Int(p[3]))
    }

    /// Palette slots the ribbon path asked for that the buffer does not
    /// hold, and slots that were not a number. See `faultBuffer`.
    public var slotFaults: (over: Int, nan: Int) {
        guard let f = faultBuffer else { return (0, 0) }
        let p = f.contents().bindMemory(to: UInt32.self, capacity: 8)
        return (Int(p[4]), Int(p[5]))
    }
    private var ribbonVertices: MTLBuffer?
    private var ribbonIndices: MTLBuffer?
    /// The per-type structures the instance structure is built over. Held
    /// because they must stay resident while the kernel traces.
    private var primitiveStructures: [MTLAccelerationStructure] = []
    private var instanceBuffer: MTLBuffer?
    /// Which instance each geometry became, or -1 when it is absent.
    private var bondInstance: Int32 = -1
    private var bondEndpoints: MTLBuffer?
    private var bondColours: MTLBuffer?
    public private(set) var bondCount = 0
    private var sphereInstance: Int32 = -1
    private var ribbonInstance: Int32 = -1
    public private(set) var atomCount = 0
    /// Traced ribbon triangles, for the caller to report alongside atoms.
    public private(set) var ribbonTriangles = 0

    public var isAvailable: Bool { structure != nil }

    /// Compiles the library and the four pipelines, or hands back the
    /// ones this device already has. See `compiled`.
    private static func programs(for device: MTLDevice) throws -> Compiled {
        compiledLock.lock()
        defer { compiledLock.unlock() }
        if let c = compiled[ObjectIdentifier(device)] { return c }
        librariesCompiled += 1
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let kernel = library.makeFunction(name: "trace"),
              let sphereFn = library.makeFunction(name: "sphereIntersection"),
              let cylinderFn = library.makeFunction(
                name: "cylinderIntersection"),
              let coverFn = library.makeFunction(name: "coverage"),
              let findFn = library.makeFunction(name: "coverageFind"),
              let countFn = library.makeFunction(name: "coverageCount")
        else { throw RayTraceError.unsupported }
        // The intersection function is linked into the pipeline, not called
        // from it: Metal RT dispatches it from inside the intersector when a
        // ray enters a bounding box.
        let linked = MTLLinkedFunctions()
        linked.functions = [sphereFn, cylinderFn]
        let desc = MTLComputePipelineDescriptor()
        desc.computeFunction = kernel
        desc.linkedFunctions = linked
        desc.threadGroupSizeIsMultipleOfThreadExecutionWidth = true
        let coverDesc = MTLComputePipelineDescriptor()
        coverDesc.computeFunction = coverFn
        coverDesc.linkedFunctions = linked
        coverDesc.threadGroupSizeIsMultipleOfThreadExecutionWidth = true
        let c = Compiled(
            library: library,
            pipeline: try device.makeComputePipelineState(
                descriptor: desc, options: [], reflection: nil),
            coveragePipeline: try device.makeComputePipelineState(
                descriptor: coverDesc, options: [], reflection: nil),
            coverageFindPipeline: try device.makeComputePipelineState(
                function: findFn),
            coverageCountPipeline: try device.makeComputePipelineState(
                function: countFn),
            sphereFn: sphereFn, cylinderFn: cylinderFn)
        compiled[ObjectIdentifier(device)] = c
        return c
    }

    public init(device: MTLDevice) throws {
        guard device.supportsRaytracing else {
            throw RayTraceError.unsupported
        }
        self.device = device
        guard let q = device.makeCommandQueue() else {
            throw RayTraceError.unsupported
        }
        self.queue = q

        let programs = try Self.programs(for: device)
        let sphereFn = programs.sphereFn
        let cylinderFn = programs.cylinderFn
        pipeline = programs.pipeline

        let tableDesc = MTLIntersectionFunctionTableDescriptor()
        tableDesc.functionCount = 2
        guard let table = pipeline.makeIntersectionFunctionTable(
            descriptor: tableDesc) else { throw RayTraceError.unsupported }
        table.setFunction(pipeline.functionHandle(function: sphereFn),
                          index: 0)
        // Slot 1: the bonds. See `cylinderIntersection`.
        table.setFunction(pipeline.functionHandle(function: cylinderFn),
                          index: 1)
        functionTable = table

        coveragePipeline = programs.coveragePipeline
        guard let coverTable = coveragePipeline.makeIntersectionFunctionTable(
            descriptor: tableDesc) else { throw RayTraceError.unsupported }
        coverTable.setFunction(
            coveragePipeline.functionHandle(function: sphereFn), index: 0)
        coverTable.setFunction(
            coveragePipeline.functionHandle(function: cylinderFn), index: 1)
        coverageTable = coverTable
        coverageFindPipeline = programs.coverageFindPipeline
        coverageCountPipeline = programs.coverageCountPipeline
    }

    /// Builds the acceleration structure from the same spheres tier A draws.
    ///
    /// Takes `positionRadius` directly — the float4 buffer the impostor
    /// renderer already has — so there is no second copy of the geometry to
    /// drift from the first. §2's "identical scene data" is a consequence of
    /// the signature rather than a promise in prose.
    /// **The ribbon is traced too, as triangles.**
    ///
    /// Tier C built its acceleration structure from bounding boxes alone, so
    /// it drew spheres and nothing else, and `TracedFigure` therefore REFUSED
    /// every cartoon. Cartoon is the default style and the commonest figure
    /// in the tool, which made `with shadows` a modifier that could not be
    /// applied to the thing people actually draw.
    ///
    /// Metal allows one primitive acceleration structure to hold both
    /// bounding-box and triangle geometry, and `RibbonMesh` already owns a
    /// vertex buffer and a `UInt32` index buffer in exactly the layout a
    /// triangle geometry descriptor wants. So the mesh ON SCREEN is the mesh
    /// that is traced — not a second tessellation that could disagree with
    /// it, which is the same argument `positionRadius` is taken directly for.
    public func build(positionRadius: [SIMD4<Float>],
                      colourIndices: [UInt8],
                      palette: [SIMD4<Float>] = [],
                      ribbon: RibbonMesh? = nil,
                      /// **THE STICKS.** Two float4 per bond, exactly as
                      /// `BondGeometry.endpoints` holds them: (a, radius)
                      /// and (b, unused). Until 2026-12-01 this function
                      /// took spheres and a ribbon and nothing else, so a
                      /// traced figure drew NO BONDS: `show the small
                      /// molecules as sticks with shadows` printed "sticks
                      /// 33 bonds" and drew ATP as 33 unconnected dots, in
                      /// the viewport and in the export. Marc met it as a
                      /// clicked residue opening as loose spheres.
                      bonds: [SIMD4<Float>] = [],
                      /// Two palette indices per bond, one for each half.
                      bondColourIndices: [UInt8] = []) throws {
        atomCount = positionRadius.count
        bondCount = bonds.count / 2
        buildCount += 1
        // The ribbon alone is enough to trace. A cartoon hides its atom
        // impostors, so a cartoon scene reaches here with NO spheres at all,
        // and the old early return made that an empty structure.
        let rib = (ribbon?.indexCount ?? 0) >= 3 ? ribbon : nil
        ribbonTriangles = (rib?.indexCount ?? 0) / 3
        guard atomCount > 0 || rib != nil || bondCount > 0 else {
            structure = nil; return
        }

        var boxes = [Float](repeating: 0, count: atomCount * 6)
        for (i, s) in positionRadius.enumerated() {
            let r = s.w
            boxes[i * 6 + 0] = s.x - r
            boxes[i * 6 + 1] = s.y - r
            boxes[i * 6 + 2] = s.z - r
            boxes[i * 6 + 3] = s.x + r
            boxes[i * 6 + 4] = s.y + r
            boxes[i * 6 + 5] = s.z + r
        }
        // A ZERO-LENGTH BUFFER IS NOT ALLOCATABLE, and a cartoon has no
        // spheres. One float4 of padding keeps the binding valid; nothing
        // reads it, because the geometry descriptor is omitted below.
        let boxBytes = max(boxes.count * 4, MemoryLayout<SIMD4<Float>>.stride)
        guard let boxBuffer = device.makeBuffer(
                length: boxBytes, options: .storageModeShared),
              let sphereBuffer = device.makeBuffer(
                length: max(positionRadius.count
                            * MemoryLayout<SIMD4<Float>>.stride,
                            MemoryLayout<SIMD4<Float>>.stride),
                options: .storageModeShared)
        else { throw RayTraceError.allocation }
        if !boxes.isEmpty {
            boxBuffer.contents().copyMemory(from: boxes, byteCount: boxes.count * 4)
        }
        if !positionRadius.isEmpty {
            sphereBuffer.contents().copyMemory(
                from: positionRadius,
                byteCount: positionRadius.count * MemoryLayout<SIMD4<Float>>.stride)
        }
        spheres = sphereBuffer
        // THE INTERSECTION FUNCTION READS FROM THE TABLE, NOT THE ENCODER.
        //
        // `[[buffer(0)]]` inside an intersection function resolves against
        // the intersection function table's own bindings; the compute
        // encoder's buffer 0 belongs to the kernel. Bound only to the
        // encoder, the sphere buffer was invisible to the intersector and
        // every ray missed — with the shader compiling and the acceleration
        // structure building perfectly.
        functionTable.setBuffer(sphereBuffer, offset: 0, index: 0)
        coverageTable.setBuffer(sphereBuffer, offset: 0, index: 0)

        var cols = colourIndices
        if cols.count < atomCount {
            cols += [UInt8](repeating: 0, count: atomCount - cols.count)
        }
        // NEVER ZERO-LENGTH. A cartoon has no spheres, so this array is
        // empty, and `makeBuffer(bytes:length:0)` RETURNS NIL — which left
        // `colours` nil, tripped the guard at the top of `trace`, and
        // dispatched nothing at all. The figure came out pure black and the
        // run still reported a successful path trace, because every step
        // after the silent return behaved normally.
        if cols.isEmpty { cols = [0] }
        colours = device.makeBuffer(bytes: cols, length: cols.count,
                                    options: .storageModeShared)

        // THE REAL PALETTE, not a hash of the index.
        //
        // The shader derived an albedo from `fract(index * 0.17)` and friends,
        // which gave a stable colour per index and THE WRONG ONE: oxygen
        // traced purple where the raster path draws it red. A figure whose
        // colours change when it is rendered for publication is a figure
        // whose caption describes the screen rather than the file.
        var rgb = palette
        if rgb.isEmpty {
            rgb = [SIMD4<Float>](repeating: SIMD4(0.70, 0.71, 0.74, 1),
                                 count: 256)
        }
        while rgb.count < 256 { rgb.append(SIMD4(0.70, 0.71, 0.74, 1)) }
        paletteBuffer = device.makeBuffer(
            bytes: rgb, length: 256 * MemoryLayout<SIMD4<Float>>.stride,
            options: .storageModeShared)
        if faultBuffer == nil {
            faultBuffer = device.makeBuffer(
                length: 8 * MemoryLayout<UInt32>.stride,
                options: .storageModeShared)
        }

        // **METAL WILL NOT MIX GEOMETRY TYPES IN ONE PRIMITIVE STRUCTURE.**
        //
        // Both descriptors built, both sizes computed, and the build then
        // sent `boundingBoxBuffer` to the TRIANGLE descriptor:
        //
        //   -[MTLAccelerationStructureTriangleGeometryDescriptor
        //     boundingBoxBuffer]: unrecognized selector
        //
        // An uncaught NSException, so the app and the CLI both died outright
        // with exit 134. It stayed hidden while cartoons were refused,
        // because every traced figure was then spheres alone or ribbon
        // alone; the first figure with a cartoon AND a sphere selection
        // crashed — and a protein cartoon with its ligand drawn as spheres
        // is one of the commonest figures anyone makes.
        //
        // So each geometry gets its OWN primitive structure and they are
        // combined by an INSTANCE acceleration structure. One instance or
        // two, always through the same path: a kernel that sometimes takes a
        // primitive structure and sometimes an instance one would be two
        // code paths through the tracer, and the one used less often is the
        // one that breaks silently.
        var primitives: [MTLAccelerationStructure] = []
        sphereInstance = -1
        ribbonInstance = -1
        if atomCount > 0 {
            let geometry = MTLAccelerationStructureBoundingBoxGeometryDescriptor()
            geometry.boundingBoxBuffer = boxBuffer
            geometry.boundingBoxCount = atomCount
            geometry.intersectionFunctionTableOffset = 0
            // **OPAQUE, AND MEASURED RATHER THAN MARKED.**
            //
            // This carried `// EXPERIMENT` for as long as it has existed,
            // which says someone tried it and never came back. Settled
            // 2026-12-11 by building it both ways:
            //
            //   opaque    gpu median   p95     settled image
            //   true      6.84 ms      9.26    —
            //   false     6.87 ms      9.13    mean |Δ| 0.043 from `true`
            //
            // 0.043 of 255 is the run-to-run floor — two renders of the
            // same scene differ by 0.02 — so the flag changes neither the
            // picture nor the cost on a sphere-heavy figure.
            //
            // It stays TRUE because it is the true statement: these
            // bounding boxes hold spheres, and `TracedFigure.untraceable`
            // refuses a transparent figure outright rather than tracing
            // one, so nothing reaching here needs the any-hit path that
            // `false` keeps alive. A flag that is inert today and correct
            // by description is the one to keep when the alternative is
            // inert today and wrong by description.
            geometry.opaque = true
            guard let a = try buildPrimitive([geometry]) else {
                throw RayTraceError.allocation
            }
            sphereInstance = Int32(primitives.count)
            primitives.append(a)
        }
        bondInstance = -1
        bondEndpoints = nil
        bondColours = nil
        if bondCount > 0 {
            // A box round each cylinder, and the cylinder itself found
            // analytically inside it — the same arrangement as the spheres,
            // and for the same reason: §1's "one geometry, two renderers".
            // The rasteriser's sticks are analytic cylinders, so a
            // tessellated copy here would have a different silhouette.
            var bondBoxes = [Float](repeating: 0, count: bondCount * 6)
            for i in 0..<bondCount {
                let a = bonds[i * 2], b = bonds[i * 2 + 1]
                let r = a.w
                bondBoxes[i * 6 + 0] = min(a.x, b.x) - r
                bondBoxes[i * 6 + 1] = min(a.y, b.y) - r
                bondBoxes[i * 6 + 2] = min(a.z, b.z) - r
                bondBoxes[i * 6 + 3] = max(a.x, b.x) + r
                bondBoxes[i * 6 + 4] = max(a.y, b.y) + r
                bondBoxes[i * 6 + 5] = max(a.z, b.z) + r
            }
            var cols = bondColourIndices
            if cols.count < bondCount * 2 {
                cols += [UInt8](repeating: 0,
                                count: bondCount * 2 - cols.count)
            }
            guard let bb = device.makeBuffer(
                    bytes: bondBoxes, length: bondBoxes.count * 4,
                    options: .storageModeShared),
                  let eb = device.makeBuffer(
                    bytes: bonds,
                    length: bondCount * 2 * MemoryLayout<SIMD4<Float>>.stride,
                    options: .storageModeShared),
                  let cb = device.makeBuffer(
                    bytes: cols, length: cols.count,
                    options: .storageModeShared)
            else { throw RayTraceError.allocation }
            bondEndpoints = eb
            bondColours = cb
            // Read by the intersection function, so bound on the TABLE:
            // see the note on the sphere buffer above.
            functionTable.setBuffer(eb, offset: 0, index: 1)
            coverageTable.setBuffer(eb, offset: 0, index: 1)
            let geometry = MTLAccelerationStructureBoundingBoxGeometryDescriptor()
            geometry.boundingBoxBuffer = bb
            geometry.boundingBoxCount = bondCount
            geometry.intersectionFunctionTableOffset = 1
            guard let a = try buildPrimitive([geometry]) else {
                throw RayTraceError.allocation
            }
            bondInstance = Int32(primitives.count)
            primitives.append(a)
        }
        if let rib, let rv = rib.vertices, let ri = rib.indices {
            let tri = MTLAccelerationStructureTriangleGeometryDescriptor()
            tri.vertexBuffer = rv
            tri.vertexStride = RibbonMesh.bytesPerVertex
            tri.vertexFormat = .float3
            tri.indexBuffer = ri
            tri.indexType = .uint32
            tri.triangleCount = rib.indexCount / 3
            // OPAQUE, STATED. A non-opaque geometry makes the intersector
            // call the function at its table offset, and offset 0 holds
            // `sphereIntersection`, a BOUNDING-BOX function. Every triangle
            // hit was handed to it and rejected, and the figure came out
            // pure white with 19,200 triangles in the structure.
            tri.opaque = true
            guard let a = try buildPrimitive([tri]) else {
                throw RayTraceError.allocation
            }
            ribbonInstance = Int32(primitives.count)
            primitives.append(a)
            ribbonVertices = rv
            ribbonIndices = ri
        } else {
            ribbonVertices = nil
            ribbonIndices = nil
        }
        guard !primitives.isEmpty else { structure = nil; return }
        structure = try buildInstances(over: primitives)
        self.primitiveStructures = primitives
    }

    /// One primitive acceleration structure over geometry of ONE type.
    private func buildPrimitive(
        _ geometry: [MTLAccelerationStructureGeometryDescriptor]
    ) throws -> MTLAccelerationStructure? {
        let desc = MTLPrimitiveAccelerationStructureDescriptor()
        desc.geometryDescriptors = geometry
        let sizes = device.accelerationStructureSizes(descriptor: desc)
        guard let accel = device.makeAccelerationStructure(
                size: sizes.accelerationStructureSize),
              let scratch = device.makeBuffer(
                length: max(sizes.buildScratchBufferSize, 1),
                options: .storageModePrivate),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeAccelerationStructureCommandEncoder()
        else { throw RayTraceError.allocation }
        enc.build(accelerationStructure: accel, descriptor: desc,
                  scratchBuffer: scratch, scratchBufferOffset: 0)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return accel
    }

    /// The instance structure that holds them, with identity transforms.
    private func buildInstances(over primitives: [MTLAccelerationStructure])
        throws -> MTLAccelerationStructure {
        var descriptors = [MTLAccelerationStructureInstanceDescriptor]()
        for (i, _) in primitives.enumerated() {
            var d = MTLAccelerationStructureInstanceDescriptor()
            // Identity: the geometry is already in scene coordinates, and an
            // instance transform here would move the traced figure away from
            // the rasterised one it has to match.
            d.transformationMatrix = MTLPackedFloat4x3(columns: (
                MTLPackedFloat3Make(1, 0, 0),
                MTLPackedFloat3Make(0, 1, 0),
                MTLPackedFloat3Make(0, 0, 1),
                MTLPackedFloat3Make(0, 0, 0)))
            d.options = []
            d.mask = 0xFF
            d.accelerationStructureIndex = UInt32(i)
            // The sphere intersection function is at table slot 0 and the
            // triangles need none, so every instance reads offset 0.
            d.intersectionFunctionTableOffset = 0
            descriptors.append(d)
        }
        let stride = MemoryLayout<MTLAccelerationStructureInstanceDescriptor>.stride
        guard let buf = device.makeBuffer(bytes: descriptors,
                                          length: descriptors.count * stride,
                                          options: .storageModeShared)
        else { throw RayTraceError.allocation }
        instanceBuffer = buf
        let desc = MTLInstanceAccelerationStructureDescriptor()
        desc.instancedAccelerationStructures = primitives
        desc.instanceCount = primitives.count
        desc.instanceDescriptorBuffer = buf
        let sizes = device.accelerationStructureSizes(descriptor: desc)
        guard let accel = device.makeAccelerationStructure(
                size: sizes.accelerationStructureSize),
              let scratch = device.makeBuffer(
                length: max(sizes.buildScratchBufferSize, 1),
                options: .storageModePrivate),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeAccelerationStructureCommandEncoder()
        else { throw RayTraceError.allocation }
        enc.build(accelerationStructure: accel, descriptor: desc,
                  scratchBuffer: scratch, scratchBufferOffset: 0)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return accel
    }


    /// Traces one sample into `target`.
    ///
    /// One sample per call so tier B's accumulator owns the convergence: a
    /// tracer with its own loop would need its own reset rule, its own budget
    /// and its own idea of when to stop, all of which already exist.
    /// Guide buffers for the denoiser: first-hit normal and albedo.
    ///
    /// A denoiser needs to know where the EDGES are, and a path-traced colour
    /// buffer cannot tell it — the noise and the detail look alike. The first
    /// hit's normal and albedo are noise-free by construction (one ray, no
    /// random choices before it), so they mark every real edge exactly and
    /// let the filter blur across noise without blurring across geometry.
    public func trace(into target: MTLTexture, camera: Camera,
                      sampleIndex: Int, bounces: Int = 2,
                      /// What the sampler is seeded with, when that is
                      /// not `sampleIndex`. See `tracedLiveFrame`.
                      seed: Int? = nil,
                      sampler: Sampler = .stratified,
                      /// **NO RANDOM CHOICE BEFORE THE BOUNCE**: the ray
                      /// goes through the pixel's centre and the shadow ray
                      /// at the middle of the lamp. For the FIRST sample of
                      /// a view, which is every frame of a moving one.
                      ///
                      /// A moving frame is one sample, and with the lens and
                      /// the lamp jittered a pixel on a silhouette or on a
                      /// shadow's edge was the figure or the ground, lit or
                      /// dark, by the toss of a coin thrown again each
                      /// frame. That is what Marc saw as sparkle on
                      /// 2026-12-01: `MotionFlickerTests` put nearly all of
                      /// the frame-to-frame change that was not motion on
                      /// those two kinds of edge. Averaging is what turns
                      /// jitter into antialiasing and a soft shadow, and one
                      /// sample has nothing to be averaged with.
                      ///
                      /// Centred, the first hit and its direct light are
                      /// exact and the same every time the same view is
                      /// drawn, so an edge moves only when the molecule
                      /// does. The bounce stays random: that is the
                      /// integral, and `TemporalReuse` carries it.
                      centred: Bool = false,
                      /// **AND THE LAMP KEEPS ITS WIDTH IN A CENTRED
                      /// SAMPLE.** `centred` sent the shadow ray at the
                      /// middle of the lamp, so a moving frame's shadows
                      /// were hard and a settled one's were soft: every
                      /// shadow in the picture changed character when the
                      /// hand came off, and while it turned each of their
                      /// edges was a staircase. Measured on 1UBQ as a
                      /// cartoon, that was the LARGER part of a dragged
                      /// frame's speckle: 3.4 of 255 in the direct light
                      /// against 2.8 in the bounced.
                      ///
                      /// With this the shadow ray is spread over the lamp
                      /// as it is at rest, and the tracer says how much of
                      /// the direct light the shadow took (`gDirect`'s
                      /// alpha) so that `Denoiser.live` can smooth THAT, a
                      /// number between nought and one, and leave the
                      /// shading it multiplies alone. The pattern is the
                      /// same on every centred frame, so what the filter
                      /// leaves does not boil.
                      softLamp: Bool = false,
                      /// Which pixel of each 2x2 block traces its second
                      /// bounce this frame, 0...3, or -1 for all of them.
                      /// Only a moving frame passes 0...3; see the kernel.
                      indirectPhase: Int32 = -1,
                      lighting: Lighting = .threePoint,
                      background: SIMD3<Float> = SIMD3(1, 1, 1),
                      guides: (normal: MTLTexture, albedo: MTLTexture)? = nil,
                      /// **LEAVE THE GUIDES AS THEY ARE**, and write only
                      /// the direct light beside them. For the samples of a
                      /// still view after its first: that first one went
                      /// through the centre of every pixel, so its guides
                      /// say exactly which surface each pixel is, and a
                      /// jittered sample's would say something different
                      /// at every silhouette on every frame. The filter and
                      /// the history are both steered by them, and a guide
                      /// that changes under a still camera is a picture
                      /// that does.
                      keepGuides: Bool = false,
                      /// The first hit's DIRECT light on its own, for
                      /// `TemporalReuse`: the part of a pixel that depends
                      /// on where the camera's lamp is, and so the part
                      /// that must not be carried over from another frame.
                      /// Written only alongside `guides`.
                      direct: MTLTexture? = nil,
                      /// **THE SOFT COLOUR BOUNDARY'S WIDTH, 0 for off.**
                      ///
                      /// Passed rather than inferred, so the tracer and the
                      /// rasteriser switch the band on together. A tracer
                      /// that decided for itself drew a soft boundary the
                      /// instant the camera settled while the dragged frame
                      /// beside it stayed hard, and turned a hydrophobicity
                      /// guide's handful of categories into 3,408 colours.
                      seamBand: Float = 0,
                      in buffer: MTLCommandBuffer) {
        // NOT `atomCount > 0`. A cartoon hides every atom impostor and is
        // traced entirely from ribbon triangles, so requiring spheres here
        // made the whole feature a no-op for the default style.
        guard let structure, let spheres, let colours,
              atomCount > 0 || ribbonTriangles > 0 || bondCount > 0 else {
            return
        }
        let aspect = Float(target.width) / Float(max(target.height, 1))
        let vp = camera.viewProjection(aspect: aspect)
        let e = camera.eye
        let key = Self.worldDirection(Self.keyDirection, camera: camera)
        let i = lighting.intensities
        // **THE SKY IS NOT THE BACKGROUND.** A bounce that left the molecule
        // used to collect `background`, so the ambient light WAS the theme:
        // white on a light ground and nothing at all on the dark one. The
        // ground is what the eye sees behind the figure; what lights the
        // figure is the rig.
        //
        // **AND THE RIG IS SPENT ON DEPTH, since 2026-12-01 (the second
        // time).** The first camera-fixed rig copied the rasteriser's sum,
        // `amb + key·dKey + fill·dFill`, with a 30% ambient floor at every
        // hit and an unshadowed fill. Three things followed, and together
        // they are what Marc called *"the old rastered version, flat and no
        // depth"*:
        //
        //   * it summed to 1.7 on an open face, so the highlights clipped
        //     and every value past 1.0 became the same colour;
        //   * the fill reached a cavity exactly as it reached a face, and
        //     so did the floor, so occlusion had only the ambient's
        //     remaining 70% to darken;
        //   * the key sat 30° off the line of sight, so the shadows it cast
        //     fell behind the things that cast them.
        //
        // I reported that rig as fixed on the strength of MEAN luma, 23 to
        // 118, which measures brightness. The complaint was depth. The
        // spread relative to the mean is what sees it, and on 1ATP it had
        // FALLEN: 0.55 to 0.70 in 1.52, 0.34 as a cartoon and 0.25 as a
        // surface after.
        //
        // So the preset's three intensities are now shares of ONE budget.
        // The key keeps its share and is shadowed. The fill and the ambient
        // are pooled into the sky, which only a bounce that ESCAPES collects
        // — that is the occlusion, and it is why a pocket is dark. A small
        // floor is left so a deep pocket is dark rather than black.
        // `exposure` then places an open, key-facing surface at about its
        // own colour instead of well past it.
        // **THE EXPOSURE ASSUMES A KEY LIGHT CARRIES THE FIGURE.**
        //
        // 1.45 was chosen so an open face lit by the key lands at the
        // colour's own brightness. With `ambient only` there IS no key:
        // the whole budget goes to the sky, which put `skyLevel` at 2.3,
        // and a first bounce that reaches the sky returns 2.3 x 0.55 =
        // 1.28 of the albedo. Most of the surface clipped to white, and
        // what clips cannot show a gradient — so the one mode whose whole
        // purpose is reading shape by occlusion came out flat.
        let directional = i.key + i.fill + i.rim
        let exposure = directional <= 1e-4 ? 1.0 : Self.exposure
        // **THE RIM IS IN THE BUDGET NOW, so adding it does not bleach
        // the figure.** The exposure was tuned with the rim missing, and
        // a third light laid on top of a tuned rig is a brighter figure,
        // not a better lit one. In the sum, the rim takes its share FROM
        // the key, which is what the raymarch path has always done.
        let total = max(i.key + i.fill + i.rim + lighting.ambient, 1e-3)
            / exposure
        let shareKey = i.key / total
        let rimWorld = Self.worldDirection(LightRig(lighting).rim, camera: camera)
        let shareSky = (i.fill + lighting.ambient) / total
        let floorLevel = Self.floorShare * shareSky
        let skyLevel = (1 - Self.floorShare) * shareSky / Self.bounceAlbedo
        var u = Uniforms(
            inverseViewProjection: vp.inverse,
            eye: SIMD4(e.x, e.y, e.z, 1),
            params: SIMD4(Float(atomCount),
                          Float((seed ?? sampleIndex) & 0xFFFF),
                          Float(bounces), boundaryAA ? 1 : 0),
            light: SIMD4(key.x, key.y, key.z, 0.12),
            fill: SIMD4(centred ? 1 : 0, Float(indirectPhase),
                        softLamp ? 1 : 0,
                        sampler == .stratified ? 1 : 0),
            rig: SIMD4(shareKey, 0, i.rim, floorLevel),
            // The same direction the raymarch gives it, turned into the
            // world the geometry is in — `keyDirection`'s own convention,
            // so the rim turns with the camera and stays a BACK light
            // rather than sliding round to the front as the figure spins.
            rimLight: SIMD4(rimWorld.x, rimWorld.y, rimWorld.z,
                            i.rim / total),
            ground: SIMD4(background.x, background.y, background.z, 1),
            sky: SIMD4(skyLevel, skyLevel, skyLevel, 1),
            seam: SIMD4(seamBand, seamBand > 0 ? 1 : 0, 0, 0),
            // THE CAMERA'S OWN ANSWER, not the matrix's. See `slab` above.
            slab: SIMD4(Self.countSlab(camera.slab != nil) ? 1 : 0,
                        camera.slab == nil ? 0 : camera.effectiveFar, 0, 0),
            // **THE CAMERA'S OWN PLANES**, not the matrix's, for the same
            // reason the flag beside it is: `effectiveNear` is where the
            // slab's front actually is, and reconstructing it from the
            // projection would be a second opinion about one number.
            slabPlane: camera.slab == nil ? .zero
                : SIMD4(camera.forward.x, camera.forward.y,
                        camera.forward.z, camera.effectiveNear))

        // The traced sample itself. `PassTimer` is nil unless a
        // harness asked for per-pass timing, and the descriptor form is
        // only taken when it is.
        guard let enc = PassTimer.current.map({
                  buffer.makeComputeCommandEncoder(
                      descriptor: $0.computePass("trace"))
              }) ?? buffer.makeComputeCommandEncoder()
        else { return }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(target, index: 0)
        enc.setBuffer(spheres, offset: 0, index: 0)
        enc.setBuffer(colours, offset: 0, index: 1)
        enc.setBuffer(paletteBuffer, offset: 0, index: 6)
        enc.setBuffer(faultBuffer, offset: 0, index: 14)
        enc.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 2)
        if let guides {
            enc.setTexture(guides.normal, index: 1)
            enc.setTexture(guides.albedo, index: 2)
        } else {
            enc.setTexture(target, index: 1)
            enc.setTexture(target, index: 2)
        }
        enc.setTexture(direct ?? target, index: 3)
        var writeGuides = guides != nil && !keepGuides
        enc.setBytes(&writeGuides, length: MemoryLayout<Bool>.stride, index: 5)
        // The ribbon, and which geometry index it is. Bound even when absent,
        // because a Metal kernel argument may not be left unbound; the index
        // is set to -1 so the kernel never takes the triangle branch.
        enc.setBuffer(ribbonVertices ?? spheres, offset: 0, index: 7)
        enc.setBuffer(ribbonIndices ?? spheres, offset: 0, index: 8)
        // WHICH INSTANCE IS THE RIBBON, so the kernel can tell a triangle
        // hit from a sphere hit. -1 when there is no ribbon at all.
        var writeDirect = guides != nil && direct != nil
        enc.setBytes(&writeDirect, length: MemoryLayout<Bool>.stride,
                     index: 10)
        // The bonds, bound even when there are none for the same reason
        // the ribbon is; the instance index is -1 then.
        enc.setBuffer(bondEndpoints ?? spheres, offset: 0, index: 11)
        enc.setBuffer(bondColours ?? colours, offset: 0, index: 12)
        var bondGeom = bondInstance
        enc.setBytes(&bondGeom, length: MemoryLayout<Int32>.stride, index: 13)
        if let bondEndpoints { enc.useResource(bondEndpoints, usage: .read) }
        var ribGeom = ribbonInstance
        enc.setBytes(&ribGeom, length: MemoryLayout<Int32>.stride, index: 9)
        if let ribbonVertices { enc.useResource(ribbonVertices, usage: .read) }
        if let ribbonIndices { enc.useResource(ribbonIndices, usage: .read) }
        enc.setAccelerationStructure(structure, bufferIndex: 3)
        enc.setIntersectionFunctionTable(functionTable, bufferIndex: 4)
        // The acceleration structure must be resident for the intersector.
        if let bondColours { enc.useResource(bondColours, usage: .read) }
        enc.useResource(structure, usage: .read)
        // The instance structure REFERENCES the per-type ones; they have to
        // be resident as well or the intersector reads freed memory.
        for p in primitiveStructures { enc.useResource(p, usage: .read) }
        // Resident for the intersection function as well as the kernel.
        enc.useResource(spheres, usage: .read)

        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        enc.endEncoding()
    }

    /// The format `coverage` writes: one word a pixel.
    public static let coverageFormat: MTLPixelFormat = .r32Uint

    /// The most rays `coverage` sends through a pixel that has an edge in
    /// it: four, and four more where those four do not agree. Four here
    /// is four for every listed pixel and no more.
    public static let coverageSamples = 8

    private struct CoverageUniforms {
        var inverseViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var limits: SIMD4<UInt32>
    }

    /// The pixels `coverageFind` listed, and beside them the count and the
    /// size of the dispatch that traces them. Made for one picture size.
    private var coverageList: MTLBuffer?
    private var coverageState: MTLBuffer?
    private var coverageCapacity = 0

    /// **WHICH SURFACE EACH PART OF AN EDGE PIXEL SEES.**
    ///
    /// A centred frame is one ray through the middle of every pixel
    /// (`trace(centred:)`), so a pixel a silhouette crosses is the figure
    /// or the ground and nothing between: a staircase down every edge and
    /// a row of dashes along every ribbon seen nearly edge-on. A third of
    /// a cartoon's pixels are within two of an edge and seven in ten of a
    /// sticks figure's, and after the lamp was made soft that — not noise
    /// in the light — was most of what a dragged frame had left: 2.59 of
    /// 255 over the whole figure against 0.9 away from edges.
    ///
    /// What is aliased there is VISIBILITY, not shading. The light on
    /// either side of a silhouette is already in the frame, in the pixels
    /// next door; the only thing one ray cannot say is how much of this
    /// pixel each side covers. So this finds the pixels whose neighbours
    /// are not all on their own surface, sends up to `coverageSamples` more
    /// rays through each — a rotated grid, the same in every pixel and on every
    /// frame — and for each ray records WHICH NEIGHBOUR'S SURFACE it
    /// landed on, or that it met nothing. `MovingFrame.compose` then
    /// shows the pixel as the mean of those neighbours' colours.
    ///
    /// The rays are primary rays alone: no shadow ray, no bounce, no
    /// shading, and only where an edge is — a few pixels in a hundred.
    /// Nothing is carried between frames, so there is nothing to ghost,
    /// and the pattern is fixed, so an edge moves only when the molecule
    /// does.
    ///
    /// **IN TWO STEPS, the pixels listed and then the list traced.** A GPU
    /// runs a kernel in groups of threads that go through it together, so
    /// what a group costs is its slowest thread. One kernel that traced
    /// wherever it found an edge cost 3.2 ms on 1UBQ at 2880 x 1800,
    /// against 2.0 for the frame's own trace: an edge is a line, so a
    /// third of the picture's groups had one or two pixels on it and all
    /// of them waited. Listed first, every thread of the second step has
    /// rays to send.
    ///
    /// **AND THE RAYS ARE THE COST, so there are as few as will do.**
    /// Eight through every listed pixel was 4.0 ms on 1ATP — 80,000
    /// pixels, six nanoseconds a ray, and with the call that walks the
    /// scene taken out the whole pass was 0.2. That put its median at
    /// 12.0 ms against a budget of 11.7. What did NOT help, measured
    /// there on 2026-12-10: the size of a group (32 to 1024, 11.98 to
    /// 12.12 ms); tracing whole 8 x 8 tiles so a group's rays are
    /// neighbours' (12.6, two thirds of each group idle); listing the
    /// pixels a 16 x 16 tile at a time so they are both (11.7). What did:
    ///
    ///   * asking only the four pixels BESIDE one whether it has an edge,
    ///     not the four at its corners — fewer listed;
    ///   * following a ray only through the depths its nine neighbours
    ///     found: a thing thinner than a pixel that all nine missed is
    ///     missed by this too;
    ///   * four rays, and four more only where those disagree. Many
    ///     listed pixels are beside an edge, not under it.
    ///
    /// Together 10.4 ms there, for a twentieth of the eight-ray picture's
    /// gain given back (cartoon, half a degree a frame: speckle 1.91
    /// against 1.86, and 2.59 without any of it).
    ///
    /// **WHY NOT THE FRAMES BEFORE, which is the usual way.** Jittering
    /// the whole frame and blending a reprojected, neighbourhood-clamped
    /// history was built first and measured (2026-12-10). On 1UBQ as a
    /// cartoon at half a degree a frame the edge pixels were 12.6 of 255
    /// from the converged picture against 8.5 for one centred ray and the
    /// stair-blending — with the reprojection verified, its scale swept
    /// through 0.8 to 1.4 and best at 1.03. The reason is in one
    /// dimension: an edge that moves a pixel and a half a frame has its
    /// history resampled half way between pixels every frame, which
    /// widens it as fast as the jitter narrows it, and the jittered frame
    /// itself is further from the truth than a centred one (0.066 of the
    /// contrast against 0.049). Only a view that is nearly still gains,
    /// and that view is about to be accumulated properly anyway.
    ///
    /// `normal` and `albedo` are the guides `trace` has just written for
    /// the same camera, the second with the first hit's distance from the
    /// eye in its w. `into` is `coverageFormat`: nought where a pixel is
    /// whole, otherwise four bits a ray — one more than the index of the
    /// neighbour in the 3 x 3 round it, row by row, or ten for the ground.
    @discardableResult
    public func coverage(normal: MTLTexture, albedo: MTLTexture,
                         into target: MTLTexture, camera: Camera,
                         in buffer: MTLCommandBuffer) -> Coverage? {
        guard let structure, let spheres else { return nil }
        // A quarter of the picture: far more than any figure's edges, and
        // a pixel past the end of it is only left to the stair-blending.
        let capacity = max(target.width * target.height / 4, 1024)
        if coverageCapacity != capacity || coverageList == nil
            || coverageState == nil {
            coverageList = device.makeBuffer(
                length: capacity * MemoryLayout<UInt32>.stride,
                options: .storageModePrivate)
            // **PUT TO NOUGHT HERE, not left to the allocator.**
            // `coverageCount` clears the running count at the end of
            // every frame, so every frame but the FIRST starts at
            // nought. Metal does not promise a new buffer's contents,
            // and a first frame that started anywhere else would take
            // `coverageFind`'s first slot from rubbish, have the count
            // clamped to the whole capacity, and antialias `capacity`
            // pixels named by a private buffer nobody has written —
            // once, on one frame, with nothing to reproduce it from.
            coverageState = device.makeBuffer(
                length: 8 * MemoryLayout<UInt32>.stride,
                options: .storageModeShared)
            if let s = coverageState {
                memset(s.contents(), 0, s.length)
            }
            coverageCapacity = capacity
        }
        guard let coverageList, let coverageState else { return nil }
        let group = min(64, coveragePipeline.maxTotalThreadsPerThreadgroup)
        let aspect = Float(target.width) / Float(max(target.height, 1))
        let e = camera.eye
        var u = CoverageUniforms(
            inverseViewProjection: camera.viewProjection(aspect: aspect).inverse,
            eye: SIMD4(e.x, e.y, e.z, Float(Self.coverageSamples)),
            limits: SIMD4(UInt32(capacity), UInt32(group),
                          // Whether to look for colour boundaries, and
                          // one more than the ribbon's instance.
                          boundaryAA ? 1 : 0,
                          UInt32(max(Int(ribbonInstance) + 1, 0))))
        guard let enc = PassTimer.current.map({
                  buffer.makeComputeCommandEncoder(
                      descriptor: $0.computePass("edge coverage"))
              }) ?? buffer.makeComputeCommandEncoder()
        else { return nil }
        enc.setTexture(normal, index: 0)
        enc.setTexture(albedo, index: 1)
        enc.setTexture(target, index: 2)
        enc.setBuffer(coverageState, offset: 0, index: 0)
        enc.setBuffer(coverageList, offset: 0, index: 1)
        enc.setBytes(&u, length: MemoryLayout<CoverageUniforms>.stride,
                     index: 2)

        enc.setComputePipelineState(coverageFindPipeline)
        let w = coverageFindPipeline.threadExecutionWidth
        let h = max(coverageFindPipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))

        enc.setBuffer(ribbonVertices ?? spheres, offset: 0, index: 5)
        enc.setBuffer(ribbonIndices ?? spheres, offset: 0, index: 6)

        enc.setComputePipelineState(coverageCountPipeline)
        enc.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 1, height: 1,
                                                           depth: 1))

        enc.setComputePipelineState(coveragePipeline)
        enc.setAccelerationStructure(structure, bufferIndex: 3)
        enc.setIntersectionFunctionTable(coverageTable, bufferIndex: 4)
        enc.useResource(structure, usage: .read)
        for p in primitiveStructures { enc.useResource(p, usage: .read) }
        enc.useResource(spheres, usage: .read)
        if let bondEndpoints { enc.useResource(bondEndpoints, usage: .read) }
        enc.dispatchThreadgroups(
            indirectBuffer: coverageState,
            indirectBufferOffset: MemoryLayout<UInt32>.stride,
            threadsPerThreadgroup: MTLSize(width: group, height: 1, depth: 1))
        enc.endEncoding()
        return Coverage(codes: target, list: coverageList,
                        state: coverageState, group: group)
    }

    /// What `coverage` found, for whoever shows it: the word a pixel, and
    /// the list of the pixels that have one, so that the pass which uses
    /// them need visit no others.
    public struct Coverage {
        /// `coverageFormat`. See `coverage`.
        public let codes: MTLTexture
        /// The listed pixels, each `y * width + x`.
        public let list: MTLBuffer
        /// Eight words: the fifth is how many are listed, and the second
        /// to the fourth are the threadgroups of a dispatch over them in
        /// groups of `group`, for `dispatchThreadgroups(indirectBuffer:)`
        /// at an offset of one word.
        public let state: MTLBuffer
        public let group: Int

        /// How many pixels the last frame to finish listed. Read from the
        /// CPU, so only meaningful once its command buffer has completed.
        public var listed: Int {
            Int(state.contents().load(
                fromByteOffset: 4 * MemoryLayout<UInt32>.stride,
                as: UInt32.self))
        }
    }

    static let shader = """
    #include <metal_stdlib>
    #include <metal_raytracing>
    using namespace metal;
    using namespace raytracing;

    struct Uniforms {
        float4x4 inverseViewProjection;
        float4 eye;
        float4 params;   // atomCount, sampleIndex, bounces, boundaryAA
        float4 light;    // key: xyz WORLD direction, w softness
        float4 fill;     // centred, indirect phase, soft lamp, sampler
        float4 rig;      // key share, unused, rim, floor
        float4 rimLight; // xyz world direction, w its share
        float4 ground;   // background rgb, w exposure
        float4 sky;      // what a bounce that escapes collects
        float4 seam;     // x band width, y on
        float4 slab;     // x: 1 when a slab cuts the figure, y: its back plane
        float4 slabPlane; // xyz view direction, w the slab front
    };

    // **HOW FAR A RAY GETS BEFORE THE SLAB RUNS OUT.**
    //
    // `1e4` — no limit — when nothing is cutting, so an unclipped figure
    // cannot move and every byte-exact render still holds. Otherwise the
    // distance at which the ray crosses whichever slab plane it is heading
    // for: past that point every occluder is material the clip took out of
    // the picture, and material nobody can see must not cast a shadow or
    // swallow a bounce.
    //
    // **THAT IS THE WHOLE MODEL A CLIP IMPLIES** — the removed half is GONE,
    // not merely undrawn — and the figure was not consistent with it until
    // 2026-12-28. Before that, `clip the view to 6 angstroms` on a surfaced
    // 1ATP lit the exposed cartoon with nothing at all: every shadow ray hit
    // the half that is no longer there, so the direct term was the ambient
    // floor, and every bounce was swallowed by the same invisible material,
    // so the only brightness on those pixels came from the rare path that
    // escaped. 256 samples of that is a field of red and blue dots over the
    // strands, which is what Marc photographed.
    //
    // One function for all three ray kinds, so they cannot disagree about
    // where the slab ends.
    static float slabReach(constant Uniforms &u, float3 o, float3 d) {
    if (u.slab.x <= 0.5) { return 1e4; }
    float3 fwd = u.slabPlane.xyz;
    float along = dot(d, fwd);
    float here = dot(o - u.eye.xyz, fwd);
    float exitAt = -1.0;
    if (along < -1e-4) {
        exitAt = (u.slabPlane.w - here) / along;   // out through the front
    } else if (along > 1e-4) {
        exitAt = (u.slab.y - here) / along;        // out through the back
    }
    return exitAt > 0.0 ? min(exitAt, 1e4) : 1e4;
    }


    // The result a bounding-box intersection function must return: Metal
    // identifies the fields by attribute, not by name, and there is no
    // built-in type to inherit from.
    struct BoundingBoxResult {
        bool accept [[accept_intersection]];
        float distance [[distance]];
    };

    // ANALYTIC RAY-SPHERE, called by the intersector when a ray enters an
    // atom's bounding box. This is §1's "one geometry, two renderers": no
    // tessellation, so the silhouette is exact at any zoom and the traced
    // image matches the impostor image it was approved from.
    [[intersection(bounding_box, instancing, triangle_data)]]
    BoundingBoxResult sphereIntersection(
            float3 origin [[origin]],
            float3 direction [[direction]],
            float minDistance [[min_distance]],
            float maxDistance [[max_distance]],
            uint primitiveIndex [[primitive_id]],
            device const float4 *spheres [[buffer(0)]]) {
        BoundingBoxResult result;
        result.accept = false;
        result.distance = 0.0;
        float4 s = spheres[primitiveIndex];
        float3 oc = origin - s.xyz;
        float b = dot(oc, direction);
        float c = dot(oc, oc) - s.w * s.w;
        float disc = b * b - c;
        if (disc < 0.0) { return result; }
        float sq = sqrt(disc);
        float t = -b - sq;
        if (t < minDistance) { t = -b + sq; }
        if (t < minDistance || t > maxDistance) { return result; }
        result.accept = true;
        result.distance = t;
        return result;
    }

    // ANALYTIC RAY-CYLINDER, for a bond: the same open cylinder the
    // rasteriser's `cylinder_fragment` solves, in world space. No end caps,
    // because a sphere of the same radius sits at each atom.
    [[intersection(bounding_box, instancing, triangle_data)]]
    BoundingBoxResult cylinderIntersection(
            float3 origin [[origin]],
            float3 direction [[direction]],
            float minDistance [[min_distance]],
            float maxDistance [[max_distance]],
            uint primitiveIndex [[primitive_id]],
            device const float4 *bonds [[buffer(1)]]) {
        BoundingBoxResult result;
        result.accept = false;
        result.distance = 0.0;
        float4 ea = bonds[primitiveIndex * 2u];
        float3 a = ea.xyz;
        float3 axis = bonds[primitiveIndex * 2u + 1u].xyz - a;
        float len = length(axis);
        if (len < 1e-5 || ea.w <= 0.0) { return result; }
        axis /= len;
        float3 m = origin - a;
        float3 dPerp = direction - axis * dot(direction, axis);
        float3 mPerp = m - axis * dot(m, axis);
        float qa = dot(dPerp, dPerp);
        if (qa < 1e-9) { return result; }
        float qb = 2.0 * dot(dPerp, mPerp);
        float qc = dot(mPerp, mPerp) - ea.w * ea.w;
        float disc = qb * qb - 4.0 * qa * qc;
        if (disc < 0.0) { return result; }
        float sq = sqrt(disc);
        // The near wall, and the far one if the near one is behind the
        // ray or past the end of the bond: a shadow ray can start inside.
        for (int k = 0; k < 2; ++k) {
            float t = (k == 0 ? -qb - sq : -qb + sq) / (2.0 * qa);
            if (t < minDistance || t > maxDistance) { continue; }
            float along = dot(origin + direction * t - a, axis);
            if (along < 0.0 || along > len) { continue; }
            result.accept = true;
            result.distance = t;
            return result;
        }
        return result;
    }

    static float3 hemisphere(float3 n, float u1, float u2) {
        float r = sqrt(u1);
        float a = 6.2831853 * u2;
        float3 up = abs(n.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0);
        float3 t = normalize(cross(up, n));
        float3 b = cross(n, t);
        return normalize(t * (r * cos(a)) + b * (r * sin(a))
                         + n * sqrt(max(0.0, 1.0 - u1)));
    }

    static float rand(thread uint &state) {
        state = state * 747796405u + 2891336453u;
        uint r = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
        return float((r >> 22u) ^ r) / 4294967295.0;
    }

    // One coordinate of the six-dimensional R sequence (Roberts' extension
    // of the golden ratio), rotated per pixel. The step for dimension d is
    // 1/phi^(d+1), phi being the root of x^7 = x + 1, held as a 32-bit
    // fixed-point fraction so that `index * step` wraps exactly; in float
    // the fraction is gone by a few thousand samples.
    constant uint sequenceSteps[6] = {
        3859688306u, 3468523226u, 3117001274u,
        2801104767u, 2517223199u, 2262111973u
    };
    // **THE PALETTE IS A BUFFER HERE AND A TEXTURE ON THE RASTER SIDE.**
    //
    // `RibbonShaders` reads the same per-vertex slot with
    // `palette.read(uint(v.positionColour.w))`, and a texture read is
    // bounds-safe: an index past the end comes back clamped. This kernel
    // reads `palette[uint(slot)]` out of a 256-entry buffer with nothing
    // between it and the rest of the address space, so the two tiers do
    // NOT fail the same way on the same bad slot — the rasteriser draws an
    // edge colour and the tracer reads whatever is next in memory, which
    // can be any float at all, in any one channel.
    static float3 paletteAt(device const float4 *palette, float slot,
                            device atomic_uint *faults) {
        if (!isfinite(slot)) {
            atomic_fetch_add_explicit(&faults[5], 1u, memory_order_relaxed);
            return float3(0.70, 0.71, 0.74);
        }
        if (slot < 0.0 || slot >= 256.0) {
            atomic_fetch_add_explicit(&faults[4], 1u, memory_order_relaxed);
            return float3(0.70, 0.71, 0.74);
        }
        return palette[uint(slot)].rgb;
    }

    static float sequence(uint pixelKey, uint index, uint dim) {
        // A different rotation for every pixel AND every dimension, or the
        // six coordinates would be the same sequence six times.
        uint h = pixelKey + dim * 0x9E3779B9u;
        h ^= h >> 16; h *= 0x7feb352du;
        h ^= h >> 15; h *= 0x846ca68bu;
        h ^= h >> 16;
        uint v = h + index * sequenceSteps[dim];
        return float(v >> 8) / 16777216.0;
    }

    \(ColourBoundary.metal)

    // The weights of a triangle's second and third corners where a ray
    // meets its PLANE, inside the triangle or not.
    static float2 planeWeights(float3 o, float3 d, float3 p0, float3 e1,
                               float3 e2) {
        float3 pv = cross(d, e2);
        float inv = 1.0 / dot(e1, pv);
        float3 tv = o - p0;
        return float2(dot(tv, pv), dot(d, cross(tv, e1))) * inv;
    }

    kernel void trace(uint2 tid [[thread_position_in_grid]],
                      texture2d<float, access::write> out [[texture(0)]],
                      texture2d<float, access::write> gNormal [[texture(1)]],
                      texture2d<float, access::write> gAlbedo [[texture(2)]],
                      texture2d<float, access::write> gDirect [[texture(3)]],
                      device const float4 *spheres [[buffer(0)]],
                      device const uchar *colours [[buffer(1)]],
                      constant Uniforms &u [[buffer(2)]],
                      instance_acceleration_structure accel [[buffer(3)]],
                      intersection_function_table<instancing, triangle_data> table [[buffer(4)]],
                      constant bool &writeGuides [[buffer(5)]],
                      device const float4 *palette [[buffer(6)]],
                      device const float4 *ribVerts [[buffer(7)]],
                      device const uint *ribIdx [[buffer(8)]],
                      constant int &ribGeometry [[buffer(9)]],
                      constant bool &writeDirect [[buffer(10)]],
                      device const float4 *bonds [[buffer(11)]],
                      device const uchar *bondColours [[buffer(12)]],
                      constant int &bondGeometry [[buffer(13)]],
                      device atomic_uint *faults [[buffer(14)]]) {
        uint w = out.get_width(), h = out.get_height();
        if (tid.x >= w || tid.y >= h) { return; }

        uint state = (tid.y * w + tid.x) * 9781u
                   + uint(u.params.y) * 6271u + 1u;

        // Jittered within the pixel, so repeated samples antialias as well as
        // integrate — the same reason tier B jitters its projection.
        // **THE FIRST SIX DIMENSIONS ARE A LOW-DISCREPANCY SEQUENCE**
        // when `u.fill.w` says so: the pixel jitter, the shadow ray and the
        // first bounce, which is where nearly all of a frame's variance is.
        // See `Sampler` on the Swift side for what it is and what it buys.
        bool stratified = u.fill.w > 0.5;
        uint pixelKey = (tid.y * w + tid.x) * 2654435761u + 12345u;
        uint index = uint(u.params.y);
        float2 jitter = (stratified
            ? float2(sequence(pixelKey, index, 0), sequence(pixelKey, index, 1))
            : float2(rand(state), rand(state))) - 0.5;
        // The first sample of a view goes through the pixel's centre and
        // at the middle of the lamp. See `trace(centred:)`.
        bool centred = u.fill.x > 0.5;
        if (centred) { jitter = float2(0.0); }
        float2 ndc = (float2(tid) + 0.5 + jitter) / float2(w, h);
        ndc = ndc * 2.0 - 1.0;
        ndc.y = -ndc.y;

        float4 nearH = u.inverseViewProjection * float4(ndc, 0.0, 1.0);
        float4 farH  = u.inverseViewProjection * float4(ndc, 1.0, 1.0);
        float3 origin = nearH.xyz / nearH.w;
        float3 dir = normalize(farH.xyz / farH.w - origin);

        // NO `assume_geometry_type`. The structure now holds bounding boxes
        // (atoms) AND triangles (the ribbon); assuming either one makes the
        // other invisible, which is a silent wrong figure rather than an
        // error — the exact substitution R2 forbids.
        // INSTANCING, because the structure is now an instance one holding
        // a bounding-box primitive structure and a triangle primitive
        // structure. Metal refuses to put both geometry types in a single
        // primitive structure, which it reports by sending a bounding-box
        // selector to the triangle descriptor and crashing the process.
        // **`triangle_data` IS WHAT MAKES A RIBBON SMOOTH.** Without it
        // there are no barycentric coordinates, so the closest-hit code had
        // only the triangle's own geometric normal to shade with — flat
        // shading, which on a cartoon is visible faceting down every helix
        // and strand. The vertex normals were in the buffer the whole time,
        // written by the ribbon builder and never read.
        //
        // The previous comment here called the plumbing its reason: it has
        // to be spelled on the intersector, the function table AND the
        // bounding-box intersection function, and Metal rejects the mix.
        // That is three words and a correct cartoon.
        intersector<instancing, triangle_data> isect;

        // **A SHADOW RAY ASKS A YES-OR-NO QUESTION, so it stops at the
        // first hit rather than searching for the nearest.**
        //
        // `accept_any_intersection` lets traversal end the moment anything
        // is in the way. Everything below reads the shadow ray as
        // `shadow.type == intersection_type::none` and nothing else — not
        // its distance, not its primitive, not its normal — so the nearest
        // hit was being computed and thrown away, on every bounce of every
        // sample of every frame.
        //
        // It must be a SECOND intersector: the flag belongs to the object,
        // and setting it on `isect` would make the eye ray accept the first
        // box the traversal happens to meet, which is a wrong picture
        // rather than a slow one. `triangle_data` is spelled here too
        // because the function table carries it and Metal rejects the mix —
        // see the note above.
        intersector<instancing, triangle_data> shadowIsect;
        shadowIsect.accept_any_intersection(true);

        float3 radiance = float3(0.0);
        float3 throughput = float3(1.0);
        int bounces = max(int(u.params.z), 1);

        // **ONE PIXEL IN FOUR CARRIES THE SECOND BOUNCE WHILE THE VIEW
        // MOVES.**
        //
        // A bounce costs a traversal and a shadow ray, both incoherent, and
        // on 6VXX it measured 16.7 ms of a 30.5 ms frame — more than half,
        // against an 11.7 ms budget. What it buys is the INDIRECT term,
        // which is low frequency by nature, is filtered before it is shown,
        // and is already carried sixteen frames by `TemporalReuse`. That is
        // the one term in the picture that can be sampled at a quarter rate
        // without the eye finding it.
        //
        // Nothing else changes: every pixel is traced, at full resolution,
        // and its first hit and direct light are exact. `RENDERER.md`
        // records Marc's ruling that a drag keeps full sharpened
        // resolution, and this keeps it — the drawable is the same size,
        // every pixel has its own primary ray, and silhouettes are where
        // they were.
        //
        // `phase` is -1 at rest, so a settling and a converged picture
        // trace every bounce of every pixel exactly as before. It is only
        // a moving frame that subsamples.
        int phase = int(u.fill.y);
        bool doIndirect = phase < 0
            || ((tid.x & 1u) + ((tid.y & 1u) << 1)) == uint(phase);
        for (int depth = 0; depth < bounces; ++depth) {
            // **THE PIXEL STILL HAS ITS DIRECT LIGHT**, which is written at
            // depth 0 above. What stops here is the bounce, and
            // `TemporalReuse` is told so through the alpha of `gDirect`.
            if (depth > 0 && !doIndirect) { break; }
            ray r;
            r.origin = origin;
            r.direction = dir;
            r.min_distance = 1e-3;
            // **THE EYE RAY SEES THE WHOLE SLAB; A BOUNCE LEAVES IT.**
            //
            // At depth 0 the ray starts on the front plane and the
            // projection's own far plane is the back one, so there is
            // nothing to clamp. A BOUNCE starts inside the cut and goes
            // wherever the hemisphere sends it — and when it leaves the
            // slab it is leaving the figure, so what it collects is the
            // sky, exactly as a bounce that escapes an unclipped molecule
            // does. Without this it kept traversing the half the clip
            // removed, came back dark almost always and blinding once in
            // a few hundred samples, and that variance is the speckle.
            r.max_distance = depth == 0
                ? 1e4 : slabReach(u, r.origin, r.direction);
            auto hit = isect.intersect(r, accel, table);
            if (hit.type == intersection_type::none) {
                // The eye sees the GROUND; a bounce collects the SKY. They
                // were one colour, which made the theme the ambient light.
                radiance += throughput
                    * (depth == 0 ? u.ground.xyz : u.sky.xyz);
                if (depth == 0 && writeGuides) {
                    gNormal.write(float4(0.0), tid);
                    // w is the hit DISTANCE, for the denoiser's depth
                    // stop. Negative says "no surface here".
                    gAlbedo.write(float4(u.ground.xyz, -1.0), tid);
                }
                // NOT inside the guides' test: a still view keeps its
                // first sample's guides and still needs every sample's
                // direct light. See `trace(keepGuides:)`.
                if (depth == 0 && writeDirect) {
                    // A ray that hit nothing has no bounce to skip, so
                    // its indirect is complete whatever the phase, and no
                    // shadow: 1 + 1. See the hit's `gDirect` below.
                    gDirect.write(float4(u.ground.xyz, 2.0), tid);
                }
                break;
            }
            float3 p = origin + dir * hit.distance;
            float3 n;
            // **THE SURFACE THE RAY ACTUALLY HIT, kept beside the one it is
            // shaded by.** They are the same for a sphere, whose normal is
            // analytic. For a triangle they are not: a mesh is shaded with
            // interpolated vertex normals so the facets do not show, and a
            // shadow ray offset along THAT normal can start below the facet
            // it came from. It then hits its own neighbour and the pixel
            // comes back black — the speckle and the short dark dashes on a
            // traced surface.
            float3 geoN = float3(0.0);
            // How far to step off the surface before asking what is in the
            // way. Fixed at 1e-3 Å it was two and a half orders of magnitude
            // smaller than a surface triangle.
            float hitScale = 0.0;
            uint idx = 0;
            // Set by the ribbon branch, which blends three palette colours
            // rather than picking one slot. Every other branch leaves it
            // alone and the slot lookup below stands.
            float3 albedo = float3(0.0);
            bool albedoSet = false;
            // On a ribbon triangle whose corners are not all one colour.
            bool band = false;
            bool selected = false;
            // **THE EYE IS LOOKING AT A CUT, not at a surface.**
            //
            // Set by each geometry branch when the thing it hit is facing
            // away from the ray — the inside of a sphere, the far wall of
            // a bond, the back of a surface triangle. With no slab that
            // cannot happen to a camera ray, which is why `u.slab.x` gates
            // it: see the block below the branches.
            bool cutFace = false;
            if (hit.type == intersection_type::triangle
                && ribGeometry >= 0
                && int(hit.instance_id) == ribGeometry) {
                // THE RIBBON. Its vertices are eight floats — xyz, palette
                // index, then the normal and the selection flag — so one
                // vertex is two float4s.
                uint t = hit.primitive_id * 3u;
                uint i0 = ribIdx[t], i1 = ribIdx[t + 1u], i2 = ribIdx[t + 2u];
                float3 p0 = ribVerts[i0 * 2u].xyz;
                float3 p1 = ribVerts[i1 * 2u].xyz;
                float3 p2 = ribVerts[i2 * 2u].xyz;
                // **THE INTERPOLATED VERTEX NORMAL.** A ribbon is a
                // smooth surface approximated by triangles; shading it with
                // each triangle's own normal draws the approximation instead
                // of the surface, and every facet is visible.
                //
                // The vertices carry their normals already — eight floats is
                // xyz + palette index, then normal + selection flag — so the
                // second float4 of each is the normal the builder computed
                // along the spline. Barycentric weights across the three is
                // ordinary Phong interpolation.
                float2 bc = hit.triangle_barycentric_coord;
                float3 n0 = ribVerts[i0 * 2u + 1u].xyz;
                float3 n1 = ribVerts[i1 * 2u + 1u].xyz;
                float3 n2 = ribVerts[i2 * 2u + 1u].xyz;
                float3 interp = n0 * (1.0 - bc.x - bc.y)
                              + n1 * bc.x + n2 * bc.y;
                // A degenerate or unset vertex normal would interpolate to
                // zero and `normalize` it into NaN, which paints black
                // speckle. The triangle's own normal is the honest fallback
                // for exactly that triangle.
                float3 geo = normalize(cross(p1 - p0, p2 - p0));
                n = length_squared(interp) > 1e-12 ? normalize(interp) : geo;
                geoN = geo;
                // The triangle's own size. A surface mesh at 0.5 Å sampling
                // gives edges of about that; a ribbon's are longer. Scaling
                // the step to the facet keeps it large enough to clear the
                // neighbour and small enough not to lift the shadow off its
                // caster — measured: of the 1,180 regions that stopped being
                // dark, 1,167 are under 50 px and the median is ONE pixel.
                hitScale = max(max(length(p1 - p0), length(p2 - p0)),
                               length(p2 - p1));
                // **TWO-SIDED FOR A SHEET; BENT, NOT FLIPPED, AT A
                // SILHOUETTE.**
                //
                // A ribbon is two-sided: a sheet lit from behind comes back
                // black without the flip. But a closed surface shaded with
                // interpolated normals has a band round its silhouette
                // where the SHADING normal has already turned away from the
                // camera while the facet itself still faces it — flipping
                // there points the normal into the molecule and draws a
                // thin dark fringe along every edge of the figure.
                //
                // The two cases are told apart by the facet: if the
                // geometry faces the camera it is a silhouette and the
                // shading normal is bent just past grazing (Schüssler's
                // shading-normal adaptation); if the geometry faces away it
                // really is the other side of a sheet, and it flips.
                //
                // **AND THE FACET IS ORIENTED AGAINST THE SHADING NORMAL
                // FIRST.** `MarchingCubes` does not wind its quads
                // consistently — measured, not assumed: half of a
                // surface's triangles disagree with their own vertex
                // normals, on both 1UBQ and 1CRN, and making the two
                // winding branches identical does not change that, so the
                // circulation around a lattice edge is simply not the same
                // rotational direction for all three axes. Nothing else in
                // the renderer depends on it, because nothing else
                // back-face culls. This does, so it orients the facet the
                // same way the shadow offset below does — and then the
                // test is about the GEOMETRY and not about the winding.
                if (dot(n, dir) > 0.0) {
                    float3 facing = geoN;
                    if (dot(facing, n) < 0.0) { facing = -facing; }
                    if (length_squared(facing) > 1e-12
                        && dot(facing, dir) < 0.0) {
                        n = normalize(n - dir * (dot(n, dir) + 1e-3));
                    } else {
                        n = -n;
                        // The facet itself faces away. Under a slab that
                        // is the cut; with no slab it is the far side of a
                        // sheet and nothing changes. `u.slab.x` decides.
                        cutFace = true;
                    }
                }
                // **THE INDEX IS NOT INTERPOLATED; THE COLOUR IS.**
                //
                // Index 3.5 is not a colour, and blending two indices picks
                // an unrelated third entry — the rainbow banding Marc met on
                // a hydrophobicity surface on 2026-12-07. The slot therefore
                // never crosses the triangle.
                //
                // Taking the first vertex's slot for the whole triangle
                // avoids that too, and is what this line did until Marc
                // said the transitions *"show heavy triangulation"*. They
                // did: a figure that steps colour along triangle edges draws
                // the approximation instead of the object. So each vertex is
                // looked up and the three COLOURS are blended on the same
                // barycentric weights as the normal above — which is also
                // what `RibbonOut.colour` now does on the raster path, so
                // the two tiers agree.
                //
                // (That blend was rejected the same day: see attempt 2 at
                // `RibbonOut.colour`. One of the three is chosen.)
                //
                // **THIS SAID, UNTIL 2026-12-11, that the vertex with the
                // largest barycentric weight "is what the rasteriser's
                // fragment arrives at", so that "the two tiers therefore
                // draw the same boundary in the same place".** They did
                // not, on any triangle with two corners of one colour, and
                // nothing had compared them: 6.6 pixels in a thousand
                // coloured differently on a two-colour cartoon through the
                // app's camera, 0.2 now (`ColourBoundaryTests`). Neither
                // tier draws a colour no vertex holds -- which matters
                // because orange and blue blend to a GREY, and grey is a
                // category in the very legend beside them.
                float w0 = 1.0 - bc.x - bc.y;
                if (u.params.w < 0.5) {
                    // AS IT WAS, kept because the test of one is the
                    // difference from the other. See `boundaryAA`.
                    uint pick = (w0 >= bc.x && w0 >= bc.y) ? i0
                              : (bc.x >= bc.y ? i1 : i2);
                    albedo = paletteAt(palette, ribVerts[pick * 2u].w, faults);
                } else {
                    // **THE LARGEST WEIGHT WAS NOT THE RASTERISER'S CHOICE,
                    // and the difference is the sawtooth Marc sent on
                    // 2026-12-11.** See `ColourBoundary`, which is the one
                    // function both tiers now call.
                    float3 slot = float3(ribVerts[i0 * 2u].w,
                                         ribVerts[i1 * 2u].w,
                                         ribVerts[i2 * 2u].w);
                    // ONE COLOUR AT ALL THREE CORNERS, which is nearly every
                    // triangle there is, and nothing below is needed.
                    albedo = paletteAt(palette, slot.x, faults);
                    if (slot.x != slot.y || slot.x != slot.z) {
                        // The line is hard here, and for every sample. A
                        // dragged frame's is made a pixel soft afterwards,
                        // by `coverage`, which is told where to look by
                        // the fourth number of the normal guide: this hit
                        // is on a triangle of two colours. See there for
                        // why none of it is done in this kernel.
                        BoundaryChoice c = boundaryChoice(
                            slot, float3(w0, bc.x, bc.y), float3(0.0),
                            float3(0.0), false);
                        band = true;
                        albedo = paletteAt(palette, slot[c.first], faults);
                    }
                }
                albedoSet = true;
                // The selection flag is the LOW BIT of the normal's fourth
                // float; the rest of it is the residue's pick id, packed as
                // `id * 2 + selected`. Reading the float whole lit every
                // residue with a non-zero id, which is all of them: the
                // first build of this drew the entire cartoon selected.
                //
                // **AND IT DREW THE ENTIRE SURFACE SELECTED, four builds
                // later, for the same reason in a different disguise.** The
                // surface rides in this mesh and packs `colour + fraction`
                // into the same float, so `fmod` of 7.999 is 1.999 and half
                // the palette read as selected. The raster shader is told
                // which mesh it has by a uniform; the tracer is not, and
                // there is no uniform here to add. A pick id is a WHOLE
                // number — that is the whole test, and it needs no uniform.
                float packedID = ribVerts[i0 * 2u + 1u].w;
                selected = depth == 0
                    && packedID == floor(packedID)
                    && fmod(packedID, 2.0) > 0.5;

                // **AND THE SOFT COLOUR BOUNDARY, WHICH THE TRACER DID
                // NOT HAVE.**
                //
                // `SurfaceBuilder` writes `otherSlot + distance` into this
                // same float on a surface, and the raster shader reads it
                // as a band and blends across the boundary. The tracer did
                // not, so `show the protein as surface` had a soft edge
                // while the camera moved and a hard one the moment it
                // settled and the traced frame took over — which is the
                // frame Marc looks at. *"the surface should be smoother
                // and I want smoother transitions between colors, and not
                // straight line edge transitions"*, 2026-12-14.
                //
                // **No uniform, by the same test as the pick id above.**
                // The raster shader is told which mesh it has; this kernel
                // is not. A cartoon packs a whole number here and a
                // surface packs a fraction, so a fraction IS the test, and
                // the cartoon's hard boundary — the 2026-12-11 ruling that
                // neither tier may draw a colour no vertex holds, because
                // orange and blue blend to a grey the legend has a
                // category for — is untouched.
                //
                // All three corners of a band triangle carry the SAME
                // `otherSlot`, so interpolating the whole float is safe:
                // `floor` is constant across it and only the distance
                // varies. See the unshared triangles in `SurfaceBuilder`.
                float sw0 = 1.0 - bc.x - bc.y;
                float ps0 = ribVerts[i0 * 2u + 1u].w;
                float ps1 = ribVerts[i1 * 2u + 1u].w;
                float ps2 = ribVerts[i2 * 2u + 1u].w;
                float packedSeam = sw0 * ps0 + bc.x * ps1 + bc.y * ps2;
                // **THE INVARIANT ABOVE IS TESTED, NOT ASSUMED — and
                // until 2026-12-29 it was assumed and false.**
                //
                // "A cartoon packs a whole number here and a surface packs
                // a fraction, so a fraction IS the test" is true of each
                // CORNER and false of the interpolation of three of them.
                // A cartoon triangle whose corners belong to different
                // residues carries three different whole numbers, and a
                // barycentric blend of those is fractional nearly
                // everywhere — so every such triangle entered this branch,
                // took `floor(packedSeam)` (half a residue pick id, in the
                // thousands) as a palette slot, and read a 256-entry
                // BUFFER out of bounds. The rasiteriser reads the same slot
                // from a texture, which clamps, so only the traced picture
                // showed it: saturated dots on the cartoon inside a cut,
                // in whichever channels the memory past the palette
                // happened to make not-a-number. Measured on 1UBQ at
                // ~1.5 million out-of-range reads a run, and 4237
                // non-finite samples on a run that speckled against 0 on
                // one that did not. See `RENDERER.md`.
                //
                // So all three corners must be fractional AND name the
                // same other slot, which is exactly what `SurfaceBuilder`
                // writes on a band triangle and what a cartoon can never
                // write.
                bool bandTriangle = ps0 != floor(ps0)
                                 && ps1 != floor(ps1)
                                 && ps2 != floor(ps2)
                                 && floor(ps0) == floor(ps1)
                                 && floor(ps0) == floor(ps2);
                if (u.seam.y > 0.5 && bandTriangle) {
                    float otherSlot = floor(packedSeam);
                    float t = clamp(packedSeam - otherSlot, 0.0, 1.0);
                    float3 across = paletteAt(palette, otherSlot, faults);
                    albedo = mix(across, albedo, 0.5 + 0.5 * t);
                }
            } else if (bondGeometry >= 0
                       && int(hit.instance_id) == bondGeometry) {
                // A BOND. The normal points away from the axis, and each
                // half takes its own atom's colour, as the rasteriser's
                // cylinder does.
                float3 a = bonds[hit.primitive_id * 2u].xyz;
                float3 axis = bonds[hit.primitive_id * 2u + 1u].xyz - a;
                float len = max(length(axis), 1e-6);
                axis /= len;
                float along = dot(p - a, axis);
                n = normalize(p - (a + axis * along));
                // Seen from inside, which a bounce can do — and which a
                // camera ray does only when a slab starts it inside the
                // cylinder. See `cutFace`.
                if (dot(n, dir) > 0.0) { n = -n; cutFace = true; }
                idx = uint(bondColours[hit.primitive_id * 2u
                                       + (along < len * 0.5 ? 0u : 1u)]);
            } else {
                float4 s = spheres[hit.primitive_id];
                n = normalize(p - s.xyz);
                // **MARC RULED ON 2026-12-28, and this is the ruling.**
                //
                // This comment used to say the sphere branch deliberately
                // did not flip its normal when hit from inside, because
                // flipping it turned 1UBQ's clipped interiors brown-black:
                // a cut face sits where every light is occluded, so it is
                // unlit whichever way its normal points. It then said that
                // what viewers really do — PyMOL paints an interior colour
                // rather than shading the cut at all — was a decision about
                // GAWP's figures and so Marc's to make, and left the two
                // tiers disagreeing until he made it.
                //
                // He made it: *"I am seeing a speckled mess inside the
                // surface"*, with a photograph of 1ATP clipped at 6 Å. Not
                // dark — SPECKLED, and permanently so, because the figure
                // stops at `ExportSampling.liveTraced` samples and a pixel
                // whose only light is a bounce that escapes the molecule
                // has not converged by then and never will.
                //
                // So the flip happens here now, and `cutFace` carries the
                // rest: the cut is shaded as a wall facing the camera, in
                // the atom's own colour, with no shadow ray and no bounce —
                // which is what `ImpostorShaders` has painted all along,
                // so tier A and tier C finally draw the same cut.
                if (dot(n, dir) > 0.0) { n = -n; cutFace = true; }
                // Albedo from the SAME palette index tier A uses, so a traced
                // figure is the same colours as the one it was approved from.
                idx = uint(colours[hit.primitive_id]);
            }
            if (!albedoSet) { albedo = palette[idx].rgb; }
            // **A SELECTED CARTOON RESIDUE, AS THE RASTERISER MARKS ONE.**
            // `RibbonMesh`'s fragment stage lifts a selected residue away
            // from its own luminance and adds an unlit cyan glow where the
            // ribbon turns from the eye. The tracer read the flag for
            // nothing, so a traced selection was the outline alone. The
            // same three numbers: 10% lift, 25% more at the rim, and the
            // glow at 1.35. Chrome, and absent from an export for the same
            // reason it is there: the exporter builds its mesh unselected.
            if (selected) {
                float facing = abs(dot(n, dir));
                float rim = pow(1.0 - facing, 2.0);
                float luma = dot(albedo, float3(0.2126, 0.7152, 0.0722));
                float3 toward = luma > 0.5 ? float3(0.0) : float3(1.0);
                albedo = mix(albedo, toward, 0.10 + rim * 0.25);
                radiance += float3(0.25, 0.85, 1.0)
                    * pow(1.0 - facing, 1.5) * 1.35;
            }

            // **A CUT IS A WALL, AND A WALL IS NOT INTEGRATED.**
            //
            // `clip the view to 6 angstroms` on a surfaced 1ATP put the eye
            // inside the molecule, so the camera ray's first hit is the far
            // wall of a cavity. Every light there is occluded: the shadow
            // ray hits the material the slab did not remove, so the direct
            // term is the floor alone, and ALL of the pixel's brightness
            // arrives through a bounce that has to escape the molecule to
            // find the sky. Those escapes are rare and each one is worth a
            // lot, which is a path tracer's definition of a firefly — and
            // the view stops at `ExportSampling.liveTraced` samples, so the
            // fireflies are not averaged out later. They are the picture.
            // That is the "speckled mess" Marc photographed, and it is
            // permanent: a capture 45 s after the camera settled is the
            // same image as one taken immediately.
            //
            // There is no sample count that fixes it, because the variance
            // is in the integrand. What fixes it is not integrating: a cut
            // face is not a surface of the molecule, it is where the slab
            // passed through, and the honest thing to draw is a wall. So
            // the normal faces the eye, the key lights it unshadowed (a cut
            // is not in the shade of the material that was taken away), and
            // the path STOPS — no bounce, no second ray, nothing random.
            // The same pixel comes back the same value every sample, which
            // is why the speckle cannot survive this.
            //
            // `-dir` and the key's own rig are exactly what
            // `ImpostorShaders` paints on a clipped sphere, so this is also
            // the two tiers agreeing for the first time.
            //
            // GATED ON `u.slab.x`: with no slab a camera ray never meets a
            // facet that faces away, so this is unreachable and an
            // unclipped figure is untouched — `ByteExactRenderTests`.
            if (cutFace && depth == 0 && u.slab.x > 0.5) {
                n = -dir;
                float3 keyDir = normalize(u.light.xyz);
                float cutRim = max(dot(n, u.rimLight.xyz), 0.0)
                             * u.rimLight.w;
                float3 wall = albedo * (u.rig.w
                                        + u.rig.x * max(dot(n, keyDir), 0.0)
                                        + cutRim);
                if (writeGuides) {
                    // Not a colour boundary: a wall is one flat colour, so
                    // `coverage` has nothing to soften here.
                    gNormal.write(float4(n, 1.0), tid);
                    gAlbedo.write(float4(albedo, length(p - u.eye.xyz)), tid);
                }
                if (writeDirect) {
                    // 1 + 1, as the miss branch writes: nothing was
                    // shadowed and there is no bounce to skip, so this
                    // pixel is complete whatever the indirect phase.
                    gDirect.write(float4(wall, 2.0), tid);
                }
                radiance += throughput * wall;
                break;
            }

            // Written from the FIRST hit only. Later bounces are where the
            // randomness lives, so a guide taken from them would carry the
            // noise it exists to help remove.
            if (depth == 0 && writeGuides) {
                // The fourth number: 2 where `coverage` should look for a
                // colour boundary, 1 on any other surface.
                gNormal.write(float4(n, band ? 2.0 : 1.0), tid);
                // FROM THE EYE, not along this ray from the near plane:
                // `TemporalReuse` compares it with the distance another
                // camera would have seen the same point at.
                gAlbedo.write(float4(albedo, length(p - u.eye.xyz)), tid);
            }
            // A soft shadow ray towards the key light. Softness widens the
            // cone, which is what turns a hard contact edge into the gradient
            // a reader perceives as depth.
            float3 L = normalize(u.light.xyz);
            bool first = stratified && depth == 0;
            // A centred frame with a soft lamp draws the SAME point of
            // the lamp at each pixel every time: the pattern stays on the
            // glass, and what the filter leaves of it does not boil.
            bool softLamp = u.fill.z > 0.5;
            uint lampIndex = centred ? 0u : index;
            float l1 = first ? sequence(pixelKey, lampIndex, 2) : rand(state);
            float l2 = first ? sequence(pixelKey, lampIndex, 3) : rand(state);
            float3 jl = hemisphere(L, l1 * u.light.w, l2);
            ray sr;
            // **OFF THE GEOMETRIC SURFACE, by a fraction of the facet.**
            // Along the shading normal and by a fixed 1e-3 Å, a smooth-shaded
            // mesh shadowed itself: `dot(n, L)` can be positive on the
            // interpolated normal while the facet itself faces away, so the
            // ray left into its own neighbour and the pixel came back black.
            float3 offN = length_squared(geoN) > 1e-12 ? geoN : n;
            if (dot(offN, n) < 0.0) { offN = -offN; }
            // **AND SCALED BY THE SLOPE, because that is where acne is.**
            //
            // A flat 5% of the facet still left a one-pixel dark hairline
            // along every crease of a traced surface — visible at ordinary
            // zoom, and the reason a smooth surface still read as cracked.
            // Raising the constant to 25% removed 590 regions of it, but a
            // bias that large everywhere lifts a contact shadow off the
            // thing casting it.
            //
            // The error a bias has to clear is the facet's own rise across
            // its width, which is the facet size times the TANGENT of the
            // angle between the surface and the light: nothing at normal
            // incidence, unbounded at grazing. So the bias is the same 5%
            // where contact shadows live and grows where the acne is,
            // capped so a silhouette cannot push it to infinity.
            float ndl = max(dot(n, L), 0.0);
            float slope = sqrt(max(0.0, 1.0 - ndl * ndl)) / max(ndl, 0.05);
            float eps = max(1e-3, hitScale * 0.05 * (1.0 + min(slope, 8.0)));
            sr.origin = p + offN * eps + n * 1e-3;
            sr.direction = centred && depth == 0 && !softLamp
                ? L : normalize(mix(L, jl, u.light.w));
            sr.min_distance = eps;
            sr.max_distance = 1e4;
            // **A SHADOW RAY STOPS WHERE THE SLAB DOES — 2026-12-28.**
            //
            // Material in FRONT of the slab's near plane is material the
            // clip took out of the picture, and it was still stopping the
            // light. So `clip the view to 6 angstroms` opened a cavity
            // whose every shadow ray hit the half of the molecule that is
            // no longer drawn: the direct term was the ambient floor
            // alone, the cartoon inside the cut came back BLACK, and the
            // only brightness anywhere on it arrived through a bounce
            // that escaped the molecule — one sample in hundreds,
            // enormous when it lands. That is what the red and blue dots
            // over the exposed strands are in the photograph, and
            // painting the cut FACE flat does not touch them, because
            // those pixels are not cut faces.
            //
            // The ray leaves the slab where `dot(q - eye, fwd)` falls
            // below the front plane; past that point the occluders are
            // invisible, so traversal is told to stop there. Occluders
            // between the shading point and that crossing are inside the
            // slab, are on screen, and still cast — a clipped figure
            // keeps its own shadows, which is the whole reason this is a
            // ray cast and not an ambient term.
            //
            // Gated on `u.slab.x`, so an unclipped figure's shadow rays
            // are untouched and `ByteExactRenderTests` still holds.
            sr.max_distance = min(sr.max_distance,
                                  slabReach(u, sr.origin, sr.direction));
            auto shadow = shadowIsect.intersect(sr, accel, table);
            float lit = shadow.type == intersection_type::none
                ? max(dot(n, L), 0.0) : 0.0;

            // A SHADOWED KEY AND A SMALL FLOOR, and nothing else at the
            // hit. The fill and the ambient arrive through the bounce
            // below, so that they are occluded where the molecule occludes
            // them: that is what makes a pocket darker than a face. See
            // `trace` for the rig this replaced and why it read as flat.
            // **AND THE RIM, UNSHADOWED.** A rim light that casts
            // shadows is not a rim light: its whole job is to put a
            // bright edge on the side the key cannot reach, and the
            // raymarch path does not shadow it either. Clamped into the
            // same budget above, so this separates the figure from the
            // page without brightening it.
            float rimLit = max(dot(n, u.rimLight.xyz), 0.0) * u.rimLight.w;
            float3 directLight = albedo * (u.rig.w + u.rig.x * lit + rimLit);
            if (depth == 0 && writeDirect) {
                // **THE DIRECT LIGHT AS IT WOULD BE WITH NO SHADOW, and
                // how much of it the shadow left.** The two multiply to
                // `directLight` exactly: the floor and the key share one
                // albedo, so the shadow scales every channel alike.
                //
                // Apart, because they are different kinds of thing. The
                // unshadowed light is shading — exact, smooth, and full of
                // the detail a filter must not touch. The share is a
                // number between nought and one that is noise wherever
                // the lamp is partly hidden, and that is what
                // `Denoiser.live` smooths.
                //
                // THE ALPHA CARRIES TWO THINGS, read by
                // `TemporalReuse.blend`. Its size less one is that share.
                // Its SIGN is whether this pixel's indirect was traced
                // this frame: negative when it was skipped and the
                // history must stand in for it.
                // **THE RIM IS IN BOTH TERMS**, because it is light the
                // shadow ray never touched. Left out of `open` the two
                // would stop multiplying to `directLight` and the
                // denoiser would smooth a guide missing the separation
                // light — the invariant this comment asserts is exactly
                // the one a new light breaks if nobody looks.
                float open = u.rig.w + u.rig.x * max(dot(n, L), 0.0)
                           + rimLit;
                float share = open > 1e-6
                    ? (u.rig.w + u.rig.x * lit + rimLit) / open : 1.0;
                gDirect.write(float4(albedo * open,
                                     (doIndirect ? 1.0 : -1.0)
                                         * (1.0 + share)), tid);
            }
            radiance += throughput * directLight;
            throughput *= albedo * 0.55;

            // Next bounce: a cosine-weighted direction in the hemisphere.
            // This is what makes it a PATH tracer rather than a ray caster —
            // light arriving from the rest of the molecule is what fills a
            // pocket with the soft gradient a surface figure needs.
            float b1 = first ? sequence(pixelKey, index, 4) : rand(state);
            float b2 = first ? sequence(pixelKey, index, 5) : rand(state);
            dir = hemisphere(n, b1, b2);
            // **THE SAME OFFSET THE SHADOW RAY GETS.**
            //
            // A fixed 1e-3 Å along the SHADING normal is what the shadow
            // ray had before 2026-12-13, and it failed for the same reason
            // here: on a smooth-shaded mesh the facet can face away from
            // the direction the ray leaves in, so the bounce starts under
            // its own triangle and comes back as a dark mark. It shows
            // worst under `ambient only`, where occlusion is ALL the
            // shading there is and every one of those marks is the figure.
            //
            // Scaled by the slope the same way: a cosine-weighted bounce
            // is most often near the normal and sometimes near grazing,
            // and it is the grazing ones that self-hit.
            float3 bN = length_squared(geoN) > 1e-12 ? geoN : n;
            if (dot(bN, n) < 0.0) { bN = -bN; }
            float bndl = max(dot(n, dir), 0.0);
            float bslope = sqrt(max(0.0, 1.0 - bndl * bndl))
                / max(bndl, 0.05);
            float beps = max(1e-3,
                             hitScale * 0.05 * (1.0 + min(bslope, 8.0)));
            origin = p + bN * beps + n * 1e-3;
        }

        // **ONE SAMPLE CANNOT OUTVOTE THE OTHER 255.**
        //
        // A firefly is a single sample returning far more light than its
        // neighbours; at 256 samples the mean still carries a 255th of
        // it, which reads as a dot rather than as grain. The check says
        // precisely that — the speckle "never averages out because the
        // view stops at 256 samples".
        //
        // Bounded here, at the one place every contribution has landed:
        // the sky and ground term, the flat cut-face paint, and each
        // bounce's direct light. Clamping ONLY the indirect bounce term
        // was tried first and is inert — dropping that clamp to 0.15
        // moved the settled grain from 1.87 to 1.88 and left the
        // fireflies at 0.2, so the outliers do not come down that path.
        // Without that control, ten green runs would have been read as a
        // fix.
        //
        // The ceiling is far above anything a lit surface returns, so an
        // ordinary figure is untouched; what it removes is the single
        // sample that no number of later ones can outvote.
        // **A NaN IS NOT A FIREFLY, AND THE DIFFERENCE IS THE WHOLE
        // DEFECT.** Counted before it is scrubbed, per channel, so that a
        // run which speckles has to SAY it produced one: a fix that cannot
        // prove it fired is the trap this hunt has fallen into twice.
        bool3 bad = !isfinite(radiance);
        if (any(bad)) {
            atomic_fetch_add_explicit(&faults[0], 1u, memory_order_relaxed);
            if (bad.x) { atomic_fetch_add_explicit(&faults[1], 1u,
                                                   memory_order_relaxed); }
            if (bad.y) { atomic_fetch_add_explicit(&faults[2], 1u,
                                                   memory_order_relaxed); }
            if (bad.z) { atomic_fetch_add_explicit(&faults[3], 1u,
                                                   memory_order_relaxed); }
        }
        out.write(float4(radiance, 1.0), tid);
    }

    // ---- `coverage`: see `RayTracedTierC.coverage` on the Swift side. ----

    struct CoverageUniforms {
        float4x4 inverseViewProjection;
        float4 eye;      // xyz, w: rays through an edge pixel
        uint4 limits;    // list capacity, threads in a group of the rays,
                         // whether to look for colour boundaries, the
                         // ribbon's instance and one
    };

    // How far before the nearest of a pixel's neighbours and past the
    // furthest one of its rays is followed, in angstroms: more than an
    // atom's radius, which is as far as a surface can fall away inside a
    // pixel.
    constant float coverageMargin = 2.0;

    // The top bit of a listed pixel that is on a ribbon triangle of two
    // colours and no silhouette, and how far apart in depth two neighbouring pixels of one
    // sheet of ribbon may be, in angstroms: a ring of it is 0.47 from the
    // next.
    constant uint coverageKnown = 0x80000000u;
    constant float coverageSheet = 0.5;

    // Eight points, no two in a row or a column, so an edge at any angle
    // is weighed in eighths: two rotated grids of four, the outer one
    // first, because those four are the ones an edge that only clips the
    // pixel will catch.
    constant float2 coverageOffsets[8] = {
        float2(-0.1875, -0.4375), float2(0.4375, -0.1875),
        float2(0.1875, 0.4375), float2(-0.4375, 0.1875),
        float2(-0.3125, -0.0625), float2(-0.0625, 0.3125),
        float2(0.3125, 0.0625), float2(0.0625, -0.3125)
    };

    static float3 unproject(float4x4 inverse, float2 pixel, float2 size,
                            float z) {
        float2 ndc = pixel / size * 2.0 - 1.0;
        ndc.y = -ndc.y;
        float4 p = inverse * float4(ndc, z, 1.0);
        return p.xyz / p.w;
    }

    // THE NINE PIXELS ROUND ONE: the first hit's distance from the eye in
    // each, row by row, negative where the ray met nothing. Four gathers
    // at the pixel's corners rather than nine reads, because this is asked
    // of every pixel in the picture.
    struct Nine {
        float depth[9];
        int hits;
    };

    static Nine nine(texture2d<float, access::sample> gAlbedo, uint2 tid,
                     float2 size) {
        constexpr sampler s(filter::nearest, address::clamp_to_edge);
        float2 corner = float2(tid);
        // Each is (left below, right below, right above, left above) of
        // the four texels meeting at that corner, "below" being the next
        // row down the picture.
        float4 a = gAlbedo.gather(s, corner / size, int2(0), component::w);
        float4 b = gAlbedo.gather(s, (corner + float2(1.0, 0.0)) / size,
                                  int2(0), component::w);
        float4 c = gAlbedo.gather(s, (corner + float2(0.0, 1.0)) / size,
                                  int2(0), component::w);
        float4 d = gAlbedo.gather(s, (corner + float2(1.0, 1.0)) / size,
                                  int2(0), component::w);
        Nine n;
        n.depth[0] = a.w; n.depth[1] = a.z; n.depth[2] = b.z;
        n.depth[3] = a.x; n.depth[4] = a.y; n.depth[5] = b.y;
        n.depth[6] = c.x; n.depth[7] = c.y; n.depth[8] = d.y;
        n.hits = 0;
        for (int k = 0; k < 9; ++k) {
            if (n.depth[k] >= 0.0) { n.hits += 1; }
        }
        return n;
    }

    // A ray's near and far points are straight-line functions of where in
    // the picture it goes, so three of each give every ray a pixel and its
    // neighbours need.
    struct Lens {
        float3 n0, nx, ny, f0, fx, fy;
    };

    static Lens lens(float4x4 inverse, uint2 tid, float2 size) {
        float2 centre = float2(tid) + 0.5;
        Lens l;
        l.n0 = unproject(inverse, centre, size, 0.0);
        l.nx = unproject(inverse, centre + float2(1.0, 0.0), size, 0.0) - l.n0;
        l.ny = unproject(inverse, centre + float2(0.0, 1.0), size, 0.0) - l.n0;
        l.f0 = unproject(inverse, centre, size, 1.0);
        l.fx = unproject(inverse, centre + float2(1.0, 0.0), size, 1.0) - l.f0;
        l.fy = unproject(inverse, centre + float2(0.0, 1.0), size, 1.0) - l.f0;
        return l;
    }

    // WHERE A FIRST HIT IS, `d` pixels from this one's centre. The guide
    // holds its distance from the EYE, which along a perspective ray is
    // the distance along it and along an orthographic one is not, so it is
    // solved for rather than assumed.
    static float along(float3 origin, float3 dir, float3 eye, float depth) {
        float3 o = origin - eye;
        float b = dot(o, dir);
        return -b + sqrt(max(b * b - dot(o, o) + depth * depth, 0.0));
    }

    static float3 hitPoint(Lens l, float2 d, float3 eye, float depth) {
        float3 origin = l.n0 + l.nx * d.x + l.ny * d.y;
        float3 dir = normalize(l.f0 + l.fx * d.x + l.fy * d.y - origin);
        return origin + dir * along(origin, dir, eye, depth);
    }

    // The guides are half floats: good to a sixteenth of an angstrom at a
    // hundred. Anything nearer a surface's own plane than this is on it.
    static float coverageSlack(Nine n) {
        float reach = 0.0;
        for (int k = 0; k < 9; ++k) { reach = max(reach, n.depth[k]); }
        return 0.06 + reach * 0.0015;
    }

    // FIND THE PIXELS WITH AN EDGE IN THEM, and list them. Every pixel of
    // the picture runs this and nearly all of them stop at the first
    // line, so it does no tracing.
    kernel void coverageFind(uint2 tid [[thread_position_in_grid]],
                             texture2d<float, access::read> gNormal [[texture(0)]],
                             texture2d<float, access::sample> gAlbedo [[texture(1)]],
                             texture2d<uint, access::write> out [[texture(2)]],
                             device atomic_uint *state [[buffer(0)]],
                             device uint *list [[buffer(1)]],
                             constant CoverageUniforms &u [[buffer(2)]]) {
        uint w = out.get_width(), h = out.get_height();
        if (tid.x >= w || tid.y >= h) { return; }
        out.write(uint4(0u), tid);
        float2 size = float2(w, h);
        Nine n = nine(gAlbedo, tid, size);
        // OPEN GROUND, which is four pixels in five.
        if (n.hits == 0) { return; }
        // IS THERE AN EDGE HERE? Some of the nine saw nothing, or one of
        // them is off the plane this pixel's own surface lies in. The
        // plane, not the distance: a face turned well away from the view
        // changes its distance by more from one pixel to the next than
        // two ribbons are apart.
        //
        // THE FOUR BESIDE IT, not the four at its corners. An edge that
        // parts a pixel from a diagonal neighbour alone clips a corner of
        // one of them, an eighth of it at most, and asking the corners
        // too lists more pixels for that.
        bool here = n.depth[4] >= 0.0;
        bool edge = (n.depth[1] >= 0.0) != here || (n.depth[3] >= 0.0) != here
                 || (n.depth[5] >= 0.0) != here || (n.depth[7] >= 0.0) != here;
        if (!edge && here) {
            float slack = coverageSlack(n);
            float spread = 0.0;
            for (int k = 1; k < 9; k += 2) {
                spread = max(spread, abs(n.depth[k] - n.depth[4]));
            }
            if (spread > slack) {
                Lens l = lens(u.inverseViewProjection, tid, size);
                float3 at = hitPoint(l, float2(0.0), u.eye.xyz, n.depth[4]);
                float3 facing = gNormal.read(tid).xyz;
                for (int k = 1; k < 9 && !edge; k += 2) {
                    float3 p = hitPoint(l, float2(k % 3 - 1, k / 3 - 1),
                                        u.eye.xyz, n.depth[k]);
                    edge = abs(dot(p - at, facing)) > slack;
                }
            }
        }
        if (!edge) {
            // **A COLOUR BOUNDARY MAY CROSS IT**: `trace` hit a ribbon
            // triangle of two colours here. Listed with its top bit set,
            // which sends `coverage` to work out how much of the pixel
            // each has instead of tracing its eight rays.
            //
            // The read is a texel for every pixel of the figure, and is
            // 0.2 to 0.3 ms of a dragged frame at 2880 x 1800. A scene
            // with no ribbon in it does not pay it.
            if (here && u.limits.z != 0u && u.limits.w != 0u
                && gNormal.read(tid).w > 1.5) {
                uint at = atomic_fetch_add_explicit(state, 1u,
                                                    memory_order_relaxed);
                if (at < u.limits.x) {
                    list[at] = (tid.y * w + tid.x) | coverageKnown;
                }
            }
            return;
        }
        // Past the end of the list a pixel is left as it was, and shown
        // as it would have been without any of this.
        uint slot = atomic_fetch_add_explicit(state, 1u, memory_order_relaxed);
        if (slot < u.limits.x) { list[slot] = tid.y * w + tid.x; }
    }

    kernel void coverageCount(device uint *state [[buffer(0)]],
                              constant CoverageUniforms &u [[buffer(2)]]) {
        uint n = min(state[0], u.limits.x);
        state[4] = n;
        state[1] = (n + u.limits.y - 1u) / max(u.limits.y, 1u);
        state[2] = 1u;
        state[3] = 1u;
        state[0] = 0u;
    }

    // THE RAYS, one thread for each listed pixel and nothing else.
    kernel void coverage(uint gid [[thread_position_in_grid]],
                         texture2d<float, access::read> gNormal [[texture(0)]],
                         texture2d<float, access::sample> gAlbedo [[texture(1)]],
                         texture2d<uint, access::write> out [[texture(2)]],
                         device const uint *state [[buffer(0)]],
                         device const uint *list [[buffer(1)]],
                         constant CoverageUniforms &u [[buffer(2)]],
                         instance_acceleration_structure accel [[buffer(3)]],
                         intersection_function_table<instancing, triangle_data> table [[buffer(4)]],
                         device const float4 *ribVerts [[buffer(5)]],
                         device const uint *ribIdx [[buffer(6)]]) {
        if (gid >= state[4]) { return; }
        if ((list[gid] & coverageKnown) != 0u) {
            // **A COLOUR BOUNDARY, MADE A PIXEL SOFT.** Two colours of one
            // ribbon meet somewhere near this pixel. The ray through its
            // centre is traced again to find the triangle; the rays of
            // the pixel to its right and the one below are met with that
            // triangle's plane, which says what one pixel is worth in the
            // triangle's weights through whichever camera made the rays;
            // and `boundaryChoice` turns that into how much of the pixel
            // is across the line. `cover` then shows the pixel as so many
            // eighths of the neighbour on that side, from the finished
            // colours.
            //
            // THE PIXEL IS NOT SHADED AS A MIXTURE, and none of this is in
            // `trace`. Four builds, in the order they failed:
            //
            //  * the mixture in the albedo guide is no neighbour's
            //    albedo, and that guide is how `TemporalReuse` and
            //    `Denoiser.live` tell one surface from another: dark dots
            //    strung along every boundary;
            //  * the mixture in the light only: the bounced light was
            //    still filtered with one side's, so the line was soft
            //    where the lamp fell and hard in every shadow;
            //  * the width worked out in `trace` and the pixel marked in
            //    the normal guide: right in the picture, and 0.15 to
            //    0.4 ms on every dragged frame of every figure, cartoon
            //    or not;
            //  * the same with a list instead of the guide: 0.5 to 0.9 ms.
            //    With the arithmetic compiled out of `trace` and nothing
            //    else changed the cost went, so it was the kernel being
            //    bigger and not anything it did.
            //
            // One ray for each such pixel costs the pixels near a line and
            // no others.
            uint w = out.get_width(), h = out.get_height();
            uint pixel = list[gid] & 0x7FFFFFFFu;
            uint2 tid = uint2(pixel % w, pixel / w);
            if (tid.y >= h || u.limits.w == 0u) { return; }
            float2 size = float2(w, h);
            Nine n = nine(gAlbedo, tid, size);
            if (n.depth[4] < 0.0) { return; }
            Lens l = lens(u.inverseViewProjection, tid, size);
            ray r;
            r.origin = l.n0;
            r.direction = normalize(l.f0 - l.n0);
            // `trace`'s own ray, end to end, and not the short stretch
            // about the depth guide that the rays below are given.
            r.min_distance = 1e-3;
            r.max_distance = 1e4;
            intersector<instancing, triangle_data> isect;
            auto hit = isect.intersect(r, accel, table);
            if (hit.type != intersection_type::triangle
                || hit.instance_id + 1u != u.limits.w) { return; }
            uint t = hit.primitive_id * 3u;
            uint i0 = ribIdx[t], i1 = ribIdx[t + 1u], i2 = ribIdx[t + 2u];
            float3 slot = float3(ribVerts[i0 * 2u].w, ribVerts[i1 * 2u].w,
                                 ribVerts[i2 * 2u].w);
            if (slot.x == slot.y && slot.x == slot.z) { return; }
            float3 p0 = ribVerts[i0 * 2u].xyz;
            float3 e1 = ribVerts[i1 * 2u].xyz - p0;
            float3 e2 = ribVerts[i2 * 2u].xyz - p0;
            float2 bc = hit.triangle_barycentric_coord;
            float3 ao = l.n0 + l.nx, bo = l.n0 + l.ny;
            // Against this ray met with the plane the same way, and not
            // against the weights the intersector gave: the difference
            // of two answers from one sum is what a pixel is worth, and
            // of two from different sums is partly their disagreement.
            float2 here = planeWeights(r.origin, r.direction, p0, e1, e2);
            float2 ax = planeWeights(ao, normalize(l.f0 + l.fx - ao),
                                     p0, e1, e2) - here;
            float2 ay = planeWeights(bo, normalize(l.f0 + l.fy - bo),
                                     p0, e1, e2) - here;
            float3 wx = float3(-ax.x - ax.y, ax.x, ax.y);
            float3 wy = float3(-ay.x - ay.y, ay.x, ay.y);
            if (!all(isfinite(wx)) || !all(isfinite(wy))) { return; }
            BoundaryChoice c = boundaryChoice(
                slot, float3(1.0 - bc.x - bc.y, bc.x, bc.y), wx, wy, true);
            if (c.second == c.first) { return; }
            // An eighth or more of it is the other side's, and never more
            // than half: past half it would be the other side's pixel.
            uint eighths = uint(min(round((1.0 - c.share) * 8.0), 4.0));
            float2 across = -normalize(c.inward);
            if (eighths == 0u || !all(isfinite(across))) { return; }
            int2 way = int2(across.x > 0.3827 ? 1
                              : (across.x < -0.3827 ? -1 : 0),
                            across.y > 0.3827 ? 1
                              : (across.y < -0.3827 ? -1 : 0));
            // Which of the nine, row by row, as `nine` has them.
            uint to = uint((way.y + 1) * 3 + (way.x + 1));
            // Only where that neighbour is the same sheet: across a fold
            // it is another residue altogether.
            if (to == 4u) { return; }
            // **AND ONLY IF THAT NEIGHBOUR IS ANOTHER COLOUR, which it is
            // not always.** This ray is `trace`'s by the same sum, and
            // through the orthographic camera it is the same ray. Through
            // a perspective one the far point is a division by a number
            // close to nought, two kernels round it differently, and the
            // two rays part by a tenth of a pixel: one pixel in twelve
            // that this put just on one side of the line, `trace` had put
            // just on the other, and it was told to borrow from a
            // neighbour of its own colour -- which left it hard, a tooth
            // in an otherwise soft line. Such a pixel is within that
            // tenth of the line, so it is half its neighbour on the
            // OTHER side.
            float3 mine = gAlbedo.read(tid).rgb;
            int2 top = int2(int(w) - 1, int(h) - 1);
            int2 step = int2(int(to % 3u) - 1, int(to / 3u) - 1);
            if (all(gAlbedo.read(uint2(clamp(int2(tid) + step, int2(0), top)))
                        .rgb == mine)) {
                to = 8u - to;
                step = -step;
                eighths = 4u;
                if (all(gAlbedo.read(uint2(clamp(int2(tid) + step, int2(0),
                                                 top))).rgb == mine)) {
                    return;
                }
            }
            if (n.depth[to] < 0.0
                || abs(n.depth[to] - n.depth[4]) > coverageSheet) { return; }
            uint code = 0u;
            for (uint k = 0u; k < 8u; ++k) {
                code |= (k < eighths ? to + 1u : 5u) << (4u * k);
            }
            out.write(uint4(code), tid);
            return;
        }
        uint w = out.get_width(), h = out.get_height();
        uint2 tid = uint2(list[gid] % w, list[gid] / w);
        if (tid.y >= h) { return; }
        int2 top = int2(int(w) - 1, int(h) - 1);
        float2 size = float2(w, h);
        Nine n = nine(gAlbedo, tid, size);
        float slack = coverageSlack(n);
        Lens l = lens(u.inverseViewProjection, tid, size);
        float3 point[9];
        float3 facing[9];
        for (int k = 0; k < 9; ++k) {
            point[k] = float3(0.0);
            facing[k] = float3(0.0);
            if (n.depth[k] < 0.0) { continue; }
            int2 d = int2(k % 3 - 1, k / 3 - 1);
            point[k] = hitPoint(l, float2(d), u.eye.xyz, n.depth[k]);
            facing[k] = gNormal.read(uint2(clamp(int2(tid) + d, int2(0),
                                                 top))).xyz;
        }
        // **THE RAYS ARE SHORT.** Whatever one of them can meet, one of the
        // nine centred rays round it has met already, so it need only be
        // followed through the depths those nine found: from a little
        // before the nearest to a little past the furthest. A ray that
        // comes out of the far end has gone past all of them, and is the
        // ground if any of the nine saw the ground and the furthest of
        // them if not.
        float nearest = 1e30, furthest = 0.0;
        int last = 4;
        for (int k = 0; k < 9; ++k) {
            if (n.depth[k] < 0.0) { continue; }
            nearest = min(nearest, n.depth[k]);
            if (n.depth[k] > furthest) { furthest = n.depth[k]; last = k; }
        }
        intersector<instancing, triangle_data> isect;
        uint code = 0u;
        int count = int(u.eye.w);
        for (int s = 0; s < count; ++s) {
            // **FOUR, AND FOUR MORE ONLY IF THEY DISAGREE.** Many
            // listed pixels are beside an edge and not under it — it runs
            // between two pixels' centres and through one of them — and
            // four rays that all land on the pixel's own surface say so.
            if (s == 4 && code == 0x5555u) { break; }
            float2 d = coverageOffsets[s];
            ray r;
            r.origin = l.n0 + l.nx * d.x + l.ny * d.y;
            r.direction = normalize(l.f0 + l.fx * d.x + l.fy * d.y - r.origin);
            r.min_distance = max(along(r.origin, r.direction, u.eye.xyz,
                                       nearest) - coverageMargin, 1e-3);
            r.max_distance = along(r.origin, r.direction, u.eye.xyz,
                                   furthest) + coverageMargin;
            uint which = n.hits < 9 ? 10u : uint(last) + 1u;
            auto hit = isect.intersect(r, accel, table);
            if (hit.type != intersection_type::none) {
                // WHICH OF THE NINE IS THIS THE SURFACE OF? The one whose
                // plane the point lies nearest, and this pixel's own
                // before any other.
                float3 p = r.origin + r.direction * hit.distance;
                float best = 1e30;
                int at = -1;
                if (n.depth[4] >= 0.0
                    && abs(dot(p - point[4], facing[4])) <= slack) {
                    at = 4;
                } else {
                    for (int k = 0; k < 9; ++k) {
                        if (n.depth[k] < 0.0) { continue; }
                        // A little for being further off, so that of two
                        // pixels on the surface the nearer one answers.
                        float2 away = float2(k % 3 - 1, k / 3 - 1) - d;
                        float score = abs(dot(p - point[k], facing[k]))
                            + slack * 0.25 * length(away);
                        if (score < best) { best = score; at = k; }
                    }
                }
                which = uint(at) + 1u;
            }
            code |= which << uint(4 * s);
        }
        out.write(uint4(code), tid);
    }
    """
}

public enum RayTraceError: Error {
    /// The device has no ray-tracing support, or a pipeline could not be
    /// built. Reported rather than silently falling back to tessellation:
    /// `IntersectionStrategy.tessellatedFallback.caveat` exists because that
    /// substitution changes what the figure claims.
    case unsupported
    case allocation
}


public extension RayTracedTierC {

    /// **EVERYTHING THE SCENE DRAWS THAT TIER C CAN TRACE, gathered once.**
    ///
    /// The app, the export and the tests each walked a built scene for its
    /// visible spheres, its palette and its ribbon, and handed them to
    /// `build`. Three copies of "what is in a figure" is how the bonds came
    /// to be in none of them: the rasteriser draws `state.bonds` through its
    /// own pipeline, and nobody gathering for the tracer was looking at it.
    /// The surface had been missed the same way a week earlier.
    ///
    /// So there is one gather, here, and a new kind of geometry is added to
    /// a traced figure in exactly one place. Returns what went in, so a
    /// caller can say so and a test can hold it to the scene.
    @discardableResult
    func build(from state: SceneGPUState)
        throws -> (atoms: Int, triangles: Int, bonds: Int) {
        var spheres: [SIMD4<Float>] = []
        var indices: [UInt8] = []
        let n = state.geometry.atomCount
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: max(n * 4, 1))
        let col = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: max(n, 1))
        for i in 0..<n where state.geometry.isVisible(i) {
            spheres.append(SIMD4(pr[i * 4], pr[i * 4 + 1], pr[i * 4 + 2],
                                 pr[i * 4 + 3]))
            indices.append(col[i])
        }
        // THE BONDS THE RASTERISER DRAWS: every one with a radius, which is
        // its own rule (`cylinder_fragment` discards the rest).
        var bonds: [SIMD4<Float>] = []
        var bondColours: [UInt8] = []
        if let b = state.bonds {
            let c = b.colourIndex.contents()
                .bindMemory(to: UInt8.self, capacity: max(b.bondCount * 2, 1))
            for i in 0..<b.bondCount {
                let (a, e) = b.endpointPair(i)
                guard a.w > 0 else { continue }
                bonds.append(a); bonds.append(e)
                bondColours.append(c[i * 2]); bondColours.append(c[i * 2 + 1])
            }
        }
        // THE SAME PALETTE THE RASTER DRAWS WITH. `PaletteTexture.indices()`
        // is the layout's one owner; a shorter copy here once traced every
        // ramp colour as the default grey.
        // **AND THE SAME SCALE BLOCK.** `indices()` without a ramp fills
        // those 64 slots with viridis, which is right for a B-factor figure
        // and wrong for a charge one — so the traced picture would have
        // disagreed with the raster beside it on exactly the figures the
        // block was added for.
        let rgb: [SIMD4<Float>] = PaletteTexture.indices(
            scale: state.scale).map {
            SIMD4($0.r, $0.g, $0.b, 1)
        }
        try build(positionRadius: spheres, colourIndices: indices,
                  palette: rgb, ribbon: state.ribbon,
                  bonds: bonds, bondColourIndices: bondColours)
        return (spheres.count, (state.ribbon?.indexCount ?? 0) / 3,
                bonds.count / 2)
    }
}

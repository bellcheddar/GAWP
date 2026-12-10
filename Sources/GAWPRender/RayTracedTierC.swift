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

    private struct Uniforms {
        var inverseViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var params: SIMD4<Float>   // atomCount, sampleIndex, bounces, aoRays
        var light: SIMD4<Float>    // key: xyz WORLD direction, w softness
        var fill: SIMD4<Float>     // centred, indirect phase, soft lamp, sampler
        var rig: SIMD4<Float>      // key share, unused, rim, floor
        var ground: SIMD4<Float>   // background rgb, w exposure
        var sky: SIMD4<Float>      // what a bounce that escapes collects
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

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLComputePipelineState
    private let functionTable: MTLIntersectionFunctionTable
    private var structure: MTLAccelerationStructure?
    private var spheres: MTLBuffer?
    private var colours: MTLBuffer?
    private var paletteBuffer: MTLBuffer?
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

    public init(device: MTLDevice) throws {
        guard device.supportsRaytracing else {
            throw RayTraceError.unsupported
        }
        self.device = device
        guard let q = device.makeCommandQueue() else {
            throw RayTraceError.unsupported
        }
        self.queue = q

        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let kernel = library.makeFunction(name: "trace"),
              let sphereFn = library.makeFunction(name: "sphereIntersection"),
              let cylinderFn = library.makeFunction(
                name: "cylinderIntersection")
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
        pipeline = try device.makeComputePipelineState(
            descriptor: desc, options: [], reflection: nil)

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
            geometry.opaque = true  // EXPERIMENT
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
                      sampleIndex: Int, bounces: Int = 2, aoRays: Int = 1,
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
        let total = max(i.key + i.fill + lighting.ambient, 1e-3)
            / Self.exposure
        let shareKey = i.key / total
        let shareSky = (i.fill + lighting.ambient) / total
        let floorLevel = Self.floorShare * shareSky
        let skyLevel = (1 - Self.floorShare) * shareSky / Self.bounceAlbedo
        var u = Uniforms(
            inverseViewProjection: vp.inverse,
            eye: SIMD4(e.x, e.y, e.z, 1),
            params: SIMD4(Float(atomCount),
                          Float((seed ?? sampleIndex) & 0xFFFF),
                          Float(bounces), Float(aoRays)),
            light: SIMD4(key.x, key.y, key.z, 0.12),
            fill: SIMD4(centred ? 1 : 0, Float(indirectPhase),
                        softLamp ? 1 : 0,
                        sampler == .stratified ? 1 : 0),
            rig: SIMD4(shareKey, 0, i.rim, floorLevel),
            ground: SIMD4(background.x, background.y, background.z, 1),
            sky: SIMD4(skyLevel, skyLevel, skyLevel, 1))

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

    static let shader = """
    #include <metal_stdlib>
    #include <metal_raytracing>
    using namespace metal;
    using namespace raytracing;

    struct Uniforms {
        float4x4 inverseViewProjection;
        float4 eye;
        float4 params;   // atomCount, sampleIndex, bounces, aoRays
        float4 light;    // key: xyz WORLD direction, w softness
        float4 fill;     // centred, indirect phase, soft lamp, sampler
        float4 rig;      // key share, unused, rim, floor
        float4 ground;   // background rgb, w exposure
        float4 sky;      // what a bounce that escapes collects
    };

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
                      constant int &bondGeometry [[buffer(13)]]) {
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
            r.max_distance = 1e4;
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
            uint idx = 0;
            // Set by the ribbon branch, which blends three palette colours
            // rather than picking one slot. Every other branch leaves it
            // alone and the slot lookup below stands.
            float3 albedo = float3(0.0);
            bool albedoSet = false;
            bool selected = false;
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
                // A ribbon is two-sided: a sheet lit from behind would come
                // back black without this.
                if (dot(n, dir) > 0.0) { n = -n; }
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
                // The vertex with the largest barycentric weight, which
                // is what the rasteriser's fragment arrives at by taking
                // the nearest of the three to its interpolated colour. The
                // two tiers therefore draw the same boundary in the same
                // place, and neither draws a colour no vertex holds --
                // which matters because orange and blue blend to a GREY,
                // and grey is a category in the very legend beside them.
                float w0 = 1.0 - bc.x - bc.y;
                uint pick = (w0 >= bc.x && w0 >= bc.y) ? i0
                          : (bc.x >= bc.y ? i1 : i2);
                albedo = palette[uint(ribVerts[pick * 2u].w)].rgb;
                albedoSet = true;
                // The selection flag is the LOW BIT of the normal's fourth
                // float; the rest of it is the residue's pick id, packed as
                // `id * 2 + selected`. Reading the float whole lit every
                // residue with a non-zero id, which is all of them: the
                // first build of this drew the entire cartoon selected.
                selected = depth == 0
                    && fmod(ribVerts[i0 * 2u + 1u].w, 2.0) > 0.5;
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
                // Seen from inside, which a bounce can do.
                if (dot(n, dir) > 0.0) { n = -n; }
                idx = uint(bondColours[hit.primitive_id * 2u
                                       + (along < len * 0.5 ? 0u : 1u)]);
            } else {
                float4 s = spheres[hit.primitive_id];
                n = normalize(p - s.xyz);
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

            // Written from the FIRST hit only. Later bounces are where the
            // randomness lives, so a guide taken from them would carry the
            // noise it exists to help remove.
            if (depth == 0 && writeGuides) {
                gNormal.write(float4(n, 1.0), tid);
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
            sr.origin = p + n * 1e-3;
            sr.direction = centred && depth == 0 && !softLamp
                ? L : normalize(mix(L, jl, u.light.w));
            sr.min_distance = 1e-3;
            sr.max_distance = 1e4;
            auto shadow = shadowIsect.intersect(sr, accel, table);
            float lit = shadow.type == intersection_type::none
                ? max(dot(n, L), 0.0) : 0.0;

            // A SHADOWED KEY AND A SMALL FLOOR, and nothing else at the
            // hit. The fill and the ambient arrive through the bounce
            // below, so that they are occluded where the molecule occludes
            // them: that is what makes a pocket darker than a face. See
            // `trace` for the rig this replaced and why it read as flat.
            float3 directLight = albedo * (u.rig.w + u.rig.x * lit);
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
                float open = u.rig.w + u.rig.x * max(dot(n, L), 0.0);
                float share = open > 1e-6
                    ? (u.rig.w + u.rig.x * lit) / open : 1.0;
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
            origin = p + n * 1e-3;
        }

        out.write(float4(radiance, 1.0), tid);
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

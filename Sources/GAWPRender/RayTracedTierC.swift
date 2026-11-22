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

public final class RayTracedTierC {
    public static let outputFormat: MTLPixelFormat = .rgba16Float

    private struct Uniforms {
        var inverseViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var params: SIMD4<Float>   // atomCount, sampleIndex, bounces, aoRays
        var light: SIMD4<Float>    // xyz direction, w softness
        var ground: SIMD4<Float>   // background rgb, w exposure
    }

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
    /// Which geometry index the ribbon occupies, so the kernel can tell a
    /// triangle hit on the ribbon from anything else in the structure.
    private var ribbonGeometryIndex = 0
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
              let sphereFn = library.makeFunction(name: "sphereIntersection")
        else { throw RayTraceError.unsupported }

        // The intersection function is linked into the pipeline, not called
        // from it: Metal RT dispatches it from inside the intersector when a
        // ray enters a bounding box.
        let linked = MTLLinkedFunctions()
        linked.functions = [sphereFn]
        let desc = MTLComputePipelineDescriptor()
        desc.computeFunction = kernel
        desc.linkedFunctions = linked
        desc.threadGroupSizeIsMultipleOfThreadExecutionWidth = true
        pipeline = try device.makeComputePipelineState(
            descriptor: desc, options: [], reflection: nil)

        let tableDesc = MTLIntersectionFunctionTableDescriptor()
        tableDesc.functionCount = 1
        guard let table = pipeline.makeIntersectionFunctionTable(
            descriptor: tableDesc) else { throw RayTraceError.unsupported }
        table.setFunction(pipeline.functionHandle(function: sphereFn),
                          index: 0)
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
                      ribbon: RibbonMesh? = nil) throws {
        atomCount = positionRadius.count
        // The ribbon alone is enough to trace. A cartoon hides its atom
        // impostors, so a cartoon scene reaches here with NO spheres at all,
        // and the old early return made that an empty structure.
        let rib = (ribbon?.indexCount ?? 0) >= 3 ? ribbon : nil
        ribbonTriangles = (rib?.indexCount ?? 0) / 3
        guard atomCount > 0 || rib != nil else { structure = nil; return }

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

        var descriptors: [MTLAccelerationStructureGeometryDescriptor] = []
        if atomCount > 0 {
            let geometry = MTLAccelerationStructureBoundingBoxGeometryDescriptor()
            geometry.boundingBoxBuffer = boxBuffer
            geometry.boundingBoxCount = atomCount
            geometry.intersectionFunctionTableOffset = 0
            descriptors.append(geometry)
        }
        // THE RIBBON, as triangles. Triangle geometry needs no intersection
        // function — Metal intersects it natively — so it carries no table
        // offset and the sphere intersector stays at offset 0 whether or not
        // the spheres are there.
        if let rib, let rv = rib.vertices, let ri = rib.indices {
            let tri = MTLAccelerationStructureTriangleGeometryDescriptor()
            tri.vertexBuffer = rv
            tri.vertexStride = RibbonMesh.bytesPerVertex
            tri.vertexFormat = .float3
            tri.indexBuffer = ri
            tri.indexType = .uint32
            tri.triangleCount = rib.indexCount / 3
            // **OPAQUE, STATED RATHER THAN DEFAULTED.**
            //
            // A non-opaque geometry makes the intersector call the function
            // at its table offset, and offset 0 holds `sphereIntersection`,
            // which is a BOUNDING-BOX function. Every triangle hit was
            // handed to it and rejected, so the acceleration structure built
            // with 19,200 triangles in it and the figure came out pure
            // white — not one non-white pixel — while every count in the
            // run reported success.
            tri.opaque = true
            descriptors.append(tri)
            ribbonVertices = rv
            ribbonIndices = ri
        } else {
            ribbonVertices = nil
            ribbonIndices = nil
        }
        // GEOMETRY INDEX, recorded for the shader. With no spheres the
        // ribbon is geometry 0, not geometry 1, and a hardcoded 1 would read
        // the sphere branch for every cartoon hit.
        ribbonGeometryIndex = (atomCount > 0 && rib != nil) ? 1 : 0

        let accelDesc = MTLPrimitiveAccelerationStructureDescriptor()
        accelDesc.geometryDescriptors = descriptors

        let sizes = device.accelerationStructureSizes(descriptor: accelDesc)
        guard let accel = device.makeAccelerationStructure(
                size: sizes.accelerationStructureSize),
              let scratch = device.makeBuffer(
                length: max(sizes.buildScratchBufferSize, 1),
                options: .storageModePrivate),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeAccelerationStructureCommandEncoder()
        else { throw RayTraceError.allocation }

        enc.build(accelerationStructure: accel, descriptor: accelDesc,
                  scratchBuffer: scratch, scratchBufferOffset: 0)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        structure = accel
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
                      light: SIMD3<Float> = SIMD3(0.4, 0.8, 0.45),
                      background: SIMD3<Float> = SIMD3(1, 1, 1),
                      guides: (normal: MTLTexture, albedo: MTLTexture)? = nil,
                      in buffer: MTLCommandBuffer) {
        // NOT `atomCount > 0`. A cartoon hides every atom impostor and is
        // traced entirely from ribbon triangles, so requiring spheres here
        // made the whole feature a no-op for the default style.
        guard let structure, let spheres, let colours,
              atomCount > 0 || ribbonTriangles > 0 else {
            return
        }
        let aspect = Float(target.width) / Float(max(target.height, 1))
        let vp = camera.viewProjection(aspect: aspect)
        let e = camera.eye
        var u = Uniforms(
            inverseViewProjection: vp.inverse,
            eye: SIMD4(e.x, e.y, e.z, 1),
            params: SIMD4(Float(atomCount), Float(sampleIndex),
                          Float(bounces), Float(aoRays)),
            light: SIMD4(light.x, light.y, light.z, 0.12),
            ground: SIMD4(background.x, background.y, background.z, 1))

        guard let enc = buffer.makeComputeCommandEncoder() else { return }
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
        var writeGuides = guides != nil
        enc.setBytes(&writeGuides, length: MemoryLayout<Bool>.stride, index: 5)
        // The ribbon, and which geometry index it is. Bound even when absent,
        // because a Metal kernel argument may not be left unbound; the index
        // is set to -1 so the kernel never takes the triangle branch.
        enc.setBuffer(ribbonVertices ?? spheres, offset: 0, index: 7)
        enc.setBuffer(ribbonIndices ?? spheres, offset: 0, index: 8)
        var ribGeom = Int32(ribbonVertices == nil ? -1 : ribbonGeometryIndex)
        enc.setBytes(&ribGeom, length: MemoryLayout<Int32>.stride, index: 9)
        if let ribbonVertices { enc.useResource(ribbonVertices, usage: .read) }
        if let ribbonIndices { enc.useResource(ribbonIndices, usage: .read) }
        enc.setAccelerationStructure(structure, bufferIndex: 3)
        enc.setIntersectionFunctionTable(functionTable, bufferIndex: 4)
        // The acceleration structure must be resident for the intersector.
        enc.useResource(structure, usage: .read)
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
        float4 light;    // xyz direction, w softness
        float4 ground;   // background rgb, w exposure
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
    [[intersection(bounding_box)]]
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

    kernel void trace(uint2 tid [[thread_position_in_grid]],
                      texture2d<float, access::write> out [[texture(0)]],
                      texture2d<float, access::write> gNormal [[texture(1)]],
                      texture2d<float, access::write> gAlbedo [[texture(2)]],
                      device const float4 *spheres [[buffer(0)]],
                      device const uchar *colours [[buffer(1)]],
                      constant Uniforms &u [[buffer(2)]],
                      acceleration_structure<> accel [[buffer(3)]],
                      intersection_function_table<> table [[buffer(4)]],
                      constant bool &writeGuides [[buffer(5)]],
                      device const float4 *palette [[buffer(6)]],
                      device const float4 *ribVerts [[buffer(7)]],
                      device const uint *ribIdx [[buffer(8)]],
                      constant int &ribGeometry [[buffer(9)]]) {
        uint w = out.get_width(), h = out.get_height();
        if (tid.x >= w || tid.y >= h) { return; }

        uint state = (tid.y * w + tid.x) * 9781u
                   + uint(u.params.y) * 6271u + 1u;

        // Jittered within the pixel, so repeated samples antialias as well as
        // integrate — the same reason tier B jitters its projection.
        float2 jitter = float2(rand(state), rand(state)) - 0.5;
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
        intersector<> isect;

        float3 radiance = float3(0.0);
        float3 throughput = float3(1.0);
        int bounces = max(int(u.params.z), 1);

        for (int depth = 0; depth < bounces; ++depth) {
            ray r;
            r.origin = origin;
            r.direction = dir;
            r.min_distance = 1e-3;
            r.max_distance = 1e4;
            auto hit = isect.intersect(r, accel, table);
            if (hit.type == intersection_type::none) {
                radiance += throughput * u.ground.xyz;
                if (depth == 0 && writeGuides) {
                    gNormal.write(float4(0.0), tid);
                    gAlbedo.write(float4(u.ground.xyz, 1.0), tid);
                }
                break;
            }
            float3 p = origin + dir * hit.distance;
            float3 n;
            uint idx;
            if (hit.type == intersection_type::triangle
                && ribGeometry >= 0 && int(hit.geometry_id) == ribGeometry) {
                // THE RIBBON. Its vertices are eight floats — xyz, palette
                // index, then the normal and the selection flag — so one
                // vertex is two float4s.
                uint t = hit.primitive_id * 3u;
                uint i0 = ribIdx[t], i1 = ribIdx[t + 1u], i2 = ribIdx[t + 2u];
                float3 p0 = ribVerts[i0 * 2u].xyz;
                float3 p1 = ribVerts[i1 * 2u].xyz;
                float3 p2 = ribVerts[i2 * 2u].xyz;
                // THE GEOMETRIC NORMAL, not an interpolated one. It is exact
                // for the triangle actually hit, and it needs no barycentric
                // coordinates — which would mean tagging the intersector and
                // the function table with `triangle_data` throughout.
                n = normalize(cross(p1 - p0, p2 - p0));
                // A ribbon is two-sided: a sheet lit from behind would come
                // back black without this.
                if (dot(n, dir) > 0.0) { n = -n; }
                // THE PALETTE INDEX IS NOT INTERPOLATED. Index 3.5 is not a
                // colour, and blending two indices picks an unrelated third
                // entry. Colour is constant along a ribbon segment, so the
                // first vertex of the triangle is the right one.
                idx = uint(ribVerts[i0 * 2u].w);
            } else {
                float4 s = spheres[hit.primitive_id];
                n = normalize(p - s.xyz);
                // Albedo from the SAME palette index tier A uses, so a traced
                // figure is the same colours as the one it was approved from.
                idx = uint(colours[hit.primitive_id]);
            }
            float3 albedo = palette[idx].rgb;

            // Written from the FIRST hit only. Later bounces are where the
            // randomness lives, so a guide taken from them would carry the
            // noise it exists to help remove.
            if (depth == 0 && writeGuides) {
                gNormal.write(float4(n, 1.0), tid);
                gAlbedo.write(float4(albedo, 1.0), tid);
            }

            // A soft shadow ray towards the key light. Softness widens the
            // cone, which is what turns a hard contact edge into the gradient
            // a reader perceives as depth.
            float3 L = normalize(u.light.xyz);
            float3 jl = hemisphere(L, rand(state) * u.light.w,
                                   rand(state));
            ray sr;
            sr.origin = p + n * 1e-3;
            sr.direction = normalize(mix(L, jl, u.light.w));
            sr.min_distance = 1e-3;
            sr.max_distance = 1e4;
            auto shadow = isect.intersect(sr, accel, table);
            float lit = shadow.type == intersection_type::none
                ? max(dot(n, L), 0.0) : 0.0;

            radiance += throughput * albedo * (0.12 + 0.88 * lit);
            throughput *= albedo * 0.55;

            // Next bounce: a cosine-weighted direction in the hemisphere.
            // This is what makes it a PATH tracer rather than a ray caster —
            // light arriving from the rest of the molecule is what fills a
            // pocket with the soft gradient a surface figure needs.
            dir = hemisphere(n, rand(state), rand(state));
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

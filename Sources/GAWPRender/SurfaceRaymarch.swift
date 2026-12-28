// Task 4.1 — the raymarcher. `RENDERER.md` §3.
//
// §3's opening line is the whole constraint: "'Regenerates during drag' is
// only achievable by never building a display mesh." The task was recorded
// complete and its BENCHMARKS entry opens "So there is no mesh — raymarched."
// **There was no raymarcher.** `SparseSDF` could allocate, compute, sample and
// invalidate; nothing ever drew the field, so surfaces reached the screen only
// once a mesher was wired to them — by the very route §3 rules out.
//
// WHY A MESH IS NOT ENOUGH, concretely. Rebuilding the solvent-excluded mesh
// for a GPCR takes about a second. Dragging the probe radius or the contour
// level through a mesh pipeline therefore gives roughly one frame per second,
// which is not a drag, it is a series of guesses. Raymarched, the same change
// is a uniform: the field is unchanged and only the ray's stopping condition
// moves.
//
// THE FIELD GOES TO THE GPU AS A DENSE 3D TEXTURE over the sparse bricks'
// bounding box. That gives up some of the sparsity — but the bricks already
// hug the molecule's shell, `SolventExcluded` already builds a dense scratch
// grid of exactly this extent, and a texture is what a shader can sample with
// hardware trilinear filtering. Sparse residency would be the next step for a
// capsid, and `maximumVoxels` refuses rather than attempting one.

import Foundation
import GAWPStyle
import Metal
import simd

public final class SurfaceRaymarch {
    public static let fieldFormat: MTLPixelFormat = .r16Float

    /// What a user drags. §3: "probe/carve are uniforms."
    ///
    /// `probeRadius` is absent on purpose: it is baked into the field and a
    /// change to it genuinely does require recomputation, which `SparseSDF`
    /// states as `requiresRecompute(movingTo:)`. Listing it here would promise
    /// an interactivity the physics does not allow.
    public struct Uniforms: Sendable, Equatable {
        public var isoLevel: Float = 0
        public var carveDistance: Float = 0
        public var opacity: Float = 1
        public var colourIndex: Float = 0
        /// Secondary rays per pixel, marched through the same field.
        ///
        /// **Tier C's visible half, on the surface.** Zero is tier A's plain
        /// lambert; one or more adds ambient occlusion and a soft shadow,
        /// decorrelated per accumulation sample so tier B averages them into
        /// smooth contact darkening rather than banding.
        ///
        /// This is NOT the full tier C of `RENDERER.md` §2 — there is no
        /// global illumination from the atom geometry, no multiple bounces
        /// and no denoiser, and it applies to surfaces only. It is the part
        /// that makes a surface figure read as three-dimensional, which is
        /// what a crevice in a binding site needs to be legible.
        public var occlusionRays: Int = 0
        /// Whether the field is a DENSITY rather than a signed distance.
        ///
        /// Task 4.3 wants a raymarched isosurface over an MRC/CCP4 map, and
        /// that is this march with the comparison reversed: a distance field
        /// is entered where the value drops BELOW the isolevel, a density
        /// where it rises ABOVE it. One pass with a flag rather than a second
        /// raymarcher — the project has paid four times today for building
        /// something that already existed.
        public var isDensity: Bool = false
        /// The surface's colour. Needed because a difference map draws TWO
        /// lobes in one frame — green for unmodelled density, red for density
        /// the model does not account for — and §2.2 is explicit that the
        /// pair must be comparable at a glance.
        public var colour: SIMD3<Float> = SIMD3(0.72, 0.74, 0.78)
        /// Negate the field before contouring, so one pass can draw the
        /// NEGATIVE lobe of a signed map without a second upload.
        public var negate: Bool = false
        /// §6's named material, approximated for tier A.
        ///
        /// `TierAAppearance(approximating:)` has mapped the seven materials
        /// to shading parameters since Phase 2 and nothing read it, so every
        /// figure rendered matte however it was asked for — including the
        /// `in waxy deep blue` form the grammar gained specifically to say
        /// otherwise.
        public var material: Material = .matte
        /// §6's lighting preset. Three point is the default, as §6 says.
        public var lighting: Lighting = .threePoint
        /// Which accumulation sample this is, so the secondary rays differ
        /// between frames instead of repeating the same pattern.
        public var sampleIndex: Int = 0

        public init(isoLevel: Float = 0, carveDistance: Float = 0,
                    opacity: Float = 1, colourIndex: Float = 0,
                    occlusionRays: Int = 0, sampleIndex: Int = 0,
                    isDensity: Bool = false,
                    colour: SIMD3<Float> = SIMD3(0.72, 0.74, 0.78),
                    negate: Bool = false,
                    material: Material = .matte,
                    lighting: Lighting = .threePoint) {
            self.isoLevel = isoLevel
            self.carveDistance = carveDistance
            self.opacity = opacity
            self.colourIndex = colourIndex
            self.occlusionRays = occlusionRays
            self.sampleIndex = sampleIndex
            self.isDensity = isDensity
            self.colour = colour
            self.negate = negate
            self.material = material
            self.lighting = lighting
        }
    }

    private struct ShaderUniforms {
        var viewProjection: simd_float4x4
        var inverseViewProjection: simd_float4x4
        var eye: SIMD4<Float>
        var origin: SIMD4<Float>      // xyz = field origin, w = voxel size
        var dimensions: SIMD4<Float>  // xyz = voxel counts, w = unused
        var params: SIMD4<Float>      // iso, carve, opacity, colourIndex
        var depthParams: SIMD4<Float> // near, far, isOrthographic, unused
        var secondary: SIMD4<Float>   // occlusionRays, sampleIndex, density, negate
        var tint: SIMD4<Float>        // rgb, unused
        var surface: SIMD4<Float>     // specExponent, specStrength, ssao, posterise
        /// §6's LIGHT RIG, in view space.
        ///
        /// View space so a preset means the same thing however the molecule
        /// is turned — a key fixed in world space would swing across the
        /// subject as the camera moved, which is the opposite of what a named
        /// preset is for.
        var keyLight: SIMD4<Float>    // xyz direction, w intensity
        var fillLight: SIMD4<Float>
        var rimLight: SIMD4<Float>    // w intensity; ambient in `surface2.x`
        var ambient: SIMD4<Float>     // x ambient, yzw spare
    }

    private let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    /// Kept so the pipeline can be rebuilt for the accumulation target's
    /// colour format, which is not the drawable's. See the same note on
    /// `ImpostorRenderer.hdrPipelines`.
    private let descriptor: MTLRenderPipelineDescriptor
    private var hdrPipeline: MTLRenderPipelineState?

    /// The pipeline for a target of `format`, built on first use.
    func pipeline(for format: MTLPixelFormat) throws
        -> MTLRenderPipelineState {
        if format == ImpostorRenderer.colourFormat { return pipeline }
        if let p = hdrPipeline { return p }
        descriptor.colorAttachments[0].pixelFormat = format
        let p = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.colorAttachments[0].pixelFormat =
            ImpostorRenderer.colourFormat
        hdrPipeline = p
        return p
    }
    private let depthState: MTLDepthStencilState
    public private(set) var field: MTLTexture?
    public private(set) var fieldOrigin: SIMD3<Float> = .zero
    public private(set) var voxelSize: Float = 0.5
    public private(set) var voxelCounts: SIMD3<Int> = .zero

    /// How many times this type has compiled its shader. See
    /// `RayTracedTierC.librariesCompiled`: `Engine.apply` replaced the whole
    /// object to drop a stale field, which recompiled this file's shader
    /// on every statement that had no surface in it — most of them.
    nonisolated(unsafe) public static var librariesCompiled = 0

    public init(device: MTLDevice) throws {
        Self.librariesCompiled += 1
        self.device = device
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "surface_vertex")
        d.fragmentFunction = library.makeFunction(name: "surface_fragment")
        d.colorAttachments[0].pixelFormat = ImpostorRenderer.colourFormat
        d.colorAttachments[1].pixelFormat = ImpostorRenderer.idFormat
        d.depthAttachmentPixelFormat = ImpostorRenderer.depthFormat
        pipeline = try device.makeRenderPipelineState(descriptor: d)
        descriptor = d

        let ds = MTLDepthStencilDescriptor()
        // The surface writes depth and tests against it, so atoms drawn by the
        // impostor pass occlude it and are occluded by it correctly. A
        // raymarch that ignored depth would float a ligand either always in
        // front of its pocket or always behind it — and which, would depend on
        // pass order rather than on geometry.
        ds.depthCompareFunction = .less
        ds.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: ds)!
    }

    /// **DROPS THE FIELD AND KEEPS THE PIPELINE.**
    ///
    /// `Engine.apply` used to drop a stale field by replacing the whole
    /// object — `surface = try? SurfaceRaymarch(device:)` — which runs
    /// `makeLibrary(source:)` over this file's shader and builds a render
    /// pipeline, on the MAIN THREAD, on every statement that has no
    /// surface in it. That is most statements: a colour change, a camera
    /// sentence, a label. Fable's 2026-12-28 read of the stall paths put
    /// it at 10–80 ms each, for the sole purpose of setting one texture
    /// reference to nil.
    ///
    /// Everything `encode` reads about the field is reset here, not just
    /// the texture: a stale origin or voxel count beside a nil field is a
    /// half-cleared object waiting to be read by the next upload.
    public func clearField() {
        field = nil
        fieldOrigin = .zero
        voxelSize = 0.5
        voxelCounts = .zero
    }

    /// Uploads a dense scalar field directly — a density map, or anything
    /// else already on a regular grid.
    ///
    /// Task 4.3's path: `MapReader` gives samples on a grid and there is no
    /// `SparseSDF` in between, so forcing one would mean bricking a volume
    /// that is already dense in order to immediately flatten it again.
    @discardableResult
    public func upload(samples: [Float], dimensions dim: SIMD3<Int>,
                       origin: SIMD3<Float>, spacing: Float,
                       maximumVoxels: Int = 200_000_000) throws -> Bool {
        let total = dim.x * dim.y * dim.z
        guard total > 0, total <= maximumVoxels,
              samples.count >= total else { return false }
        var voxels = [Float16](repeating: 0, count: total)
        for i in 0..<total { voxels[i] = Float16(samples[i]) }

        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = Self.fieldFormat
        desc.width = dim.x; desc.height = dim.y; desc.depth = dim.z
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let t = device.makeTexture(descriptor: desc) else {
            throw GPUError.allocationFailed(bytes: total * 2)
        }
        voxels.withUnsafeBytes { raw in
            t.replace(region: MTLRegionMake3D(0, 0, 0, dim.x, dim.y, dim.z),
                      mipmapLevel: 0, slice: 0,
                      withBytes: raw.baseAddress!,
                      bytesPerRow: dim.x * 2,
                      bytesPerImage: dim.x * dim.y * 2)
        }
        field = t
        voxelSize = spacing
        voxelCounts = dim
        fieldOrigin = origin
        return true
    }

    /// Uploads a `SparseSDF` as a dense 3D texture over its bounding box.
    ///
    /// Refuses rather than attempting an allocation that would thrash: a
    /// surface that takes a minute and tens of gigabytes is not a feature, and
    /// silently falling back to a mesh would reintroduce the second
    /// implementation this exists to remove.
    /// How many field uploads have happened, and what they cost.
    ///
    /// The same instrument as `MapIsosurface.fieldCalls`, and here for the
    /// same reason: the σ slider costs ~30 s a nudge on 1ATP, the contour
    /// itself is 0.1 s of that, and the next thing the field passes
    /// through is this. A suspect is not a cause until the number moves.
    nonisolated(unsafe) public static var uploadCalls = 0
    nonisolated(unsafe) public static var uploadSeconds: Double = 0

    @discardableResult
    public func upload(_ sdf: SparseSDF,
                       maximumVoxels: Int = 200_000_000) throws -> Bool {
        let uploadClock = Date()
        defer {
            Self.uploadCalls += 1
            Self.uploadSeconds += Date().timeIntervalSince(uploadClock)
        }
        let d = SDFBrick.dimension
        guard !sdf.bricks.isEmpty else { field = nil; return false }

        var lo = SIMD3<Int32>(repeating: .max)
        var hi = SIMD3<Int32>(repeating: .min)
        for k in sdf.bricks.keys {
            lo = simd_min(lo, k); hi = simd_max(hi, k)
        }
        let spanK = (hi &- lo) &+ SIMD3<Int32>(repeating: 1)
        let dim = SIMD3<Int>(Int(spanK.x) * d, Int(spanK.y) * d,
                             Int(spanK.z) * d)
        let total = dim.x * dim.y * dim.z
        guard total > 0, total <= maximumVoxels else { return false }

        // Outside every brick the field is solvent — positive and far — so an
        // unallocated voxel must read as OUTSIDE, not as zero. Zero is the
        // isosurface itself, and a grid initialised to zero would render a
        // solid block the size of the bounding box.
        var voxels = [Float16](repeating: Float16(10), count: total)
        for (k, brick) in sdf.bricks {
            let bk = k &- lo
            let base = SIMD3<Int>(Int(bk.x) * d, Int(bk.y) * d, Int(bk.z) * d)
            for z in 0..<d {
                for y in 0..<d {
                    for x in 0..<d {
                        let o = (z * d + y) * d + x
                        let i = ((base.z + z) * dim.y + base.y + y) * dim.x
                            + base.x + x
                        voxels[i] = Float16(brick.samples[o])
                    }
                }
            }
        }

        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = Self.fieldFormat
        desc.width = dim.x; desc.height = dim.y; desc.depth = dim.z
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let t = device.makeTexture(descriptor: desc) else {
            throw GPUError.allocationFailed(bytes: total * 2)
        }
        voxels.withUnsafeBytes { raw in
            t.replace(region: MTLRegionMake3D(0, 0, 0, dim.x, dim.y, dim.z),
                      mipmapLevel: 0, slice: 0,
                      withBytes: raw.baseAddress!,
                      bytesPerRow: dim.x * 2,
                      bytesPerImage: dim.x * dim.y * 2)
        }
        field = t
        voxelSize = sdf.voxelSize
        voxelCounts = dim
        fieldOrigin = sdf.origin
            + SIMD3<Float>(lo) * sdf.voxelSize * Float(d)
        return true
    }

    /// Draws the surface into an existing pass.
    public func encode(into enc: MTLRenderCommandEncoder, camera: Camera,
                       width: Int, height: Int, uniforms u: Uniforms,
                       // The format of the target being rendered into: the
                       // drawable's, or the accumulation target's.
                       format: MTLPixelFormat = ImpostorRenderer.colourFormat) {
        guard let field else { return }
        guard let pipe = try? pipeline(for: format) else { return }
        let aspect = Float(width) / Float(max(height, 1))
        let vp = camera.viewProjection(aspect: aspect)
        let e = camera.eye
        // The rig in VIEW space, so a preset means the same thing however
        // the molecule is turned.
        let rig = LightRig(u.lighting)
        var s = ShaderUniforms(
            viewProjection: vp,
            inverseViewProjection: vp.inverse,
            eye: SIMD4(e.x, e.y, e.z, 1),
            origin: SIMD4(fieldOrigin.x, fieldOrigin.y, fieldOrigin.z,
                          voxelSize),
            dimensions: SIMD4(Float(voxelCounts.x), Float(voxelCounts.y),
                              Float(voxelCounts.z), 0),
            params: SIMD4(u.isoLevel, u.carveDistance, u.opacity,
                          u.colourIndex),
            // The slab's planes; see `CameraUniforms.depthParams`.
            depthParams: SIMD4(camera.effectiveNear, camera.effectiveFar,
                               camera.isOrthographic ? 1 : 0, 0),
            secondary: SIMD4(Float(u.occlusionRays), Float(u.sampleIndex),
                             u.isDensity ? 1 : 0, u.negate ? 1 : 0),
            tint: SIMD4(u.colour.x, u.colour.y, u.colour.z, 1),
            surface: {
                let a = TierAAppearance(approximating: u.material)
                return SIMD4(a.specularExponent, a.specularStrength,
                             a.ssaoWeight, a.posterise ? 1 : 0)
            }(),
            keyLight: SIMD4(rig.key, rig.keyIntensity),
            fillLight: SIMD4(rig.fill, rig.fillIntensity),
            rimLight: SIMD4(rig.rim, rig.rimIntensity),
            ambient: SIMD4(rig.ambient, 0, 0, 0))
        enc.setRenderPipelineState(pipe)
        enc.setDepthStencilState(depthState)
        enc.setVertexBytes(&s, length: MemoryLayout<ShaderUniforms>.stride,
                           index: 0)
        enc.setFragmentBytes(&s, length: MemoryLayout<ShaderUniforms>.stride,
                             index: 0)
        enc.setFragmentTexture(field, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4x4 viewProjection;
        float4x4 inverseViewProjection;
        float4 eye;
        float4 origin;      // xyz origin, w voxel size
        float4 dimensions;  // xyz voxel counts
        float4 params;      // iso, carve, opacity, colourIndex
        float4 depthParams; // near, far, isOrthographic
        float4 secondary;   // occlusionRays, sampleIndex, density, negate
        float4 tint;        // rgb
        float4 surface;     // specExponent, specStrength, ssao, posterise
        float4 keyLight;    // xyz direction (view space), w intensity
        float4 fillLight;
        float4 rimLight;
        float4 ambient;     // x
    };

    struct VOut { float4 position [[position]]; float2 ndc; };

    vertex VOut surface_vertex(uint id [[vertex_id]],
                               constant Uniforms &u [[buffer(0)]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        VOut o;
        o.position = float4(p * 2.0 - 1.0, 1.0, 1.0);
        o.ndc = p * 2.0 - 1.0;
        return o;
    }

    // **THE ID ATTACHMENT IS DECLARED AND WRITTEN.**
    //
    // The live pass binds an `r32Uint` ID texture to attachment 1, and
    // this pipeline declared only attachment 0 — which Metal reports as
    // `(MTLPixelFormatInvalid) does not match (MTLPixelFormatR32Uint)`,
    // and which left the ID buffer's surface fragments UNDEFINED. Picking
    // reads that buffer, so clicking a surface could return whatever
    // happened to be in memory: a random atom, confidently.
    //
    // `bondSentinel` means "something was drawn here, but it is not an
    // atom you can select" — the value the bond geometry already uses and
    // that `pickLive` already skips. A surface that resolved to its
    // nearest atom would be better still and is not what this fixes.
    struct FOut {
        float4 colour [[color(0)]];
        uint atomID [[color(1)]];
        float depth [[depth(any)]];
    };

    // Trilinear sample in world space. Returns the field value, or a large
    // positive number outside the volume — outside is SOLVENT, and a sampler
    // clamped to the edge would smear the boundary voxels outward into a
    // shell of false surface around the whole box.
    static float sampleField(texture3d<float> f, constant Uniforms &u,
                             float3 p) {
        float3 local = (p - u.origin.xyz) / u.origin.w;
        if (any(local < float3(0.0)) || any(local >= u.dimensions.xyz)) {
            // Outside the volume: far OUTSIDE whichever way the field runs.
            // A density must read as empty space, a distance as solvent, and
            // the same large positive number does not serve both.
            return u.secondary.z > 0.5 ? -1e4 : 10.0;
        }
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        float v = f.sample(s, local / u.dimensions.xyz).r;
        // NEGATED IN THE SAMPLER, so the whole march — hit test, bisection,
        // gradient and occlusion — sees one consistent field. Negating at the
        // hit test alone would give a surface whose normals pointed the wrong
        // way, which reads as a lighting bug.
        return u.secondary.w > 0.5 ? -v : v;
    }

    fragment FOut surface_fragment(VOut in [[stage_in]],
                                   constant Uniforms &u [[buffer(0)]],
                                   texture3d<float> fieldTex [[texture(0)]]) {
        FOut out;
        out.colour = float4(0.0);
        out.atomID = 0xFFFFFFFFu;   // drawn, but not a selectable atom
        out.depth = 1.0;

        // The ray through this pixel, from the inverse view-projection. Two
        // unprojected points rather than eye+direction, so the orthographic
        // case works without a special path: an orthographic ray's origin
        // varies per pixel and its direction does not.
        float4 nearH = u.inverseViewProjection * float4(in.ndc, 0.0, 1.0);
        float4 farH  = u.inverseViewProjection * float4(in.ndc, 1.0, 1.0);
        float3 nearP = nearH.xyz / nearH.w;
        float3 farP  = farH.xyz / farH.w;
        float3 dir = normalize(farP - nearP);

        // Slab test against the field's box, so the march starts at the
        // volume rather than at the near plane. Marching from the near plane
        // across empty space is the difference between a surface that holds
        // 120 Hz and one that does not.
        float3 boxMin = u.origin.xyz;
        float3 boxMax = u.origin.xyz + u.dimensions.xyz * u.origin.w;
        float3 invDir = 1.0 / dir;
        float3 t0 = (boxMin - nearP) * invDir;
        float3 t1 = (boxMax - nearP) * invDir;
        float3 tn = min(t0, t1), tf = max(t0, t1);
        float tEnter = max(max(tn.x, tn.y), tn.z);
        float tExit  = min(min(tf.x, tf.y), tf.z);
        if (tExit <= tEnter || tExit <= 0.0) { discard_fragment(); }
        float t = max(tEnter, 0.0);

        float iso = u.params.x - u.params.y;   // contour minus carve
        bool density = u.secondary.z > 0.5;
        float step = u.origin.w;               // one voxel
        bool hit = false;
        float3 p = nearP;

        // Fixed-step march, not sphere tracing. The field is a true distance
        // only outside the union of balls; inside the overlaps it
        // underestimates, and a sphere trace that trusts it there steps past
        // thin features. One voxel per step is the conservative choice, and
        // the step count is bounded so a degenerate ray cannot hang the GPU.
        for (int i = 0; i < 512 && t < tExit; ++i) {
            p = nearP + dir * t;
            float v = sampleField(fieldTex, u, p);
            // A DISTANCE field is entered where the value falls below the
            // isolevel; a DENSITY where it rises above. Same march.
            if (density ? (v > iso) : (v < iso)) { hit = true; break; }
            t += step;
        }
        if (!hit) { discard_fragment(); }

        // One bisection pass to place the crossing inside its voxel. Without
        // it the surface is visibly terraced at one-voxel intervals, which
        // reads as a modelling artefact rather than a sampling one.
        float lo = max(t - step, tEnter), hi = t;
        for (int i = 0; i < 6; ++i) {
            float mid = 0.5 * (lo + hi);
            float v = sampleField(fieldTex, u, nearP + dir * mid);
            if (density ? (v > iso) : (v < iso)) { hi = mid; } else { lo = mid; }
        }
        p = nearP + dir * hi;

        // Central differences for the normal, at one voxel.
        float h = u.origin.w;
        float3 grad = float3(
            sampleField(fieldTex, u, p + float3(h, 0, 0))
          - sampleField(fieldTex, u, p - float3(h, 0, 0)),
            sampleField(fieldTex, u, p + float3(0, h, 0))
          - sampleField(fieldTex, u, p - float3(0, h, 0)),
            sampleField(fieldTex, u, p + float3(0, 0, h))
          - sampleField(fieldTex, u, p - float3(0, 0, h)));
        // Density increases INWARD, distance increases outward, so the
        // gradient points the wrong way for one of them. Without the flip a
        // map's isosurface is lit from inside and reads as a hole.
        float3 n = normalize(density ? -grad : grad);

        // THE DEPTH OF THE HIT, which this did not write.
        //
        // `out.depth` was initialised to 1.0 and never updated, so every
        // fragment failed `less` against a depth buffer cleared to 1.0 and
        // the surface drew NOTHING — while compiling perfectly and uploading
        // a correct field. Caught by a test that counted covered pixels; no
        // amount of reading the shader would have shown it, because the line
        // that was missing is not there to be read.
        float4 clip = u.viewProjection * float4(p, 1.0);
        out.depth = clip.z / clip.w;

        float3 toEye = normalize(u.eye.xyz - p);
        float lambert = max(dot(n, toEye), 0.0);

        // SECONDARY RAYS, marched through the same field.
        //
        // Ambient occlusion from short rays into the hemisphere, plus one
        // shadow ray towards the key light. Decorrelated by pixel AND by
        // accumulation sample, so tier B averages them into smooth contact
        // darkening; correlated noise would band instead of converge, and
        // banding looks like a modelling artefact rather than sampling.
        float visibility = 1.0;
        int rays = int(u.secondary.x);
        if (rays > 0) {
            float seed = fract(sin(dot(in.ndc, float2(12.9898, 78.233))
                                   + u.secondary.y * 0.7913) * 43758.5453);
            float occluded = 0.0;
            // Offset off the surface so a ray does not immediately
            // re-intersect the voxel it started in.
            float3 start = p + n * (u.origin.w * 1.5);
            for (int i = 0; i < rays; ++i) {
                float a = (float(i) + seed) / float(rays) * 6.2831853;
                float z = fract(seed * 7.0 + float(i) * 0.37) * 0.9 + 0.1;
                float r = sqrt(max(0.0, 1.0 - z * z));
                // A cosine-ish hemisphere around the normal, built from an
                // arbitrary tangent frame.
                float3 up = abs(n.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0);
                float3 t = normalize(cross(up, n));
                float3 b = cross(n, t);
                float3 dirAO = normalize(t * (r * cos(a)) + b * (r * sin(a))
                                         + n * z);
                // Short march: occlusion is a LOCAL quantity, and a long ray
                // would darken a surface simply for being part of a large
                // molecule.
                float reach = u.origin.w * 12.0;
                bool blocked = false;
                for (int k = 1; k <= 8; ++k) {
                    float3 q = start + dirAO * (reach * float(k) / 8.0);
                    float vq = sampleField(fieldTex, u, q);
                    if (density ? (vq > iso) : (vq < iso)) {
                        blocked = true; break;
                    }
                }
                if (blocked) { occluded += 1.0; }
            }
            visibility = 1.0 - 0.75 * (occluded / float(rays));
        }

        // §6'S MATERIALS, approximated for tier A.
        //
        // A Blinn-Phong highlight with the material's own exponent and
        // strength: matte has almost none, glossy a broad one, metallic a
        // tight bright one. Toon posterises instead, which is what makes it
        // read as a diagram rather than a photograph.
        float3 base = u.tint.rgb;
        // A KEY LIGHT OFFSET FROM THE EYE. A pure headlight puts the
        // highlight dead centre on every curved surface, which reads as a
        // flat disc rather than a sphere — the specular has to come from
        // somewhere other than the camera to say anything about shape.
        //
        // Offset up and to the left, which is where a reader's visual system
        // expects light to come from and where every molecular viewer puts
        // it.
        // §6's RIG, three lights and an ambient term, replacing the single
        // hard-coded key. `Lighting` has carried five presets since Phase 2
        // and nothing read it — task 4.14 is "materials AND lighting", and I
        // built the materials and missed the second half until an automated
        // reachability inventory named the type.
        float3 key = normalize(u.keyLight.xyz);
        float3 fill = normalize(u.fillLight.xyz);
        float3 rimDir = normalize(u.rimLight.xyz);
        // Not `h` (the voxel step, above) and not `half` (a Metal type).
        float3 halfway = normalize(toEye + key);
        float spec = pow(max(dot(n, halfway), 0.0), max(u.surface.x, 1.0))
                   * u.surface.y * u.keyLight.w;
        // Clamped at 1: a rig whose intensities summed above one would blow
        // out the lit side, and the colour would stop meaning the property it
        // encodes.
        float diffuse = min(u.ambient.x
                            + max(dot(n, key), 0.0) * u.keyLight.w
                            + max(dot(n, fill), 0.0) * u.fillLight.w
                            + max(dot(n, rimDir), 0.0) * u.rimLight.w,
                            1.0);
        if (u.surface.w > 0.5) {
            // Four bands, which is what a toon shader is: the quantisation
            // IS the style, so it happens before the specular is added and
            // the highlight stays a flat patch rather than a gradient.
            diffuse = floor(diffuse * 4.0) / 4.0 + 0.125;
            spec = spec > 0.5 ? u.surface.y : 0.0;
        }
        float ao = mix(1.0, visibility, u.surface.z);
        out.colour = float4(base * diffuse * ao + float3(spec), u.params.z);
        out.atomID = 0xFFFFFFFFu;   // `Frame.bondSentinel`: not an atom
        return out;
    }
    """
}

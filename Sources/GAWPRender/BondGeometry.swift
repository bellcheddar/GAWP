// Bond geometry and the ray–cylinder impostor (`RENDERER.md`, task 2.3).
//
// Bonds follow the same principle as atoms: no mesh, no tessellation, one quad
// per bond and an analytic intersection in the fragment shader. A cylinder
// built from triangles needs 20-odd sides to look round at close range, so a
// 2M-atom scene with 2M bonds would cost 40M triangles for the bonds alone.
// The impostor costs four vertices.
//
// Cylinders are OPEN, with no end caps, because that is how sticks actually
// work: a sphere of the same radius sits at every atom, so the joints are
// covered and a cap would be invisible geometry. Ball-and-stick covers them
// with the balls.
//
// Each bond is drawn in two halves, one per atom's colour. A bond coloured by
// only one of its atoms is the PyMOL default and it misreads — a C–N bond in a
// carbon-coloured selection looks like it belongs entirely to the carbon.

import Foundation
import Metal
import simd
import GAWPData
import GAWPStyle

public final class BondGeometry {
    public let device: MTLDevice
    public let bondCount: Int

    /// Two float4 per bond: (ax, ay, az, radius) and (bx, by, bz, unused).
    public let endpoints: MTLBuffer
    /// Two palette indices per bond, one per half.
    public let colourIndex: MTLBuffer

    /// **THE ATOM EACH HALF BELONGS TO, so a bond can be outlined.**
    ///
    /// Marc, 2026-12-03: *"halos on selected residues should be a
    /// continuous outline, including bonds; in some orientations the halo
    /// is not displaying on bonds and only shows on endcaps and
    /// corners"*.
    ///
    /// The endcaps are the atom spheres. The bond fragment wrote one
    /// sentinel — `0xFFFFFFFF`, "not a pickable atom" — for every pixel
    /// of every cylinder, so `MarkingPass` read every bond as background
    /// and no bond pixel was ever marked. The halo was never broken on
    /// bonds; it was never drawn on them.
    ///
    /// One index per HALF, matching `colourIndex`, because a bond between
    /// a selected residue and an unselected one genuinely belongs to both
    /// and the selection boundary falls down its middle. The same `which`
    /// the fragment already computes for colour picks this.
    ///
    /// These are 1-BASED, as the ID texture is: `markedAt` reads 0 as
    /// "nothing drawn here" and subtracts one before indexing.
    public let atomIndex: MTLBuffer

    private let endpointStore: PageAlignedStorage
    private let colourStore: PageAlignedStorage
    private let atomStore: PageAlignedStorage

    public var residentBytes: Int {
        endpointStore.byteCount + colourStore.byteCount + atomStore.byteCount
    }
    public var bytesPerBond: Double {
        bondCount > 0 ? Double(residentBytes) / Double(bondCount) : 0
    }

    public init(device: MTLDevice? = nil, bondCount: Int) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice() else {
            throw GPUError.noDevice
        }
        self.device = device
        self.bondCount = bondCount
        endpointStore = try PageAlignedStorage(byteCount: max(bondCount * 32, 1))
        colourStore = try PageAlignedStorage(byteCount: max(bondCount * 2, 1))
        atomStore = try PageAlignedStorage(byteCount: max(bondCount * 8, 1))

        func wrap(_ s: PageAlignedStorage) throws -> MTLBuffer {
            guard let b = device.makeBuffer(bytesNoCopy: s.pointer,
                                            length: s.allocatedBytes,
                                            options: .storageModeShared,
                                            deallocator: nil) else {
                throw GPUError.allocationFailed(bytes: s.allocatedBytes)
            }
            return b
        }
        endpoints = try wrap(endpointStore)
        colourIndex = try wrap(colourStore)
        atomIndex = try wrap(atomStore)
    }

    /// Fills from an inferred bond table.
    /// The stick radius, in Ångström. Shared so the cylinders and the atom
    /// caps that round their joints cannot disagree — a cap wider than its
    /// cylinder shows as a bead on every bond, a narrower one shows daylight
    /// at every elbow.
    public static let defaultRadius: Float = 0.18

    public func write(structure: Structure, bonds: BondTable,
                      radius: Float = BondGeometry.defaultRadius,
                      colourIndices: [UInt8]? = nil,
                      transform: Transform = .identity) {
        let n = min(bondCount, bonds.bonds.count)
        let e = endpointStore.bind(as: Float.self, count: bondCount * 8)
        let c = colourStore.bind(as: UInt8.self, count: bondCount * 2)
        let ai = atomStore.bind(as: UInt32.self, count: bondCount * 2)
        let a = structure.atoms
        let identity = transform.isIdentity

        for i in 0..<n {
            let bond = bonds.bonds[i]
            let ia = Int(bond.a), ib = Int(bond.b)
            let pa: SIMD3<Float> = identity
                ? SIMD3(a.x[ia], a.y[ia], a.z[ia])
                : transform.apply(x: a.x[ia], y: a.y[ia], z: a.z[ia])
            let pb: SIMD3<Float> = identity
                ? SIMD3(a.x[ib], a.y[ib], a.z[ib])
                : transform.apply(x: a.x[ib], y: a.y[ib], z: a.z[ib])
            e[i * 8 + 0] = pa.x; e[i * 8 + 1] = pa.y
            e[i * 8 + 2] = pa.z; e[i * 8 + 3] = radius
            e[i * 8 + 4] = pb.x; e[i * 8 + 5] = pb.y
            e[i * 8 + 6] = pb.z; e[i * 8 + 7] = 0
            c[i * 2] = colourIndices?[ia] ?? 0
            c[i * 2 + 1] = colourIndices?[ib] ?? 0
            // 1-based: the ID texture reads 0 as "nothing drawn here".
            ai[i * 2] = UInt32(ia) + 1
            ai[i * 2 + 1] = UInt32(ib) + 1
        }
    }

    public func endpointPair(_ i: Int) -> (SIMD4<Float>, SIMD4<Float>) {
        let e = endpointStore.bind(as: Float.self, count: bondCount * 8)
        return (SIMD4(e[i*8], e[i*8+1], e[i*8+2], e[i*8+3]),
                SIMD4(e[i*8+4], e[i*8+5], e[i*8+6], e[i*8+7]))
    }

    public static func projectedBytes(bonds: Int) -> Int { bonds * 32 + bonds * 2 }
}

public enum CylinderShaders {

    public static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct CameraUniforms {
        float4x4 viewProjection;
        float4x4 view;
        float4x4 projection;
        float4   eye;
        float4   viewport;
        float4   depthParams;   // near, far, orthographic, unused
        float4   instancing;    // must match CameraUniforms exactly
        // THE THIRD COPY. I added `material` to the Swift struct, to
        // ImpostorShaders and to RibbonShaders, and missed this one — the
        // strengthened layout test found it in seconds, which is exactly
        // what it is for. Before strengthening, it checked only
        // `instancing`: the one field whose addition had broken it once.
        //
        // A guard that checks the last thing that went wrong stops guarding
        // the moment something else does.
        float4   material;      // specExponent, specStrength, posterise, _
        float4   lighting;      // key, fill, rim, ambient
        // **LAST, LIKE EVERY FIELD ADDED SINCE.** This shader does not
        // read it; it is declared so the layout matches. See
        // `CameraUniforms.seam`.
        float4   seam;          // half width in A, on/off, 0, 0
    };

    struct CylinderOut {
        float4 position [[position]];
        float3 aView;           // endpoint A in view space
        float3 bView;           // endpoint B in view space
        float  radius;
        float3 viewPos;         // this fragment's point on the quad
        uint   bondID;
    };

    constant float2 kCorners[4] = {
        float2(-1, -1), float2( 1, -1), float2(-1,  1), float2( 1,  1)
    };

    vertex CylinderOut cylinder_vertex(
        uint vid                        [[vertex_id]],
        uint iid                        [[instance_id]],
        const device float4 *ends       [[buffer(0)]],
        constant CameraUniforms &cam    [[buffer(3)]])
    {
        CylinderOut out;
        float4 ea = ends[iid * 2];
        float4 eb = ends[iid * 2 + 1];
        float3 aView = (cam.view * float4(ea.xyz, 1.0)).xyz;
        float3 bView = (cam.view * float4(eb.xyz, 1.0)).xyz;
        float r = ea.w;

        bool ortho = cam.depthParams.z > 0.5;
        float p00 = cam.projection[0][0];
        float p11 = cam.projection[1][1];

        // The quad plane is at the NEAREST possible intersection depth, which
        // for a cylinder is the nearer endpoint brought forward by the radius.
        // Same reason as for spheres: it keeps [[depth(greater)]] honest, so
        // early-Z stays on, and it survives tight near planes.
        // The quad plane is pushed a hair NEARER than the nearest possible
        // intersection. Placing it exactly there makes the [[depth(greater)]]
        // promise hold only to within rounding, and at the apex — where the hit
        // depth equals the plane depth analytically — float32 puts some
        // fragments marginally in front, which is undefined behaviour and shows
        // up as the primitive silently drawing nothing.
        //
        // The margin scales with depth because float32's spacing does: ~3e-6 at
        // 24 Å and ~6e-5 at 500 Å. It stays far below any visible or clip-plane
        // scale.
        float eps = max(abs(aView.z), abs(bView.z)) * 1e-5 + 1e-5;
        float zq = max(aView.z, bView.z) + r + eps;
        float scale = ortho ? 1.0 : abs(zq) / max(max(abs(aView.z), abs(bView.z)), 1e-6);

        // Conservative screen bounds: both endpoints projected onto that plane,
        // expanded by the radius.
        float2 pa = aView.xy * (ortho ? 1.0 : abs(zq) / max(abs(aView.z), 1e-6));
        float2 pb = bView.xy * (ortho ? 1.0 : abs(zq) / max(abs(bView.z), 1e-6));
        float2 lo = min(pa, pb) - r * scale;
        float2 hi = max(pa, pb) + r * scale;

        float2 limit = ortho
            ? float2(1.0 / p00, 1.0 / p11)
            : float2(abs(zq) / p00, abs(zq) / p11);
        limit *= 1.05;
        lo = max(lo, -limit);
        hi = min(hi,  limit);
        hi = max(hi, lo);

        float2 planar = mix(lo, hi, (kCorners[vid] + 1.0) * 0.5);
        float3 offsetView = float3(planar, zq);

        out.position = cam.projection * float4(offsetView, 1.0);
        out.aView = aView;
        out.bView = bView;
        out.radius = r;
        out.viewPos = offsetView;
        out.bondID = iid;
        return out;
    }

    struct FragmentOut {
        float4 colour [[color(0)]];
        uint   atomID [[color(1)]];
        // Conservative depth keeps early-Z on, same as the sphere shader. The
        // promise holds because the quad sits at the near surface plus a margin.
        float  depth  [[depth(greater)]];
    };

    fragment FragmentOut cylinder_fragment(
        CylinderOut in                  [[stage_in]],
        const device uchar *colourIdx   [[buffer(1)]],
        const device uint  *bondAtom    [[buffer(2)]],
        constant CameraUniforms &cam    [[buffer(3)]],
        texture1d<float> palette        [[texture(0)]])
    {
        FragmentOut out;
        if (in.radius <= 0.0) { discard_fragment(); }

        bool ortho = cam.depthParams.z > 0.5;
        float3 dir    = ortho ? float3(0.0, 0.0, -1.0) : normalize(in.viewPos);
        float3 origin = ortho ? float3(in.viewPos.xy, 0.0) : float3(0.0);

        float3 axis = in.bView - in.aView;
        float  len  = length(axis);
        if (len < 1e-5) { discard_fragment(); }
        axis /= len;

        // Analytic ray-cylinder: project the ray and the offset perpendicular
        // to the axis, then solve the resulting 2-D circle equation.
        float3 m = origin - in.aView;
        float3 dPerp = dir - axis * dot(dir, axis);
        float3 mPerp = m   - axis * dot(m,   axis);
        float a = dot(dPerp, dPerp);
        if (a < 1e-9) { discard_fragment(); }       // looking along the axis
        float b = 2.0 * dot(dPerp, mPerp);
        float c = dot(mPerp, mPerp) - in.radius * in.radius;
        float disc = b * b - 4.0 * a * c;
        if (disc < 0.0) { discard_fragment(); }
        float t = (-b - sqrt(disc)) / (2.0 * a);
        float3 hit = origin + dir * t;

        // Open cylinder: no end caps, because a sphere of the same radius sits
        // at every atom and covers the joint. A cap would be invisible.
        float along = dot(hit - in.aView, axis);
        if (along < 0.0 || along > len) { discard_fragment(); }

        float3 onAxis = in.aView + axis * along;
        float3 normal = normalize(hit - onAxis);

        float4 clip = cam.projection * float4(hit, 1.0);
        out.depth = clip.z / clip.w;

        // Each half takes its own atom's colour: a bond coloured by only one
        // end is the PyMOL default and it misreads, making a C–N bond look as
        // though it belongs entirely to the carbon.
        uint which = (along < len * 0.5) ? 0u : 1u;
        float4 base = palette.read(uint(colourIdx[in.bondID * 2u + which]));

        float3 light = normalize(float3(0.3, 0.5, 1.0));
        float diffuse = max(dot(normal, light), 0.0);
        // §6'S LIGHT RIG, not a hard-coded 0.25/0.75.
        //
        // `Lighting.intensities` and `.ambient` have carried these numbers
        // since task 4.14 and nothing read them, so all five presets
        // rendered byte-identically — while STYLE.md's decision log said
        // they were "implemented as a view-space light rig and reached
        // through --lighting". True of `gawp-cli raymarch`, false of every
        // figure.
        float amb = cam.lighting.w;
        float key = cam.lighting.x;
        float3 lit = base.rgb * (amb + key * diffuse);

        // §6's material on the BONDS, so a stick figure shades like the
        // spheres beside it. The cylinder fragment already takes `cam`, so
        // this needed no new binding — unlike the ribbon, whose fragment
        // stage had none.
        float specStrength = cam.material.y;
        if (specStrength > 0.0) {
            float3 halfway = normalize(light + float3(0.0, 0.0, 1.0));
            float spec = pow(max(dot(normal, halfway), 0.0),
                             max(cam.material.x, 2.0));
            lit += float3(spec * specStrength);
        }
        if (cam.material.z > 0.5) {
            lit = floor(lit * 4.0 + 0.5) / 4.0;
        }
        out.colour = float4(lit, 1.0);
        // **THE ATOM THIS HALF BELONGS TO**, so the selection outline runs
        // along a bond instead of stopping at its ends.
        //
        // This wrote `0xFFFFFFFF` for every bond pixel — one sentinel
        // meaning "not a pickable atom" — and `MarkingPass.markedAt`
        // treats that exactly as it treats background. So no bond pixel
        // was ever marked, and a selected residue was outlined only
        // where its atom spheres poked out: the endcaps and corners Marc
        // reported, in every orientation rather than some.
        //
        // `which` is the half the fragment already chose its colour by,
        // so the outline and the colour divide a bond in the same place.
        // A bond between a selected residue and an unselected one is
        // marked for half its length, which is where the boundary is.
        //
        // **PICKING STILL EXCLUDES BONDS**, by bond ids being 1-based
        // atom indices that `pick` filters on its own atom test rather
        // than by a sentinel — see `ImpostorRenderer.pick`.
        out.atomID = bondAtom[in.bondID * 2u + which] | 0x80000000u;
        return out;
    }
    """#
}

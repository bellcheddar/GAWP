// The impostor shaders (`RENDERER.md`, task 2.2).
//
// An atom is never a mesh. Each one is a screen-aligned quad whose fragment
// shader solves the ray–sphere intersection analytically, writes the true
// intersection depth, and derives the normal from the hit point. Three
// consequences, which together are the argument of `RENDERER.md`:
//
//  - ~17 bytes per atom, because there is no vertex buffer to tessellate. A
//    2M-atom assembly is 34 MB rather than gigabytes.
//  - Perfect silhouettes at any zoom. A tessellated sphere shows facets once it
//    fills the screen; an analytic one cannot, because there is no geometry to
//    facet.
//  - Correct intersection with other geometry for free, because the depth
//    written is the real surface depth and not a flat quad's.
//
// Held as a string and compiled with `makeLibrary(source:)` rather than built
// into a .metallib, which keeps it testable headless with no bundle and no
// resource-copying build step — and the silhouette and depth properties are
// exactly what needs a test.

import Foundation

public enum ImpostorShaders {

    public static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct CameraUniforms {
        float4x4 viewProjection;
        float4x4 view;
        float4x4 projection;
        float4   eye;
        float4   viewport;      // w, h, 1/w, 1/h
        float4   depthParams;   // near, far, orthographic, unused
        float4   instancing;    // atomCount, instanceCount, unused, unused
        float4   material;      // specExponent, specStrength, posterise, _
        float4   lighting;      // key, fill, rim, ambient
        // **LAST, LIKE EVERY FIELD ADDED SINCE.** This shader does not
        // read it; it is declared so the layout matches. See
        // `CameraUniforms.seam`.
        float4   seam;          // half width in A, on/off, 0, 0
    };

    struct ImpostorOut {
        float4 position [[position]];
        // Centre and radius in VIEW space. Solving there keeps the eye at the
        // origin, so the ray needs no inverse matrix in the fragment shader.
        float3 centreView;
        float  radius;
        // THE UNEXPANDED RADIUS, so the fragment can tell the atom from its
        // halo. A selected atom's `radius` above is grown by HALO_SCALE to
        // make room for the rim; this is what the atom actually is.
        float  trueRadius;
        float3 viewPos;         // this fragment's point on the quad, view space
        uint   atomID;
    };

    // The quad is generated from the vertex id. No vertex buffer exists, so the
    // only per-atom read is the 16-byte position+radius.
    constant float2 kCorners[4] = {
        float2(-1, -1), float2( 1, -1), float2(-1,  1), float2( 1,  1)
    };

    vertex ImpostorOut impostor_vertex(
        uint vid                        [[vertex_id]],
        uint iid                        [[instance_id]],
        const device float4 *posRadius  [[buffer(0)]],
        const device uchar  *visibility [[buffer(2)]],
        constant CameraUniforms &cam    [[buffer(3)]],
        const device float4 *instances  [[buffer(4)]],
        const device uchar  *selection  [[buffer(6)]])
    {
        ImpostorOut out;
        // One copy of the geometry serves every copy of the assembly: the draw
        // issues atomCount × instanceCount instances and the index is divided
        // to recover which atom and which symmetry operator this is. A 60-mer
        // capsid is 35k atoms of storage, not 2.1M.
        uint atomCount = uint(cam.instancing.x);
        uint atomIdx = (atomCount > 0u) ? (iid % atomCount) : iid;
        uint instIdx = (atomCount > 0u) ? (iid / atomCount) : 0u;

        float4 pr = posRadius[atomIdx];
        float3 world = pr.xyz;
        // Instance 0 is always the identity, so the common single-copy case
        // reads no transform at all.
        if (instIdx > 0u) {
            float4 r0 = instances[instIdx * 3u + 0u];
            float4 r1 = instances[instIdx * 3u + 1u];
            float4 r2 = instances[instIdx * 3u + 2u];
            float4 p4 = float4(pr.xyz, 1.0);
            world = float3(dot(r0, p4), dot(r1, p4), dot(r2, p4));
        }
        float3 centreView = (cam.view * float4(world, 1.0)).xyz;
        float  r = pr.w;

        // A hidden atom collapses to a degenerate quad rather than being
        // branched around: one bit per atom, no indirect draw, and nothing to
        // rebuild when the user toggles `hide`.
        bool visible = (visibility[atomIdx >> 3] & (1u << (atomIdx & 7u))) != 0;
        if (!visible) { r = 0.0; }

        // **A SELECTED ATOM NO LONGER GROWS.** It used to: `r *= 1.22`
        // here, with the fragment stage painting the shell between the true
        // radius and the grown one as a cyan rim.
        //
        // Two things were wrong with that, and the second is why it is gone.
        // It marked ATOMS, one at a time, so selecting a residue drawn as a
        // cartoon lit nothing — a ribbon writes no impostor. And it changed
        // the GEOMETRY to show a UI state, so a selected atom's silhouette
        // moved when you selected it.
        //
        // The selection is a screen-space outline now, over whatever drew
        // the pixel: see `MarkingPass.swift`. `trueR` stays because the
        // fragment stage still uses it for the sphere's own intersection.
        float trueR = r;

        // The quad must cover the silhouette, which under perspective is larger
        // than the radius. Scaling by r alone clips the edges of near atoms.
        // For a sphere at distance d the silhouette subtends r·d/sqrt(d²−r²).
        float d = max(length(centreView), r * 1.001 + 1e-4);
        float silhouette = (cam.depthParams.z > 0.5)
            ? r
            : r * d / sqrt(max(d * d - r * r, 1e-6));

        // The quad sits at the sphere's NEAR SURFACE, not at its centre, and
        // is clamped to the visible part of the silhouette. Both are
        // correctness requirements rather than optimisations, and the 1000x
        // zoom criterion of task 2.2 fails without either:
        //
        //  - At the centre depth, a quad is clipped away by tight near/far
        //    planes even when the surface it represents is inside them. Tight
        //    planes are exactly what Camera.frame sets in order to keep depth
        //    precision, so the two features fought each other.
        //  - At full silhouette size, a deeply zoomed quad projects to hundreds
        //    of units in NDC, overruns the hardware guard band, and the
        //    primitive is dropped entirely.
        //
        // Clamping stays exact because the fragment shader derives its ray from
        // the interpolated view-space point, so a smaller quad still produces
        // the correct ray for every pixel it covers.
        bool ortho = cam.depthParams.z > 0.5;
        float p00 = cam.projection[0][0];
        float p11 = cam.projection[1][1];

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
        float eps = abs(centreView.z) * 1e-5 + 1e-5;
        float zq = centreView.z + r + eps;    // nearest surface point, plus margin
        // Under perspective, covering the same screen extent on a nearer plane
        // needs a proportionally smaller world size.
        float scale = ortho ? 1.0 : abs(zq) / max(abs(centreView.z), 1e-6);
        float2 cq = centreView.xy * scale;    // the centre, projected onto that plane
        float halfExtent = silhouette * scale;   // `half` is a Metal type name

        float2 limit = ortho
            ? float2(1.0 / p00, 1.0 / p11)
            : float2(abs(zq) / p00, abs(zq) / p11);
        limit *= 1.05;                        // a margin for the silhouette edge

        // Asymmetric bounds, so an atom whose centre is off-screen still draws
        // whatever part of it is on-screen. Entirely off-screen collapses to a
        // zero-area quad, which rasterises nothing with no branch and no
        // indirect draw.
        float2 lo = max(cq - halfExtent, -limit);
        float2 hi = min(cq + halfExtent,  limit);
        hi = max(hi, lo);

        float2 corner = kCorners[vid];
        float2 planar = mix(lo, hi, (corner + 1.0) * 0.5);
        float3 offsetView = float3(planar, zq);

        out.position   = cam.projection * float4(offsetView, 1.0);
        out.centreView = centreView;
        out.radius     = r;
        out.trueRadius = trueR;
        out.viewPos    = offsetView;
        // The id is the ATOM, not the instance: clicking any copy of a capsid
        // subunit should select that atom, because selections are over atoms
        // and instances are an orthogonal axis (SYMMETRY_MAPS.md §1.2).
        out.atomID     = atomIdx;
        return out;
    }

    struct FragmentOut {
        float4 colour [[color(0)]];
        uint   atomID [[color(1)]];
        // CONSERVATIVE depth, not [[depth(any)]].
        //
        // Writing arbitrary depth disables early-Z, so every fragment of every
        // occluded impostor runs the full ray-sphere solve before the depth
        // test can reject it. On a 2M-atom scene that is most of the work.
        //
        // `greater` is a promise that the shader never writes a depth NEARER
        // than the rasterised fragment's, which lets the hardware keep early-Z.
        // The promise holds by construction because the vertex shader places
        // the quad at the sphere's NEAR surface: every intersection is at or
        // behind that plane, so the written depth is always >= the
        // interpolated one. The two choices are load-bearing together — move
        // the quad back to the centre and this attribute becomes a lie that
        // manifests as missing pixels.
        float  depth  [[depth(greater)]];
    };

    fragment FragmentOut impostor_fragment(
        ImpostorOut in                  [[stage_in]],
        const device uchar *colourIdx   [[buffer(1)]],
        constant CameraUniforms &cam    [[buffer(3)]],
        const device uchar *honesty     [[buffer(5)]],
        texture1d<float> palette        [[texture(0)]])
    {
        FragmentOut out;
        if (in.radius <= 0.0) { discard_fragment(); }

        bool ortho = cam.depthParams.z > 0.5;
        float3 dir    = ortho ? float3(0.0, 0.0, -1.0) : normalize(in.viewPos);
        float3 origin = ortho ? float3(in.viewPos.xy, 0.0) : float3(0.0);

        // Analytic intersection. Nothing is tessellated, so nothing can facet.
        float3 oc = origin - in.centreView;
        float b = dot(oc, dir);
        float c = dot(oc, oc) - in.radius * in.radius;
        float disc = b * b - c;
        if (disc < 0.0) { discard_fragment(); }   // outside the silhouette
        float root = sqrt(disc);
        float t = -b - root;                      // near root
        float3 hit = origin + dir * t;
        float3 normal = normalize(hit - in.centreView);

        // **A CLIPPED SPHERE IS CUT OPEN, NOT FLATTENED ONTO THE PLANE.**
        //
        // `out.depth` below writes the sphere's TRUE surface depth, which is
        // what lets impostors intersect ribbons and each other. It is also
        // why depth clipping alone cannot cut one: a surface in front of the
        // near plane projects to a negative depth, Metal CLAMPS a written
        // depth to [0, 1], and the clamped fragment then passes a `less`
        // test — so the front of the sphere would be painted flat onto the
        // near plane instead of removed. The quad is clipped by the
        // projection; the sphere is not.
        //
        // Taking the FAR root instead shows the INSIDE of the back half,
        // which is what clipping into a pocket means in every viewer that
        // has it: you see the cavity's far wall, not a hole and not a disc.
        //
        // **AND IT IS SHADED AS A CUT FACE, FACING THE CAMERA, which the
        // first version got wrong and a screenshot found.** The obvious
        // normal for the inside surface is the geometric one, flipped:
        // `-normalize(hit - centre)`. It faces away from the light by
        // construction, so every revealed interior came out near black, and
        // a clipped figure was covered in dark crescents that read as grime
        // rather than as a cut. Measured on 1UBQ as spheres clipped to 8 Å —
        // the tests were all green and the picture was wrong, which is what
        // screenshots are for.
        //
        // `-dir` instead: the cut face is lit as if square-on to the viewer,
        // so it reads as a flat wall in the atom's own colour, which is what
        // PyMOL's interior looks like and what a cut surface should be.
        //
        // Costs nothing when there is no slab: the derived near plane sits
        // `2r` in front of the target, well clear of every atom, so no
        // unclipped figure reaches this branch — `ByteExactRenderTests`
        // holds that.
        if (-hit.z < cam.depthParams.x) {
            float3 back = origin + dir * (-b + root);
            if (-back.z < cam.depthParams.x) { discard_fragment(); }
            hit = back;
            normal = -dir;
        }

        // TRUE surface depth, not the quad's. This is what lets impostors
        // intersect ribbons, surfaces and each other correctly.
        float4 clip = cam.projection * float4(hit, 1.0);
        out.depth = clip.z / clip.w;

        // **THE RIM IS GONE**, with the growth that made room for it. It
        // painted the shell between the true radius and a 1.22× one in a
        // fixed cyan, which marked atoms and could not mark a cartoon; the
        // selection is a screen-space outline now, in Mol*'s own colour.
        // See `MarkingPass.swift`, and the note in the vertex stage.

        float4 base = palette.read(uint(colourIdx[in.atomID]));

        // Tier A lighting: Lambert plus ambient, plus the MATERIAL'S OWN
        // specular. This comment used to claim tier A approximated the
        // material while the code was a fixed Lambert, so all seven
        // materials rendered byte-identically.
        //
        // `TierAAppearance(approximating:)` maps roughness to a specular
        // exponent monotonically — rougher is always a broader highlight —
        // and `matte` carries 0.05 strength, so the DEFAULT figure barely
        // moves while `glossy` and `metallic` become genuinely different.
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

        // Blinn–Phong, on the half-vector, because the view direction is
        // already to hand in view space: `dir` is the eye ray.
        float specStrength = cam.material.y;
        if (specStrength > 0.0) {
            // `half` IS A RESERVED TYPE IN METAL (16-bit float), so naming
            // the half-vector `half` is a compile error — and Metal compiles
            // at RUNTIME, so the symptom was `ImpostorRenderer()` failing
            // and the CLI reporting "no Metal device". A shader typo looks
            // like absent hardware.
            float3 halfway = normalize(light - dir);
            float spec = pow(max(dot(normal, halfway), 0.0),
                             max(cam.material.x, 2.0));
            lit += float3(spec * specStrength);
        }
        // `toon` posterises: §6 calls it stylised, and a stylised material
        // that shaded smoothly would be the one material whose name promised
        // something the picture did not show.
        if (cam.material.z > 0.5) {
            lit = floor(lit * 4.0 + 0.5) / 4.0;
        }

        // ANNOTATION.md §7 — MODEL HONESTY AS TEXTURE, NEVER COLOUR.
        //
        // The colour channel is already carrying data: B-factor, pLDDT,
        // chain, charge. A figure that spent it on provenance would stop
        // showing the property it was made to show, so honesty has to be
        // legible BESIDE the data rather than instead of it.
        //
        // Computed in SCREEN space, not on the sphere. A texture mapped onto
        // the impostor would shrink with the atom and vanish at exactly the
        // scale a published figure is read at — a 3 Å sphere in an 89 mm
        // column is a few pixels across. In screen space the stripe stays one
        // stripe wide however far away the atom is.
        uint code = (honesty[in.atomID >> 2] >> ((in.atomID & 3u) * 2u)) & 3u;
        if (code == 1u) {
            // GHOSTED — unobserved, or zero occupancy. Toward the ground
            // rather than transparent: an alpha hole would let whatever is
            // behind it read as the molecule.
            lit = mix(lit, float3(0.86), 0.62);
        } else if (code == 2u) {
            // HATCHED — modelled differently from how it is drawn: altlocs,
            // engineered mutations, a side chain the depositor could not see.
            // `in.position` IS the fragment coordinate. A separate
            // `float4 fragCoord [[position]]` parameter is what I wrote
            // first, and Metal rejected it: ImpostorOut already declares
            // [[position]], and one shader cannot claim that attribute
            // twice. The Swift compiled; the shader did not.
            float stripe = fract((in.position.x + in.position.y) * 0.17);
            if (stripe < 0.42) { lit = mix(lit, float3(0.97), 0.55); }
        } else if (code == 3u) {
            // DOTTED — crystallisation chemistry and expression tags: present
            // in the file, not part of the biology. The single most common
            // way a figure overstates its evidence is a glycerol drawn like a
            // ligand.
            float2 cell = fract(in.position.xy * 0.22) - 0.5;
            if (dot(cell, cell) < 0.1) { lit = mix(lit, float3(0.97), 0.7); }
        }

        out.colour = float4(lit, 1.0);
        // 0 means "no atom", so the ID buffer can be cleared to zero.
        out.atomID = in.atomID + 1u;
        return out;
    }
    """#
}

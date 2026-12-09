// MarkingPass.swift — the selection outline, Mol*'s way.
//
// **WHAT THIS REPLACES.** A selected atom used to be drawn as a GROWN SPHERE
// with a cyan rim: the vertex stage multiplied its radius by 1.22 and the
// fragment stage painted the shell between the true radius and the grown one.
// That marks atoms, one at a time, and it cannot mark anything else — a
// cartoon writes no impostor, so selecting a residue shown as a ribbon lit
// nothing at all. It also changed the geometry to show a UI state, which is
// why a selected atom's silhouette moved when you selected it.
//
// Marc, 2026-11-26: *"check the selected residue is highlighted with a neon
// outline like mol* does (check its code for implementation, it defaults to
// neon pink/magenta)"*.
//
// **WHAT MOL* ACTUALLY DOES**, read from
// `packages/graphics/src/canvas3d/passes/marking.ts` and its `overlay.frag`
// at molstar/molstar master on 2026-11-26 rather than from memory:
//
//   - A screen-space MASK of the marked geometry, then an edge detected on
//     it: `edge = max(|m(x+s) - m(x-s)|, |m(y+s) - m(y-s)|)`. A central
//     difference, so the band straddles the silhouette — half outside the
//     marked region, half inside it.
//
// **GAWP COMPARES EACH NEIGHBOUR WITH THE CENTRE INSTEAD, which is the
// second departure.** A central difference is blind to any object narrower
// than its own sample offset: both samples land outside it and agree. On a
// water three pixels across that meant no outline whatever — Marc,
// 2026-12-02: "pink selection halos not consistently showing on waters". On
// anything wider than 2s the two rules give the same band.
//
// **GAWP DRAWS THE BAND INSIDE ONLY, and that is a deliberate departure
// from Mol\*.** Marc, 2026-11-28: *"clicking on a water changes the size of
// the water; this should not happen. Nothing should ever change size on
// selection."*
//
// He was right and it was this. A straddling band paints pixels OUTSIDE the
// silhouette, so a selected object's painted extent grows by the scale on
// every side. On a protein that is invisible; on a water drawn three pixels
// across it is most of the object, and selecting one made it visibly
// larger. The impostor's own `r *= 1.22` was removed for exactly this
// reason — "it changed the GEOMETRY to show a UI state" — and the outline
// was quietly doing the same thing in screen space.
//
// Inside-only also makes the band THICKER safely, which is the other half
// of what he asked for: at any width the silhouette is unchanged, so the
// halo can be read at a glance without moving anything.
//   - The side is told apart by the mask AT the pixel, and the inner half is
//     multiplied by `innerEdgeFactor` (default 1.5) "for added contrast".
//   - `edgeScale` (default 1, multiplied by the device pixel ratio) is the
//     sample offset in texels, which is what makes the line thicker.
//   - Edges of marked geometry HIDDEN behind other geometry are drawn at
//     `ghostEdgeStrength` (default 0.3). **GAWP has no ghost edges**: its ID
//     buffer holds only the fragment that won the depth test, so geometry
//     behind other geometry is not in the mask at all. That is a difference,
//     recorded rather than papered over.
//   - The default colours, computed with Mol*'s own `Color.darken` (Lab
//     lightness − 18, D65): highlight `#C8306B` and select `#00CA00`. The
//     pink is the HIGHLIGHT colour, which is the one Marc described.
//
// **ONE RULE, TWO IMPLEMENTATIONS, AND THAT IS THE RISK.** The viewport is a
// compute kernel over the drawable; an exported figure is this file's Swift
// over a `Frame`. They have to agree, so the rule lives here once in prose
// and in `edge(at:)`, the kernel is written against the same four samples,
// and `MarkingTests` checks the Swift against hand-worked cases that the
// kernel's comment restates. A second copy that drifts would show one
// outline on screen and another in the file, which is the parity defect this
// project has had twice.
import Foundation
import Metal
import simd

public enum Marking {

    /// Mol*'s `highlightEdgeColor`: `darken(rgb(255, 102, 153), 1.0)`, which
    /// is Lab lightness − 18 and comes to `#C8306B`. Not a hand-picked pink:
    /// the number their default resolves to.
    public static let edgeColour: (r: UInt8, g: UInt8, b: UInt8) = (200, 48, 107)

    /// Mol*'s `edgeScale` default, in pixels. Multiplied by the backing
    /// scale at the call site, as Mol* multiplies by the device pixel ratio.
    /// **THREE, not Mol\*'s one.** Marc asked for a thicker halo on
    /// 2026-11-28 and got two; on 2026-12-02, *"pink selection halos not
    /// consistently showing on waters"*. Looked at in the real window: the
    /// halo IS on every selected water, as a hairline two drawable pixels
    /// deep on a ball eighty across, and against the bright side of a white
    /// sphere two pixels of pink do not read. Inside-only drawing is what
    /// makes a thicker one safe: the band grows inwards, so the silhouette
    /// is the same width at any scale and nothing changes size.
    ///
    /// It also changes what "small" means for the rule in `edge(atX:…)`:
    /// a mark narrower than the band is painted solid, so a water far
    /// enough away to be a few pixels is a pink dot rather than a ring
    /// nobody can see.
    public static let edgeScale = 3

    /// Mol*'s `innerEdgeFactor` default. The half of the band that lies
    /// INSIDE the marked region is multiplied by this, which is what makes
    /// the outline read against a dark figure as well as a light one.
    public static let innerEdgeFactor: Float = 1.5

    /// What a pixel is, for the outline.
    public enum Edge: Equatable {
        /// No boundary within `edgeScale` of this pixel.
        case none
        /// A boundary, and this pixel is NOT marked: the outer half.
        case outer
        /// A boundary, and this pixel IS marked: the inner half, brighter.
        case inner
    }

    /// **THE RULE.** Four samples, two differences, one comparison.
    ///
    /// `marked` answers whether the pixel at (x, y) is part of the selection;
    /// out-of-bounds reads are clamped to the edge of the image, which is
    /// what `texture2d::read` does with a clamped sampler and what stops a
    /// selection touching the border from drawing a line along it.
    public static func edge(atX x: Int, y: Int, width: Int, height: Int,
                            scale: Int,
                            marked: (Int, Int) -> Bool) -> Edge {
        guard width > 0, height > 0 else { return .none }
        let s = max(1, scale)
        func at(_ px: Int, _ py: Int) -> Bool {
            marked(min(max(px, 0), width - 1), min(max(py, 0), height - 1))
        }
        // **ONLY A MARKED PIXEL CAN BE AN EDGE.** Checked first, so an
        // unmarked pixel beside the silhouette is never painted and the
        // object's extent cannot grow. `.outer` therefore no longer occurs
        // from this function; the case stays because an exported figure's
        // older frames and the tests still describe both halves.
        guard at(x, y) else { return .none }
        // **A NEIGHBOUR THAT DIFFERS FROM THIS PIXEL, not a pair that
        // differ from each other.**
        //
        // Marc, 2026-12-02: *"pink selection halos not consistently showing
        // on waters"*. Mol\*'s rule is a central difference — `at(x+s) !=
        // at(x-s)` — which is right for an object wider than the sample
        // offset and says NOTHING about one narrower than it. A water drawn
        // three pixels across at `edgeScale` 2 has both horizontal samples
        // OUTSIDE it: they agree, they agree vertically too, and the whole
        // object comes out `.none`. Not a halo that is faint on small
        // things; no halo at all, and whether a water got one depended on
        // how far the camera happened to be from it.
        //
        // Comparing each neighbour with the CENTRE answers the question the
        // band is actually asking: is this marked pixel within `s` of the
        // boundary? On anything larger than 2s it gives exactly what the
        // central difference gave — an interior pixel has four marked
        // neighbours and is still `.none`, so the band is the same width
        // and still inside-only — and on anything smaller it paints the
        // object solid, which is the only honest way to mark three pixels.
        let horizontal = !at(x + s, y) || !at(x - s, y)
        let vertical = !at(x, y + s) || !at(x, y - s)
        guard horizontal || vertical else { return .none }
        return .inner
    }

    /// The colour an edge pixel takes, as 8-bit sRGB.
    ///
    /// The inner half is `edgeColour * innerEdgeFactor`, clamped — which is
    /// what Mol* does, and why a 200/48/107 pink becomes a hotter
    /// 255/72/160 just inside the silhouette.
    public static func colour(for edge: Edge) -> (UInt8, UInt8, UInt8)? {
        switch edge {
        case .none: return nil
        case .outer: return edgeColour
        case .inner:
            func up(_ v: UInt8) -> UInt8 {
                UInt8(min(255, Int((Float(v) * innerEdgeFactor).rounded())))
            }
            return (up(edgeColour.r), up(edgeColour.g), up(edgeColour.b))
        }
    }

    /// Draws the outline over a rendered frame's pixels, in place.
    ///
    /// `colour` is BGRA, which is what `Frame` carries. Returns how many
    /// pixels were painted, so a caller — or a test — can tell "drew an
    /// outline" from "drew nothing and said so".
    @discardableResult
    public static func apply(to colour: inout [UInt8], ids: [UInt32],
                             width: Int, height: Int,
                             scale: Int = edgeScale,
                             isSelected: (Int) -> Bool) -> Int {
        guard width > 0, height > 0,
              colour.count >= width * height * 4,
              ids.count >= width * height else { return 0 }
        func marked(_ x: Int, _ y: Int) -> Bool {
            let v = ids[y * width + x]
            // **A BOND COUNTS AS ITS ATOM HERE, and not when picking.**
            // `Frame.marking` strips the bond flag; `Frame.pickable`
            // refuses it. Marc, 2026-12-03: the halo must run along a
            // bond, and a click on a stick must still select nothing.
            guard let a = ImpostorRenderer.Frame.marking(v) else {
                return false
            }
            return isSelected(a)
        }
        var painted = 0
        for y in 0..<height {
            for x in 0..<width {
                let e = edge(atX: x, y: y, width: width, height: height,
                             scale: scale, marked: marked)
                guard let (r, g, b) = Self.colour(for: e) else { continue }
                let o = (y * width + x) * 4
                colour[o] = b
                colour[o + 1] = g
                colour[o + 2] = r
                painted += 1
            }
        }
        return painted
    }
}

/// The same rule on the GPU, for the live viewport.
///
/// INTERNAL: the renderer applies this itself, exactly as it does the
/// colour-vision pass, and nothing outside this module needs to name it.
final class MarkingGPUPass {
    private let pipeline: MTLComputePipelineState

    init(device: MTLDevice) throws {
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        guard let fn = library.makeFunction(name: "mark_edges") else {
            throw RenderError.shaderCompilation("mark_edges missing")
        }
        pipeline = try device.makeComputePipelineState(function: fn)
    }

    struct Uniforms {
        var colour: SIMD3<Float>
        var innerEdgeFactor: Float
        var scale: Int32
        var sentinel: UInt32
    }

    func apply(to target: MTLTexture, ids: MTLTexture,
               selection: MTLBuffer, scale: Int,
               in buffer: MTLCommandBuffer) {
        guard let enc = (PassTimer.current.map { buffer.makeComputeCommandEncoder(descriptor: $0.computePass("selection outline")) } ?? buffer.makeComputeCommandEncoder()) else { return }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(target, index: 0)
        enc.setTexture(ids, index: 1)
        enc.setBuffer(selection, offset: 0, index: 0)
        var u = Uniforms(
            colour: SIMD3(Float(Marking.edgeColour.r) / 255,
                          Float(Marking.edgeColour.g) / 255,
                          Float(Marking.edgeColour.b) / 255),
            innerEdgeFactor: Marking.innerEdgeFactor,
            scale: Int32(max(1, scale)),
            sentinel: ImpostorRenderer.Frame.bondSentinel)
        enc.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        let w = pipeline.threadExecutionWidth
        let h = max(pipeline.maxTotalThreadsPerThreadgroup / w, 1)
        enc.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        enc.endEncoding()
    }

    /// **THE SAME FOUR SAMPLES AS `Marking.edge`.** A central difference
    /// either side of the pixel, painted on MARKED pixels only so the
    /// silhouette never grows, at `innerEdgeFactor` for contrast. The drawable
    /// holds sRGB-encoded values — the colour-vision pass linearises by hand
    /// for the same reason — so the colour is written as it is stored.
    static let shader = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct MarkUniforms {
        float3 colour;
        float innerEdgeFactor;
        int scale;
        uint sentinel;
    };

    inline bool markedAt(texture2d<uint, access::read> ids,
                         constant uchar *selection,
                         int x, int y, uint sentinel) {
        int w = int(ids.get_width()), h = int(ids.get_height());
        uint2 p = uint2(clamp(x, 0, w - 1), clamp(y, 0, h - 1));
        uint v = ids.read(p).r;
        // The bond flag marks geometry belonging to an atom: a cylinder
        // half. It is STRIPPED here so a bond outlines with its residue,
        // and REFUSED in picking so a stick still selects nothing. The
        // surface sentinel is all ones, flag included, and is excluded
        // outright because it belongs to no single atom.
        if (v == 0u || v == sentinel) { return false; }
        uint a = (v & 0x7FFFFFFFu) - 1u;
        return (selection[a >> 3] & (1u << (a & 7u))) != 0u;
    }

    kernel void mark_edges(texture2d<float, access::read_write> tex
                               [[texture(0)]],
                           texture2d<uint, access::read> ids [[texture(1)]],
                           constant uchar *selection [[buffer(0)]],
                           constant MarkUniforms &u [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= tex.get_width() || gid.y >= tex.get_height()) { return; }
        int x = int(gid.x), y = int(gid.y), s = max(1, u.scale);
        // INSIDE ONLY — see `Marking.edge`. An unmarked pixel is never
        // painted, so a selected object never grows.
        if (!markedAt(ids, selection, x, y, u.sentinel)) { return; }
        bool l = markedAt(ids, selection, x - s, y, u.sentinel);
        bool r = markedAt(ids, selection, x + s, y, u.sentinel);
        bool d = markedAt(ids, selection, x, y - s, u.sentinel);
        bool t = markedAt(ids, selection, x, y + s, u.sentinel);
        // Each neighbour against THIS pixel, not against its opposite: an
        // object narrower than 2s has both opposites outside it, they
        // agree, and the old `l == r && d == t` left a selected water with
        // no halo at all. See `Marking.edge`.
        if (l && r && d && t) { return; }
        float3 c = min(u.colour * u.innerEdgeFactor, 1.0);
        tex.write(float4(c, 1.0), gid);
    }
    """#
}

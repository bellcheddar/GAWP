// VectorExport.swift — the cartoon as real vector paths, in a real PDF.
//
// `STYLE.md` §8 asks for a hybrid export: "cartoons are vectors". `ExportPlan`
// has reported `vector: cartoon, label · raster: surface` on every export
// since Phase 2 — and **there was no PDF writer at all**. The plan announced
// a layer split that nothing honoured, which is precisely the plausible-wrong
// answer R2 forbids: a reader had no way to tell the claim from the fact.
//
// WHAT IS GENUINELY VECTOR HERE: the cartoon's triangles, the legend's text
// and its swatches. Surfaces, volumes and impostor spheres stay raster,
// because they are not polygons — a raymarched surface has no path to emit —
// and `ExportContent.layer` already says so.
//
// DEPTH IS A PAINTER'S SORT, and that is a real limitation, stated rather
// than hidden: PDF has no depth buffer, so triangles are drawn back to front
// by centroid. Two triangles that interpenetrate cannot both be right. A
// ribbon rarely self-intersects at a single sample, so the artefact is small,
// but it is there and `RenderBudget` is not the place to pretend otherwise.
import Foundation
import CoreGraphics
import CoreText
import AppKit
import simd
import GAWPStyle

public enum VectorExport {

    public enum Failure: Error, CustomStringConvertible {
        case contextFailed(String)
        /// A raster container reached the vector writer. See
        /// `VectorFigure.write`'s `.png` case for why this is thrown rather
        /// than quietly written.
        case notVector(String)
        public var description: String {
            switch self {
            case .contextFailed(let p): "cannot open a PDF context at \(p)"
            case .notVector(let c):
                "`\(c)` is a raster container and the vector writer was "
                + "asked for it; nothing was written"
            }
        }
    }

    /// One flat-shaded triangle, already in clip space.
    public struct Facet {
        public var a: SIMD2<Double>, b: SIMD2<Double>, c: SIMD2<Double>
        public var depth: Double
        public var shade: Double
        public var colour: SIMD3<Double>
    }

    /// The ribbon shader's own light, repeated here because the vector and
    /// raster forms of one figure must not be lit differently.
    ///
    ///     float3 light = normalize(float3(0.3, 0.5, 1.0));
    ///     float diffuse = abs(dot(n, light));         // two-sided
    ///     out.colour = base.rgb * (0.25 + 0.75 * diffuse);
    static let light = simd_normalize(SIMD3<Double>(0.3, 0.5, 1.0))
    static let ambient = 0.25
    static let diffuseWeight = 0.75

    /// Builds the cartoon's facets from the SAME cross-section the GPU mesh
    /// uses, projected with the SAME view-projection matrix.
    public static func facets(_ ribbon: RibbonGeometry,
                       viewProjection: simd_float4x4,
                       view: simd_float4x4,
                       style: GAWPStyle.Style = .cartoon,
                       options: RibbonOptions = RibbonOptions(),
                       colourFor: (Int32) -> SIMD3<Double>) -> [Facet] {
        let arrows = options.arrows
        var out: [Facet] = []
        for segment in ribbon.segments where segment.count >= 2 {
            var previous: [SIMD3<Float>]?
            var previousSample: RibbonSample?
            for i in segment {
                let sample = ribbon.samples[i]
                let ring = RibbonMesh.crossSection(sample, style: style,
                                                          arrows: arrows)
                defer { previous = ring; previousSample = sample }
                guard let a = previous, let aS = previousSample else { continue }
                let colour = colourFor(sample.residueIndex)
                // Four quads per pair of rings, two triangles each — the same
                // stitching order as the index buffer.
                // THE RING SIZE, not a literal 4 — the cross-section is a
                // superellipse of `RibbonMesh.defaultSides` points now, and
                // this exporter shares that exact function so the PDF and the
                // PNG cannot disagree about the ribbon's shape.
                let m = ring.count
                for k in 0..<m {
                    let k1 = k, k2 = (k + 1) % m
                    add(&out, a[k1], ring[k1], ring[k2], aS, sample,
                        colour, viewProjection, view)
                    add(&out, a[k1], ring[k2], a[k2], aS, sample,
                        colour, viewProjection, view)
                }
            }
        }
        // THE BASE LADDER REACHES THE PDF TOO.
        //
        // §8 says cartoons are vectors, and a nucleic-acid cartoon is the
        // backbone AND the bases. Emitting only the tube would print a duplex
        // as two bare wires — the exact figure the ladder was built to stop —
        // and it would do it silently, in the format a journal actually
        // receives.
        if RibbonMesh.drawsLadder(style), options.bases != .hidden {
            // THE PAIR LOOKUP THE SCREEN USES, not a second rule. A ladder
            // that spanned a pair in the viewport and stopped at a nitrogen
            // in the PDF would be the exporter's own stated failure — "a
            // figure whose vector and raster forms disagree is worse than
            // one that only rasterises" — for the third time.
            let byResidue = options.bases == .ladder
                ? ribbon.rungsByResidue() : [:]
            for rung in ribbon.rungs {
                let colour = colourFor(rung.residueIndex)
                ladder(&out, rung,
                       ribbon.attachment(rung, bases: options.bases),
                       ribbon.rungEnd(rung, bases: options.bases, byResidue),
                       options.bases, colour, viewProjection, view)
            }
        }

        // BACK TO FRONT. PDF has no depth buffer; this is the whole of the
        // visibility solution, and it is why interpenetrating geometry is a
        // stated limitation rather than a bug to be found later.
        out.sort { $0.depth > $1.depth }
        return out
    }

    /// One nucleotide: the rung from the strand, and whatever fill the base
    /// option asks for.
    ///
    /// The triangles are the same ones `RibbonMesh.appendPlate` and
    /// `appendStick` emit, in the same winding and the same ORDER, so a
    /// printed base and a rendered one are the same polygon rather than two
    /// descriptions of it. The order matters because this function and that
    /// one are the two places a base exists, and the previous pair had
    /// already drifted: the mesh grew a rim and the exporter kept flat quads.
    private static func ladder(_ out: inout [Facet], _ rung: RibbonRung,
                               _ attachment: SIMD3<Float>,
                               _ end: SIMD3<Float>,
                               _ bases: BaseStyle,
                               _ colour: SIMD3<Double>,
                               _ vp: simd_float4x4, _ view: simd_float4x4) {
        // ① The rung, from the drawn strand to whatever this option ends it
        // at: a pair's midpoint for a ladder, the glycosidic nitrogen
        // otherwise.
        stick(&out, attachment, end, bases.rungRadius, colour, vp, view)
        guard bases.fillsRings else { return }
        switch bases {
        case .filled:
            plate(&out, rung.base.ring, rung.base.centre,
                  rung.base.planeNormal, bases.halfThickness,
                  bases.rungRadius, colour, vp, view)
            if let sugar = rung.sugar {
                plate(&out, sugar.ring, sugar.centre, sugar.planeNormal,
                      bases.halfThickness, bases.rungRadius, colour, vp, view)
            }
            // ② The glycosidic bond itself.
            stick(&out, rung.anchor, rung.glycosidic, bases.rungRadius,
                  colour, vp, view)
        case .blocks:
            plate(&out, rung.base.blockOutline(), rung.base.centre,
                  rung.base.planeNormal, bases.halfThickness, 0,
                  colour, vp, view)
        case .ladder, .stubs, .hidden:
            break
        }
    }

    /// A filled polygon with either a rim of tubes or a rim of quads, exactly
    /// as `RibbonMesh.appendPlate` chooses between them.
    private static func plate(_ out: inout [Facet],
                              _ outline: [SIMD3<Float>],
                              _ centre: SIMD3<Float>,
                              _ planeNormal: SIMD3<Float>,
                              _ halfThickness: Float, _ rim: Float,
                              _ colour: SIMD3<Double>,
                              _ vp: simd_float4x4, _ view: simd_float4x4) {
        let n = outline.count
        guard n >= 3 else { return }
        let up = planeNormal * halfThickness
        for side in [Float(1), -1] {
            let face = up * side
            for k in 0..<n {
                let a = outline[k] + face
                let b = outline[(k + 1) % n] + face
                // The underside reverses so the winding cull keeps whichever
                // face the camera is actually looking at.
                if side > 0 {
                    add(&out, centre + face, a, b, nil, nil, colour, vp, view)
                } else {
                    add(&out, centre + face, b, a, nil, nil, colour, vp, view)
                }
            }
        }
        if rim > 0 {
            for k in 0..<n {
                stick(&out, outline[k], outline[(k + 1) % n], rim,
                      colour, vp, view)
            }
            return
        }
        for k in 0..<n {
            let a = outline[k], b = outline[(k + 1) % n]
            add(&out, a + up, b + up, b - up, nil, nil, colour, vp, view)
            add(&out, a + up, b - up, a - up, nil, nil, colour, vp, view)
        }
    }

    /// A prism of the same number of sides the mesh uses.
    private static func stick(_ out: inout [Facet],
                              _ from: SIMD3<Float>, _ to: SIMD3<Float>,
                              _ radius: Float,
                              _ colour: SIMD3<Double>,
                              _ vp: simd_float4x4, _ view: simd_float4x4) {
        let axis = to - from
        let length = simd_length(axis)
        guard length > 1e-4, radius > 0 else { return }
        let t = axis / length
        let seed: SIMD3<Float> = abs(t.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0)
        let u = simd_normalize(simd_cross(t, seed))
        let v = simd_cross(t, u)
        let sides = RibbonMesh.stickSides
        for k in 0..<sides {
            let th0 = 2 * Float.pi * Float(k) / Float(sides)
            let th1 = 2 * Float.pi * Float(k + 1) / Float(sides)
            let d0 = (u * cos(th0) + v * sin(th0)) * radius
            let d1 = (u * cos(th1) + v * sin(th1)) * radius
            add(&out, from + d0, to + d0, to + d1, nil, nil, colour, vp, view)
            add(&out, from + d0, to + d1, from + d1, nil, nil, colour, vp, view)
        }
    }

    private static func add(_ out: inout [Facet],
                            _ p0: SIMD3<Float>, _ p1: SIMD3<Float>,
                            _ p2: SIMD3<Float>,
                            _ s0: RibbonSample?, _ s1: RibbonSample?,
                            _ colour: SIMD3<Double>,
                            _ vp: simd_float4x4, _ view: simd_float4x4,
                            cullByWinding: Bool = true) {
        func project(_ p: SIMD3<Float>) -> (SIMD2<Double>, Double)? {
            let clip = vp * SIMD4<Float>(p, 1)
            guard clip.w > 0 else { return nil }
            let ndc = SIMD3<Float>(clip.x, clip.y, clip.z) / clip.w
            return (SIMD2<Double>(Double(ndc.x), Double(ndc.y)),
                    Double(clip.w))
        }
        guard let (a, da) = project(p0), let (b, db) = project(p1),
              let (c, dc) = project(p2) else { return }

        // BACK FACES ARE CULLED, and this is not cosmetic.
        //
        // The ribbon is a closed, opaque box section, so its inside faces are
        // never visible — but a painter's sort does not know that, and it was
        // drawing them over the top faces wherever a centroid happened to be
        // nearer. The result was a dark stipple running the length of every
        // helix and strand: the inside of the tube, showing through.
        //
        // Culled by SCREEN-SPACE WINDING rather than by a world normal,
        // because the winding is what the projection actually produced and
        // needs no assumption about which way `cross(e1, e2)` points.
        if cullByWinding {
            let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
            guard area > 0 else { return }
        }

        // The facet's own geometric normal, in view space, so the shading
        // follows the surface rather than the sample's stored normal — a flat
        // triangle lit by a smooth normal shows its edges.
        let e1 = SIMD3<Double>(Double(p1.x - p0.x), Double(p1.y - p0.y),
                               Double(p1.z - p0.z))
        let e2 = SIMD3<Double>(Double(p2.x - p0.x), Double(p2.y - p0.y),
                               Double(p2.z - p0.z))
        let world = simd_cross(e1, e2)
        guard simd_length(world) > 0 else { return }
        let n4 = view * SIMD4<Float>(Float(world.x), Float(world.y),
                                     Float(world.z), 0)
        let n = simd_normalize(SIMD3<Double>(Double(n4.x), Double(n4.y),
                                             Double(n4.z)))
        let diffuse = abs(simd_dot(n, light))
        _ = (s0, s1)
        out.append(Facet(a: a, b: b, c: c, depth: (da + db + dc) / 3,
                         shade: ambient + diffuseWeight * diffuse,
                         colour: colour))
    }

    /// Facets from a triangle mesh — task 4.2's "geometry emitted for vector
    /// figures".
    ///
    /// §4.2 runs marching cubes **on export only**, and this is the reason
    /// why: a raymarched surface has no path to emit, so a vector figure
    /// needs a mesh that the interactive renderer never builds. Both go
    /// through `SurfaceBuilder.field`, so the mesher and the raymarcher
    /// cannot disagree about what the surface IS — only about how it reaches
    /// the page.
    /// Facets from the INTERLEAVED mesh the surface builder produces.
    ///
    /// Its layout is the ribbon's — eight floats per vertex, position then
    /// colour then normal — because `RibbonMesh.upload` takes both: *"a
    /// second triangle pipeline that differed only in where its vertices came
    /// from would be two things to keep in step for no gain."* The same
    /// reasoning applies here, so the exporter reads that one layout rather
    /// than asking for a second.
    public static func facets(interleaved mesh: InterleavedMesh,
                              viewProjection: simd_float4x4,
                              view: simd_float4x4,
                              colour: SIMD3<Double>) -> [Facet] {
        var out: [Facet] = []
        func position(_ v: Int) -> SIMD3<Float>? {
            let o = v * 8
            guard o + 2 < mesh.vertices.count else { return nil }
            return SIMD3(mesh.vertices[o], mesh.vertices[o + 1],
                         mesh.vertices[o + 2])
        }
        // THE STORED NORMAL, not the screen-space winding.
        //
        // Winding works for the ribbon, whose cross-sections are emitted in a
        // known order. **Marching cubes winding is not reliably consistent**,
        // so culling by it kept back faces and dropped front ones — dark
        // cracks through every concave region of the surface, which is
        // exactly where a reader looks at a binding site.
        //
        // The mesh's normals come from the SDF gradient and point outward by
        // construction, so they are the thing to trust.
        func normal(_ v: Int) -> SIMD3<Float>? {
            let o = v * 8 + 4
            guard o + 2 < mesh.vertices.count else { return nil }
            return SIMD3(mesh.vertices[o], mesh.vertices[o + 1],
                         mesh.vertices[o + 2])
        }
        var i = 0
        while i + 2 < mesh.indices.count {
            let a = Int(mesh.indices[i]), b = Int(mesh.indices[i + 1])
            let c = Int(mesh.indices[i + 2])
            i += 3
            guard let pa = position(a), let pb = position(b),
                  let pc = position(c) else { continue }
            if let na = normal(a), let nb = normal(b), let nc = normal(c) {
                let n = na + nb + nc
                let viewSpace = view * SIMD4<Float>(n, 0)
                // Metal's view space looks down −z, so a face turned toward
                // the camera has a normal with positive z.
                guard viewSpace.z > 0 else { continue }
            }
            add(&out, pa, pb, pc, nil, nil, colour, viewProjection, view,
                cullByWinding: false)
        }
        out.sort { $0.depth > $1.depth }
        return out
    }

    public static func facets(mesh: SurfaceMesh,
                              viewProjection: simd_float4x4,
                              view: simd_float4x4,
                              colour: SIMD3<Double>) -> [Facet] {
        var out: [Facet] = []
        var i = 0
        while i + 2 < mesh.indices.count {
            let a = Int(mesh.indices[i]), b = Int(mesh.indices[i + 1])
            let c = Int(mesh.indices[i + 2])
            i += 3
            guard a < mesh.positions.count, b < mesh.positions.count,
                  c < mesh.positions.count else { continue }
            add(&out, mesh.positions[a], mesh.positions[b], mesh.positions[c],
                nil, nil, colour, viewProjection, view)
        }
        out.sort { $0.depth > $1.depth }
        return out
    }

    /// Writes a hybrid PDF: a raster image for what cannot be a path, vector
    /// paths for the cartoon, and vector text for the legend.
    ///
    /// Sized in POINTS, from the preset's millimetres — a PDF has no dpi, and
    /// a figure laid out in pixels is the thing journals reject.
    public static func writePDF(raster: [UInt8]?, rasterWidth: Int,
                                rasterHeight: Int,
                                facets: [Facet],
                                legend: Legend?,
                                widthMillimetres: Double,
                                heightMillimetres: Double,
                                measurements: [MeasurementLines.Placed],
                                pointsPerAngstrom: Double,
                                // The length a script stated, or nil for
                                // the round one. No default: see
                                // `VectorFigure.write` on why a figure's
                                // furniture never gets one.
                                barÅngströms: Double?,
                                // The figure's title, already resolved to
                                // words, or nil for none. No default.
                                title: String?,
                                ground: Colour,
                                provenance: FigureProvenance?,
                                to path: String) throws {
        let pointsPerMillimetre = 72.0 / 25.4
        let w = widthMillimetres * pointsPerMillimetre
        let h = heightMillimetres * pointsPerMillimetre
        var box = CGRect(x: 0, y: 0, width: w, height: h)

        // The script, in the PDF's own metadata. A PDF keyword tolerates 127
        // characters where a PNG tolerates 79, which is why
        // `FigureContainer.maximumKeyLength` distinguishes them.
        var info: [CFString: Any] = [:]
        if let provenance {
            for (key, value) in provenance.entries()
            where key == FigureProvenance.Key.summary.rawValue {
                info[kCGPDFContextSubject] = value
            }
            info[kCGPDFContextKeywords] = provenance.script
            info[kCGPDFContextCreator] = provenance.application
        }
        guard let ctx = CGContext(URL(fileURLWithPath: path) as CFURL,
                                  mediaBox: &box,
                                  info as CFDictionary) else {
            throw Failure.contextFailed(path)
        }
        ctx.beginPDFPage(nil)

        // **§7 MAKES THE GROUND THE FIGURE'S PROPERTY, and this filled
        // white whatever the figure said.**
        //
        // Harmless for as long as a raster layer covered the page — every
        // figure with atoms in it has one — and illegible for the figure
        // that does not: a pure-vector cartoon on a stated dark ground
        // came out as light furniture ink on a white page, because
        // `FigureInk` follows the ground and the page did not. Found
        // 2026-12-05 while writing the SVG container, which had to decide
        // the same question and could not honestly answer it differently
        // from the PDF.
        //
        // The sentence this replaces was "journals want white", and they
        // do: the DEFAULT ground is white and a figure that says nothing
        // still gets it.
        ctx.setFillColor(red: CGFloat(ground.r), green: CGFloat(ground.g),
                         blue: CGFloat(ground.b), alpha: 1)
        ctx.fill(box)

        // RASTER FIRST, because it is the backdrop the vectors sit on: a
        // surface drawn over its own cartoon would hide it.
        if let raster, rasterWidth > 0, rasterHeight > 0 {
            if let image = cgImage(raster, rasterWidth, rasterHeight) {
                ctx.draw(image, in: box)
            }
        }

        for f in facets {
            ctx.beginPath()
            ctx.move(to: point(f.a, box))
            ctx.addLine(to: point(f.b, box))
            ctx.addLine(to: point(f.c, box))
            ctx.closePath()
            let c = f.colour * f.shade
            ctx.setFillColor(red: c.x, green: c.y, blue: c.z, alpha: 1)
            // Stroked with the fill colour as well as filled: adjacent
            // triangles otherwise leave hairline seams where the rasteriser
            // rounds their shared edge to different pixels, and a cartoon
            // stippled with white threads is the most obvious way for a
            // vector export to look worse than the raster it replaced.
            ctx.setStrokeColor(red: c.x, green: c.y, blue: c.z, alpha: 1)
            ctx.setLineWidth(0.15)
            ctx.drawPath(using: .fillStroke)
        }

        // **THROUGH THE SHARED CANVAS, as the SVG container does.** Not a
        // detour: it is what makes the two formats the same drawing rather
        // than two drawings that agree today.
        let canvas = CoreGraphicsCanvas(ctx)
        if let legend {
            drawLegend(legend, on: canvas, box: box, ground: ground)
        }

        // **THE FURNITURE, AS VECTORS, which is what §8 promises about this
        // format and what this format alone did not have.** A PDF's user
        // space is points, so the scale is 1: the same drawing the raster
        // exporter does at `dpi / 72`.
        MeasurementRenderer.draw(measurements, on: canvas,
                                 width: box.width, height: box.height,
                                 scale: 1, ground: ground)
        if pointsPerAngstrom > 0 {
            ScaleBarRenderer.draw(on: canvas, width: box.width,
                                  height: box.height, scale: 1,
                                  pointsPerAngstrom: pointsPerAngstrom,
                                  asked: barÅngströms,
                                  ground: ground)
        }
        if let title {
            TitleRenderer.draw(title, on: canvas, width: box.width,
                               height: box.height, scale: 1, ground: ground)
        }

        ctx.endPDFPage()
        ctx.closePDF()
    }

    /// Writes the SAME hybrid figure as `writePDF`, as SVG.
    ///
    /// **TASK 4b.6, and the last of §14's four formats.** `FigureFormat`
    /// refused `svg` by name, with a refusal that named what was missing:
    /// *"GAWP has a vector writer (it is what `.pdf` uses) and no SVG
    /// container for it."* This is the container.
    ///
    /// Sized in MILLIMETRES with a viewBox in POINTS. Both, deliberately:
    /// the millimetres are what a journal specifies and what Illustrator
    /// opens the file at, and the points are the PDF path's user space, so
    /// the two formats of one figure are the same drawing at the same
    /// coordinates rather than two layouts that agree by arithmetic.
    ///
    /// A PDF has no dpi and neither has this: `pointsPerAngstrom` is what
    /// makes the scale bar measure the figure, and a figure laid out in
    /// pixels is the thing journals reject.
    public static func writeSVG(raster: [UInt8]?, rasterWidth: Int,
                                rasterHeight: Int,
                                facets: [Facet],
                                legend: Legend?,
                                widthMillimetres: Double,
                                heightMillimetres: Double,
                                measurements: [MeasurementLines.Placed],
                                pointsPerAngstrom: Double,
                                // The length a script stated, or nil for
                                // the round one. No default: see
                                // `VectorFigure.write` on why a figure's
                                // furniture never gets one.
                                barÅngströms: Double?,
                                // The figure's title, already resolved to
                                // words, or nil for none. No default.
                                title: String?,
                                ground: Colour,
                                provenance: FigureProvenance?,
                                to path: String) throws {
        let pointsPerMillimetre = 72.0 / 25.4
        let w = widthMillimetres * pointsPerMillimetre
        let h = heightMillimetres * pointsPerMillimetre
        let box = CGRect(x: 0, y: 0, width: w, height: h)
        func n(_ v: Double) -> String {
            var s = String(format: "%.4f", v)
            while s.contains("."), s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
            return s
        }

        var parts: [String] = []
        parts.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        parts.append(
            "<svg xmlns=\"http://www.w3.org/2000/svg\" "
            + "xmlns:xlink=\"http://www.w3.org/1999/xlink\" "
            + "width=\"\(n(widthMillimetres))mm\" "
            + "height=\"\(n(heightMillimetres))mm\" "
            + "viewBox=\"0 0 \(n(w)) \(n(h))\">")

        // **THE SCRIPT, IN THE FIGURE** — task 4.17, in the one container
        // that can hold it as text a human reads without a tool. PNG needs
        // `iTXt` chunks and a PDF needs its info dictionary; an SVG is a
        // document, so the provenance is an element in it.
        if let provenance {
            parts.append("<metadata>")
            parts.append("<gawp:provenance xmlns:gawp=\"\(provenanceNamespace)\">")
            for (key, value) in provenance.entries() {
                parts.append(
                    "<gawp:entry key=\"\(SVGCanvas.escape(key))\">"
                    + SVGCanvas.escape(value) + "</gawp:entry>")
            }
            parts.append("</gawp:provenance>")
            parts.append("</metadata>")
        }

        // **THE FIGURE'S GROUND, not a white page.** §7 makes the ground
        // the figure's own property, and the raster path and the furniture
        // ink have honoured it since 2026-11-25. A pure-vector figure on a
        // stated dark ground would otherwise come out as light ink on
        // white — the one combination of this file's parts that is
        // illegible.
        parts.append(
            "<rect x=\"0\" y=\"0\" width=\"\(n(w))\" height=\"\(n(h))\" "
            + "fill=\"\(SVGCanvas.hex(Double(ground.r), Double(ground.g), Double(ground.b)))\"/>")

        // RASTER FIRST, for the same reason as the PDF: it is the backdrop
        // the vectors sit on. Referenced as a data URI rather than a
        // sibling file, because a figure that depends on a second file
        // beside it is a figure that arrives at a journal broken.
        if let raster, rasterWidth > 0, rasterHeight > 0,
           let png = pngData(raster, rasterWidth, rasterHeight) {
            parts.append(
                "<image x=\"0\" y=\"0\" width=\"\(n(w))\" "
                + "height=\"\(n(h))\" "
                // **`xlink:href`, AND ONLY ONCE.** My first version wrote
                // the data URI twice — `href` for SVG 2 and `xlink:href`
                // for SVG 1.1 — which is a 1.9 MB base64 payload in the
                // file twice, measured on `fixtures/figure3.gawp`. SVG 2
                // requires processors to keep reading `xlink:href`
                // precisely so that files stay portable, and every
                // renderer a figure meets — browsers, Illustrator,
                // Inkscape, librsvg, Preview — reads it. A deliverable
                // twice the size it needs to be is a worse defect than a
                // deprecated attribute name.
                + "xlink:href=\"data:image/png;base64,"
                + "\(png.base64EncodedString())\" "
                + "preserveAspectRatio=\"none\"/>")
        }

        // THE CARTOON, AS PATHS — already depth-sorted by `facets`, which
        // is what makes a painter's-algorithm figure correct without a
        // depth buffer.
        for f in facets {
            let a = point(f.a, box), b = point(f.b, box), c = point(f.c, box)
            let col = f.colour * f.shade
            let hex = SVGCanvas.hex(col.x, col.y, col.z)
            parts.append(
                "<polygon points=\""
                + "\(n(Double(a.x))),\(n(h - Double(a.y))) "
                + "\(n(Double(b.x))),\(n(h - Double(b.y))) "
                + "\(n(Double(c.x))),\(n(h - Double(c.y)))\" "
                + "fill=\"\(hex)\" stroke=\"\(hex)\" "
                // Stroked as well as filled, at the PDF's width and for
                // the PDF's reason: adjacent triangles otherwise leave
                // hairline seams where the renderer rounds their shared
                // edge, and a cartoon stippled with white threads is the
                // most obvious way for a vector export to look worse than
                // the raster it replaced.
                + "stroke-width=\"0.15\"/>")
        }

        // THE FURNITURE, THROUGH THE SAME PAINTERS THE PDF USES. Not a
        // second legend, not a second scale bar: `FigureCanvas` exists so
        // that this file cannot lay them out differently.
        let canvas = SVGCanvas(height: h)
        if let legend {
            drawLegend(legend, on: canvas, box: box, ground: ground)
        }
        MeasurementRenderer.draw(measurements, on: canvas,
                                 width: box.width, height: box.height,
                                 scale: 1, ground: ground)
        if pointsPerAngstrom > 0 {
            ScaleBarRenderer.draw(on: canvas, width: box.width,
                                  height: box.height, scale: 1,
                                  pointsPerAngstrom: pointsPerAngstrom,
                                  asked: barÅngströms,
                                  ground: ground)
        }
        if let title {
            TitleRenderer.draw(title, on: canvas, width: box.width,
                               height: box.height, scale: 1, ground: ground)
        }
        if !canvas.body.isEmpty { parts.append(canvas.body) }
        parts.append("</svg>")

        try (parts.joined(separator: "\n") + "\n")
            .write(to: URL(fileURLWithPath: path), atomically: true,
                   encoding: .utf8)
    }

    /// The namespace the provenance lives in, in one place, because the
    /// writer and the reader must agree about it.
    static let provenanceNamespace = "https://gawp.app/ns/provenance/1"

    /// PNG bytes in memory, for the data URI.
    ///
    /// The same `CGImage` the PDF embeds, encoded rather than written —
    /// ImageIO to a `CFMutableData` destination, so there is no temporary
    /// file to clean up and no second opinion about byte order.
    static func pngData(_ rgba: [UInt8], _ w: Int, _ h: Int) -> Data? {
        guard let image = cgImage(rgba, w, h) else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data as CFMutableData, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Reads provenance back out of an SVG GAWP wrote.
    ///
    /// **THE ROUND TRIP IS THE ACCEPTANCE CRITERION**, as it is for PNG:
    /// §11 asks that a reviewer can regenerate the figure from the figure,
    /// and a block nobody can parse back into a runnable script has not met
    /// that whatever it contains. `gawp-cli regenerate` reads this.
    public static func readSVGProvenance(_ path: String) throws
        -> [String: String] {
        let text = try String(contentsOf: URL(fileURLWithPath: path),
                              encoding: .utf8)
        let parser = ProvenanceParser()
        return parser.parse(text)
    }

    static func point(_ ndc: SIMD2<Double>, _ box: CGRect) -> CGPoint {
        CGPoint(x: (ndc.x * 0.5 + 0.5) * box.width,
                y: (ndc.y * 0.5 + 0.5) * box.height)
    }

    static func cgImage(_ rgba: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard rgba.count >= w * h * 4 else { return nil }
        let space = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else {
            return nil
        }
        return CGImage(width: w, height: h, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: space,
                       bitmapInfo: CGBitmapInfo(
                           rawValue: CGImageAlphaInfo.premultipliedLast
                               .rawValue),
                       provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The legend as VECTOR text and vector swatches.
    ///
    /// Text is what suffers most from rasterisation in print — a 7 pt label
    /// at 300 dpi is 29 pixels tall, and §8's minimum legible type exists
    /// because that is already marginal. In a PDF it is resolution-
    /// independent.
    ///
    /// **The first version invented its own spacing and put the labels on top
    /// of their own swatches.** The raster legend had measured its text since
    /// the day it was written; I had not looked. It now uses the same layout
    /// and the same painting code, at 72 dpi so the "pixels" are points.
    /// **`ground:` IS NOT DECORATION HERE.** This drew every legend with
    /// `ink: 0.12, dark: false` — black type in a white panel — whatever
    /// the figure's ground was, so a vector figure on a stated dark ground
    /// carried a white legend box while the PNG of the same script carried
    /// a dark one. Found 2026-12-05 by exporting `colour the background in
    /// black` to both formats and LOOKING at them, which is also how the
    /// white page under the same figure was found, one function above.
    static func drawLegend(_ legend: Legend, on canvas: FigureCanvas,
                           box: CGRect, ground: Colour) {
        guard let l = LegendRenderer.layout(
            legend, width: Int(box.width), height: Int(box.height),
            points: 7, dpi: 72) else { return }
        let dark = FigureInk.isDark(ground)
        LegendRenderer.paint(legend, on: canvas, x: l.x, y: l.y,
                             chipWidth: l.chipWidth, chipHeight: l.chipHeight,
                             gap: l.gap, rowHeight: l.rowHeight,
                             swatch: l.swatch, font: l.font,
                             titleFont: l.titleFont,
                             ink: FigureInk.grey(on: ground), dark: dark,
                             // **THE COLUMNS TOO.** Without these the PDF
                             // drew a long key in one column while the PNG
                             // drew it in two, from the same figure.
                             perColumn: l.perColumn,
                             columnWidth: l.columnWidth)
    }

    static func draw(_ text: String, at p: CGPoint, size: Double,
                     in ctx: CGContext) {
        // CoreText, so the glyphs are real outlines in the PDF rather than a
        // bitmap of them. `CGContext.show` with a bitmap font would defeat the
        // entire point of a vector layer.
        let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: font,
                         .foregroundColor: CGColor(gray: 0, alpha: 1)])
        let line = CTLineCreateWithAttributedString(attributed)
        ctx.textPosition = p
        CTLineDraw(line, ctx)
    }
}

// VectorFigure.swift — the hybrid PDF, written once for both callers.
//
// TASK 4b.5. This logic lived inside `gawp-cli`'s `ExecuteScript.swift` and
// nowhere else, which is why the app exported PNG only and why the App Store
// description had to be corrected: it claimed vector PDF for a binary that
// could not write one.
//
// COPYING IT INTO THE APP WOULD HAVE BEEN THE BUG AGAIN. The divergence this
// task exists to close was caused by one of two callers holding a rule the
// other could not reach, and this file's whole purpose is that there is now
// one copy. `SceneGPUState` already carries `ribbonStyle` and `ribbonOptions`
// for the same reason, each added after the exporter took a default that
// disagreed with the screen.
//
// The comments below are the CLI's own, moved rather than rewritten: each
// records a measurement or a defect, and paraphrasing them would lose the
// evidence.
import Foundation
import Metal
import simd
import GAWPStyle
import GAWPGrammar

public enum VectorFigure {

    /// What the figure turned out to be made of.
    ///
    /// Returned rather than printed, because the CLI prints a `layers` line
    /// and the app shows a card: the shared code must not decide which. It is
    /// the honest answer to "is this really vector?", which is the question
    /// the whole hybrid path exists to be able to answer.
    public struct Layers: Sendable, Equatable {
        public let cartoonFacets: Int
        public let surfaceFacets: Int
        public let legendText: Bool
        /// `nil` when there is no raster layer at all.
        public let rasterAtoms: Int?
        public let rasterIncludesSurface: Bool
        /// What became of the title and of the scale bar, in points: drawn,
        /// or the reason not. Nil when the script asked for neither. The
        /// CLI prints these and the app shows them; this function only
        /// knows the page, which is what the answer depends on.
        public let title: TitleRenderer.Layout?
        public let scaleBar: ScaleBarRenderer.Layout?

        public var isPureVector: Bool { rasterAtoms == nil }
    }

    /// Writes STYLE.md §8's hybrid figure: vector where there are paths to
    /// emit, raster only for what has none.
    public static func write(state: SceneGPUState,
                             camera: Camera,
                             renderer: ImpostorRenderer,
                             pixelWidth: Int,
                             pixelHeight: Int,
                             widthMillimetres: Double,
                             ground: Colour,
                             samples: Int,
                             provenance: FigureProvenance?,
                             // **NO DEFAULT, DELIBERATELY.** `RibbonMesh`
                             // took `arrows: Bool = true` and all five call
                             // sites used the default, so a decoration that
                             // could not be typed could also not have worked
                             // — STYLE.md's 2026-11-21 row. A figure's
                             // furniture is exactly that shape of argument,
                             // and it reached the PDF path through nobody.
                             measurements: [MeasurementLines.Placed],
                             /// **THE EXPORT PANEL'S TWO RADIO BUTTONS.**
                             /// Marc, 2026-12-17. No defaults, for the
                             /// reason the comment above `measurements`
                             /// gives in full: a figure's furniture is
                             /// exactly the shape of argument that reaches
                             /// one writer and not the other, and this
                             /// writer is the one it did not reach last
                             /// time.
                             legend: Bool,
                             // **NOT A BOOL SINCE 2026-12-30**: a script
                             // can state the bar's length, and a second
                             // argument beside this one is the shape that
                             // reaches one caller and not the other. The
                             // type changed so the compiler found both.
                             scaleBar: Furniture.ScaleBar,
                             // The title's words, or nil. The caller
                             // resolves `label the figure` to the
                             // structure's name, because the caller is
                             // what knows which structure is the figure's.
                             title: String?,
                             // **WHICH VECTOR CONTAINER, WITH NO DEFAULT.**
                             // Task 4b.6 added SVG beside the PDF, and a
                             // default here would have let one of the two
                             // callers keep writing PDF while the other
                             // honoured the script — which is the exact
                             // divergence task 4b.5 existed to close, and
                             // what the `arrows: Bool = true` note above
                             // records about defaults on figure arguments.
                             container: FigureContainer,
                             to path: String) throws -> Layers {
        let aspect = Float(pixelWidth) / Float(pixelHeight)
        var facets: [VectorExport.Facet] = []
        if let geo = state.ribbonGeometry, !geo.isEmpty {
            // THE SAME TABLE THE GPU SAMPLES, not a reconstruction of it.
            // `PaletteTexture.indices()` is what the shader reads through its
            // 1D texture, index 0 reserved for "the style's default colour" —
            // so the PDF's colours are the raster's colours by construction
            // rather than by coincidence.
            // Including the figure's own scale: an exported PDF of a
            // charge figure would otherwise carry viridis while the screen
            // carried the diverging ramp. BOTH call sites in this file need
            // it — the second reads ONE entry, by `surfacePaletteIndex`,
            // which for a surface coloured by a ramp IS a scale slot.
            let palette = PaletteTexture.indices(scale: state.scale)
            let indices = state.ribbonResidueColours
            facets = VectorExport.facets(
                geo, viewProjection: camera.viewProjection(aspect: aspect),
                view: camera.viewMatrix,
                // THE STYLE THE SCENE ACTUALLY BUILT. Omitting this took the
                // `.cartoon` default, so a trace printed as a cartoon.
                style: state.ribbonStyle,
                // AND THE OPTIONS IT BUILT WITH, for the same reason. The
                // base shape is part of the drawing, not of the renderer.
                options: state.ribbonOptions,
                colourFor: { residue in
                    let r = Int(residue)
                    let slot = r >= 0 && r < indices.count ? indices[r] : 0
                    let c = palette[min(Int(slot), palette.count - 1)]
                    return SIMD3<Double>(Double(c.r), Double(c.g), Double(c.b))
                })
        }

        // TASK 4.2 — MARCHING CUBES, ON EXPORT ONLY.
        //
        // The interactive renderer raymarches the surface and never builds a
        // mesh, because it does not need one. A vector figure does: a
        // raymarched surface has no path to emit. The mesh the scene ALREADY
        // built is used here; meshing a second time risks two surfaces that
        // disagree.
        var surfaceFacets: [VectorExport.Facet] = []
        if let mesh = state.surfaceMesh, !mesh.indices.isEmpty {
            let palette = PaletteTexture.indices(scale: state.scale)
            let c = palette[min(Int(state.surfacePaletteIndex),
                                palette.count - 1)]
            surfaceFacets = VectorExport.facets(
                interleaved: mesh,
                viewProjection: camera.viewProjection(aspect: aspect),
                view: camera.viewMatrix,
                colour: SIMD3<Double>(Double(c.r), Double(c.g), Double(c.b)))
        }

        // THE RASTER LAYER CARRIES ONLY WHAT HAS NO PATH TO EMIT.
        //
        // The first version embedded the FULL rendered frame underneath the
        // vector cartoon — so the cartoon was in the file twice, once as
        // paths and once as pixels of itself. A PDF that claims a vector
        // cartoon while carrying a raster of the same cartoon is the claim
        // R2 forbids, just better hidden than the missing writer was.
        //
        // So the raster layer is re-rendered WITHOUT the ribbon. If nothing
        // else is visible, there is no raster layer at all and the figure is
        // pure vector.
        let visibleAtoms = state.geometry.visibleCount
        // A SURFACE IS NO LONGER A REASON TO RASTERISE. It was, until
        // marching cubes ran at export — which is the whole of task 4.2.
        let needsRaster = visibleAtoms > 0
            || (state.surfaceField != nil && state.surfaceMesh == nil)
        var rasterPixels: [UInt8] = []
        if needsRaster {
            let bare = try renderer.render(
                geometry: state.geometry, bonds: state.bonds, ribbon: nil,
                instances: state.instances, camera: camera,
                width: pixelWidth, height: pixelHeight,
                clear: MTLClearColorMake(Double(ground.r), Double(ground.g),
                                         Double(ground.b), 1),
                samples: samples)
            rasterPixels = bare.colour
        }

        // **THE FIGURE'S OWN FURNITURE, which this path carried none of.**
        //
        // §8 promises that "labels and measurement lines export as true
        // vectors", and the format that promise is about was the one
        // without them: `FigureFurniture` was written into the raster
        // exporter on 2026-11-25 and reached here through nobody, so a PNG
        // of a measured figure stated the distance and the PDF of the same
        // script stated nothing. The scale bar likewise.
        //
        // Drawn from the same placement the raster path uses, in points,
        // because the PDF's user space IS points.
        let heightMillimetres = widthMillimetres
            * Double(pixelHeight) / Double(pixelWidth)
        let halfHeight = Double(camera.distance)
            * tan(Double(camera.fieldOfView) * .pi / 360)
        let pointsPerMillimetre = 72.0 / 25.4
        // **ZERO MEANS NO BAR**, which is the test both serialisers already
        // make — `if pointsPerAngstrom > 0`. So "hide the scale bar" is
        // said in the scale rather than in a second branch inside each
        // writer, and the two containers cannot disagree about it.
        let pointsPerAngstrom = (halfHeight > 0 && scaleBar.shown)
            ? heightMillimetres * pointsPerMillimetre / (2 * halfHeight) : 0

        // ONE FIGURE, TWO SERIALISERS. Everything above — the facets, the
        // raster layer, the furniture's placement — is the same work for
        // both formats, which is why the branch is here at the end and not
        // in the caller.
        switch container {
        case .pdf:
            try VectorExport.writePDF(
                raster: needsRaster ? rasterPixels : nil,
                rasterWidth: needsRaster ? pixelWidth : 0,
                rasterHeight: needsRaster ? pixelHeight : 0,
                facets: surfaceFacets + facets,
                legend: legend ? state.legend : nil,
                widthMillimetres: widthMillimetres,
                heightMillimetres: heightMillimetres,
                measurements: measurements,
                pointsPerAngstrom: pointsPerAngstrom,
                barÅngströms: scaleBar.ångströms,
                title: title,
                ground: ground,
                provenance: provenance, to: path)
        case .svg:
            try VectorExport.writeSVG(
                raster: needsRaster ? rasterPixels : nil,
                rasterWidth: needsRaster ? pixelWidth : 0,
                rasterHeight: needsRaster ? pixelHeight : 0,
                facets: surfaceFacets + facets,
                legend: legend ? state.legend : nil,
                widthMillimetres: widthMillimetres,
                heightMillimetres: heightMillimetres,
                measurements: measurements,
                pointsPerAngstrom: pointsPerAngstrom,
                barÅngströms: scaleBar.ångströms,
                title: title,
                ground: ground,
                provenance: provenance, to: path)
        case .png:
            // **LOUD, PER R2.** A raster container cannot arrive here: the
            // callers route `png` and `tiff` through `RasterExport`, and a
            // caller that got this wrong would otherwise be handed a PDF
            // under a `.png` name, which is the silent wrong answer this
            // whole task is about.
            throw VectorExport.Failure.notVector(container.rawValue)
        }

        let pageWidth = widthMillimetres * pointsPerMillimetre
        let pageHeight = heightMillimetres * pointsPerMillimetre
        return Layers(cartoonFacets: facets.count,
                      surfaceFacets: surfaceFacets.count,
                      legendText: legend && state.legend != nil,
                      rasterAtoms: needsRaster ? visibleAtoms : nil,
                      rasterIncludesSurface: state.surfaceField != nil,
                      title: title.map {
                          TitleRenderer.layout($0, width: pageWidth,
                                               height: pageHeight, scale: 1)
                      },
                      scaleBar: pointsPerAngstrom > 0
                          ? ScaleBarRenderer.layout(
                              width: pageWidth, scale: 1,
                              pointsPerAngstrom: pointsPerAngstrom,
                              asked: scaleBar.ångströms)
                          : nil)
    }
}

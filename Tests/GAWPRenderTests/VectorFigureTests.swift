import Testing
import Metal
import Foundation
import simd
import GAWPGrammar
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **The hybrid PDF builder, which until task 4b.5 lived inside `gawp-cli`.**
///
/// The App Store description claimed vector PDF export for the app. The app
/// could not write one: `VectorExport.writePDF` was reachable from the CLI
/// and from nothing else, so the claim was false for the binary being
/// listed. Copying the CLI's eighty lines into the app would have reproduced
/// the exact divergence that caused it, so the builder moved to `GAWPRender`
/// and both callers reach the one copy.
///
/// These tests exist because that move is only worth anything if the shared
/// copy is checked. The app's own glue around it cannot be tested — `GAWPApp`
/// is an executable target that no test bundle can import — which is the
/// second reason as little as possible lives there.
@Suite("the shared vector figure")
struct VectorFigureTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Builds a scene the way a script does and writes it as a PDF, returning
    /// what the figure turned out to be made of.
    static func figure(_ script: [String], _ name: String = "1ubq.cif",
                       container: FigureContainer = .pdf,
                       // **THE DEFAULTS ARE WHAT THESE TESTS MEASURED
                       // BEFORE.** The export panel can now turn either off
                       // (Marc, 2026-12-17) and `VectorFigure.write` takes
                       // them with no default, deliberately — but a test
                       // written to count facets should keep counting the
                       // same facets, so the two live here instead.
                       legend: Bool = true, scaleBar: Bool = true)
        throws -> (layers: VectorFigure.Layers, bytes: Data)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure(name)
        var scene = SceneState()
        for line in script {
            guard let parsed = try? Canon.parse(line) else {
                Issue.record("could not parse \(line)")
                return nil
            }
            _ = scene.apply(parsed)
        }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device,
            surfaces: .mesh, selfName: nil, peers: nil, notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: false)
        _ = camera.frame(on: Array(0..<s.atomCount), in: s)
        let path = NSTemporaryDirectory()
            + "gawp-vectorfigure-\(UUID().uuidString)."
            + container.rawValue
        defer { try? FileManager.default.removeItem(atPath: path) }
        let layers = try VectorFigure.write(
            state: state, camera: camera, renderer: renderer,
            pixelWidth: 600, pixelHeight: 450,
            widthMillimetres: 89, ground: Palette.white,
            samples: 1, provenance: nil, measurements: [],
            // What the SCRIPT says, when it says anything — which is how
            // both real callers read it since 2026-12-30 — and this
            // helper's own argument when it does not.
            legend: scene.legendShown ?? legend,
            scaleBar: scene.scaleBar ?? Furniture.ScaleBar(shown: scaleBar),
            title: scene.titleWords(structure: s.id),
            container: container, to: path)
        guard let bytes = FileManager.default.contents(atPath: path) else {
            Issue.record("no file at \(path)")
            return nil
        }
        return (layers, bytes)
    }

    /// **THE SAME SCENE, THE OTHER CONTAINER** — task 4b.6.
    ///
    /// `VectorFigure` builds one figure and serialises it twice, so the
    /// claim worth testing is not that an SVG appears but that it is made
    /// of the SAME facets as the PDF. A second path that built its own
    /// geometry would pass a test that only looked at the file.
    @Test("the same scene writes an SVG from the same facets")
    func sameSceneWritesSVG() throws {
        let script = ["load 1ubq", "hide water",
                      "show the protein as cartoon"]
        guard let pdf = try Self.figure(script),
              let svg = try Self.figure(script, container: .svg)
        else { return }
        #expect(svg.bytes.starts(with: Array("<?xml".utf8)),
                "the SVG does not begin as XML: \(svg.bytes.prefix(8))")
        #expect(svg.layers == pdf.layers,
                "the two containers report different layers: \(svg.layers) against \(pdf.layers)")
        let text = String(decoding: svg.bytes, as: UTF8.self)
        let polygons = text.components(separatedBy: "<polygon").count - 1
        #expect(polygons == pdf.layers.cartoonFacets
                    + pdf.layers.surfaceFacets,
                "\(polygons) polygons for \(pdf.layers.cartoonFacets) cartoon and \(pdf.layers.surfaceFacets) surface facets")
    }

    @Test("a cartoon writes a real PDF made of paths")
    func cartoonIsVector() throws {
        guard let f = try Self.figure([
            "load 1ubq", "hide water", "show the protein as cartoon",
        ]) else { return }
        // A PDF, not a PNG under a .pdf name — the exact substitution this
        // whole path exists to refuse.
        #expect(f.bytes.starts(with: Array("%PDF".utf8)),
                "the file does not begin %PDF: \(f.bytes.prefix(8))")
        #expect(f.layers.cartoonFacets > 0,
                "a cartoon produced \(f.layers.cartoonFacets) facets")
    }

    /// THE CLAIM THAT MATTERS. "Vector" is what a journal is being promised,
    /// and a figure showing only a cartoon must carry no raster layer at all,
    /// or the promise is "mostly" and nothing says so.
    @Test("a cartoon-only figure carries no raster layer")
    func cartoonOnlyIsPureVector() throws {
        guard let f = try Self.figure([
            "load 1ubq", "hide water", "show the protein as cartoon",
        ]) else { return }
        #expect(f.layers.isPureVector,
                "raster atoms: \(String(describing: f.layers.rasterAtoms))")
    }

    /// NEGATIVE CONTROL, and the other half of the hybrid rule: spheres have
    /// no path to emit, so a figure containing them MUST rasterise. Without
    /// this the test above passes for a builder that never rasterises
    /// anything, which would be a worse defect than the one being fixed.
    @Test("visible atoms force a raster layer")
    func atomsRasterise() throws {
        guard let f = try Self.figure([
            "load 1ubq", "hide water", "show the protein as spheres",
        ]) else { return }
        #expect(!f.layers.isPureVector,
                "spheres produced a figure claiming to be entirely vector")
        #expect((f.layers.rasterAtoms ?? 0) > 0,
                "raster atoms: \(String(describing: f.layers.rasterAtoms))")
    }

    /// The style the scene built is the style that prints. This is the defect
    /// `SceneGPUState.ribbonStyle` was added for: the exporter took a
    /// `.cartoon` default, so `as trace` rasterised as a thread and printed
    /// as a full ribbon — 3,364 facets either way, measured. Moving the
    /// builder between modules is exactly when that would come back.
    @Test("trace and cartoon do not print the same figure")
    func styleReachesThePDF() throws {
        guard let cartoon = try Self.figure([
            "load \"fixtures/cif/1bna.cif\"", "hide water",
            "show the nucleic acid as cartoon",
        ], "1bna.cif") else { return }
        guard let trace = try Self.figure([
            "load \"fixtures/cif/1bna.cif\"", "hide water",
            "show the nucleic acid as trace",
        ], "1bna.cif") else { return }
        #expect(cartoon.layers.cartoonFacets > trace.layers.cartoonFacets,
                "cartoon \(cartoon.layers.cartoonFacets) facets, trace \(trace.layers.cartoonFacets)")
    }
}

/// **A selection has to be visible in the representation people actually use.**
///
/// Marc, 2026-11-22: "selection not working". It was working. A click picked
/// the atom, wrote `select residue 10 of chain A` through the command layer,
/// set `lastSelection` and lit the halo — in the impostor shader, which draws
/// ATOMS, while the default view after a load is a cartoon. The highlight was
/// lit on geometry nobody was drawing and every stage reported success.
///
/// These tests assert the flag reaches the mesh, because the shading itself
/// is a fragment program no test can read. What is checkable is that selected
/// and unselected builds differ, and that they differ ONLY where they should.
@Suite("the cartoon shows what is selected")
struct RibbonSelectionTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Builds the scene a script describes and reports which residues the
    /// ribbon was told are selected, by reading the vertex buffer back.
    static func built(_ script: [String], _ name: String = "1ubq.cif")
        throws -> (selectedVertices: Int, totalVertices: Int)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure(name)
        var scene = SceneState()
        for line in script {
            guard let parsed = try? Canon.parse(line) else {
                Issue.record("could not parse \(line)")
                return nil
            }
            _ = scene.apply(parsed)
        }
        let state = try SceneRenderer.build(
            scene: scene, structure: s, device: device,
            surfaces: .mesh, selfName: nil, peers: nil, notify: { _ in })
        guard let mesh = state.ribbon, let buf = mesh.vertices else {
            return nil
        }
        // Eight floats per vertex. The eighth USED to be the selection
        // flag alone; since the cartoon became pickable it packs the
        // residue's atom as well — `(atom + 1) * 2 + selected` — because
        // the vertex had no spare channel. Reading it raw counted every
        // vertex as selected, which is how this test caught the change.
        let count = buf.length / (8 * MemoryLayout<Float>.size)
        let p = buf.contents().bindMemory(to: Float.self, capacity: count * 8)
        var selected = 0
        for v in 0..<count
        where p[v * 8 + 7].truncatingRemainder(dividingBy: 2) > 0.5 {
            selected += 1
        }
        return (selected, count)
    }

    @Test("nothing is selected until something is")
    func noSelectionNoFlag() throws {
        guard let b = try Self.built([
            "load 1ubq", "hide water", "show the protein as cartoon",
        ]) else { return }
        #expect(b.totalVertices > 0, "the cartoon built no vertices")
        #expect(b.selectedVertices == 0,
                "\(b.selectedVertices) vertices were flagged with no selection")
    }

    /// THE POSITIVE CONTROL, and the one that matters: a `select` statement
    /// must reach the cartoon's vertices.
    @Test("a select statement flags residues in the cartoon")
    func selectionReachesTheRibbon() throws {
        guard let b = try Self.built([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "select residue 10 of chain A",
        ]) else { return }
        #expect(b.selectedVertices > 0,
                "a select statement flagged no cartoon vertices at all")
        // AND NOT EVERYTHING. A highlight on the whole chain is the failure
        // `GPUGeometry` already warns about for the atom halo: "no halo
        // rather than every halo".
        #expect(b.selectedVertices < b.totalVertices / 4,
                "\(b.selectedVertices) of \(b.totalVertices) vertices were flagged for one residue")
    }

    /// A bigger selection flags more. Without this, the test above passes for
    /// an implementation that flags a fixed arbitrary slab.
    @Test("a larger selection flags more of the cartoon")
    func largerSelectionFlagsMore() throws {
        guard let one = try Self.built([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "select residue 10 of chain A",
        ]), let many = try Self.built([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "select residues from 10 to 30 of chain A",
        ]) else { return }
        #expect(many.selectedVertices > one.selectedVertices,
                "one residue flagged \(one.selectedVertices), twenty-one flagged \(many.selectedVertices)")
    }

    /// A selection that resolves to nothing highlights nothing, rather than
    /// everything.
    @Test("an unresolvable selection flags nothing")
    func unresolvableFlagsNothing() throws {
        guard let b = try Self.built([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "select residue 9999 of chain A",
        ]) else { return }
        #expect(b.selectedVertices == 0,
                "a selection matching no residue flagged \(b.selectedVertices) vertices")
    }
}

/// **`show the map` with no map open was silent in both binaries.**
///
/// `scene.mapShown` with `map == nil` fell straight through the drawing
/// branch and said nothing: the CLI wrote the figure without a word and the
/// app showed no card. The rail's own `map` tool emits exactly this
/// statement, so the most likely way to produce it was a button that then
/// appeared to do nothing at all.
@Suite("asking for density that is not there")
struct MissingMapTests {
    @Test("the scene says so when a map is asked for and none is open")
    func saysSo() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for line in ["load 1ubq", "show the protein as cartoon", "show the map"] {
            guard let p = try? Canon.parse(line) else {
                Issue.record("could not parse \(line)"); continue
            }
            _ = scene.apply(p)
        }
        var said: [String] = []
        _ = try SceneRenderer.build(scene: scene, structure: s, device: device,
                                    surfaces: .mesh, notify: { said.append($0) })
        #expect(said.contains { $0.contains("none is open") },
                "nothing was said about the missing map: \(said)")
        #expect(said.contains { $0.contains("CCP4") },
                "the message does not say what to open: \(said)")
    }

    /// NEGATIVE CONTROL: a scene that does not ask for a map must not be
    /// told one is missing, or the message fires on every figure anyone
    /// makes.
    @Test("a scene that asks for no map is not told one is missing")
    func silentWhenNotAsked() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        let s = try MMCIFReader().read(contentsOf: url)
        var scene = SceneState()
        for line in ["load 1ubq", "show the protein as cartoon"] {
            guard let p = try? Canon.parse(line) else { continue }
            _ = scene.apply(p)
        }
        var said: [String] = []
        _ = try SceneRenderer.build(scene: scene, structure: s, device: device,
                                    surfaces: .mesh, notify: { said.append($0) })
        #expect(!said.contains { $0.contains("none is open") },
                "a figure with no map statement was told a map is missing")
    }

}

/// **THE EXPORT PANEL'S TWO RADIO BUTTONS, in the vector path.**
///
/// A suite of its own rather than three more tests in
/// `VectorFigureTests`: these are about the figure's FURNITURE, which
/// is a different claim from the facets the suite above counts, and the
/// builder they share is `static` precisely so a second suite can use
/// it.
@Suite("what the export panel's furniture buttons do to a vector figure")
struct VectorFurnitureTests {
    // Marc, 2026-12-17: *"radio buttons to show legend, and scale bar (off
    // by default)"*. Both reach `VectorFigure.write` as arguments with no
    // default, for the reason this file's own `measurements` parameter
    // carries in a comment: a figure's furniture is exactly the shape of
    // argument that reaches one writer and not the other, and the vector
    // path is the one it did not reach last time.
    //
    // **TESTED AS A DIFFERENCE IN THE FILE, not as a flag going in.** A
    // test that asserts `layers.legendText == false` would pass on a build
    // that reported the flag and drew the legend anyway, which is this
    // repository's signature defect and the one the flag is fixing.

    @Test("hiding the legend takes its text out of the figure")
    func legendOff() throws {
        let script = ["load 1ubq", "hide water",
                      "show the protein as cartoon",
                      "colour the protein by chain"]
        guard let on = try VectorFigureTests.figure(script, legend: true),
              let off = try VectorFigureTests.figure(script, legend: false)
        else { return }
        #expect(on.layers.legendText,
                "a figure coloured by chain has no legend to hide")
        #expect(!off.layers.legendText)
        // The facets are the molecule and must be untouched: hiding the
        // legend is not a different figure.
        #expect(on.layers.cartoonFacets == off.layers.cartoonFacets,
                "hiding the legend changed the molecule")
        let shrank = "the PDF did not get smaller: "
            + "\(on.bytes.count) bytes with the legend, "
            + "\(off.bytes.count) without"
        #expect(off.bytes.count < on.bytes.count, "\(shrank)")
    }

    @Test("hiding the scale bar takes it out of the figure")
    func scaleBarOff() throws {
        let script = ["load 1ubq", "hide water",
                      "show the protein as cartoon"]
        guard let on = try VectorFigureTests.figure(script, scaleBar: true),
              let off = try VectorFigureTests.figure(script, scaleBar: false)
        else { return }
        #expect(on.layers.cartoonFacets == off.layers.cartoonFacets,
                "hiding the scale bar changed the molecule")
        let shrank = "the PDF did not get smaller: "
            + "\(on.bytes.count) bytes with the bar, "
            + "\(off.bytes.count) without"
        #expect(off.bytes.count < on.bytes.count, "\(shrank)")
    }

    /// **AND THE SVG AGREES WITH THE PDF**, which is what putting the gate
    /// in `pointsPerAngstrom` rather than in each serialiser buys: the two
    /// containers cannot disagree about whether the bar is there.
    @Test("the SVG honours the same two buttons")
    func svgHonoursTheButtons() throws {
        let script = ["load 1ubq", "hide water",
                      "show the protein as cartoon",
                      "colour the protein by chain"]
        guard let both = try VectorFigureTests.figure(script, container: .svg,
                                         legend: true, scaleBar: true),
              let neither = try VectorFigureTests.figure(script, container: .svg,
                                            legend: false, scaleBar: false)
        else { return }
        #expect(both.layers.legendText)
        #expect(!neither.layers.legendText)
        #expect(neither.bytes.count < both.bytes.count,
                "the SVG is the same size with the furniture and without")
    }
}

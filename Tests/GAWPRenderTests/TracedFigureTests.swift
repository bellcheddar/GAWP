import Testing
import Metal
import Foundation
import GAWPGrammar
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **`with shadows` was accepted and dropped by the app, silently.**
///
/// It routes to tier C, which path-traces, and the app had no tier C at all.
/// `reportUnrunVerbs` covers VERBS and `show … with shadows` is a `show`, so
/// nothing noticed the modifier it could not honour: the figure came out
/// without shadows and said nothing. v1.1 item 4, delivered and accepted on
/// the strength of the CLI.
@Suite("tier C traces, or refuses with a reason")
struct TracedFigureTests {

    static func scene(_ lines: [String]) -> SceneState {
        var s = SceneState()
        for l in lines {
            guard let p = try? Canon.parse(l) else {
                Issue.record("could not parse \(l)"); continue
            }
            _ = s.apply(p)
        }
        return s
    }

    static func structure() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func attempt(_ lines: [String],
                        surfaces: SceneRenderer.SurfaceMode = .mesh)
        throws -> Result<(atoms: Int, triangles: Int),
                         TracedFigure.Refusal>? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure()
        let sc = scene(lines)
        let state = try SceneRenderer.build(scene: sc, structure: s,
                                            device: device, surfaces: surfaces,
                                            notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: true)
        _ = camera.frame(on: Array(0..<s.atomCount), in: s)
        do {
            let out = try TracedFigure.render(
                scene: sc, state: state, renderer: renderer, camera: camera,
                width: 160, height: 120, samples: 4, bounces: 1,
                denoise: false)
            return .success((out.atoms, out.triangles))
        } catch let r as TracedFigure.Refusal {
            return .failure(r)
        }
    }

    /// Returns the traced FRAME, which `attempt` throws away.
    static func tracedFrame(_ lines: [String])
        throws -> ImpostorRenderer.Frame? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure()
        let sc = scene(lines)
        let state = try SceneRenderer.build(scene: sc, structure: s,
                                            device: device, surfaces: .mesh,
                                            notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: true)
        _ = camera.frame(on: Array(0..<s.atomCount), in: s)
        return try? TracedFigure.render(
            scene: sc, state: state, renderer: renderer, camera: camera,
            width: 160, height: 120, samples: 4, bounces: 1,
            denoise: false).frame
    }

    /// **A TRACED FRAME MUST SAY WHAT IS AT EACH PIXEL, not only its colour.**
    ///
    /// `renderTraced` returns `ids: [], depth: []` — a path tracer
    /// accumulates radiance and rasterises nothing. Everything downstream
    /// that asks what is at a pixel then reads an empty buffer, and §3's four
    /// stylisation passes each guard on the depth count and return 0 having
    /// touched nothing, while printing their own success. `with a wash`,
    /// `with hatching`, `with halftone`, `with flat colour` and `with
    /// outlines`: five passes, silently dead, reported as applied.
    ///
    /// Harmless while tracing was opt-in; the default from the day the loader
    /// began writing `with shadows` into every script, and shipped in 1.47.
    ///
    /// The gate could not catch it: its four checks matched `[0-9]*`, which
    /// "0 pixels softened" satisfies. Both ends are fixed, and this is the
    /// end that names the cause rather than the symptom.
    @Test("a traced frame carries a depth buffer and ids, not empty ones")
    func tracedFrameHasGuides() throws {
        guard let frame = try Self.tracedFrame([
            "load 1ubq", "show the protein as spheres with shadows"])
        else { return }
        let pixels = frame.width * frame.height
        #expect(frame.depth.count == pixels,
                "traced depth buffer is \(frame.depth.count), wanted \(pixels)")
        #expect(frame.ids.count == pixels,
                "traced id buffer is \(frame.ids.count), wanted \(pixels)")
        // AND IT DESCRIBES THIS FIGURE. A buffer of the right length that is
        // uniformly 1 is the same silence with a count in front of it: every
        // pass reads "nothing was drawn" and does nothing, as before.
        let onSubject = frame.depth.filter { $0 < 1 }.count
        #expect(onSubject > 0,
                "every traced pixel reads as empty space, so no §3 pass can act")
        #expect(onSubject < pixels,
                "every traced pixel reads as subject, so the depth is not real")
    }

    @Test("shadows are detected only when asked for")
    func wantedDetects() {
        #expect(TracedFigure.wanted(Self.scene([
            "load 1ubq", "show the protein as spheres with shadows"])),
                "a script asking for shadows was not detected")
        #expect(!TracedFigure.wanted(Self.scene([
            "load 1ubq", "show the protein as spheres"])),
                "a script with no shadows was detected as wanting them")
    }

    /// **A CARTOON IS TRACED NOW — this test used to assert the opposite.**
    ///
    /// It read "A CARTOON IS REFUSED, NOT TRACED", and it was right: tier C
    /// built its acceleration structure from bounding boxes alone, so
    /// tracing a cartoon could only have handed back the atoms underneath
    /// the ribbon — a space-filling model under the name of a ribbon, which
    /// is the substitution R2 forbids.
    ///
    /// The refusal was never the goal. It was the honest answer to a tracer
    /// that could not draw ribbons, and it made `with shadows` inapplicable
    /// to the DEFAULT STYLE. The structure now carries the ribbon's own
    /// triangles, so the traced cartoon is the cartoon on screen and the
    /// refusal is gone with the reason for it.
    @Test("a cartoon is traced, not refused")
    func cartoonTraced() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as cartoon with shadows"]) else { return }
        switch r {
        case .success(let out):
            #expect(out.triangles > 0,
                    "a cartoon traced with no ribbon triangles: \(out.triangles)")
        case .failure(let refusal):
            // A device without ray tracing refuses, which is correct.
            #expect(refusal == .deviceCannotTrace, "refusal: \(refusal)")
        }
    }

    /// **A MESHED SURFACE IS TRACED AS ITS OWN TRIANGLES.**
    ///
    /// This suite used to assert the opposite: "a surface is refused by
    /// name", on the premise that tier C had no triangles for one. Since
    /// 1a29705 the app's surface is a mesh in the ribbon buffer, which is
    /// the buffer the tracer takes, so the refusal rastered every surface
    /// figure for a reason that was no longer true. Marc, 2026-12-01: the
    /// surface is not ray traced.
    ///
    /// ZERO ATOMS is the half that matters. The defect the refusal existed
    /// to prevent was tracing the atoms UNDER the surface, and a surface
    /// over the whole protein hides every one of them — so any atom in the
    /// traced count is that substitution coming back.
    @Test("a meshed surface is traced as triangles, with no atoms under it")
    func surfaceTraced() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as surface with shadows"]) else { return }
        switch r {
        case .success(let out):
            #expect(out.triangles > 1000,
                    "the traced surface has \(out.triangles) triangles, which is not a surface")
            #expect(out.atoms == 0,
                    "\(out.atoms) atoms were traced under a surface that covers the whole protein")
        case .failure(let refusal):
            #expect(refusal == .deviceCannotTrace,
                    "a meshed surface was refused: \(refusal)")
        }
    }

    /// **AND ONE WITH NO MESH IS STILL REFUSED, BY NAME.** The raymarched
    /// path puts no triangles in the ribbon buffer, so tracing it would
    /// trace the atoms underneath — the substitution, exactly.
    @Test("a raymarched surface is refused by name")
    func raymarchedSurfaceRefused() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as surface with shadows"],
            surfaces: .raymarch) else { return }
        guard case .failure(let refusal) = r else {
            Issue.record("a raymarched surface was traced rather than refused")
            return
        }
        guard case .untraceableStyles(let names) = refusal else {
            #expect(refusal == .deviceCannotTrace, "refusal: \(refusal)")
            return
        }
        #expect(names.contains("surface"), "named: \(names)")
        #expect(refusal.description.contains("space-filling"),
                "the refusal does not say what would have gone wrong")
    }

    /// A transparent surface is refused too: tier C's triangles are opaque.
    @Test("a transparent surface is refused rather than traced solid")
    func transparentSurfaceRefused() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as surface, 50% transparent with shadows"])
        else { return }
        guard case .failure(let refusal) = r else {
            Issue.record("a 50% transparent surface was traced as a solid one")
            return
        }
        if case .untraceableStyles(let names) = refusal {
            #expect(names.contains("surface"), "named: \(names)")
        } else {
            #expect(refusal == .deviceCannotTrace, "refusal: \(refusal)")
        }
    }

    /// Spheres are what tier C draws, so they trace.
    @Test("a spheres figure traces its visible atoms")
    func spheresTrace() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as spheres with shadows"]) else { return }
        switch r {
        case .success(let out):
            // THE SCRIPT'S ATOMS, not the file's. `hide water` means the
            // waters are not traced: the first version built the tracer from
            // every atom in the file and traced a space-filling model WITH
            // the waters in it.
            #expect(out.atoms == 602,
                    "traced \(out.atoms) atoms; 1UBQ has 602 non-water")
        case .failure(let refusal):
            #expect(refusal == .deviceCannotTrace,
                    "spheres were refused for the wrong reason: \(refusal)")
        }
    }

    /// Hiding everything leaves nothing to trace, and that is its own answer.
    @Test("a figure with nothing visible says so")
    func nothingVisible() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide everything",
            "show the protein as spheres with shadows"]) else { return }
        if case .failure(let refusal) = r {
            #expect(refusal == .nothingVisible || refusal == .deviceCannotTrace,
                    "refusal: \(refusal)")
        }
    }

    /// **WHAT ONLY THE RASTERISER DRAWS IS REFUSED, NOT LEFT OUT.** Each of
    /// these traced before 2026-12-01 as the figure without the thing: solid
    /// where the script says half transparent, matte where it says glossy.
    @Test("a figure tier C would draw wrongly is refused with the reason",
          arguments: [
            (["load 1ubq", "hide water",
              "show the protein as spheres, 50% transparent with shadows"],
             "transparent"),
            (["load 1ubq", "hide water",
              "show the protein as cartoon in glossy deep blue with shadows"],
             "glossy"),
          ])
    func obstaclesRefused(_ c: ([String], String)) throws {
        guard let r = try Self.attempt(c.0) else { return }
        guard case .failure(let refusal) = r else {
            Issue.record("\(c.0.last ?? "") was traced, without the \(c.1) it asks for")
            return
        }
        if refusal == .deviceCannotTrace { return }
        #expect(refusal.description.contains(c.1),
                "the refusal does not name what is in the way: \(refusal.description)")
    }

    /// And the control: the same figures without the obstacle trace.
    @Test("a plain figure has nothing in the way")
    func noObstacles() throws {
        let sc = Self.scene(["load 1ubq", "hide water",
                             "show the protein as cartoon with shadows",
                             "show residue 48 of chain A as sticks"])
        #expect(TracedFigure.obstacles(sc, state: nil).isEmpty,
                "a cartoon with sticks is refused: \(TracedFigure.obstacles(sc, state: nil))")
    }

    /// **A DEFAULT'S `with shadows` YIELDS TO WHAT THE AUTHOR WROTE AFTER
    /// IT.** The loader opens every structure `as cartoon with shadows`.
    /// The first refusal `obstacles` ever issued was for `use the Ink
    /// style`, whose toon cartoon came after that default: the CLI exited 1
    /// on a figure nobody had asked to trace. Order decides, as it does for
    /// every other pair of statements.
    @Test("an obstacle stated after `with shadows` rasters; one stated with it or before it is refused",
          arguments: [
            (["show the protein as cartoon with shadows",
              "show the protein as cartoon in toon deep blue with outlines"],
             "raster"),
            (["show the protein as cartoon with shadows",
              "show the protein as spheres, 50% transparent"],
             "raster"),
            (["show the protein as cartoon in toon deep blue with shadows"],
             "refuse"),
            (["show the protein as cartoon in toon deep blue",
              "show residue 48 of chain A as sticks with shadows"],
             "refuse"),
            (["show the protein as cartoon with shadows",
              "show residue 48 of chain A as sticks"],
             "trace"),
          ])
    func orderDecides(_ c: ([String], String)) {
        let sc = Self.scene(c.0)
        let got: String
        switch TracedFigure.verdict(sc, state: nil) {
        case .trace: got = "trace"
        case .raster: got = "raster"
        case .refuse: got = "refuse"
        }
        #expect(got == c.1,
                "\(c.0) is \(got) and should be \(c.1)")
    }
}

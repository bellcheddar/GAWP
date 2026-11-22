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

    static func attempt(_ lines: [String])
        throws -> Result<(atoms: Int, triangles: Int),
                         TracedFigure.Refusal>? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let s = try structure()
        let sc = scene(lines)
        let state = try SceneRenderer.build(scene: sc, structure: s,
                                            device: device, surfaces: .mesh,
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

    /// **A SURFACE IS STILL REFUSED, BY NAME.** Tier C has no triangles for
    /// one, and tracing the atoms underneath it would be exactly the
    /// substitution the cartoon refusal above existed to prevent.
    @Test("a surface is refused by name")
    func surfaceRefused() throws {
        guard let r = try Self.attempt([
            "load 1ubq", "hide water",
            "show the protein as surface with shadows"]) else { return }
        guard case .failure(let refusal) = r else {
            Issue.record("a surface was traced rather than refused")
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
}

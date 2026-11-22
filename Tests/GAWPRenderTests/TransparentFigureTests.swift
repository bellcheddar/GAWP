import Testing
import Metal
import Foundation
import GAWPGrammar
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **`60% transparent` is the first example in the App Store description.**
///
/// It parsed, round-tripped, wrote a card, and produced a byte-identical
/// figure — in the app. `gawp-cli` has composed it since task 4.12, in a loop
/// no other caller could reach.
///
/// Two layers, blended, rather than alpha in the shaders: a transparent
/// CARTOON cannot be separated from what is behind it by atom id, because
/// ribbons write no ids at all.
@Suite("a transparent selection is composed, and says what happened")
struct TransparentFigureTests {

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

    static func compose(_ lines: [String])
        throws -> (layers: [TransparentFigure.Layer], device: Bool) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            return ([], false)
        }
        let s = try structure()
        let sc = scene(lines)
        let state = try SceneRenderer.build(scene: sc, structure: s,
                                            device: device, surfaces: .mesh,
                                            notify: { _ in })
        let renderer = try ImpostorRenderer(device: device)
        var camera = Camera(isOrthographic: true)
        _ = camera.frame(on: Array(0..<s.atomCount), in: s)
        let frame = try renderer.render(
            geometry: state.geometry, bonds: state.bonds,
            ribbon: state.ribbon, instances: state.instances,
            camera: camera, width: 300, height: 220,
            clear: MTLClearColorMake(1, 1, 1, 1), samples: 1)
        let out = TransparentFigure.compose(
            frame, scene: sc, structure: s, device: device,
            renderer: renderer, camera: camera, width: 300, height: 220,
            clear: MTLClearColorMake(1, 1, 1, 1))
        return (out.layers, true)
    }

    /// NO TRANSPARENCY, NO WORK. A caller uses this unconditionally, so the
    /// opaque path must cost a dictionary lookup and nothing else.
    @Test("an opaque scene composes nothing")
    func opaqueIsUntouched() throws {
        let r = try Self.compose(["load 1ubq", "hide water",
                                  "show the protein as cartoon"])
        guard r.device else { return }
        #expect(r.layers.isEmpty, "an opaque scene produced \(r.layers.count) layers")
    }

    /// THE CASE THAT NEEDS TWO LAYERS: a transparent cartoon, which no atom
    /// id can separate from what is behind it.
    @Test("a transparent cartoon blends real pixels")
    func cartoonBlends() throws {
        let r = try Self.compose([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "show residues 10 to 30 of chain A as cartoon, 50% transparent",
        ])
        guard r.device else { return }
        let layer = try #require(r.layers.first)
        #expect(layer.blendedPixels > 0,
                "a transparent cartoon blended \(layer.blendedPixels) pixels")
        #expect(layer.fraction == 0.5, "fraction: \(layer.fraction)")
        #expect(!layer.needsOIT, "one selection claimed to need OIT")
    }

    /// **TWO DIFFERENT FAILURES, TWO DIFFERENT ANSWERS.**
    ///
    /// The first version of this had one `else` for "the phrase selects
    /// nothing" and "the layers could not be rendered", and reported both as
    /// the former. A CLI run then said `the protein` selected nothing while
    /// resolving it to 602 atoms. Blaming the user's phrase for a renderer
    /// failure is the plausible wrong answer R2 forbids, written into the
    /// error path of a feature being fixed for being silent.
    @Test("a phrase that selects nothing says exactly that")
    func selectsNothingIsItsOwnAnswer() throws {
        let r = try Self.compose([
            "load 1ubq", "show the protein as cartoon",
            "show the zinc as spheres, 50% transparent",
        ])
        guard r.device else { return }
        let layer = try #require(r.layers.first)
        #expect(layer.outcome == .selectsNothing,
                "1UBQ has no zinc; outcome was \(layer.outcome)")
        #expect(layer.blendedPixels == 0, "it blended something")
    }

    /// AND THE CASE THIS COMPOSITION CANNOT DO is flagged rather than
    /// silently approximated.
    @Test("two transparent selections are flagged as needing OIT")
    func twoLayersNeedOIT() throws {
        let r = try Self.compose([
            "load 1ubq", "hide water", "show the protein as cartoon",
            "show residues 10 to 20 of chain A as cartoon, 50% transparent",
            "show residues 40 to 50 of chain A as cartoon, 30% transparent",
        ])
        guard r.device else { return }
        #expect(r.layers.count == 2, "composed \(r.layers.count) layers")
        let allFlagged = r.layers.allSatisfy { $0.needsOIT }
        #expect(allFlagged,
                "two overlapping transparent selections were not flagged")
    }
}

// TransparentFigure.swift — a transparent selection, composed for both binaries.
//
// `show the protein as cartoon in light grey, 60% transparent` is the FIRST
// EXAMPLE IN THE APP STORE DESCRIPTION. It parsed, round-tripped, wrote a
// card, and the figure was byte-identical with and without it — in the app.
// `gawp-cli` has composed it since task 4.12, inline, in a loop no other
// caller could reach.
//
// TWO LAYERS, BLENDED — not alpha in the shaders. The scene is already built
// per member and composited, so a transparent selection is one more layer:
// the rest of the figure without it, then it over the top at its own opacity.
// No shader changes, and the opaque path that 34 acceptance checks depend on
// is untouched.
//
// It has to be two real layers rather than a mask over the finished frame,
// because ribbons write no atom IDs — a transparent CARTOON cannot be told
// from what is behind it by ID.
//
// Correct for ONE transparent selection over opaque geometry, which is what
// `STYLE.md` §12.1 asks for. Two overlapping transparent selections need true
// order-independent blending, which `TransparencyPass` implements and this
// does not. That is SAID in the result rather than left for someone whose
// figure has two.
import Foundation
import Metal
import GAWPData
import GAWPGrammar
import GAWPStyle

public enum TransparentFigure {

    /// What was composed, for the caller to report.
    public struct Layer: Sendable, Equatable {
        /// **Why a layer produced nothing**, which is not one answer.
        ///
        /// The first version of this had ONE `else` for two very different
        /// failures and reported both as "selects nothing". A CLI run then
        /// said `the protein` selected nothing while resolving it to 602
        /// atoms: the scene build had failed, and the message blamed the
        /// user's phrase. That is the plausible wrong answer R2 forbids,
        /// written into the error path of a feature being fixed for being
        /// silent.
        public enum Outcome: Sendable, Equatable {
            case blended(pixels: Int)
            case selectsNothing
            case couldNotRender
        }
        public let selection: String
        public let fraction: Float
        public let outcome: Outcome
        /// True when more than one transparent selection was asked for, which
        /// this composition cannot do correctly.
        public let needsOIT: Bool

        public var blendedPixels: Int {
            if case .blended(let p) = outcome { return p }
            return 0
        }
    }

    /// Composes every transparent selection over `frame`, in script order.
    ///
    /// Returns the frame unchanged, and no layers, when the scene asks for no
    /// transparency — so a caller can use this unconditionally and the opaque
    /// path costs one dictionary lookup.
    ///
    /// A selection that resolves to nothing produces a `Layer` with zero
    /// blended pixels rather than silence: `60% transparent` on a phrase that
    /// selects nothing is a line the user believes they have applied.
    public static func compose(
        _ frame: ImpostorRenderer.Frame,
        scene: SceneState,
        structure: Structure,
        device: MTLDevice,
        renderer: ImpostorRenderer,
        camera: Camera,
        width: Int,
        height: Int,
        clear: MTLClearColor,
        samples: Int = 1,
        material: Material = .matte,
        lighting: Lighting = .threePoint,
        /// **Passed through, not defaulted.**
        ///
        /// The first version dropped these and took `SceneRenderer.build`'s
        /// own defaults, so an export composing a transparent SURFACE built
        /// its layers by raymarching while the figure around them was meshed.
        /// The build failed and the layer was reported as selecting nothing.
        surfaces: SceneRenderer.SurfaceMode = .mesh,
        selfName: String? = nil,
        peers: StructureSet? = nil
    ) -> (frame: ImpostorRenderer.Frame, layers: [Layer]) {
        let asked = scene.inOrder(scene.transparency, .transparency).filter { $0.value > 0 }
        guard !asked.isEmpty else { return (frame, []) }
        var out = frame
        var layers: [Layer] = []
        for (key, fraction) in asked {
            // THE TWO FAILURES ARE SEPARATED, and reported apart.
            guard let object = try? Canon.parse("show \(key)").object,
                  let sel = try? SelectionEngine(structure: structure)
                      .resolve(object), sel.count > 0 else {
                layers.append(Layer(selection: key, fraction: fraction,
                                    outcome: .selectsNothing,
                                    needsOIT: asked.count > 1))
                continue
            }
            guard let behind = try? SceneRenderer.build(
                    scene: scene, structure: structure, device: device,
                    surfaces: surfaces, selfName: selfName, peers: peers,
                    excluding: sel, notify: { _ in }),
                  let front = try? SceneRenderer.build(
                    scene: scene, structure: structure, device: device,
                    surfaces: surfaces, selfName: selfName, peers: peers,
                    restrictTo: sel, notify: { _ in }),
                  let base = try? renderer.render(
                    geometry: behind.geometry, bonds: behind.bonds,
                    ribbon: behind.ribbon, instances: behind.instances,
                    camera: camera, width: width, height: height,
                    clear: clear, samples: samples,
                    material: material, lighting: lighting),
                  let over = try? renderer.render(
                    geometry: front.geometry, bonds: front.bonds,
                    ribbon: front.ribbon, instances: front.instances,
                    camera: camera, width: width, height: height,
                    clear: clear, samples: samples,
                    material: material, lighting: lighting)
            else {
                layers.append(Layer(selection: key, fraction: fraction,
                                    outcome: .couldNotRender,
                                    needsOIT: asked.count > 1))
                continue
            }
            let blend = ImpostorRenderer.Frame.blended(base, with: over,
                                                       alpha: 1 - fraction)
            out = blend.frame
            layers.append(Layer(selection: key, fraction: fraction,
                                outcome: .blended(pixels: blend.pixels),
                                needsOIT: asked.count > 1))
        }
        return (out, layers)
    }
}

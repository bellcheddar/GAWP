// TracedFigure.swift — `with shadows`, for both binaries.
//
// `with shadows` routes to tier C, which path-traces. `gawp-cli` has done it
// since v1.1 item 4; the app accepted the decoration and drew the figure
// without shadows, SILENTLY — `reportUnrunVerbs` covers verbs and `show … with
// shadows` is a `show`, so nothing noticed the modifier it could not honour.
//
// The rules below are the CLI's and are moved rather than rewritten. Each was
// paid for:
//
// - **The traced figure must match the script.** The first version built the
//   tracer from every atom in the file, so `hide water` and `show the protein
//   as cartoon` traced a space-filling model WITH the waters in it. It looked
//   like a fine figure and was not the one the script described.
//
// - **Visibility is BIT-PACKED.** Reading it as bytes compiled, ran, and
//   traced 76 atoms of 602 — the first 76, not the visible ones. The count
//   happened to equal ubiquitin's residue count, which is the kind of
//   coincidence that sends you hunting a selection bug that is not there.
//
// - **A cartoon is REFUSED, not traced.** Tier C draws spheres. Tracing the
//   atoms under a ribbon hands back a space-filling model under the name of a
//   ribbon, which is the substitution R2 forbids. A warning above a wrong
//   figure is still a wrong figure, and it is the one a reader keeps.
import Foundation
import Metal
import GAWPData
import GAWPStyle

public enum TracedFigure {

    public enum Refusal: Error, Sendable, Equatable, CustomStringConvertible {
        case deviceCannotTrace
        /// Styles tier C cannot draw, named.
        case untraceableStyles([String])
        case nothingVisible

        public var description: String {
            switch self {
            case .deviceCannotTrace:
                "this device cannot ray trace, so `with shadows` cannot be drawn"
            case .untraceableStyles(let names):
                "\(names.sorted().joined(separator: ", ")) cannot be traced — "
                + "tier C draws spheres, and tracing the atoms under a ribbon "
                + "would hand back a space-filling model under the name of "
                + "one. Export without shadows for those."
            case .nothingVisible:
                "nothing visible to trace — the script hides everything, or "
                + "asks only for a representation tier C cannot draw"
            }
        }
    }

    /// True when the script asks for shadows anywhere.
    public static func wanted(_ scene: SceneState) -> Bool {
        scene.decorations.values.contains { $0.contains("shadows") }
    }

    /// Path-traces the scene, or refuses with a reason.
    ///
    /// `camera` keeps its ORIENTATION and loses its projection: tier C is a
    /// perspective tracer, and building a fresh camera here gave a traced
    /// figure framed on a bounding sphere and pointed down whichever axis the
    /// coordinates were deposited in, while the raster figure from the SAME
    /// script was oriented and framed on its screen extents. Two images of
    /// one script that did not agree about where the camera was.
    public static func render(scene: SceneState,
                              state: SceneGPUState,
                              renderer: ImpostorRenderer,
                              camera: Camera,
                              width: Int, height: Int,
                              samples: Int = 64,
                              bounces: Int = 3,
                              denoise: Bool = true)
        throws -> (frame: ImpostorRenderer.Frame, atoms: Int) {
        guard let tracer = try? RayTracedTierC(device: renderer.device) else {
            // Reported, never worked around. Falling back to the raster path
            // would hand back a different image under the same request.
            throw Refusal.deviceCannotTrace
        }
        let untraceable = scene.styles.filter {
            guard let st = Style(rawValue: $0.value) else { return false }
            return st.group == .polymer || st.group == .surface
        }
        guard untraceable.isEmpty else {
            throw Refusal.untraceableStyles(Array(Set(untraceable.values)))
        }
        var spheres: [SIMD4<Float>] = []
        var indices: [UInt8] = []
        let n = state.geometry.atomCount
        let pr = state.geometry.positionRadius.contents()
            .bindMemory(to: Float.self, capacity: n * 4)
        let col = state.geometry.colourIndex.contents()
            .bindMemory(to: UInt8.self, capacity: n)
        for i in 0..<n where state.geometry.isVisible(i) {
            spheres.append(SIMD4(pr[i * 4], pr[i * 4 + 1], pr[i * 4 + 2],
                                 pr[i * 4 + 3]))
            indices.append(col[i])
        }
        guard !spheres.isEmpty else { throw Refusal.nothingVisible }

        // Palette index 0 is the renderer's default grey; 1...n are
        // `Palette.all`, so index i is `Palette.all[i - 1]`.
        var rgb: [SIMD4<Float>] = [SIMD4(0.70, 0.71, 0.74, 1)]
        for entry in Palette.all.prefix(255) {
            let c = entry.colour
            rgb.append(SIMD4(c.r, c.g, c.b, 1))
        }
        try tracer.build(positionRadius: spheres, colourIndices: indices,
                         palette: rgb)
        var traceCam = camera
        traceCam.isOrthographic = false
        traceCam.frame(points: state.visiblePoints, aspect: 4.0 / 3.0)
        let traced = try renderer.renderTraced(
            tracer, camera: traceCam, width: width, height: height,
            samples: samples, bounces: bounces, denoise: denoise)
        return (traced, spheres.count)
    }
}

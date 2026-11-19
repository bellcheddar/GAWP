// OutlinePass.swift — `with outlines`, §3's cel-shaded edges.
//
// `STYLE.md` §3: *"cel-shaded edges; enormously popular for figures,
// currently needs `ray_trace_mode` plus guesswork"*. §10 lists it in **v1**.
// The decoration parsed, round-tripped, and did nothing.
//
// A POST-PASS OVER THE DEPTH BUFFER, not a shader change. The frame already
// carries depth, so an edge is a depth discontinuity — which needs no change
// to the impostor or ribbon pipelines, and works identically for both. A
// ribbon writes no atom IDs, so an ID-based edge detector would outline
// spheres and miss cartoons entirely.
import Foundation

public enum OutlinePass {

    /// Draws edges where depth steps sharply.
    ///
    /// `threshold` is a RELATIVE depth step: edges scale with the scene's
    /// depth range rather than being tuned to one molecule's size. An
    /// absolute threshold outlines everything on a small structure and
    /// nothing on a capsid.
    public static func apply(to colour: inout [UInt8], depth: [Float],
                             width: Int, height: Int,
                             threshold: Float = 0.0015,
                             ink: UInt8 = 40) -> Int {
        guard colour.count >= width * height * 4,
              depth.count >= width * height else { return 0 }
        var drawn = 0
        // The source depth is read from a copy, so an edge drawn at one pixel
        // cannot seed an edge at the next — otherwise outlines thicken along
        // whichever direction the loop happens to run.
        let d = depth
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                // Nothing drawn here: the far plane has no silhouette of its
                // own, and outlining the background would frame the image.
                guard d[i] < 1 else { continue }
                let right = d[i + 1], below = d[i + width]
                let step = max(abs(d[i] - right), abs(d[i] - below))
                guard step > threshold else { continue }
                let o = i * 4
                for k in 0..<3 { colour[o + k] = ink }
                drawn += 1
            }
        }
        return drawn
    }
}

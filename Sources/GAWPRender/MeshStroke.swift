import Foundation
import simd

/// **A LINE OF A STATED WEIGHT, FROM LINES THAT HAVE NONE.** 2027-01-01.
///
/// The map is drawn with Metal's line primitive, which is one pixel
/// wide and cannot be told otherwise. `show atoms with mesh width 0.5`
/// names a weight in points on the page, so:
///
///   * **heavier than a pixel** is the same lines drawn again, each
///     time moved by part of a pixel, on rings a pixel apart out to
///     half the extra width. Eight directions a ring, because a line
///     can run any way and it is the offsets ACROSS it that widen it.
///   * **lighter than a pixel** is the lines drawn once at that
///     fraction of their colour: what a line thinner than a pixel is,
///     once a pixel has sampled it.
///
/// The rule is here, away from the renderer, so a test can hold it to
/// its arithmetic without a GPU.
public enum MeshStroke {

    /// What the shader is handed: `MeshStroke` in `RibbonMesh`'s source.
    struct Uniform {
        var offset: SIMD2<Float>
        var alpha: Float
        var pad: Float
    }

    public struct Pass: Equatable, Sendable {
        /// In pixels, from where the line is.
        public let offset: SIMD2<Float>
        public let alpha: Float
    }

    /// The lightest a line is drawn: below this it is not in the figure.
    public static let leastPixels: Float = 0.05
    /// The heaviest: past this it is 129 draws of the map, for a line
    /// nobody would call a mesh.
    public static let mostPixels: Float = 16

    /// One pixel is one pass at full weight: the figure as it always was.
    public static func passes(widthPixels asked: Float) -> [Pass] {
        let w = min(mostPixels, max(leastPixels, asked))
        // A tenth of a pixel over is a pixel: eight more draws of the
        // map would move nothing anyone could see.
        guard w > 1.1 else { return [Pass(offset: .zero, alpha: min(w, 1))] }
        let reach = (w - 1) / 2
        var radii: [Float] = []
        var r: Float = 1
        while r < reach {
            radii.append(r)
            r += 1
        }
        radii.append(reach)
        var out = [Pass(offset: .zero, alpha: 1)]
        for radius in radii {
            for k in 0..<8 {
                let a = Float(k) * .pi / 4
                out.append(Pass(offset: SIMD2(radius * cos(a),
                                              radius * sin(a)), alpha: 1))
            }
        }
        return out
    }

    /// A weight in points, as pixels of a frame drawn at `dpi`.
    public static func pixels(points: Float, dpi: Float) -> Float {
        points * dpi / 72
    }
}

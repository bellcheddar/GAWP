// Writing a raster figure to disk — the half of task 4.16 that was planned but
// never implemented.
//
// `Exporter.plan` decided the pixel width, the dpi, the hybrid layer split and
// whether the type would be legible. It did everything except produce a file,
// so "export" was a correctly-reasoned intention. That gap only became visible
// when G4 asked for a side-by-side comparison against PyMOL and there was
// nothing to compare: GAWP could describe the figure it would make and could
// not make one.
//
// The dpi goes into the PNG's own metadata (pHYs, via CoreGraphics' DPI keys)
// rather than only into the pixel count, because a journal's submission system
// reads the file, not the plan. A 1051-pixel image claiming 72 dpi is rejected
// at 89 mm even though its resolution is right.

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

public enum RasterExport {

    public enum Failure: Error, CustomStringConvertible {
        case badDimensions(Int, Int)
        case noContext
        case noDestination(String)
        case writeFailed(String)

        public var description: String {
            switch self {
            case .badDimensions(let w, let h): "cannot write a \(w)×\(h) image"
            case .noContext: "could not create a bitmap context"
            case .noDestination(let p): "could not open \(p) for writing"
            case .writeFailed(let p): "writing \(p) failed"
            }
        }
    }

    /// Writes RGBA8 pixels to a PNG, carrying the dpi in the file's metadata.
    ///
    /// Takes raw pixels rather than a `Frame` so the volume and vector paths can
    /// use it too — a writer that only understood one producer would be the
    /// reason a second one grew.
    /// Byte order of the supplied pixels.
    ///
    /// Not a detail: `ImpostorRenderer.colourFormat` is `.bgra8Unorm`, so a
    /// `Frame`'s bytes are BGRA and writing them as RGBA swaps red and blue.
    /// **Grey hid it perfectly** — R, G and B are equal, so every figure
    /// rendered before a colour statement looked right. It surfaced the first
    /// time a figure asked for a colour: `in red` came out blue, `in yellow`
    /// came out teal, which is exactly the signature of an R/B swap rather
    /// than the index error it first looked like.
    public enum ByteOrder { case rgba, bgra }

    public static func writePNG(rgba: [UInt8], width: Int, height: Int,
                                dpi: Int, order: ByteOrder = .rgba,
                                to path: String) throws {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else {
            throw Failure.badDimensions(width, height)
        }
        let space = CGColorSpaceCreateDeviceRGB()
        var pixels = rgba
        // BGRA is described to CoreGraphics rather than swapped by hand:
        // a little-endian 32-bit word with alpha first IS BGRA in memory, so
        // the framework does the reinterpretation and there is no per-pixel
        // loop to get wrong on a 1051×788 image.
        let info: UInt32 = switch order {
        case .rgba: CGImageAlphaInfo.premultipliedLast.rawValue
        case .bgra: CGImageAlphaInfo.premultipliedFirst.rawValue
                  | CGBitmapInfo.byteOrder32Little.rawValue
        }
        guard let ctx = pixels.withUnsafeMutableBytes({ buf -> CGContext? in
            CGContext(data: buf.baseAddress, width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: space, bitmapInfo: info)
        }) else { throw Failure.noContext }
        guard let image = ctx.makeImage() else { throw Failure.noContext }

        let url = URL(fileURLWithPath: path)
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.noDestination(path) }

        // The dpi in the file, not just in the plan. §8's journal presets are
        // meaningless if the submission system reads 72.
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw Failure.writeFailed(path)
        }
    }

    /// Convenience for an `ImpostorRenderer.Frame`, whose colour is already
    /// RGBA8 in the order a PNG wants.
    /// A `Frame`'s colour is BGRA, because that is the renderer's attachment
    /// format. Stated in the call rather than left to the caller to remember.
    public static func writePNG(_ frame: ImpostorRenderer.Frame,
                                dpi: Int, to path: String) throws {
        try writePNG(rgba: frame.colour, width: frame.width,
                     height: frame.height, dpi: dpi, order: .bgra, to: path)
    }
}

// FigureImage.swift — a rendered frame as a CGImage, for compositing.
//
// `RasterExport` turns a frame into a FILE. The store-screenshot path needs the
// same pixels as an IMAGE, to draw inside the app's own chrome: `ImageRenderer`
// cannot snapshot an `NSViewRepresentable`, so the Metal viewport comes out as
// macOS's yellow-and-prohibition-sign placeholder and the app had NO WAY TO
// PRODUCE AN APP STORE SCREENSHOT AT ALL. The live listing has none, and a
// macOS app cannot pass review without one.
//
// Compositing is legitimate here precisely because both halves are GAWP's own
// output: the figure is the real renderer's frame at the real sampling, and
// the chrome is the real SwiftUI view tree. Nothing is drawn by hand, so the
// result is what the app looks like rather than a picture of what it might.
import Foundation
import CoreGraphics

public enum FigureImage {

    public enum Failure: Error, CustomStringConvertible {
        case badDimensions(Int, Int)
        case noContext
        public var description: String {
            switch self {
            case .badDimensions(let w, let h):
                "cannot make an image \(w)×\(h)"
            case .noContext:
                "CoreGraphics would not make a bitmap context for the frame"
            }
        }
    }

    /// The frame's pixels as a `CGImage`.
    ///
    /// BGRA is DESCRIBED to CoreGraphics rather than swapped by hand, exactly
    /// as `RasterExport` does it: a little-endian 32-bit word with alpha first is
    /// BGRA in memory, so there is no per-pixel loop here to get wrong.
    public static func make(rgba: [UInt8], width: Int, height: Int,
                            order: RasterExport.ByteOrder = .bgra)
        throws -> CGImage {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else {
            throw Failure.badDimensions(width, height)
        }
        var pixels = rgba
        let info: UInt32 = switch order {
        case .rgba: CGImageAlphaInfo.premultipliedLast.rawValue
        case .bgra: CGImageAlphaInfo.premultipliedFirst.rawValue
                  | CGBitmapInfo.byteOrder32Little.rawValue
        }
        guard let ctx = pixels.withUnsafeMutableBytes({ buf -> CGContext? in
            CGContext(data: buf.baseAddress, width: width, height: height,
                      bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)
        }), let image = ctx.makeImage() else {
            throw Failure.noContext
        }
        return image
    }
}

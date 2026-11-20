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
import GAWPStyle

public enum RasterExport {

    public enum Failure: Error, CustomStringConvertible {
        case badDimensions(Int, Int)
        case noContext
        case noDestination(String)
        case writeFailed(String)
        /// A provenance entry did not survive the write.
        case provenanceNotStored(String)

        public var description: String {
            switch self {
            case .badDimensions(let w, let h): "cannot write a \(w)×\(h) image"
            case .noContext: "could not create a bitmap context"
            case .noDestination(let p): "could not open \(p) for writing"
            case .writeFailed(let p): "writing \(p) failed"
            case .provenanceNotStored(let k):
                "the figure was written but its provenance did not survive: "
                + "\(k) is missing or altered in the file"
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

    /// The raster containers GAWP writes.
    ///
    /// §14 defines `FORMAT := png | pdf | svg | tiff`, calling tiff and svg
    /// "the two a journal submission routinely asks for". Both parsed and
    /// NEITHER was written: `export as svg` produced a file with PNG magic
    /// bytes under an `.svg` name, and reported "wrote … at 300 dpi".
    ///
    /// A journal asked for vector and would have received raster, or asked
    /// for TIFF and received a PNG its pipeline may reject — and the output
    /// said it had done what was asked.
    public enum Container: String, Sendable, CaseIterable {
        case png, tiff

        var utType: String {
            switch self {
            case .png: UTType.png.identifier
            case .tiff: UTType.tiff.identifier
            }
        }

        /// Whether the container can carry GAWP's embedded script.
        ///
        /// `PNGTextChunks` writes `iTXt` chunks, which are PNG's own
        /// structure. TIFF has metadata of its own and this writer does not
        /// use it — so a TIFF figure is NOT regenerable, and task 4.17's
        /// promise does not hold for it. Stated rather than left for someone
        /// to discover when `regenerate` finds nothing.
        var carriesProvenance: Bool { self == .png }
    }

    public static func writePNG(rgba: [UInt8], width: Int, height: Int,
                                dpi: Int, order: ByteOrder = .rgba,
                                provenance: FigureProvenance? = nil,
                                container: Container = .png,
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
            url as CFURL, container.utType as CFString, 1, nil)
        else { throw Failure.noDestination(path) }

        // The dpi in the file, not just in the plan. §8's journal presets are
        // meaningless if the submission system reads 72.
        // `let`, because nothing adds to it any more. It was `var` when the
        // provenance keys went in here — and they could not: CoreGraphics
        // silently drops non-standard PNG keywords, which is why
        // `PNGTextChunks` writes the `iTXt` chunks itself. The mutability
        // outlived the reason for it.
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]

        // THE SCRIPT, IN THE FIGURE. Task 4.17: "a reviewer can regenerate
        // from the figure."
        //
        // `FigureProvenance` has modelled the entries since Phase 2 —
        // including `keysFit`, which exists because a PNG keyword silently
        // truncates past 79 characters and makes the block unreadable in
        // exactly the case it is needed — and **nothing ever wrote them**.
        // An exported figure carried a dpi and no record of how it was made.
        //
        // A figure that cannot be traced back to its script is the thing this
        // project exists to replace: the script IS the provenance, and
        // leaving it out of the file means the two can be separated by one
        // drag into a folder.
        // NOT through kCGImagePropertyPNGDictionary, which accepts only the
        // standard PNG keywords — Author, Description, Software and a few
        // more. GAWP's keys are `gawp:script`, `gawp:stamp`, `gawp:created`;
        // ImageIO DROPPED THEM WITHOUT A WORD and the figure came out
        // carrying one Adobe XMP chunk and nothing else, from a clean build
        // and a write that reported success.
        //
        // `PNGTextChunks` writes the iTXt chunks itself, after this file is
        // closed, and the exporter reads them back to check.
        _ = provenance
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw Failure.writeFailed(path)
        }

        // The script, into the closed file.
        // PNG ONLY. `PNGTextChunks` writes `iTXt`, which is PNG's own
        // structure — appending it to a TIFF would corrupt the file, and
        // doing nothing silently would leave a figure that `regenerate`
        // cannot read while the export line claimed provenance.
        if let provenance, container.carriesProvenance {
            let entries = provenance.entries()
            try PNGTextChunks.append(entries, to: path)
            // VERIFIED, NOT ASSUMED. The bug this replaced was a write that
            // reported success and stored nothing, so a figure claiming to be
            // reproducible has to prove it before the exporter says so.
            let got = try PNGTextChunks.read(path)
            for (key, value) in entries where got[key] != value {
                throw Failure.provenanceNotStored(key)
            }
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

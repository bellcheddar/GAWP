import Testing
import Foundation
import GAWPStyle
import ImageIO
import CoreGraphics
@testable import GAWPRender

@Suite("Task 4.17 — the figure carries its own script")
struct PNGProvenanceTests {

    /// **The first attempt stored nothing.** It passed the provenance through
    /// `kCGImagePropertyPNGDictionary`, which accepts only the standard PNG
    /// keywords — Author, Description, Software and a few more. GAWP's keys
    /// are `gawp:script`, `gawp:stamp`, `gawp:created`.
    ///
    /// **ImageIO dropped them without a word.** The exported figure came out
    /// carrying one Adobe XMP chunk and nothing else, from a clean build and
    /// a write that reported success — the same silent-truncation failure
    /// `FigureProvenance.keysFit` guards against, arriving by another route.
    @Test("custom keys survive a round trip")
    func customKeysSurvive() throws {
        let path = try Self.blankPNG()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let entries = [
            (key: "gawp:script", value: "load 1ubq\nshow the protein"),
            (key: "gawp:stamp", value: "# gawp 0.1 · locale en-GB"),
        ]
        try PNGTextChunks.append(entries, to: path)
        let got = try PNGTextChunks.read(path)
        #expect(got["gawp:script"] == "load 1ubq\nshow the protein",
                "\(got["gawp:script"] ?? "nil")")
        #expect(got["gawp:stamp"] == "# gawp 0.1 · locale en-GB",
                "\(got["gawp:stamp"] ?? "nil")")
    }

    /// **iTXt, not tEXt.** A GAWP script is UTF-8: frozen measurement records
    /// contain Å, ≤ and ···, and statements are newline-separated. `tEXt` is
    /// Latin-1 only, so it would mangle exactly the provenance a reviewer
    /// needs.
    @Test("UTF-8 and newlines survive intact")
    func utf8Survives() throws {
        let path = try Self.blankPNG()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let script = """
            measure hydrogen bonds between ATP and the site
              -> 4 bonds · donor–acceptor ≤ 3.5 Å, D–H···A ≥ 120°
            """
        try PNGTextChunks.append([(key: "gawp:script", value: script)],
                                 to: path)
        let got = try PNGTextChunks.read(path)
        #expect(got["gawp:script"] == script, "\(got["gawp:script"] ?? "nil")")
    }

    /// A PNG keyword is 1–79 bytes. Past that the chunk is malformed, and a
    /// half-written provenance block is **worse than none** because it looks
    /// complete.
    @Test("an over-long keyword is refused, not truncated")
    func longKeywordRefused() throws {
        let path = try Self.blankPNG()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let tooLong = String(repeating: "k", count: 80)
        #expect(throws: PNGTextChunks.Failure.self) {
            try PNGTextChunks.append([(key: tooLong, value: "x")], to: path)
        }
        // And the file is untouched: nothing was half-written.
        #expect(try PNGTextChunks.read(path).isEmpty,
                "a refused write still modified the file")
    }

    /// The chunks go BEFORE IEND, because IEND must be the last chunk in the
    /// file — a decoder that honours the spec stops there, so anything after
    /// it is invisible. Verified by the file still being a readable PNG.
    @Test("the file is still a valid PNG afterwards")
    func stillAValidPNG() throws {
        let path = try Self.blankPNG()
        defer { try? FileManager.default.removeItem(atPath: path) }
        try PNGTextChunks.append([(key: "gawp:script", value: "load 1ubq")],
                                 to: path)
        // CoreGraphics is the independent check: if the CRC or chunk order
        // were wrong, this returns nil rather than an image.
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let source = try #require(CGImageSourceCreateWithData(
            data as CFData, nil))
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        #expect(image != nil, "the PNG no longer decodes")
        #expect(image?.width == 4, "\(image?.width ?? -1)")
    }

    /// The CRC covers the chunk TYPE and its body, not the length — a detail
    /// that produces a file every decoder rejects if taken on faith. Checked
    /// against the spec's own test value.
    @Test("the CRC matches the PNG specification")
    func crcIsRight() {
        // IEND's body is empty, and its CRC is a fixed, published value.
        let got = String(format: "%08X",
                         PNGTextChunks.crc32(Data("IEND".utf8)))
        #expect(PNGTextChunks.crc32(Data("IEND".utf8)) == 0xAE42_6082,
                "\(got)")
    }

    static func blankPNG() throws -> String {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-prov-\(UUID().uuidString).png").path
        try RasterExport.writePNG(rgba: [UInt8](repeating: 255, count: 4 * 4 * 4),
                                  width: 4, height: 4, dpi: 300, to: path)
        return path
    }
}

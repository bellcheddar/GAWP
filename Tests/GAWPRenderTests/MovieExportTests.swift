import Testing
import Foundation
import CoreGraphics
import ImageIO
@testable import GAWPRender

/// The movie file, 2027-01-01: written, read back, and held to what a
/// movie is. `export a spin movie` wrote a PNG for a month, so the
/// checks here are on the file and not on a report saying one was made.
@Suite("a movie is written as a file that plays, and reads back")
struct MovieExportTests {

    static let width = 64, height = 48

    /// A white frame with a black block `x` pixels from the left.
    static func frame(blockAt x: Int) -> [UInt8] {
        var p = [UInt8](repeating: 255, count: width * height * 4)
        for row in 8..<40 {
            for col in x..<min(width, x + 16) {
                let i = (row * width + col) * 4
                p[i] = 0; p[i + 1] = 0; p[i + 2] = 0
            }
        }
        return p
    }

    static func file(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-movie-\(UUID().uuidString)-\(name)")
    }

    /// The app's movie reads each frame back from the figure ⌘E wrote
    /// (2027-01-02). A page is often an odd number of pixels — a slide is
    /// 1500 by 1125 — and H.264 takes even ones.
    @Test("a written figure comes back as a frame, cut to even, the right way up")
    func figureAsFrame() throws {
        let w = 65, h = 49
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        // One red pixel in the top-left corner, one blue at the bottom
        // of the first column that survives the cut.
        rgba[0] = 255; rgba[1] = 0; rgba[2] = 0
        let low = ((h - 2) * w) * 4
        rgba[low] = 0; rgba[low + 1] = 0; rgba[low + 2] = 255
        let url = Self.file("figure.png")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = CFDataCreate(nil, rgba, rgba.count)!
        let image = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: data)!, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)!
        let dest = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))

        let frame = try #require(MovieWriter.frame(ofImageAt: url))
        #expect(frame.width == 64 && frame.height == 48)
        #expect(frame.bgra.count == 64 * 48 * 4)
        // BGRA: the red pixel is at the top left.
        #expect(frame.bgra[0] < 40 && frame.bgra[1] < 40 && frame.bgra[2] > 215,
                "top-left is \(Array(frame.bgra[0..<4]))")
        let at = (47 * 64) * 4
        #expect(frame.bgra[at] > 215 && frame.bgra[at + 2] < 40,
                "bottom-left is \(Array(frame.bgra[at..<(at + 4)]))")
        // And a writer takes it.
        let movie = Self.file("from-figure.mp4")
        defer { try? FileManager.default.removeItem(at: movie) }
        let writer = try MovieWriter(to: movie, width: frame.width,
                                     height: frame.height, framesPerSecond: 30)
        try writer.append(bgra: frame.bgra)
        try writer.append(bgra: frame.bgra)
        try writer.finish()
        #expect(writer.frames == 2)
        #expect(MovieWriter.frame(ofImageAt: Self.file("absent.png")) == nil)
    }

    @Test("frames in, the same number out, at the size and length said")
    func roundTrip() throws {
        let url = Self.file("moving.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try MovieWriter(to: url, width: Self.width, height: Self.height,
                                framesPerSecond: 30,
                                script: "load 1atp\nexport a spin movie")
        for k in 0..<12 { try w.append(bgra: Self.frame(blockAt: k * 4)) }
        try w.finish()
        #expect(w.frames == 12)

        let head = try Data(contentsOf: url).prefix(12)
        #expect(String(decoding: head.dropFirst(4).prefix(4), as: UTF8.self)
                == "ftyp")

        let m = try MovieInfo.read(url)
        #expect(m.frames == 12)
        #expect(m.width == Self.width && m.height == Self.height)
        #expect(abs(m.seconds - 0.4) < 0.05, "\(m.seconds)")
        // The block is 16 by 32 of 64 by 48, and by the middle frame it
        // has moved clear of where it began: both places differ.
        #expect(m.moved > 0.2, "\(m.moved)")
        #expect(m.script == "load 1atp\nexport a spin movie",
                "\(m.script ?? "none")")
    }

    /// The positive control for `moved`: a movie of one still must say
    /// nothing moved, or the number means nothing.
    @Test("a movie of one still says nothing moved")
    func still() throws {
        let url = Self.file("still.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try MovieWriter(to: url, width: Self.width, height: Self.height,
                                framesPerSecond: 30)
        for _ in 0..<12 { try w.append(bgra: Self.frame(blockAt: 20)) }
        try w.finish()
        let m = try MovieInfo.read(url)
        #expect(m.frames == 12)
        #expect(m.moved == 0, "\(m.moved)")
        #expect(m.script == nil)
    }

    @Test("a frame comes back as the picture that went in")
    func oneFrame() throws {
        let url = Self.file("frame.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try MovieWriter(to: url, width: Self.width, height: Self.height,
                                framesPerSecond: 30)
        for k in 0..<12 { try w.append(bgra: Self.frame(blockAt: k * 4)) }
        try w.finish()
        let f = try MovieInfo.frame(6, of: url)
        #expect(f.width == Self.width && f.height == Self.height)
        // Frame 6 has its block at 24…39: dark inside, light outside.
        func blue(_ col: Int, _ row: Int) -> Int {
            Int(f.pixels[(row * Self.width + col) * 4])
        }
        #expect(blue(32, 24) < 60, "\(blue(32, 24))")
        #expect(blue(8, 24) > 195, "\(blue(8, 24))")
        #expect(blue(56, 24) > 195, "\(blue(56, 24))")
        #expect(throws: (any Error).self) { try MovieInfo.frame(12, of: url) }
    }

    @Test("what H.264 cannot hold is refused before anything is written",
          arguments: [(63, 48), (64, 47), (8, 8), (0, 0)])
    func badSize(width: Int, height: Int) {
        let url = Self.file("bad.mp4")
        #expect(throws: MovieWriter.Failure.self) {
            _ = try MovieWriter(to: url, width: width, height: height,
                                framesPerSecond: 30)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("a frame of another size is refused")
    func wrongFrame() throws {
        let url = Self.file("wrong.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let w = try MovieWriter(to: url, width: Self.width, height: Self.height,
                                framesPerSecond: 30)
        #expect(throws: MovieWriter.Failure.self) {
            try w.append(bgra: [UInt8](repeating: 0, count: 16))
        }
    }

    @Test("a second movie to the same place replaces the first")
    func replaces() throws {
        let url = Self.file("twice.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        for count in [12, 6] {
            let w = try MovieWriter(to: url, width: Self.width,
                                    height: Self.height, framesPerSecond: 30)
            for k in 0..<count { try w.append(bgra: Self.frame(blockAt: k * 4)) }
            try w.finish()
        }
        #expect(try MovieInfo.read(url).frames == 6)
    }

    @Test("a file that is not a movie says so")
    func notAMovie() throws {
        let url = Self.file("not.mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("this is not a movie".utf8).write(to: url)
        #expect(throws: (any Error).self) { try MovieInfo.read(url) }
    }
}

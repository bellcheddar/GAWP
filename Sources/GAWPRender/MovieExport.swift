import Foundation
import AVFoundation
import CoreVideo
import CoreGraphics
import ImageIO

/// **FRAMES INTO A FILE A VIEWER PLAYS.** 2027-01-01.
///
/// H.264 in an MP4, because that is what a journal's supplementary
/// movie is and what every player opens. Written with AVFoundation,
/// which needs no window and no display: the tool writes it with the
/// screen off.
///
/// The frames are the figure's own — BGRA, the bytes the PNG writer is
/// given — so a movie's frame 0 is the still.
public final class MovieWriter {

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    public let width: Int
    public let height: Int
    public let framesPerSecond: Int
    public private(set) var frames = 0

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor

    /// **A FIGURE THAT WAS WRITTEN, AS A MOVIE'S FRAME** — 2027-01-02.
    /// The app's movie is its own ⌘E run once a frame, so that a frame
    /// has the figure's legend, labels and scale bar; what ⌘E makes is a
    /// file, and this reads it back. The rows are cut to an even number
    /// each way, which is all H.264 takes.
    public static func frame(ofImageAt url: URL)
        -> (bgra: [UInt8], width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let width = image.width & ~1, height = image.height & ~1
        guard width >= 16, height >= 16 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)
                    ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            // The top-left corner stays: the row cut off, if one is, is
            // the last.
            context.draw(image, in: CGRect(
                x: 0, y: height - image.height,
                width: image.width, height: image.height))
            return true
        }
        return drawn ? (pixels, width, height) : nil
    }

    /// `script`: written into the file as its description, so a movie
    /// carries the sentences that made it, as a figure does.
    public init(to url: URL, width: Int, height: Int,
                framesPerSecond: Int, script: String? = nil) throws {
        guard width >= 16, height >= 16, width % 2 == 0, height % 2 == 0 else {
            throw Failure(description: "a movie's frame is an even number "
                + "of pixels each way and at least 16; \(width) by "
                + "\(height) is not")
        }
        guard framesPerSecond > 0 else {
            throw Failure(description: "a movie plays at some rate")
        }
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
        // AVAssetWriter will not write over a file. The figure's writer
        // does, and a script run twice should leave one movie.
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ])
        input.expectsMediaDataInRealTime = false
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String:
                    kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])
        guard writer.canAdd(input) else {
            throw Failure(description: "this machine will not encode "
                + "H.264 at \(width) by \(height)")
        }
        writer.add(input)
        if let script {
            let item = AVMutableMetadataItem()
            item.identifier = .commonIdentifierDescription
            item.value = script as NSString
            item.extendedLanguageTag = "und"
            writer.metadata = [item]
        }
        guard writer.startWriting() else {
            throw Failure(description: "the movie could not be started: "
                + (writer.error?.localizedDescription ?? "no reason given"))
        }
        writer.startSession(atSourceTime: .zero)
    }

    /// One frame: `width * height * 4` bytes, blue first, top row first.
    public func append(bgra: [UInt8]) throws {
        guard bgra.count == width * height * 4 else {
            throw Failure(description: "frame \(frames) is "
                + "\(bgra.count / 4) pixels and the movie is "
                + "\(width * height)")
        }
        var waited = 0
        while !input.isReadyForMoreMediaData {
            usleep(2_000)
            waited += 1
            guard waited < 15_000 else {
                throw Failure(description: "the encoder stopped taking "
                    + "frames at frame \(frames)")
            }
        }
        guard let pool = adaptor.pixelBufferPool else {
            throw Failure(description: "the encoder gave no buffers: "
                + (writer.error?.localizedDescription ?? "no reason given"))
        }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else {
            throw Failure(description: "no buffer for frame \(frames)")
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            let stride = CVPixelBufferGetBytesPerRow(buffer)
            bgra.withUnsafeBytes { source in
                for row in 0..<height {
                    memcpy(base + row * stride,
                           source.baseAddress! + row * width * 4,
                           width * 4)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let at = CMTime(value: CMTimeValue(frames),
                        timescale: CMTimeScale(framesPerSecond))
        guard adaptor.append(buffer, withPresentationTime: at) else {
            throw Failure(description: "frame \(frames) was not taken: "
                + (writer.error?.localizedDescription ?? "no reason given"))
        }
        frames += 1
    }

    public func finish() throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(
            value: CMTimeValue(frames),
            timescale: CMTimeScale(framesPerSecond)))
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else {
            throw Failure(description: "the movie was not finished: "
                + (writer.error?.localizedDescription ?? "no reason given"))
        }
    }
}

/// **WHAT A MOVIE FILE HOLDS, READ BACK.** The check a written movie is
/// held to: a file with the right first bytes says nothing about whether
/// anything in it moves.
public enum MovieInfo {

    public struct Read: Equatable, Sendable {
        public let frames: Int
        public let width: Int
        public let height: Int
        public let seconds: Double
        /// The share of pixels that differ between the first frame and
        /// the one half way through. A movie of one still is 0.
        public let moved: Double
        /// The script the file carries, if it carries one.
        public let script: String?
    }

    /// One frame, as the bytes the figure's own writer takes.
    public static func frame(_ index: Int, of url: URL) throws
        -> (pixels: [UInt8], width: Int, height: Int) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else {
            throw MovieWriter.Failure(
                description: "\(url.lastPathComponent) has no video in it")
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String:
                kCVPixelFormatType_32BGRA,
        ])
        reader.add(output)
        guard reader.startReading() else {
            throw MovieWriter.Failure(description: "could not be read")
        }
        var at = 0
        while let sample = output.copyNextSampleBuffer() {
            defer { at += 1 }
            guard at == index,
                  let image = CMSampleBufferGetImageBuffer(sample) else {
                continue
            }
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            let width = CVPixelBufferGetWidth(image)
            let height = CVPixelBufferGetHeight(image)
            let stride = CVPixelBufferGetBytesPerRow(image)
            var frame = [UInt8](repeating: 0, count: width * height * 4)
            if let base = CVPixelBufferGetBaseAddress(image) {
                frame.withUnsafeMutableBytes { into in
                    for row in 0..<height {
                        memcpy(into.baseAddress! + row * width * 4,
                               base + row * stride, width * 4)
                    }
                }
            }
            return (frame, width, height)
        }
        throw MovieWriter.Failure(
            description: "there is no frame \(index): it has \(at)")
    }

    public static func read(_ url: URL) throws -> Read {
        let asset = AVURLAsset(url: url)
        // The synchronous accessors, on purpose: a file on this disk
        // is read whole, from a command-line tool with nothing else to
        // do, and the async ones need an isolation this type has not got.
        let tracks = asset.tracks(withMediaType: .video)
        let metadata = asset.metadata
        let duration = asset.duration
        guard let track = tracks.first else {
            throw MovieWriter.Failure(
                description: "\(url.lastPathComponent) has no video in it")
        }
        // Twice through: once to count, once to take the first frame
        // and the one half way. Holding every frame of a minute at
        // 720p would be five gigabytes.
        func pass(keeping wanted: Set<Int>) throws
            -> (count: Int, width: Int, height: Int, kept: [Int: [UInt8]]) {
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(
                track: track, outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String:
                        kCVPixelFormatType_32BGRA,
                ])
            reader.add(output)
            guard reader.startReading() else {
                throw MovieWriter.Failure(
                    description: "could not be read: "
                    + (reader.error?.localizedDescription
                       ?? "no reason given"))
            }
            var count = 0, width = 0, height = 0
            var kept: [Int: [UInt8]] = [:]
            while let sample = output.copyNextSampleBuffer() {
                guard let image = CMSampleBufferGetImageBuffer(sample) else {
                    continue
                }
                if wanted.contains(count) {
                    CVPixelBufferLockBaseAddress(image, .readOnly)
                    width = CVPixelBufferGetWidth(image)
                    height = CVPixelBufferGetHeight(image)
                    let stride = CVPixelBufferGetBytesPerRow(image)
                    var frame = [UInt8](repeating: 0,
                                        count: width * height * 4)
                    if let base = CVPixelBufferGetBaseAddress(image) {
                        frame.withUnsafeMutableBytes { into in
                            for row in 0..<height {
                                memcpy(into.baseAddress! + row * width * 4,
                                       base + row * stride, width * 4)
                            }
                        }
                    }
                    CVPixelBufferUnlockBaseAddress(image, .readOnly)
                    kept[count] = frame
                }
                count += 1
            }
            return (count, width, height, kept)
        }
        let counted = try pass(keeping: [0])
        let count = counted.count
        let width = counted.width, height = counted.height
        var moved = 0.0
        if count >= 2, let a = counted.kept[0],
           let b = try pass(keeping: [count / 2]).kept[count / 2],
           a.count == b.count {
            var differ = 0
            var i = 0
            while i < a.count {
                let d = abs(Int(a[i]) - Int(b[i]))
                    + abs(Int(a[i + 1]) - Int(b[i + 1]))
                    + abs(Int(a[i + 2]) - Int(b[i + 2]))
                // Past what the encoder's own rounding does to a still.
                if d > 48 { differ += 1 }
                i += 4
            }
            moved = Double(differ) / Double(max(1, a.count / 4))
        }
        let script = metadata.first {
            $0.identifier == .commonIdentifierDescription
                || $0.commonKey == .commonKeyDescription
        }?.stringValue
        return Read(frames: count, width: width, height: height,
                    seconds: CMTimeGetSeconds(duration), moved: moved,
                    script: script)
    }
}

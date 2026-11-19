// PNGTextChunks.swift — the script, written into the figure itself.
//
// WHY THIS EXISTS RATHER THAN CoreGraphics' PNG DICTIONARY.
//
// The first attempt passed the provenance through
// `kCGImagePropertyPNGDictionary`, which accepts only the standard PNG
// keywords — Author, Description, Software and a handful more. GAWP's keys are
// `gawp:script`, `gawp:stamp`, `gawp:created`. **ImageIO dropped them without
// a word**, and the exported figure came out carrying one Adobe XMP chunk and
// nothing else. The build was clean and the write "succeeded".
//
// That is the same silent-truncation failure `FigureProvenance.keysFit` was
// written to guard against, arriving by a different route — which is why this
// file verifies its own output rather than trusting the write.
//
// iTXt RATHER THAN tEXt. A GAWP script is UTF-8: it contains Å, ≤ and ··· in
// frozen measurement records, and newlines between statements. `tEXt` is
// Latin-1 only, so it would mangle exactly the provenance a reviewer needs.
import Foundation

public enum PNGTextChunks {

    public enum Failure: Error, CustomStringConvertible {
        case notAPNG(String)
        case noEND(String)
        case keywordTooLong(String)

        public var description: String {
            switch self {
            case .notAPNG(let p): "not a PNG: \(p)"
            case .noEND(let p): "PNG has no IEND chunk: \(p)"
            case .keywordTooLong(let k):
                "PNG keyword exceeds 79 bytes and would be truncated: \(k)"
            }
        }
    }

    static let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    /// Appends UTF-8 text chunks to a PNG on disk, before its IEND.
    ///
    /// The chunks go **before** IEND because IEND must be the last chunk in
    /// the file; a decoder that honours the spec stops there, so anything
    /// written after it is invisible.
    public static func append(_ entries: [(key: String, value: String)],
                              to path: String) throws {
        var data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard data.count > 8, Array(data.prefix(8)) == signature else {
            throw Failure.notAPNG(path)
        }
        // A PNG keyword is 1–79 bytes. Past that the chunk is malformed, and a
        // half-written provenance block is worse than none because it looks
        // complete.
        for (key, _) in entries where key.utf8.count > 79 {
            throw Failure.keywordTooLong(key)
        }
        guard let end = indexOfIEND(data) else { throw Failure.noEND(path) }

        var insert = Data()
        for (key, value) in entries { insert.append(iTXt(key: key, text: value)) }
        data.insert(contentsOf: insert, at: end)
        try data.write(to: URL(fileURLWithPath: path))
    }

    /// Reads back the UTF-8 text chunks of a PNG.
    ///
    /// Present so the exporter can **verify what it wrote** rather than
    /// assume it — the bug this file exists for was a write that reported
    /// success and stored nothing.
    public static func read(_ path: String) throws -> [String: String] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard data.count > 8, Array(data.prefix(8)) == signature else {
            throw Failure.notAPNG(path)
        }
        var out: [String: String] = [:]
        var i = 8
        while i + 8 <= data.count {
            let length = Int(be32(data, i))
            let type = String(decoding: data[(i + 4)..<(i + 8)])
            let body = (i + 8)..<min(i + 8 + length, data.count)
            if type == "iTXt", body.lowerBound < body.upperBound {
                if let (k, v) = parseITXt(Data(data[body])) { out[k] = v }
            }
            if type == "IEND" { break }
            i += 12 + length
        }
        return out
    }

    // MARK: - chunk building

    static func iTXt(key: String, text: String) -> Data {
        var body = Data(key.utf8)
        body.append(0)          // keyword terminator
        body.append(0)          // compression flag: uncompressed
        body.append(0)          // compression method
        body.append(0)          // language tag: empty, then terminator
        body.append(0)          // translated keyword: empty, then terminator
        body.append(Data(text.utf8))
        return chunk(type: "iTXt", body: body)
    }

    static func chunk(type: String, body: Data) -> Data {
        var out = Data()
        out.append(contentsOf: be32Bytes(UInt32(body.count)))
        var typed = Data(type.utf8)
        typed.append(body)
        out.append(typed)
        // The CRC covers the type AND the body, not the length — a detail
        // that produces a file every decoder rejects if taken on faith.
        out.append(contentsOf: be32Bytes(crc32(typed)))
        return out
    }

    static func parseITXt(_ body: Data) -> (String, String)? {
        let bytes = [UInt8](body)
        guard let kEnd = bytes.firstIndex(of: 0), kEnd > 0 else { return nil }
        let key = String(decoding: body[0..<kEnd])
        // flag, method, then two null-terminated fields.
        var i = kEnd + 1
        guard i + 1 < bytes.count else { return nil }
        i += 2
        var nulls = 0
        while i < bytes.count, nulls < 2 {
            if bytes[i] == 0 { nulls += 1 }
            i += 1
        }
        guard i <= bytes.count else { return nil }
        return (key, String(decoding: body[(body.startIndex + i)...]))
    }

    // MARK: - bytes

    static func indexOfIEND(_ data: Data) -> Int? {
        var i = 8
        while i + 8 <= data.count {
            let length = Int(be32(data, i))
            let type = String(decoding: data[(i + 4)..<(i + 8)])
            if type == "IEND" { return i }
            i += 12 + length
        }
        return nil
    }

    static func be32(_ d: Data, _ at: Int) -> UInt32 {
        let b = d[(d.startIndex + at)..<(d.startIndex + at + 4)].map(UInt32.init)
        return b[0] << 24 | b[1] << 16 | b[2] << 8 | b[3]
    }

    static func be32Bytes(_ v: UInt32) -> [UInt8] {
        [UInt8(v >> 24 & 0xFF), UInt8(v >> 16 & 0xFF),
         UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]
    }

    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

extension String {
    init(decoding bytes: some Sequence<UInt8>) {
        self = String(decoding: Array(bytes), as: UTF8.self)
    }
}

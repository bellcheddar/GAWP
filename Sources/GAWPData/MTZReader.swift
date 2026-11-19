// MTZReader.swift — reading an actual MTZ file.
//
// `MTZColumnDetector` has been thoroughly tested since Phase 4 began: eight
// tests covering FWT/PHWT, DELFWT/PHDELWT, missing pairs, ambiguous pairs and
// column TYPES rather than just labels. All of them construct an `MTZFile` by
// hand. **Nothing could read one**, so the detector that makes "the
// wrong-column class of error impossible" could not be pointed at a file.
//
// THE FORMAT, because it is not obvious from the bytes:
//
//   0..3    "MTZ "
//   4..7    int32: where the header block starts, in 4-byte WORDS, 1-INDEXED
//   8..11   machine stamp, which also gives the byte order
//   80..    the reflection table: nref rows of ncol float32, row-major
//   then    80-character text records: VERS, TITLE, NCOL, CELL, COLUMN…, END
//
// The word index is one-indexed and in words rather than bytes, which is two
// chances to be off by a factor of four and one to be off by one. Both are
// checked against the file length rather than trusted.
import Foundation

public struct MTZReader: Sendable {

    public init() {}

    public func read(contentsOf url: URL) throws -> MTZFile {
        try read(Data(contentsOf: url))
    }

    public func read(_ data: Data) throws -> MTZFile {
        guard data.count >= 80 else { throw MTZError.truncated("under 80 bytes") }
        guard Array(data[0..<4]) == Array("MTZ ".utf8) else {
            throw MTZError.notAnMTZ
        }

        // Byte order from the machine stamp, exactly as the map reader does
        // it: a file written on a big-endian machine is still a valid MTZ and
        // reading it as little-endian gives numbers, not an error.
        let stamp = data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
        }
        let bigEndian = (stamp & 0xFF00_0000) != 0 && (stamp & 0xFF) == 0

        func i32(_ byteOffset: Int) -> Int32 {
            let v = data.withUnsafeBytes {
                $0.loadUnaligned(fromByteOffset: byteOffset, as: UInt32.self)
            }
            return Int32(bitPattern: bigEndian ? v.bigEndian : v.littleEndian)
        }

        // ONE-INDEXED, AND IN WORDS.
        let headerWord = Int(i32(4))
        guard headerWord > 0 else {
            throw MTZError.truncated("header location \(headerWord)")
        }
        let headerStart = (headerWord - 1) * 4
        guard headerStart >= 80, headerStart <= data.count else {
            throw MTZError.truncated(
                "header at byte \(headerStart) of \(data.count) — the location "
                + "is in 4-byte words and 1-indexed, so a factor of four or an "
                + "off-by-one lands here")
        }

        // The 80-character records.
        var records: [String] = []
        var at = headerStart
        while at + 80 <= data.count {
            let text = String(decoding: data[at..<(at + 80)], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
            at += 80
            if text.hasPrefix("MTZENDOFHEADERS") { break }
            if !text.isEmpty { records.append(text) }
            if text == "END" { continue }
        }
        guard !records.isEmpty else {
            throw MTZError.truncated("no header records")
        }

        func record(_ key: String) -> [String]? {
            guard let line = records.first(where: {
                $0.hasPrefix(key + " ") || $0 == key
            }) else { return nil }
            return line.dropFirst(key.count)
                .split(separator: " ").map(String.init)
        }

        // CELL — six values. Without a cell the reflections cannot be placed,
        // so this is an error rather than a default.
        guard let cellWords = record("CELL"), cellWords.count >= 6,
              let a = Float(cellWords[0]), let b = Float(cellWords[1]),
              let c = Float(cellWords[2]), let al = Float(cellWords[3]),
              let be = Float(cellWords[4]), let ga = Float(cellWords[5])
        else { throw MTZError.truncated("no usable CELL record") }

        let ncolWords = record("NCOL") ?? []
        let ncol = ncolWords.count > 0 ? Int(ncolWords[0]) ?? 0 : 0
        let nref = ncolWords.count > 1 ? Int(ncolWords[1]) ?? 0 : 0

        // The reflection table must actually be there. A file whose NCOL
        // claims more rows than the bytes hold is truncated, and saying so is
        // better than reading a short table as a complete one.
        let needed = 80 + ncol * nref * 4
        guard ncol > 0, nref > 0, needed <= data.count else {
            throw MTZError.truncated(
                "NCOL says \(ncol)×\(nref) reflections, needing \(needed) "
                + "bytes; the file is \(data.count)")
        }

        var columns: [MTZColumn] = []
        for line in records where line.hasPrefix("COLUMN ") {
            let f = line.dropFirst(7).split(separator: " ").map(String.init)
            guard f.count >= 2, let type = f[1].first else { continue }
            columns.append(MTZColumn(label: f[0], type: type))
        }
        guard columns.count == ncol else {
            throw MTZError.truncated(
                "NCOL says \(ncol) columns and \(columns.count) COLUMN "
                + "records were found")
        }

        var low: Float = 0, high: Float = 0
        if let r = record("RESO"), r.count >= 2,
           let lo = Float(r[0]), let hi = Float(r[1]) {
            // RESO is in 1/d² — stated here because reading it as resolution
            // in Å gives numbers near zero that look like a very good
            // dataset.
            low = lo > 0 ? 1 / sqrt(lo) : 0
            high = hi > 0 ? 1 / sqrt(hi) : 0
        }

        var spaceGroup = 1
        if let s = record("SYMINF"), s.count >= 4, let n = Int(s[3]) {
            spaceGroup = n
        }

        return MTZFile(columns: columns,
                       cellLengths: (a, b, c),
                       cellAngles: (al, be, ga),
                       resolutionRange: (low, high),
                       spaceGroupNumber: spaceGroup,
                       reflectionCount: nref)
    }

    /// The reflection table, as rows of floats.
    ///
    /// Separate from the header read because the header is small and the
    /// table is not: a caller that only needs to know which columns exist —
    /// which is what the detector needs — should not pay for the reflections.
    public func reflections(_ data: Data, columns: Int,
                            count: Int) throws -> [[Float]] {
        let needed = 80 + columns * count * 4
        guard needed <= data.count else {
            throw MTZError.truncated("reflection table")
        }
        let stamp = data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
        }
        let bigEndian = (stamp & 0xFF00_0000) != 0 && (stamp & 0xFF) == 0
        var out: [[Float]] = []
        out.reserveCapacity(count)
        for r in 0..<count {
            var row = [Float](repeating: 0, count: columns)
            for c in 0..<columns {
                let o = 80 + (r * columns + c) * 4
                let v = data.withUnsafeBytes {
                    $0.loadUnaligned(fromByteOffset: o, as: UInt32.self)
                }
                row[c] = Float(bitPattern: bigEndian ? v.bigEndian
                                                     : v.littleEndian)
            }
            out.append(row)
        }
        return out
    }
}

// BinaryCIF -> CIFDocument.
//
// BinaryCIF is the same data model as mmCIF with a different container: every
// column is a byte blob plus a chain of encodings, applied in order at write
// time and so undone in REVERSE at read time. Decoding to the same
// `CIFCategory` shape means `MMCIFReader` is reused unchanged — there is one
// structure-building path, not two that can drift apart.
//
// Encodings per the BinaryCIF spec: ByteArray, FixedPoint,
// IntervalQuantization, RunLength, Delta, IntegerPacking, StringArray.
//
// Known cost: decoded values are held as strings in `CIFValue`, so a numeric
// column round-trips through text. Swift's shortest-round-trip float
// description makes that lossless, but it is slower and larger than a typed
// column. A typed column variant is a Phase 2 optimisation, logged rather than
// guessed at now, because the renderer's needs decide the right shape.

import Foundation

public enum BinaryCIFError: Error, CustomStringConvertible, Equatable {
    case notAMap
    case noDataBlocks
    case missingColumnData(category: String, column: String)
    case unknownEncoding(String)
    case badEncodingParameters(String)

    public var description: String {
        switch self {
        case .notAMap: "BinaryCIF root is not a MessagePack map"
        case .noDataBlocks: "BinaryCIF has no dataBlocks"
        case .missingColumnData(let c, let col): "column \(c).\(col) has no data"
        case .unknownEncoding(let e): "unknown BinaryCIF encoding '\(e)'"
        case .badEncodingParameters(let e): "encoding '\(e)' has missing or invalid parameters"
        }
    }
}

/// A decoded BinaryCIF column: numbers or strings, plus the null mask.
private enum Decoded {
    case ints([Int64])
    case doubles([Double])
    case strings([String?])     // nil where the encoder wrote no string

    var count: Int {
        switch self {
        case .ints(let a): a.count
        case .doubles(let a): a.count
        case .strings(let a): a.count
        }
    }
}

public struct BinaryCIFReader {

    public init() {}

    public func document(from data: Data) throws -> CIFDocument {
        let root = try MessagePack.decode(data)
        guard root.mapValue != nil else { throw BinaryCIFError.notAMap }
        guard let blocks = root["dataBlocks"]?.arrayValue, !blocks.isEmpty else {
            throw BinaryCIFError.noDataBlocks
        }

        var out: [CIFDataBlock] = []
        for b in blocks {
            let header = b["header"]?.stringValue ?? ""
            var cats: [String: CIFCategory] = [:]
            for c in b["categories"]?.arrayValue ?? [] {
                // Category names carry the leading underscore in BinaryCIF.
                var name = c["name"]?.stringValue ?? ""
                if name.hasPrefix("_") { name.removeFirst() }
                let rowCount = c["rowCount"]?.intValue ?? 0
                var columns: [String: [CIFValue]] = [:]
                for col in c["columns"]?.arrayValue ?? [] {
                    let colName = col["name"]?.stringValue ?? ""
                    columns[colName] = try values(of: col, category: name,
                                                  column: colName, rowCount: rowCount)
                }
                cats[name] = CIFCategory(name: name, columns: columns, rowCount: rowCount)
            }
            out.append(CIFDataBlock(name: header, categories: cats))
        }
        return CIFDocument(blocks: out)
    }

    public func read(_ data: Data, id fallbackID: String = "") throws -> Structure {
        try MMCIFReader().read(document(from: data), fallbackID: fallbackID)
    }

    public func read(contentsOf url: URL) throws -> Structure {
        try read(Data(contentsOf: url),
                 id: url.deletingPathExtension().lastPathComponent)
    }

    // MARK: - column

    private func values(of col: MessagePackValue, category: String,
                        column: String, rowCount: Int) throws -> [CIFValue] {
        guard let dataField = col["data"] else {
            throw BinaryCIFError.missingColumnData(category: category, column: column)
        }
        let decoded = try decode(dataField)

        // The mask marks each row present (0), inapplicable (1) or unknown (2).
        var mask: [Int64]? = nil
        if let m = col["mask"], m.mapValue != nil, case .ints(let a) = try decode(m) {
            mask = a
        }

        var out = [CIFValue](); out.reserveCapacity(max(rowCount, decoded.count))
        for r in 0..<decoded.count {
            if let mask, r < mask.count {
                if mask[r] == 1 { out.append(.inapplicable); continue }
                if mask[r] == 2 { out.append(.unknown); continue }
            }
            switch decoded {
            case .ints(let a): out.append(.text(String(a[r])))
            case .doubles(let a): out.append(.text(Self.text(a[r])))
            case .strings(let a):
                if let s = a[r] { out.append(.text(s)) } else { out.append(.unknown) }
            }
        }
        return out
    }

    /// Shortest representation that reads back as the same value, so a column
    /// held as text is not quietly rounded.
    private static func text(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
        let f = Float(d)
        return Double(f) == d ? "\(f)" : "\(d)"
    }

    // MARK: - encoding chain

    private func decode(_ field: MessagePackValue) throws -> Decoded {
        guard let encodings = field["encoding"]?.arrayValue else {
            throw BinaryCIFError.badEncodingParameters("encoding list absent")
        }
        guard let raw = field["data"]?.binaryValue else {
            throw BinaryCIFError.badEncodingParameters("data blob absent")
        }
        // Applied in order at write time, so undone last-first.
        var current: Decoded = .ints(raw.map { Int64($0) })
        var bytes: [UInt8]? = raw
        for e in encodings.reversed() {
            let kind = e["kind"]?.stringValue ?? e["type"]?.stringValue ?? ""
            switch kind {
            case "ByteArray":
                // The spec names this parameter `type`, not `srcType` — every
                // other encoding uses `srcType` for the type it DECODES to,
                // while ByteArray's names the type it reads FROM.
                guard let srcType = e["type"]?.intValue ?? e["srcType"]?.intValue,
                      let b = bytes else {
                    throw BinaryCIFError.badEncodingParameters(kind)
                }
                current = try Self.byteArray(b, srcType: srcType)
                bytes = nil
            case "FixedPoint":
                guard let factor = e["factor"]?.doubleValue, factor != 0 else {
                    throw BinaryCIFError.badEncodingParameters(kind)
                }
                current = .doubles(try Self.asInts(current).map { Double($0) / factor })
            case "IntervalQuantization":
                guard let minV = e["min"]?.doubleValue, let maxV = e["max"]?.doubleValue,
                      let steps = e["numSteps"]?.intValue, steps > 1 else {
                    throw BinaryCIFError.badEncodingParameters(kind)
                }
                let delta = (maxV - minV) / Double(steps - 1)
                current = .doubles(try Self.asInts(current).map { minV + delta * Double($0) })
            case "RunLength":
                guard let srcSize = e["srcSize"]?.intValue else {
                    throw BinaryCIFError.badEncodingParameters(kind)
                }
                current = .ints(try Self.runLength(Self.asInts(current), srcSize: srcSize))
            case "Delta":
                let origin = Int64(e["origin"]?.intValue ?? 0)
                current = .ints(Self.delta(try Self.asInts(current), origin: origin))
            case "IntegerPacking":
                guard let byteCount = e["byteCount"]?.intValue,
                      let srcSize = e["srcSize"]?.intValue else {
                    throw BinaryCIFError.badEncodingParameters(kind)
                }
                let unsigned = Self.isTrue(e["isUnsigned"])
                current = .ints(Self.integerUnpacking(try Self.asInts(current),
                                                      byteCount: byteCount,
                                                      isUnsigned: unsigned,
                                                      srcSize: srcSize))
            case "StringArray":
                // The blob holds indices into the string table, themselves
                // encoded by `dataEncoding`; reading the raw bytes as indices
                // would silently produce garbage for any column whose indices
                // are delta- or run-length-coded, which is most of them.
                let indices: [Int64]
                if let b = bytes, let de = e["dataEncoding"]?.arrayValue {
                    indices = try Self.asInts(try decode(.map([
                        "data": .binary(b), "encoding": .array(de),
                    ])))
                    bytes = nil
                } else {
                    indices = try Self.asInts(current)
                }
                current = .strings(try stringArray(e, indices: indices))
            default:
                throw BinaryCIFError.unknownEncoding(kind)
            }
        }
        return current
    }

    private static func isTrue(_ v: MessagePackValue?) -> Bool {
        guard let v else { return false }
        if case .bool(let b) = v { return b }
        return (v.intValue ?? 0) != 0
    }

    private static func asInts(_ d: Decoded) throws -> [Int64] {
        switch d {
        case .ints(let a): return a
        case .doubles(let a): return a.map { Int64($0) }
        case .strings: throw BinaryCIFError.badEncodingParameters(
            "a string column cannot be the input to a numeric encoding")
        }
    }

    /// srcType codes are fixed by the BinaryCIF spec.
    private static func byteArray(_ b: [UInt8], srcType: Int) throws -> Decoded {
        func le<T: FixedWidthInteger>(_ k: Int, _ size: Int, as _: T.Type) -> T {
            var v: T = 0
            for n in 0..<size { v |= T(truncatingIfNeeded: Int(b[k + n]) << (8 * n)) }
            return v
        }
        switch srcType {
        case 1:  return .ints(b.map { Int64(Int8(bitPattern: $0)) })                  // Int8
        case 2:  return .ints(stride(from: 0, to: b.count - 1, by: 2).map {
                     Int64(le($0, 2, as: Int16.self)) })                              // Int16
        case 3:  return .ints(stride(from: 0, to: b.count - 3, by: 4).map {
                     Int64(le($0, 4, as: Int32.self)) })                              // Int32
        case 4:  return .ints(b.map { Int64($0) })                                    // Uint8
        case 5:  return .ints(stride(from: 0, to: b.count - 1, by: 2).map {
                     Int64(le($0, 2, as: UInt16.self)) })                             // Uint16
        case 6:  return .ints(stride(from: 0, to: b.count - 3, by: 4).map {
                     Int64(le($0, 4, as: UInt32.self)) })                             // Uint32
        case 32: return .doubles(stride(from: 0, to: b.count - 3, by: 4).map {
                     Double(Float(bitPattern: le($0, 4, as: UInt32.self))) })         // Float32
        case 33: return .doubles(stride(from: 0, to: b.count - 7, by: 8).map {
                     Double(bitPattern: le($0, 8, as: UInt64.self)) })                // Float64
        default: throw BinaryCIFError.badEncodingParameters("ByteArray srcType \(srcType)")
        }
    }

    private static func runLength(_ a: [Int64], srcSize: Int) throws -> [Int64] {
        var out = [Int64](); out.reserveCapacity(srcSize)
        var i = 0
        while i + 1 < a.count {
            let value = a[i], count = Int(a[i + 1])
            guard count >= 0 else {
                throw BinaryCIFError.badEncodingParameters("RunLength negative run")
            }
            out.append(contentsOf: repeatElement(value, count: count))
            i += 2
        }
        return out
    }

    private static func delta(_ a: [Int64], origin: Int64) -> [Int64] {
        guard !a.isEmpty else { return [] }
        var out = [Int64](repeating: 0, count: a.count)
        out[0] = a[0] + origin
        for i in 1..<a.count { out[i] = a[i] + out[i - 1] }
        return out
    }

    /// Values at the type's limit mean "add and keep reading", which is how
    /// BinaryCIF fits mostly-small integers into one or two bytes.
    private static func integerUnpacking(_ a: [Int64], byteCount: Int,
                                         isUnsigned: Bool, srcSize: Int) -> [Int64] {
        let upper: Int64 = isUnsigned
            ? (byteCount == 1 ? 0xFF : 0xFFFF)
            : (byteCount == 1 ? 0x7F : 0x7FFF)
        let lower: Int64 = isUnsigned ? 0 : -upper - 1

        var out = [Int64](); out.reserveCapacity(srcSize)
        var i = 0
        while i < a.count {
            var value: Int64 = 0
            var t = a[i]
            while t == upper || (!isUnsigned && t == lower) {
                value += t
                i += 1
                guard i < a.count else { break }
                t = a[i]
            }
            if i < a.count { value += t; i += 1 }
            out.append(value)
        }
        return out
    }

    private func stringArray(_ e: MessagePackValue, indices: [Int64]) throws -> [String?] {
        guard let stringData = e["stringData"]?.stringValue else {
            throw BinaryCIFError.badEncodingParameters("StringArray stringData")
        }
        // Offsets are themselves an encoded blob.
        guard let offsetsBlob = e["offsets"]?.binaryValue,
              let offsetEncoding = e["offsetEncoding"]?.arrayValue else {
            throw BinaryCIFError.badEncodingParameters("StringArray offsets")
        }
        let offsets = try Self.asInts(try decode(.map([
            "data": .binary(offsetsBlob),
            "encoding": .array(offsetEncoding),
        ])))

        // Offsets index UTF-16-free character positions; the spec counts
        // Unicode scalars, so slice on a scalar array rather than on String
        // indices, which would be O(n) per lookup.
        let scalars = Array(stringData.unicodeScalars)
        var table = [String](); table.reserveCapacity(max(offsets.count - 1, 0))
        for k in 0..<max(offsets.count - 1, 0) {
            let lo = Int(offsets[k]), hi = Int(offsets[k + 1])
            guard lo >= 0, hi <= scalars.count, lo <= hi else { table.append(""); continue }
            var s = String.UnicodeScalarView()
            s.append(contentsOf: scalars[lo..<hi])
            table.append(String(s))
        }

        return indices.map { idx in
            let i = Int(idx)
            guard i >= 0, i < table.count else { return nil }
            return table[i]
        }
    }
}

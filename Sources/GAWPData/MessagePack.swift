// Minimal MessagePack decoder — only what BinaryCIF uses.
//
// BinaryCIF is MessagePack all the way down, and pulling in a dependency for
// one container format would put a third party on the file-open path for every
// structure GAWP ever reads. The subset is small and frozen by the BinaryCIF
// spec: maps, arrays, strings, binary blobs, integers, floats, bool and nil.

import Foundation

public enum MessagePackError: Error, CustomStringConvertible, Equatable {
    case truncated(at: Int)
    case unsupportedTag(UInt8, at: Int)
    case notUTF8(at: Int)

    public var description: String {
        switch self {
        case .truncated(let i):        "MessagePack ended mid-value at byte \(i)"
        case .unsupportedTag(let t, let i):
            "unsupported MessagePack tag 0x\(String(t, radix: 16)) at byte \(i)"
        case .notUTF8(let i):          "MessagePack string at byte \(i) is not UTF-8"
        }
    }
}

public enum MessagePackValue: Sendable {
    case nil_
    case bool(Bool)
    case int(Int64)
    case uint(UInt64)
    case double(Double)
    case string(String)
    case binary([UInt8])
    case array([MessagePackValue])
    case map([String: MessagePackValue])

    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var binaryValue: [UInt8]? { if case .binary(let b) = self { return b }; return nil }
    public var arrayValue: [MessagePackValue]? { if case .array(let a) = self { return a }; return nil }
    public var mapValue: [String: MessagePackValue]? { if case .map(let m) = self { return m }; return nil }

    public var intValue: Int? {
        switch self {
        case .int(let i): Int(i)
        case .uint(let u): Int(exactly: u)
        case .double(let d): Int(exactly: d.rounded())
        default: nil
        }
    }
    public var doubleValue: Double? {
        switch self {
        case .double(let d): d
        case .int(let i): Double(i)
        case .uint(let u): Double(u)
        default: nil
        }
    }
    public subscript(_ key: String) -> MessagePackValue? { mapValue?[key] }
}

public struct MessagePack {

    public static func decode(_ data: Data) throws -> MessagePackValue {
        var r = Reader(bytes: [UInt8](data))
        return try r.value()
    }
    public static func decode(_ bytes: [UInt8]) throws -> MessagePackValue {
        var r = Reader(bytes: bytes)
        return try r.value()
    }

    struct Reader {
        let bytes: [UInt8]
        var i = 0

        mutating func byte() throws -> UInt8 {
            guard i < bytes.count else { throw MessagePackError.truncated(at: i) }
            defer { i += 1 }
            return bytes[i]
        }
        mutating func uint(_ n: Int) throws -> UInt64 {
            guard i + n <= bytes.count else { throw MessagePackError.truncated(at: i) }
            var v: UInt64 = 0
            for k in 0..<n { v = (v << 8) | UInt64(bytes[i + k]) }   // big-endian
            i += n
            return v
        }
        mutating func slice(_ n: Int) throws -> [UInt8] {
            guard i + n <= bytes.count else { throw MessagePackError.truncated(at: i) }
            defer { i += n }
            return Array(bytes[i..<(i + n)])
        }
        mutating func text(_ n: Int) throws -> String {
            let at = i
            let raw = try slice(n)
            guard let s = String(bytes: raw, encoding: .utf8) else {
                throw MessagePackError.notUTF8(at: at)
            }
            return s
        }
        mutating func array(_ n: Int) throws -> MessagePackValue {
            var out = [MessagePackValue](); out.reserveCapacity(n)
            for _ in 0..<n { out.append(try value()) }
            return .array(out)
        }
        mutating func map(_ n: Int) throws -> MessagePackValue {
            var out = [String: MessagePackValue](minimumCapacity: n)
            for _ in 0..<n {
                // BinaryCIF only ever uses string keys.
                let k = try value()
                let v = try value()
                if let ks = k.stringValue { out[ks] = v }
            }
            return .map(out)
        }

        mutating func value() throws -> MessagePackValue {
            let at = i
            let t = try byte()
            switch t {
            case 0x00...0x7F: return .uint(UInt64(t))                 // positive fixint
            case 0xE0...0xFF: return .int(Int64(Int8(bitPattern: t))) // negative fixint
            case 0x80...0x8F: return try map(Int(t & 0x0F))           // fixmap
            case 0x90...0x9F: return try array(Int(t & 0x0F))         // fixarray
            case 0xA0...0xBF: return .string(try text(Int(t & 0x1F))) // fixstr
            case 0xC0: return .nil_
            case 0xC2: return .bool(false)
            case 0xC3: return .bool(true)
            case 0xC4: return .binary(try slice(Int(try uint(1))))    // bin 8
            case 0xC5: return .binary(try slice(Int(try uint(2))))    // bin 16
            case 0xC6: return .binary(try slice(Int(try uint(4))))    // bin 32
            case 0xCA:                                               // float 32
                return .double(Double(Float(bitPattern: UInt32(try uint(4)))))
            case 0xCB:                                               // float 64
                return .double(Double(bitPattern: try uint(8)))
            case 0xCC: return .uint(try uint(1))
            case 0xCD: return .uint(try uint(2))
            case 0xCE: return .uint(try uint(4))
            case 0xCF: return .uint(try uint(8))
            case 0xD0: return .int(Int64(Int8(bitPattern: UInt8(try uint(1)))))
            case 0xD1: return .int(Int64(Int16(bitPattern: UInt16(try uint(2)))))
            case 0xD2: return .int(Int64(Int32(bitPattern: UInt32(try uint(4)))))
            case 0xD3: return .int(Int64(bitPattern: try uint(8)))
            case 0xD9: return .string(try text(Int(try uint(1))))     // str 8
            case 0xDA: return .string(try text(Int(try uint(2))))     // str 16
            case 0xDB: return .string(try text(Int(try uint(4))))     // str 32
            case 0xDC: return try array(Int(try uint(2)))             // array 16
            case 0xDD: return try array(Int(try uint(4)))             // array 32
            case 0xDE: return try map(Int(try uint(2)))               // map 16
            case 0xDF: return try map(Int(try uint(4)))               // map 32
            default: throw MessagePackError.unsupportedTag(t, at: at)
            }
        }
    }
}

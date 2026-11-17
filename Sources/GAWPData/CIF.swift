// CIF 1.1 tokenizer and document model.
//
// Hand-written rather than regex-driven because mmCIF has four quoting forms
// that a regex pass gets subtly wrong, and because the reader is on the file-open
// path: `DATASOURCES.md` wants a 2 GB trajectory open without a stall, so the
// tokenizer walks UTF-8 bytes once and never materialises an intermediate
// string it does not keep.
//
// Scope per `BUILD.md` 1.9: enough CIF to read the wwPDB dictionary faithfully —
// data blocks, loops, key/value categories, all quoting forms, and the two null
// markers. Save frames (DDL2 dictionaries) are out of scope and are skipped.

import Foundation

public enum CIFError: Error, CustomStringConvertible, Equatable {
    case unterminatedQuote(line: Int)
    case unterminatedTextField(line: Int)
    case loopWithNoTags(line: Int)
    case loopRaggedRow(category: String, expected: Int, got: Int, line: Int)
    case valueBeforeTag(line: Int)
    case noDataBlock

    public var description: String {
        switch self {
        case .unterminatedQuote(let l):     "unterminated quoted value at line \(l)"
        case .unterminatedTextField(let l): "unterminated semicolon text field starting at line \(l)"
        case .loopWithNoTags(let l):        "loop_ with no tags at line \(l)"
        case .loopRaggedRow(let c, let e, let g, let l):
            "loop \(c) expected a multiple of \(e) values, got a row of \(g) at line \(l)"
        case .valueBeforeTag(let l):        "value with no preceding tag at line \(l)"
        case .noDataBlock:                  "file contains no data_ block"
        }
    }
}

/// A CIF value. `.inapplicable` is `.` and `.unknown` is `?`; conflating either
/// with the empty string loses real information — an unobserved residue is `?`,
/// a residue genuinely named "" is a corrupt file.
public enum CIFValue: Equatable, Sendable {
    case text(String)
    case inapplicable
    case unknown

    public var string: String? {
        if case .text(let s) = self { return s }
        return nil
    }
    /// Treats both null markers as absent, which is what most call sites want.
    public var isNull: Bool { self != .text(self.string ?? "\u{0}") }
    public var int: Int? { string.flatMap { Int($0) } }
    public var double: Double? { string.flatMap { Double($0) } }
    public var float: Float? { string.flatMap { Float($0) } }
}

enum CIFToken {
    case tag(String)            // _category.item
    case value(CIFValue)
    case loopStart
    case dataBlock(String)
    case saveFrame(String?)     // skipped, but must be recognised to skip correctly
}

struct CIFTokenizer {
    private let bytes: [UInt8]
    private var i = 0
    private(set) var line = 1

    init(_ data: Data) { self.bytes = [UInt8](data) }
    init(_ text: String) { self.bytes = [UInt8](text.utf8) }

    private func isSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D }

    private mutating func skipSpaceAndComments() {
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x0A { line += 1; i += 1 }
            else if isSpace(b) { i += 1 }
            else if b == 0x23 {                     // '#'
                while i < bytes.count, bytes[i] != 0x0A { i += 1 }
            } else { return }
        }
    }

    private var atLineStart: Bool {
        i == 0 || bytes[i - 1] == 0x0A
    }

    mutating func next() throws -> CIFToken? {
        skipSpaceAndComments()
        guard i < bytes.count else { return nil }

        // Semicolon text field: only when the ';' is the first byte of a line.
        if bytes[i] == 0x3B, atLineStart {
            let startLine = line
            i += 1
            var out = [UInt8]()
            while true {
                guard i < bytes.count else { throw CIFError.unterminatedTextField(line: startLine) }
                if bytes[i] == 0x0A {
                    line += 1; i += 1
                    // A ';' opening the next line closes the field.
                    if i < bytes.count, bytes[i] == 0x3B { i += 1; break }
                    out.append(0x0A)
                } else {
                    out.append(bytes[i]); i += 1
                }
            }
            // Leading newline is part of the delimiter, trailing one is too.
            var s = String(decoding: out, as: UTF8.self)
            if s.hasPrefix("\n") { s.removeFirst() }
            if s.hasSuffix("\n") { s.removeLast() }
            return .value(.text(s))
        }

        // Quoted value. The closing quote must be followed by whitespace or EOF,
        // so an apostrophe inside a word (5'-ATP) does not terminate it.
        if bytes[i] == 0x27 || bytes[i] == 0x22 {
            let quote = bytes[i]
            let startLine = line
            i += 1
            var out = [UInt8]()
            while true {
                guard i < bytes.count else { throw CIFError.unterminatedQuote(line: startLine) }
                if bytes[i] == quote, i + 1 >= bytes.count || isSpace(bytes[i + 1]) {
                    i += 1
                    return .value(.text(String(decoding: out, as: UTF8.self)))
                }
                if bytes[i] == 0x0A { line += 1 }
                out.append(bytes[i]); i += 1
            }
        }

        // Bare token.
        let start = i
        while i < bytes.count, !isSpace(bytes[i]) { i += 1 }
        let raw = String(decoding: bytes[start..<i], as: UTF8.self)

        if raw.hasPrefix("_") { return .tag(raw) }
        let lower = raw.lowercased()
        if lower == "loop_" { return .loopStart }
        if lower.hasPrefix("data_") { return .dataBlock(String(raw.dropFirst(5))) }
        if lower.hasPrefix("save_") {
            let n = String(raw.dropFirst(5))
            return .saveFrame(n.isEmpty ? nil : n)
        }
        if raw == "." { return .value(.inapplicable) }
        if raw == "?" { return .value(.unknown) }
        return .value(.text(raw))
    }
}

/// One CIF category, stored column-major. Key/value categories and `loop_`
/// categories collapse to the same shape — a key/value category is simply a
/// loop with one row — so call sites never branch on which form the file used.
public struct CIFCategory: Sendable {
    public let name: String
    public private(set) var columns: [String: [CIFValue]]
    public private(set) var rowCount: Int

    init(name: String, columns: [String: [CIFValue]], rowCount: Int) {
        self.name = name; self.columns = columns; self.rowCount = rowCount
    }

    public func column(_ item: String) -> [CIFValue]? { columns[item] }
    public var items: [String] { columns.keys.sorted() }

    /// Value at a row, or nil when the item is absent from this file. Callers
    /// must tolerate nil: mmCIF items are optional far more often than the
    /// dictionary suggests.
    public func value(_ item: String, _ row: Int) -> CIFValue? {
        guard let c = columns[item], row < c.count else { return nil }
        return c[row]
    }
    public func string(_ item: String, _ row: Int) -> String? { value(item, row)?.string }
    public func int(_ item: String, _ row: Int) -> Int? { value(item, row)?.int }
    public func float(_ item: String, _ row: Int) -> Float? { value(item, row)?.float }
}

public struct CIFDataBlock: Sendable {
    public let name: String
    public private(set) var categories: [String: CIFCategory]
    public subscript(_ category: String) -> CIFCategory? { categories[category] }

    init(name: String, categories: [String: CIFCategory]) {
        self.name = name; self.categories = categories
    }
}

public struct CIFDocument: Sendable {
    public let blocks: [CIFDataBlock]
    public var first: CIFDataBlock { blocks[0] }

    public static func parse(_ data: Data) throws -> CIFDocument {
        return try parse(CIFTokenizer(data))
    }
    public static func parse(_ text: String) throws -> CIFDocument {
        return try parse(CIFTokenizer(text))
    }

    private static func split(_ tag: String) -> (category: String, item: String) {
        // "_atom_site.Cartn_x" -> ("atom_site", "Cartn_x"). A tag with no dot is
        // a CIF 1.0 flat name; treat the whole thing as its own category.
        let body = tag.dropFirst()
        guard let dot = body.firstIndex(of: ".") else { return (String(body), "") }
        return (String(body[body.startIndex..<dot]), String(body[body.index(after: dot)...]))
    }

    private static func parse(_ tokenizer: CIFTokenizer) throws -> CIFDocument {
        var tk = tokenizer
        var blocks: [CIFDataBlock] = []
        var blockName: String? = nil
        var cats: [String: [String: [CIFValue]]] = [:]
        var rows: [String: Int] = [:]
        var inSaveFrame = false
        // One slot of pushback. A loop body ends at the first non-value token,
        // and that token can be anything — including another `loop_`, which is
        // the common case in mmCIF. It must be re-dispatched, not discarded.
        var pushback: CIFToken? = nil

        func nextToken() throws -> CIFToken? {
            if let p = pushback { pushback = nil; return p }
            return try tk.next()
        }

        func flush() {
            guard let n = blockName else { return }
            var built: [String: CIFCategory] = [:]
            for (cat, cols) in cats {
                built[cat] = CIFCategory(name: cat, columns: cols, rowCount: rows[cat] ?? 0)
            }
            blocks.append(CIFDataBlock(name: n, categories: built))
            cats = [:]; rows = [:]
        }

        var pendingTag: (category: String, item: String)? = nil

        while let tok = try nextToken() {
            switch tok {
            case .dataBlock(let n):
                flush(); blockName = n; inSaveFrame = false; pendingTag = nil

            case .saveFrame(let n):
                // save_NAME opens a DDL2 frame, bare save_ closes it. Dictionary
                // content is not structure content, so the body is skipped.
                inSaveFrame = (n != nil)

            case .loopStart:
                let startLine = tk.line
                var tags: [(category: String, item: String)] = []
                var values: [CIFValue] = []
                var trailing: CIFToken? = nil

                // Header: tags up to the first non-tag token.
                while let t = try nextToken() {
                    if case .tag(let g) = t { tags.append(split(g)) } else { trailing = t; break }
                }
                guard !tags.isEmpty else { throw CIFError.loopWithNoTags(line: startLine) }

                // Body: values up to the first non-value token.
                if let t = trailing, case .value(let v) = t {
                    values.append(v); trailing = nil
                }
                if trailing == nil {
                    while let t = try nextToken() {
                        if case .value(let v) = t { values.append(v) } else { trailing = t; break }
                    }
                }
                pushback = trailing

                guard values.count % tags.count == 0 else {
                    throw CIFError.loopRaggedRow(category: tags[0].category,
                                                 expected: tags.count,
                                                 got: values.count % tags.count,
                                                 line: tk.line)
                }
                guard !inSaveFrame else { continue }
                let n = values.count / tags.count
                for (c, tag) in tags.enumerated() {
                    var col = [CIFValue](); col.reserveCapacity(n)
                    for r in 0..<n { col.append(values[r * tags.count + c]) }
                    cats[tag.category, default: [:]][tag.item] = col
                    rows[tag.category] = n
                }

            case .tag(let g):
                pendingTag = split(g)

            case .value(let v):
                guard !inSaveFrame else { pendingTag = nil; continue }
                guard let tag = pendingTag else { throw CIFError.valueBeforeTag(line: tk.line) }
                cats[tag.category, default: [:]][tag.item] = [v]
                rows[tag.category] = 1
                pendingTag = nil
            }
        }
        flush()
        guard !blocks.isEmpty else { throw CIFError.noDataBlock }
        return CIFDocument(blocks: blocks)
    }
}

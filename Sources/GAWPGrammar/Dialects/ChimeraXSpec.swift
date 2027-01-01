import Foundation

// **ChimeraX'S TARGET SPECIFICATION, READ.**
//
// `#1/E:72@NZ` is a path — model, chain, residue, atom — with `,` lists
// and `-` ranges at each level; `&`, `|` and `~` combine them; `@<`, `:<`
// are zones; and a few dozen words (`protein`, `ligand`, `sel`, `helix`,
// an element symbol) are sets by themselves. `&` binds tighter than `|`.
struct ChimeraXSpec {
    private var t: [String]
    private(set) var i: Int

    /// A character only a specifier has was seen.
    private(set) var evidence = false
    /// Bare words that are not built in: user-defined names, or English.
    private(set) var unknownWords: [String] = []

    init(tokens: [String], from start: Int) {
        t = tokens
        i = start
    }

    /// Split a command line into tokens, keeping quoted strings whole and
    /// the specifier operators apart.
    static func tokens(_ line: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        func flush() { if !cur.isEmpty { out.append(cur); cur = "" } }
        let chars = Array(line)
        var k = 0
        while k < chars.count {
            let ch = chars[k]
            if let q = quote {
                cur.append(ch)
                if ch == q { quote = nil }
                k += 1
                continue
            }
            if ch == "\"" || (ch == "'" && cur.isEmpty) {
                quote = ch
                cur.append(ch)
            } else if ch == " " || ch == "\t" {
                flush()
            } else if ch == "(" || ch == ")" || ch == "&" || ch == "|" {
                flush()
                out.append(String(ch))
            } else if ch == "~", cur.isEmpty {
                out.append("~")
            } else if (ch == "@" || ch == ":" || ch == "/" || ch == "#"),
                      k + 1 < chars.count,
                      chars[k + 1] == "<" || chars[k + 1] == ">" {
                flush()
                out.append(String(ch) + String(chars[k + 1]))
                k += 1
            } else {
                cur.append(ch)
            }
            k += 1
        }
        flush()
        return out
    }

    private var cur: String? { i < t.count ? t[i] : nil }

    static let builtins: [String: FSel] = [
        "protein": .entity("the protein"),
        "nucleic": .entity("the nucleic acid"),
        "ligand": .entity("the ligand"),
        "ions": .entity("metals"),
        "solvent": .entity("the water"),
        "sel": .ref("the selection"),
        "helix": .entity("helices"),
        "strand": .entity("sheets"),
        "coil": .entity("loops"),
        "sidechain": .entity("sidechains"),
        "sideonly": .entity("sidechains"),
        "backbone": .entity("the backbone"),
        "mainchain": .entity("the backbone"),
        "disulfide": .entity("the disulfides"),
        "all": .all,
        "main": .or([.entity("the protein"), .entity("the nucleic acid")]),
    ]

    static let elements: Set<String> = [
        "C", "N", "O", "S", "P", "F", "Cl", "Br", "I", "Fe", "Mg", "Mn",
        "Zn", "Ca", "Na", "K", "Cu", "Ni", "Co", "Se",
    ]

    static func isSpecStart(_ tok: String) -> Bool {
        guard let f = tok.first else { return false }
        if tok == "~" || tok == "(" { return true }
        if "#/:@".contains(f), tok.count > 1,
           !(tok.count == 2 && (tok.last == "<" || tok.last == ">")) {
            return true
        }
        if builtins[tok] != nil { return true }
        if tok == "H" || elements.contains(tok) { return true }
        return false
    }

    /// Parse a specifier starting at `i`. Returns nil, consuming nothing,
    /// when what is there does not begin one.
    mutating func parse(allowNames: Bool = false) throws -> FSel? {
        guard let first = cur else { return nil }
        guard Self.isSpecStart(first) || (allowNames && Self.isName(first))
        else { return nil }
        return try union(allowNames: allowNames)
    }

    static func isName(_ tok: String) -> Bool {
        guard let f = tok.first, f.isLetter else { return false }
        return tok.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private mutating func union(allowNames: Bool) throws -> FSel {
        var parts = [try intersection(allowNames: allowNames)]
        while cur == "|" {
            i += 1
            evidence = true
            parts.append(try intersection(allowNames: true))
        }
        return parts.count == 1 ? parts[0] : .or(parts)
    }

    private mutating func intersection(allowNames: Bool) throws -> FSel {
        var parts = [try zone(allowNames: allowNames)]
        while cur == "&" {
            i += 1
            evidence = true
            parts.append(try zone(allowNames: true))
        }
        return parts.count == 1 ? parts[0] : .and(parts)
    }

    private mutating func zone(allowNames: Bool) throws -> FSel {
        var base = try unary(allowNames: allowNames)
        while let op = cur, op.count >= 2,
              let kind = op.first, "@:/#".contains(kind),
              op.dropFirst().first == "<" || op.dropFirst().first == ">" {
            let beyond = op.dropFirst().first == ">"
            var number = String(op.dropFirst(2))
            i += 1
            if number.isEmpty {
                guard let nxt = cur else {
                    throw ForeignRefusal(why: "the zone `\(op)` has no "
                        + "distance")
                }
                number = nxt
                i += 1
            }
            guard let d = Double(number), d >= 0 else {
                throw ForeignRefusal(why: "`\(number)` is not a zone "
                    + "distance")
            }
            guard kind == "@" || kind == ":" else {
                throw ForeignRefusal(why: "`\(op)` widens a zone to whole "
                    + "chains or models, and GAWP's distance filter stops "
                    + "at residues")
            }
            evidence = true
            let near = FSel.near(of: base, dist: d, whole: true,
                                 residues: kind == ":")
            base = beyond ? .not(near) : near
        }
        return base
    }

    private mutating func unary(allowNames: Bool) throws -> FSel {
        guard let tok = cur else {
            throw ForeignRefusal(why: "the specifier stops short")
        }
        if tok == "~" {
            i += 1
            evidence = true
            return .not(try unary(allowNames: true))
        }
        if tok == "(" {
            i += 1
            evidence = true
            let inner = try union(allowNames: true)
            guard cur == ")" else {
                throw ForeignRefusal(why: "a parenthesis is not closed")
            }
            i += 1
            return inner
        }
        i += 1
        if let f = tok.first, "#/:@".contains(f) {
            evidence = true
            return try Self.path(tok)
        }
        if let b = Self.builtins[tok] {
            if tok == "sel" { evidence = true }
            return b
        }
        if tok == "H" { return .entity("hydrogens") }
        if Self.elements.contains(tok) { return .elem([tok]) }
        guard allowNames, Self.isName(tok) else {
            throw ForeignRefusal(why: "`\(tok)` is not a ChimeraX "
                + "specifier GAWP reads")
        }
        unknownWords.append(tok)
        return .ref(tok)
    }

    /// One hierarchical token: `#1/E:72@NZ`, `:lys,arg@cb`, `@@bfactor>40`.
    static func path(_ tok: String) throws -> FSel {
        var parts: [FSel] = []
        let chars = Array(tok)
        var k = 0
        while k < chars.count {
            let level = chars[k]
            var doubled = false
            k += 1
            if k < chars.count, chars[k] == level, level == "@"
                || level == ":" || level == "#" {
                doubled = true
                k += 1
            }
            var value = ""
            while k < chars.count, !"#/:@".contains(chars[k]) {
                value.append(chars[k])
                k += 1
            }
            guard !value.isEmpty else {
                throw ForeignRefusal(why: "`\(tok)` has an empty level")
            }
            if doubled {
                parts.append(try attribute(value, level: level, in: tok))
                continue
            }
            let items = value.split(separator: ",").map(String.init)
            switch level {
            case "#":
                guard items.count == 1, let n = Int(value), n >= 1 else {
                    throw ForeignRefusal(why: "`#\(value)` names a "
                        + "submodel or several models; GAWP reads one "
                        + "model by its number")
                }
                parts.append(.model("model \(n)"))
            case "/":
                parts.append(.chain(items))
            case ":":
                let numeric = items.filter { $0.first?.isNumber == true }
                let named = items.filter { $0.first?.isNumber != true }
                var here: [FSel] = []
                if !numeric.isEmpty {
                    here.append(.resi(try PyMOLSelection.ranges(
                        numeric.joined(separator: ","), separator: ",")))
                }
                if !named.isEmpty { here.append(.resn(named)) }
                parts.append(here.count == 1 ? here[0] : .or(here))
            default:
                parts.append(.name(items))
            }
        }
        return parts.count == 1 ? parts[0] : .and(parts.reversed())
    }

    static func attribute(_ value: String, level: Character,
                          in tok: String) throws -> FSel {
        // `::num_atoms>=10`: the one residue attribute GAWP has a filter
        // for. Whole numbers, so `>=10` is `above 9` exactly — the filter
        // is strict — and not the rounding it is for a B-factor.
        if level == ":" {
            for op in [">=", "<=", ">", "<"] {
                guard let r = value.range(of: op) else { continue }
                guard value[value.startIndex..<r.lowerBound].lowercased()
                        == "num_atoms",
                      let n = Int(value[r.upperBound...]) else { break }
                let bound = op == ">=" ? n - 1 : (op == "<=" ? n + 1 : n)
                return .property("with atom count "
                    + (op.hasPrefix(">") ? "above" : "below") + " \(bound)")
            }
        }
        guard level == "@" else {
            throw ForeignRefusal(why: "`\(tok)` tests a residue or model "
                + "attribute, and GAWP's filters are on atoms (it reads "
                + "`::num_atoms>=10`)")
        }
        // `@@display`: the atoms that are drawn. GAWP's word for it is
        // what the script's hides have left; see `SelectionEngine.onShow`.
        if value.lowercased() == "display" {
            return .entity("the visible atoms")
        }
        for op in [">=", "<=", ">", "<"] {
            guard let r = value.range(of: op) else { continue }
            let key = value[value.startIndex..<r.lowerBound].lowercased()
            guard let v = Double(value[r.upperBound...]) else { break }
            let what: String
            switch key {
            case "bfactor": what = "B-factor"
            case "occupancy": what = "occupancy"
            default:
                throw ForeignRefusal(why: "`@@\(key)` is not an "
                    + "attribute GAWP filters on")
            }
            return .property("with \(what) "
                + (op.hasPrefix(">") ? "above" : "below") + " "
                + ForeignEmitter.number(v))
        }
        throw ForeignRefusal(why: "`@@\(value)` tests an attribute GAWP "
            + "does not filter on (it reads `@@bfactor>40` and "
            + "`@@occupancy<1`)")
    }
}

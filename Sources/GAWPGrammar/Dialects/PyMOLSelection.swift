import Foundation

// **PyMOL'S SELECTION ALGEBRA, READ.**
//
// The grammar here is PyMOL's, not GAWP's, and it is read generously:
// every selector on the Selection Algebra page and its dotted
// abbreviation, the `/object/segi/chain/resi/name` macro, `+` lists,
// ranges, `around`, `within … of`, `byres`.
//
// PRECEDENCE, which GRAMMAR.md §1 calls sin 5. This reader takes `not`
// tightest, then `and`, then `or`, and `byres` over everything to its
// right — and when a line mixes `and` with `or` and has no parentheses to
// say which was meant, `mixedWithoutParentheses` is set so the echo can
// say how it was read. GAWP's own sentence never has the question,
// because a union is spelled as two noun phrases.
struct PyMOLSelection {
    private var t: [String]
    private var i = 0

    /// A word only PyMOL uses was seen, so this is not English.
    private(set) var evidence = false
    private(set) var mixedWithoutParentheses = false
    private var sawAnd = false
    private var sawOr = false
    private var depth = 0

    private static let punctuation: Set<Character> = ["(", ")", "&", "|", "!"]

    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character?
        for ch in s {
            if let q = quote {
                cur.append(ch)
                if ch == q { quote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                // `C5'` is an atom name, not the start of a string.
                if ch == "'", !cur.isEmpty, cur.last != "+" {
                    cur.append(ch)
                    continue
                }
                quote = ch
                cur.append(ch)
                continue
            }
            if ch == " " || ch == "\t" {
                if !cur.isEmpty { out.append(cur); cur = "" }
            } else if punctuation.contains(ch) {
                if !cur.isEmpty { out.append(cur); cur = "" }
                out.append(String(ch))
            } else if ch == ">" || ch == "<" || ch == "=" {
                if !cur.isEmpty { out.append(cur); cur = "" }
                if let last = out.last, last == ">" || last == "<",
                   ch == "=" {
                    out[out.count - 1] = last + "="
                } else {
                    out.append(String(ch))
                }
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    init(_ s: String) { t = Self.tokens(s) }

    private var cur: String? { i < t.count ? t[i] : nil }
    private var low: String? { cur?.lowercased() }

    private mutating func next() throws -> String {
        guard let c = cur else {
            throw ForeignRefusal(why: "the selection stops short")
        }
        i += 1
        return c
    }

    /// Parse the whole string, or throw. nil when it is empty.
    static func parse(_ s: String) throws -> (FSel, PyMOLSelection)? {
        var p = PyMOLSelection(s)
        guard !p.t.isEmpty else { return nil }
        let sel = try p.expression()
        if let extra = p.cur {
            throw ForeignRefusal(
                why: "`\(extra)` is not a PyMOL selection word GAWP reads")
        }
        if p.sawAnd, p.sawOr, p.mixedAtTopLevel {
            p.mixedWithoutParentheses = true
        }
        return (sel, p)
    }

    private var mixedAtTopLevel = false

    private mutating func expression() throws -> FSel {
        if let l = low, ["byres", "br."].contains(l) {
            i += 1
            evidence = true
            return .byres(try expression())
        }
        if let l = low, Self.unreadableWideners[l] != nil {
            throw ForeignRefusal(why: "`\(l)` widens a selection to "
                + "\(Self.unreadableWideners[l]!), and GAWP has no filter "
                + "for that yet")
        }
        return try union()
    }

    private static let unreadableWideners: [String: String] = [
        "bychain": "whole chains", "bc.": "whole chains",
        "byobject": "whole objects", "bo.": "whole objects",
        "bymolecule": "whole molecules", "bm.": "whole molecules",
        "byfragment": "whole fragments", "bf.": "whole fragments",
        "bysegi": "whole segments", "bs.": "whole segments",
        "bycalpha": "alpha carbons", "bca.": "alpha carbons",
        "byring": "whole rings", "bycell": "the unit cell",
    ]

    private mutating func union() throws -> FSel {
        var parts = [try intersection()]
        var localAnd = sawAndHere
        while let l = low, l == "or" || l == "|" {
            i += 1
            sawOr = true
            sawAndHere = false
            parts.append(try intersection())
            localAnd = localAnd || sawAndHere
            if localAnd { mixedAtTopLevel = true }
        }
        return parts.count == 1 ? parts[0] : .or(parts)
    }

    private var sawAndHere = false

    private mutating func distance() throws -> Double {
        let w = try next()
        guard let d = Double(w), d >= 0 else {
            throw ForeignRefusal(why: "`\(w)` is not a distance")
        }
        return d
    }

    private mutating func intersection() throws -> FSel {
        var lhs = try unary()
        while let l = low {
            switch l {
            case "and", "&":
                i += 1
                sawAnd = true
                sawAndHere = true
                let rhs = try unary()
                if case .and(let parts) = lhs {
                    lhs = .and(parts + [rhs])
                } else {
                    lhs = .and([lhs, rhs])
                }
            case "around", "a.":
                i += 1
                evidence = true
                lhs = .near(of: lhs, dist: try distance(),
                            whole: false, residues: false)
            case "expand", "x.":
                i += 1
                evidence = true
                lhs = .near(of: lhs, dist: try distance(),
                            whole: true, residues: false)
            case "within", "w.", "near_to", "nto.", "beyond", "be.":
                i += 1
                let d = try distance()
                guard low == "of" else {
                    throw ForeignRefusal(why: "`\(l)` wants `of` after "
                        + "its distance")
                }
                i += 1
                let rhs = try intersectionOperand()
                var test: FSel = .near(of: rhs, dist: d,
                                       whole: !l.hasPrefix("n"),
                                       residues: false)
                if l.hasPrefix("be") { test = .not(test) }
                if lhs == .all {
                    lhs = test
                } else {
                    lhs = .and([lhs, test])
                }
            default:
                return lhs
            }
        }
        return lhs
    }

    /// What follows `within N of`: the rest of the conjunction.
    private mutating func intersectionOperand() throws -> FSel {
        var lhs = try unary()
        while let l = low, l == "and" || l == "&" {
            i += 1
            lhs = .and([lhs, try unary()])
        }
        return lhs
    }

    private mutating func unary() throws -> FSel {
        guard let l = low else {
            throw ForeignRefusal(why: "the selection stops short")
        }
        if l == "not" || l == "!" {
            i += 1
            return .not(try unary())
        }
        if l == "byres" || l == "br." {
            i += 1
            evidence = true
            return .byres(try unary())
        }
        if l == "(" {
            i += 1
            depth += 1
            let savedAnd = sawAndHere
            let savedMixed = mixedAtTopLevel
            sawAndHere = false
            let inner = try expression()
            // What is inside parentheses was said explicitly.
            mixedAtTopLevel = savedMixed
            sawAndHere = savedAnd
            guard cur == ")" else {
                throw ForeignRefusal(why: "a parenthesis is not closed")
            }
            i += 1
            depth -= 1
            evidence = true
            return inner
        }
        return try selector()
    }

    private static func items(_ s: String) -> [String] {
        s.split(separator: "+", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(
                in: CharacterSet(charactersIn: "\"'")) }
    }

    static func ranges(_ word: String,
                       separator: Character) throws -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for item in word.split(separator: separator) {
            let parts = item.split(separator: "-", maxSplits: 1,
                                   omittingEmptySubsequences: true)
            if item.hasPrefix("-") || parts.isEmpty {
                throw ForeignRefusal(why: "`\(word)` is a residue number "
                    + "GAWP does not read (negative, or with an "
                    + "insertion code)")
            }
            guard let a = Int(parts[0]),
                  let b = Int(parts.count == 2 ? parts[1] : parts[0]),
                  a <= b else {
                throw ForeignRefusal(why: "`\(word)` is a residue number "
                    + "GAWP does not read (negative, or with an "
                    + "insertion code)")
            }
            out.append(a...b)
        }
        guard !out.isEmpty else {
            throw ForeignRefusal(why: "`\(word)` names no residue")
        }
        return out
    }

    static func secondary(_ word: String) throws -> FSel {
        var kinds: [FSel] = []
        for item in items(word) {
            let e: String
            switch item.lowercased() {
            case "h": e = "helices"
            case "s": e = "sheets"
            case "l", "": e = "loops"
            default:
                throw ForeignRefusal(why: "`ss \(word)` names a secondary "
                    + "structure GAWP does not read")
            }
            if !kinds.contains(.entity(e)) { kinds.append(.entity(e)) }
        }
        return kinds.count == 1 ? kinds[0] : .or(kinds)
    }

    /// Words that are a set by themselves.
    static let keywords: [String: FSel] = [
        "all": .all, "*": .all, "everything": .all,
        "none": .none,
        // What the script's hides have left in the figure — read since
        // 2026-12-31; see `SelectionEngine.onShow`.
        "visible": .entity("the visible atoms"),
        "v.": .entity("the visible atoms"),
        "hydro": .entity("hydrogens"), "hydrogens": .entity("hydrogens"),
        "h.": .entity("hydrogens"),
        "hetatm": .entity("heteroatoms"), "het": .entity("heteroatoms"),
        "organic": .entity("the ligand"), "org.": .entity("the ligand"),
        "inorganic": .entity("metals"), "ino.": .entity("metals"),
        "metals": .entity("metals"),
        "solvent": .entity("the water"), "sol.": .entity("the water"),
        "polymer": .or([.entity("the protein"),
                        .entity("the nucleic acid")]),
        "pol.": .or([.entity("the protein"), .entity("the nucleic acid")]),
        "polymer.protein": .entity("the protein"),
        "polymer.nucleic": .entity("the nucleic acid"),
        "backbone": .entity("the backbone"), "bb.": .entity("the backbone"),
        "sidechain": .entity("sidechains"), "sc.": .entity("sidechains"),
        "sele": .ref("the selection"),
    ]

    /// Words that make a line PyMOL's rather than English.
    static let foreignKeywords: Set<String> = [
        "hydro", "h.", "hetatm", "organic", "org.", "inorganic", "ino.",
        // Not `polymer`: it is GAWP's own abbreviation for the protein
        // (`hide polymer`), and PyMOL means the nucleic acid as well.
        "sol.", "pol.", "polymer.protein", "polymer.nucleic",
        "bb.", "sc.", "sele",
    ]

    static let unreadable: [String: String] = [
        "id": "atom serial numbers", "index": "atom indices",
        "rank": "atom ranks", "segi": "segment identifiers",
        "s.": "segment identifiers", "alt": "alternate locations",
        "flag": "atom flags", "state": "object states",
        "rep": "what is drawn", "color": "atom colours",
        "pepseq": "sequence patterns", "ps.": "sequence patterns",
        "partial_charge": "partial charges", "pc.": "partial charges",
        "formal_charge": "formal charges", "fc.": "formal charges",
        "text_type": "force-field types", "numeric_type": "force-field types",
        "stereo": "stereo labels", "p.": "atom properties",
        "enabled": "which objects are enabled",
        "present": "atoms with coordinates in this state",
        "first": "the first atom of a set", "last": "the last atom of a set",
        "guide": "guide atoms", "center": "the pseudo-atom at the centre",
        "origin": "the pseudo-atom at the origin",
        "bonded": "atoms with bonds", "fixed": "fixed atoms",
        "restrained": "restrained atoms", "masked": "masked atoms",
        "protected": "protected atoms",
        "pk1": "picked atoms", "pk2": "picked atoms",
        "lb": "picked atoms", "rb": "picked atoms",
    ]

    private mutating func selector() throws -> FSel {
        let word = try next()
        let l = word.lowercased()
        switch l {
        case "resn", "r.", "resname":
            evidence = true
            return .resn(Self.items(try next()))
        case "resi", "i.", "resid", "resident":
            evidence = true
            return .resi(try Self.ranges(try next(), separator: "+"))
        case "chain", "c.":
            if l == "c." { evidence = true }
            return .chain(Self.items(try next()))
        case "name", "n.":
            evidence = true
            return .name(Self.items(try next()))
        case "elem", "e.", "symbol", "element":
            evidence = true
            return .elem(Self.items(try next()))
        case "alt":
            // **`alt A+""` IS `conformer A`**, 2027-01-01: the atoms
            // labelled A and the ones every conformer shares, which is
            // how PyMOL writes "one whole copy of the molecule" and is
            // exactly GAWP's noun — 637 of 1EJG's 843 atoms either way.
            // `alt A` alone is the 175 labelled atoms and nothing that
            // joins them up; GAWP has no noun for that, and says so
            // rather than answer with the 637.
            evidence = true
            let value = try next()
            let parts = value.split(separator: "+",
                                    omittingEmptySubsequences: false)
                .map { $0.filter { $0 != "\"" && $0 != "'" } }
            let letters = parts.filter { !$0.isEmpty }
            guard letters.count == 1, parts.count == 2,
                  letters[0].count == 1, letters[0].allSatisfy(\.isLetter)
            else {
                throw ForeignRefusal(why: "`alt \(value)` selects by "
                    + "alternate locations, and GAWP selects a whole "
                    + "conformer — the labelled atoms and the ones every "
                    + "conformer shares — which PyMOL writes `alt A+\"\"` "
                    + "and GAWP `conformer A`")
            }
            return .entity("conformer \(letters[0].uppercased())")
        case "ss":
            evidence = true
            return try Self.secondary(try next())
        case "model", "m.", "object":
            // **`model 12` IS GAWP'S OWN SENTENCE.** A number after
            // `model` is the twelfth model of an NMR ensemble in GAWP and
            // an object called "12" in PyMOL. Read as PyMOL, `select model
            // 12` became `select 12`, which is residue 12: the line
            // round-tripped to a different selection. A number is
            // therefore not evidence that the line is PyMOL's; an object
            // NAME still is.
            let name = try next()
            if l != "model" || !name.allSatisfy(\.isNumber) {
                evidence = true
            }
            return .model(name)
        case "b", "q":
            let op = try next()
            let v = try next()
            guard let value = Double(v), [">", "<", ">=", "<="].contains(op)
            else {
                throw ForeignRefusal(why: "`\(l) \(op) \(v)` is not a "
                    + "comparison GAWP reads")
            }
            evidence = true
            let what = l == "b" ? "B-factor" : "occupancy"
            let how = op.hasPrefix(">") ? "above" : "below"
            return .property("with \(what) \(how) "
                             + ForeignEmitter.number(value))
        case "bound_to", "bto.", "neighbor", "nbr.":
            evidence = true
            let inner = try unary()
            // Bonded is a covalent radius away; 2 Å is past every bond to
            // a first-row atom and short of every contact.
            return .near(of: inner, dist: 2, whole: l.hasPrefix("b"),
                         residues: false)
        case "donors", "don.":
            evidence = true
            return .entity("the donors")
        case "acceptors", "acc.":
            evidence = true
            return .entity("the acceptors")
        default:
            break
        }
        if let k = Self.keywords[l] {
            if Self.foreignKeywords.contains(l) { evidence = true }
            return k
        }
        if let what = Self.unreadable[l] {
            throw ForeignRefusal(why: "`\(l)` selects by \(what), which "
                + "GAWP does not select by")
        }
        if word.contains("/") {
            evidence = true
            return try Self.macro(word)
        }
        guard word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_"
                                || $0 == "-" || $0 == "." }) else {
            throw ForeignRefusal(
                why: "`\(word)` is not a PyMOL selection word GAWP reads")
        }
        return .ref(word)
    }

    /// `/object/segi/chain/resi/name`, or the right-aligned short form
    /// `chain/resi/name`.
    static func macro(_ word: String) throws -> FSel {
        guard word.allSatisfy({ $0.isLetter || $0.isNumber
                                || "/+-_'`*.".contains($0) }) else {
            throw ForeignRefusal(
                why: "`\(word)` is not a PyMOL selection macro")
        }
        var fields = word.split(separator: "/",
                                omittingEmptySubsequences: false)
            .map(String.init)
        var object = "", chain = "", resi = "", name = ""
        if word.hasPrefix("/") {
            fields.removeFirst()
            // `/E` is ChimeraX's chain E far more often than a PyMOL
            // object called E, and the two cannot both be right.
            if fields.count == 1, fields[0].count <= 2 {
                throw ForeignRefusal(why: "`\(word)` is one short field "
                    + "after a slash: a chain in ChimeraX, an object in "
                    + "PyMOL. Say `chain \(fields[0])`.")
            }
            while fields.count < 5 { fields.append("") }
            guard fields.count == 5, fields[1].isEmpty else {
                throw ForeignRefusal(why: "`\(word)` has a segment "
                    + "identifier or too many fields")
            }
            object = fields[0]; chain = fields[2]
            resi = fields[3]; name = fields[4]
        } else {
            guard fields.count <= 3 else {
                throw ForeignRefusal(why: "`\(word)` has too many fields "
                    + "for a macro without a leading slash")
            }
            // Right-aligned on the atom name: `E/72/CA`, `72/CA`.
            while fields.count < 3 { fields.insert("", at: 0) }
            chain = fields[0]; resi = fields[1]; name = fields[2]
        }
        var parts: [FSel] = []
        if !name.isEmpty { parts.append(.name(items(name))) }
        if !resi.isEmpty {
            // `LYS`72` is residue name and number together.
            let bits = resi.split(separator: "`").map(String.init)
            if bits.count == 2 {
                parts.append(.resi(try ranges(bits[1], separator: "+")))
                parts.append(.resn([bits[0]]))
            } else if resi.first?.isNumber == true {
                parts.append(.resi(try ranges(resi, separator: "+")))
            } else {
                parts.append(.resn(items(resi)))
            }
        }
        if !chain.isEmpty { parts.append(.chain(items(chain))) }
        if !object.isEmpty { parts.append(.model(object)) }
        guard !parts.isEmpty else {
            throw ForeignRefusal(why: "`\(word)` names nothing")
        }
        return parts.count == 1 ? parts[0] : .and(parts)
    }
}

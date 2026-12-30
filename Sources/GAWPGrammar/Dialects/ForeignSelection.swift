import Foundation

// **A SELECTION IN SOMEBODY ELSE'S ALGEBRA, AS A TREE.**
//
// PyMOL writes `byres (polymer.protein within 5 of (resn ATP and not elem
// H))`; ChimeraX writes `/E:72@NZ` and `:ATP :< 5`. GRAMMAR.md §1 lists
// what is wrong with both as things to TYPE, and §5.2 bans their booleans
// from GAWP's own sentences. Neither is a reason to refuse to READ them:
// a structural biologist's hands already know these, and §10 planned the
// PyMOL reader as the first escape hatch.
//
// So both dialects parse into this one tree, and one emitter turns the
// tree into GAWP's noun phrases:
//
//   - a conjunction of tests is ONE noun phrase — a head and its filters,
//     which is what §5.1's juxtaposition already means;
//   - a union is §5's `and` between object phrases;
//   - anything deeper — a union inside `within … of`, a by-residue
//     expansion of an atom-level test — is a NAMED STEP, exactly as §5.2
//     prescribes: `select …` first, and the next sentence says
//     `the selection`.
//
// Nothing here executes. The output is text, the text goes through the
// ordinary parser, and what the user sees echoed and what the script
// records is GAWP's sentence, never the foreign line.

/// A foreign selection expression.
indirect enum FSel: Equatable, Sendable {
    case all
    case none
    case chain([String])
    case resn([String])
    case resi([ClosedRange<Int>])
    case name([String])
    case elem([String])
    /// A GAWP entity or flag taken whole: `the protein`, `helices`.
    case entity(String)
    /// A name the foreign line used for a set it defined.
    case ref(String)
    /// A whole loaded structure, by GAWP's name for it: `1atp`, `model 2`.
    case model(String)
    /// A trailing filter taken whole: `with B-factor above 40`.
    case property(String)
    case and([FSel])
    case or([FSel])
    case not(FSel)
    /// Atoms (or whole residues) within `dist` of `of`. `whole` says the
    /// reference set itself is included, which is ChimeraX's zone and
    /// PyMOL's `within`; PyMOL's `around` leaves it out.
    case near(of: FSel, dist: Double, whole: Bool, residues: Bool)
    case byres(FSel)
}

/// What the emitter could not say, in words fit to show the user.
struct ForeignRefusal: Error, Equatable {
    let why: String
}

/// A selection rendered for GAWP: sentences that must run first, and the
/// noun phrase that then names the set.
struct Emitted: Equatable {
    var steps: [String] = []
    var phrase: String
}

enum ForeignEmitter {

    // MARK: normal form

    /// One test, possibly negated.
    struct Literal: Equatable {
        var negated = false
        var test: FSel
    }

    /// Tests that must all hold. `residues` widens the result to whole
    /// residues (PyMOL's `byres`).
    struct Conjunct: Equatable {
        var literals: [Literal]
        var residues = false
    }

    static let limit = 6

    /// Disjunctive normal form, or nil when the expression is too deep to
    /// flatten into a handful of noun phrases.
    static func dnf(_ s: FSel, negated: Bool = false) -> [Conjunct]? {
        switch s {
        case .and(let parts), .or(let parts):
            let isAnd: Bool
            if case .and = s { isAnd = !negated } else { isAnd = negated }
            var acc: [Conjunct] = isAnd ? [Conjunct(literals: [])] : []
            for p in parts {
                guard let d = dnf(p, negated: negated) else { return nil }
                if isAnd {
                    var next: [Conjunct] = []
                    for a in acc {
                        for b in d {
                            // A by-residue widening applies to its own
                            // operand, not to what it is intersected with.
                            if b.residues, !a.literals.isEmpty { return nil }
                            if a.residues, !b.literals.isEmpty { return nil }
                            next.append(Conjunct(
                                literals: a.literals + b.literals,
                                residues: a.residues || b.residues))
                        }
                    }
                    acc = next
                } else {
                    acc += d
                }
                if acc.count > limit { return nil }
            }
            return acc
        case .not(let inner):
            return dnf(inner, negated: !negated)
        case .byres(let inner):
            if negated { return nil }
            guard let d = dnf(inner), d.count == 1 else { return nil }
            return [Conjunct(literals: d[0].literals, residues: true)]
        case .resi(let ranges) where ranges.count > 1 && !negated
                && !ranges.allSatisfy({ $0.count == 1 }):
            // `50,70-85` is two tests joined by OR; a phrase holds one.
            return ranges.map {
                Conjunct(literals: [Literal(test: .resi([$0]))])
            }
        case .all:
            return negated ? [Conjunct(literals: [Literal(test: .none)])]
                           : [Conjunct(literals: [])]
        default:
            return [Conjunct(literals: [Literal(negated: negated, test: s)])]
        }
    }

    // MARK: phrases

    static let water: Set<String> = ["HOH", "WAT", "H2O", "DOD", "SOL"]
    static let polymerCodes: Set<String> = [
        "ALA", "ARG", "ASN", "ASP", "CYS", "GLN", "GLU", "GLY", "HIS",
        "ILE", "LEU", "LYS", "MET", "PHE", "PRO", "SER", "THR", "TRP",
        "TYR", "VAL", "MSE", "SEC", "PYL",
        "A", "C", "G", "U", "T", "DA", "DC", "DG", "DT", "DU",
    ]

    static func list(_ items: [String]) -> String {
        items.joined(separator: ", ")
    }

    static func number(_ d: Double) -> String {
        d == d.rounded() ? String(Int(d)) : String(d)
    }

    static func resnPhrase(_ codes: [String]) -> String {
        let up = codes.map { $0.uppercased() }
        if up.allSatisfy(water.contains) { return "the water" }
        if up.count == 1, !polymerCodes.contains(up[0]) { return up[0] }
        return "residues named " + list(up)
    }

    static func resiPhrase(_ ranges: [ClosedRange<Int>]) -> String {
        if ranges.count == 1 {
            let r = ranges[0]
            return r.count == 1 ? "residue \(r.lowerBound)"
                : "residues from \(r.lowerBound) to \(r.upperBound)"
        }
        return "residues " + list(ranges.map { String($0.lowerBound) })
    }

    static func chainPhrase(_ ids: [String]) -> String {
        ids.count == 1 ? "chain \(ids[0])"
            : "chains " + ids.dropLast().joined(separator: ", ")
                + " and " + ids[ids.count - 1]
    }

    /// The phrase for a single un-negated test standing alone.
    static func simple(_ t: FSel) -> String? {
        switch t {
        case .all: return "everything"
        case .chain(let c): return chainPhrase(c)
        case .resn(let n): return resnPhrase(n)
        case .resi(let r): return resiPhrase(r)
        case .name(let n):
            return "atoms named " + list(n.map { $0.uppercased() })
        case .elem(let e): return "atoms of element " + list(e.map(symbol))
        case .entity(let e): return e
        case .ref(let r): return r
        case .model(let m): return m
        default: return nil
        }
    }

    static func symbol(_ e: String) -> String {
        guard let f = e.first else { return e }
        return String(f).uppercased() + e.dropFirst().lowercased()
    }

    /// How fine a test is: the finest one present is the head of the
    /// phrase, and the coarser ones scope it.
    static func rank(_ t: FSel) -> Int {
        switch t {
        case .name: return 0
        case .elem: return 1
        case .resi: return 2
        case .resn: return 3
        case .entity: return 4
        case .chain: return 5
        case .ref: return 6
        case .model: return 7
        default: return 9
        }
    }

    static func isAtomLevel(_ t: FSel) -> Bool { rank(t) <= 1 }

    /// Render one conjunct. `steps` collects sentences that must run
    /// first; at most one, because the only anonymous register GAWP has is
    /// `the selection`.
    static func phrase(_ c: Conjunct,
                       steps: inout [String]) throws -> String {
        func isNear(_ t: FSel) -> Bool {
            if case .near = t { return true }
            return false
        }
        func isProperty(_ t: FSel) -> Bool {
            if case .property = t { return true }
            return false
        }
        var positives = c.literals.filter {
            !$0.negated && !isNear($0.test) && !isProperty($0.test)
        }.map(\.test)
        if positives.contains(.none) {
            throw ForeignRefusal(why: "it selects nothing by construction")
        }
        positives.sort { rank($0) < rank($1) }
        let nears = c.literals.filter { isNear($0.test) }
        let properties = c.literals.filter { isProperty($0.test) }
        let negatives = c.literals.filter {
            $0.negated && !isNear($0.test) && !isProperty($0.test)
        }

        var wantResidues = c.residues
        for n in nears where !n.negated {
            if case .near(_, _, _, let residues) = n.test, residues {
                wantResidues = true
            }
        }
        // `not named O` is a test on atoms, so the phrase must be about
        // atoms: `atoms in CYS not named O`.
        let atomNegative = negatives.contains { isAtomLevel($0.test) }
        if wantResidues, atomNegative
            || positives.first.map(isAtomLevel) == true {
            throw ForeignRefusal(why:
                "it widens an atom-name test to whole residues, which "
                + "is two steps in GAWP: select the atoms, then "
                + "`select residues touching the selection`")
        }

        var out: String
        var scopes = positives
        if atomNegative, positives.first.map(isAtomLevel) != true {
            out = "atoms"
        } else if let head = positives.first {
            guard let h = simple(head) else {
                throw ForeignRefusal(why: "GAWP has no phrase for part of it")
            }
            out = h
            scopes.removeFirst()
        } else {
            out = wantResidues ? "residues" : "atoms"
        }
        for scope in scopes {
            guard let s = simple(scope) else {
                throw ForeignRefusal(why: "GAWP has no phrase for part of it")
            }
            if case .model = scope {
                out += " of " + s
            } else if case .resn(let codes) = scope, codes.count == 1,
                      !water.contains(codes[0].uppercased()) {
                out += " in " + codes[0].uppercased()
            } else if case .resi(let rs) = scope, rs.count == 1,
                      rs[0].count > 1 {
                // A scope is a name and cannot carry a clause, but a
                // range is a filter of its own and sits flat.
                out += " from \(rs[0].lowerBound) to \(rs[0].upperBound)"
            } else {
                out += " in " + s
            }
        }
        for p in properties {
            guard case .property(var text) = p.test else { continue }
            if p.negated {
                text = text.contains(" above ")
                    ? text.replacingOccurrences(of: " above ", with: " below ")
                    : text.replacingOccurrences(of: " below ", with: " above ")
            }
            out += " " + text
        }
        for n in nears {
            guard case .near(let of, let dist, let whole, _) = n.test else {
                continue
            }
            let target = try target(of, steps: &steps)
            if n.negated {
                out += " more than \(number(dist)) Å from \(target)"
            } else {
                out += " within \(number(dist)) Å of \(target)"
                if !whole { out += " not in \(target)" }
            }
        }
        for n in negatives {
            switch n.test {
            case .entity("hydrogens"):
                out += " without hydrogens"
            case .name(let names):
                for x in names { out += " not named " + x.uppercased() }
            case .elem(let es):
                for x in es {
                    out += symbol(x) == "H" ? " without hydrogens"
                        : " not of element " + symbol(x)
                }
            case .resn(let codes):
                for x in codes {
                    out += water.contains(x.uppercased())
                        ? " not in the water" : " not in " + x.uppercased()
                }
            case .resi(let ranges):
                for r in ranges {
                    guard r.count == 1 else {
                        throw ForeignRefusal(why: "it excludes a range of "
                            + "residue numbers, which GAWP says in two "
                            + "steps: select the range, `call that` "
                            + "something, and write `not in` the name")
                    }
                    out += " not in residue \(r.lowerBound)"
                }
            case .chain(let ids):
                for x in ids { out += " not in chain " + x }
            case .model(let m):
                out += " not of " + m
            default:
                guard let s = simple(n.test) else {
                    throw ForeignRefusal(
                        why: "GAWP has no phrase for part of it")
                }
                out += " not in " + s
            }
        }
        return out
    }

    /// The reference set of a distance test. A single plain test is said
    /// in place; anything else is selected first.
    static func target(_ s: FSel, steps: inout [String]) throws -> String {
        if let d = dnf(s), d.count == 1, d[0].literals.count == 1,
           !d[0].literals[0].negated, !d[0].residues,
           let p = simple(d[0].literals[0].test) {
            return p
        }
        guard steps.isEmpty else {
            throw ForeignRefusal(why:
                "it nests two compound selections, and GAWP names one "
                + "step at a time: select the inner set, `call that` "
                + "something, and use the name")
        }
        var inner: [String] = []
        let e = try emit(s, steps: &inner)
        guard inner.isEmpty else {
            throw ForeignRefusal(why:
                "it nests two compound selections, and GAWP names one "
                + "step at a time: select the inner set, `call that` "
                + "something, and use the name")
        }
        steps.append("select " + e)
        return "the selection"
    }

    static func emit(_ s: FSel, steps: inout [String]) throws -> String {
        guard let d = dnf(s), !d.isEmpty else {
            throw ForeignRefusal(why:
                "it is too deeply nested to flatten into GAWP's noun "
                + "phrases; build it in named steps with `select` and "
                + "`call that`")
        }
        var phrases: [String] = []
        let conjuncts = d.flatMap(splitScopes)
        guard conjuncts.count <= 8 else {
            throw ForeignRefusal(why:
                "it is a union of \(conjuncts.count) sets, and a GAWP "
                + "sentence joins eight at most; select part, `call "
                + "that` something, and add the rest")
        }
        for c in conjuncts {
            let p = try phrase(c, steps: &steps)
            if !phrases.contains(p) { phrases.append(p) }
        }
        return phrases.joined(separator: " and ")
    }

    /// A scope is a NAME in GAWP's grammar — `in CYS`, `in residue 72` —
    /// so a scope that lists several is said once for each.
    static func splitScopes(_ c: Conjunct) -> [Conjunct] {
        let alone = c.literals.count == 1
        for (k, lit) in c.literals.enumerated() where !lit.negated {
            var pieces: [FSel] = []
            switch lit.test {
            case .name(let xs) where xs.count > 1:
                pieces = xs.map { .name([$0]) }
            case .elem(let xs) where xs.count > 1:
                pieces = xs.map { .elem([$0]) }
            case .resn(let xs) where xs.count > 1 && !alone:
                pieces = xs.map { .resn([$0]) }
            case .resi(let xs) where xs.count > 1 && !alone:
                pieces = xs.map { .resi([$0]) }
            case .chain(let xs) where xs.count > 1 && !alone:
                pieces = xs.map { .chain([$0]) }
            default:
                continue
            }
            return pieces.flatMap { piece -> [Conjunct] in
                var copy = c
                copy.literals[k].test = piece
                return splitScopes(copy)
            }
        }
        return [c]
    }

    /// The whole selection, ready for a sentence.
    static func emit(_ s: FSel) throws -> Emitted {
        var steps: [String] = []
        if let d = dnf(s), d.count == 1, d[0].literals.isEmpty,
           !d[0].residues {
            return Emitted(phrase: "everything")
        }
        let p = try emit(s, steps: &steps)
        return Emitted(steps: steps, phrase: p)
    }
}

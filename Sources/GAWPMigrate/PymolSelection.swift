import Foundation
import GAWPGrammar

/// PyMOL selection algebra → a GAWP noun phrase (GRAMMAR.md §10).
///
/// This is deliberately narrow: it covers the selection idioms that actually occur
/// in real `.pml` scripts. Anything it cannot translate is reported rather than
/// guessed (BUILD.md R2).
enum PymolSelection {

    /// A translated selection, plus the facts a peephole merge needs.
    struct Translated {
        var noun: String
        /// True when the PyMOL expression excluded backbone atoms
        /// (`and not name C+N+O`), which GAWP expresses as `sidechains`.
        var sidechainsOnly = false
        /// True when the expression was `... and elem C`, i.e. a carbon-only
        /// colouring, which GAWP expresses as `with <colour> carbons`.
        var carbonsOnly = false
        /// Named selections this expression referenced.
        var references: [String] = []
    }

    static func translate(_ expr: String,
                          names: [String: Translated]) throws -> Translated {
        var s = expr.trimmingCharacters(in: .whitespaces)
        var out = Translated(noun: "")

        // `and elem C` / `and elem c` — carbon-only colouring.
        if let r = s.range(of: #"\s+and\s+elem\s+[Cc]\b"#, options: .regularExpression) {
            out.carbonsOnly = true
            s.removeSubrange(r)
        }
        // `and not name C+N+O` — exclude backbone, i.e. sidechains.
        if let r = s.range(of: #"\s+and\s+not\s+name\s+C\+N\+O\b"#,
                           options: [.regularExpression, .caseInsensitive]) {
            out.sidechainsOnly = true
            s.removeSubrange(r)
        }
        s = s.trimmingCharacters(in: .whitespaces)

        // byres ( ... ) — residue expansion; GAWP's residue/sidechain entities imply it.
        var byres = false
        if let r = s.range(of: #"^(byres|br\.)\s*"#, options: .regularExpression) {
            byres = true
            s.removeSubrange(r)
            s = s.trimmingCharacters(in: .whitespaces)
        }
        // Strip one balanced outer paren pair.
        if s.hasPrefix("("), s.hasSuffix(")") {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }

        // A bare reference to an earlier named selection.
        if let prior = names[s] {
            out.noun = prior.noun
            out.references = [s]
            out.sidechainsOnly = out.sidechainsOnly || prior.sidechainsOnly
            return out
        }

        // polymer within N of <sel>
        if let m = s.firstMatch(#"^(polymer(?:\.protein)?|polymer)\s+within\s+([0-9.]+)\s+of\s+(.+)$"#) {
            let dist = m[2]
            let inner = try translate(m[3], names: names)
            let entity = (byres || out.sidechainsOnly) ? (out.sidechainsOnly ? "sidechains" : "residues")
                                                       : "atoms"
            out.noun = "\(entity) within \(trimZero(dist)) Å of \(inner.noun)"
            out.references = inner.references
            return out
        }

        // <sel> within N of <sel>
        if let m = s.firstMatch(#"^(.+?)\s+within\s+([0-9.]+)\s+of\s+(.+)$"#) {
            let lhs = try translate(m[1], names: names)
            let inner = try translate(m[3], names: names)
            out.noun = "\(lhs.noun) within \(trimZero(m[2])) Å of \(inner.noun)"
            out.references = lhs.references + inner.references
            return out
        }

        // resn ATP  /  resi 45-67  /  chain A  /  elem N
        if let m = s.firstMatch(#"^resn\s+(\S+)$"#) { out.noun = m[1]; return out }
        if let m = s.firstMatch(#"^resi\s+([0-9]+)-([0-9]+)$"#) {
            out.noun = "residues from \(m[1]) to \(m[2])"; return out
        }
        if let m = s.firstMatch(#"^resi\s+([0-9]+)$"#) {
            out.noun = "residue \(m[1])"; return out
        }
        if let m = s.firstMatch(#"^chain\s+(\S+)$"#) { out.noun = "chain \(m[1])"; return out }

        // `X and not hydro` → `X without hydrogens` (GRAMMAR.md §5.4). This is
        // the single commonest idiom the translator could not render: 316 of
        // 3,000 generated scripts in task 3.4's first run, and the only failure
        // left once the colour map and the coloured-decoration clause were
        // fixed. `without hydrogens` was specified all along and simply did not
        // parse until now.
        if let m = s.firstMatch(#"^(.+?)\s+and\s+not\s+(hydro|elem\s+h|hydrogens?)$"#) {
            var inner = try translate(String(m[1]), names: names)
            guard !inner.noun.isEmpty else {
                throw MigrateError.untranslatableSelection(expr)
            }
            inner.noun += " without hydrogens"
            return inner
        }

        switch s.lowercased() {
        case "polymer", "polymer.protein": out.noun = "the protein"; return out
        case "organic":                    out.noun = "the ligand"; return out
        case "solvent", "resn hoh":        out.noun = "water"; return out
        case "hydro", "elem h":            out.noun = "hydrogens"; return out
        case "metals":                     out.noun = "metals"; return out
        case "sidechain":                  out.noun = "sidechains"; return out
        case "backbone":                   out.noun = "backbone"; return out
        case "all", "everything":          out.noun = "atoms"; return out
        default: break
        }

        throw MigrateError.untranslatableSelection(expr)
    }

    private static func trimZero(_ s: String) -> String {
        guard s.contains("."), let d = Double(s) else { return s }
        return d == d.rounded() ? String(Int(d)) : s
    }
}

extension String {
    /// Returns capture groups 0...n for the first regex match, or nil.
    func firstMatch(_ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self))
        else { return nil }
        return (0..<m.numberOfRanges).map { idx in
            guard let r = Range(m.range(at: idx), in: self) else { return "" }
            return String(self[r]).trimmingCharacters(in: .whitespaces)
        }
    }
}

public enum MigrateError: Error, CustomStringConvertible {
    case untranslatableSelection(String)
    case unsupportedCommand(String)
    case emittedUnparseable(String, String)

    public var description: String {
        switch self {
        case .untranslatableSelection(let s):
            return "Cannot translate PyMOL selection \"\(s)\" — not guessing (BUILD.md R2)."
        case .unsupportedCommand(let c):
            return "No GAWP equivalent for PyMOL command \"\(c)\"."
        case .emittedUnparseable(let line, let why):
            return "Reader emitted an unparseable statement:\n  \(line)\n  \(why)"
        }
    }
}

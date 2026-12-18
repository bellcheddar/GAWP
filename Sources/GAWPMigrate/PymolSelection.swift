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

        /// The noun WITH the sidechain restriction already applied.
        ///
        /// **WHY THIS IS A PROPERTY AND NOT EACH CALLER'S JOB.** `sidechainsOnly`
        /// is a fact about the selection, and the one caller that acted on it did
        /// so with `noun.replacingOccurrences(of: "residues ", with: "sidechains ")`
        /// — which silently did NOTHING whenever the noun was not a residue
        /// phrase. `show sticks, polymer and not name C+N+O` therefore converted
        /// to `show the protein as sticks`: the backbone exclusion dropped, no
        /// warning, a figure that draws more than the script asked for. Three
        /// other callers (`hide`, `colour`, and both `distance` operands) never
        /// looked at the flag at all. The restriction travels with the noun now,
        /// so a caller cannot forget it. Found by exercising every idiom the
        /// reader claims to convert, which is BUILD.md task 3.4's acceptance.
        var resolvedNoun: String {
            guard sidechainsOnly else { return noun }
            // ALREADY RESOLVED. The `byres (… within … of …)` branch chooses the
            // entity itself, so its noun is a sidechain phrase already and the
            // flag is still set; applying the rule twice would read
            // `sidechains in sidechains within 4.5 Å of ATP`. That is exactly
            // how the old caller-side `replacingOccurrences` survived here —
            // by finding nothing to replace.
            if noun == "sidechains" || noun.hasPrefix("sidechains ") { return noun }
            if noun.hasPrefix("residues ") {
                return "sidechains " + noun.dropFirst("residues ".count)
            }
            // `the protein`, `atoms` and `residues` ARE the whole scope, so the
            // sidechains of them are just `sidechains`; anything narrower keeps
            // its scope (`sidechains in chain A`, GRAMMAR.md §5).
            if noun == "residues" || noun == "atoms" || noun == "the protein" {
                return "sidechains"
            }
            return "sidechains in \(noun)"
        }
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
            out.noun = "\(entity) within \(trimZero(dist)) Å of \(inner.resolvedNoun)"
            out.references = inner.references
            return out
        }

        // <sel> within N of <sel>
        if let m = s.firstMatch(#"^(.+?)\s+within\s+([0-9.]+)\s+of\s+(.+)$"#) {
            let lhs = try translate(m[1], names: names)
            let inner = try translate(m[3], names: names)
            out.noun = "\(lhs.resolvedNoun) within \(trimZero(m[2])) Å of \(inner.resolvedNoun)"
            out.references = lhs.references + inner.references
            return out
        }

        // resn ATP  /  resi 45-67  /  chain A  /  elem N
        //
        // **WATER FIRST, OR THE CLAIM BELOW IS UNREACHABLE.** The switch at the
        // foot of this function lists `"solvent", "resn hoh"` together, but
        // `resn hoh` never reached it: the generic `resn` rule matched first and
        // returned the ligand code `hoh`, so `show spheres, resn HOH` converted
        // to `show hoh as spheres` — a residue name GAWP will look for and not
        // find, where `water` is a noun it has. PyMOL's own water residue names
        // are HOH, WAT, H2O and DOD; `firstMatch` is case-insensitive.
        if s.firstMatch(#"^resn\s+(hoh|wat|h2o|dod)$"#) != nil {
            // `the water` since 2026-12-18: the reader emits CANONICAL GAWP,
            // and this noun's canonical spelling gained its article.
            out.noun = "the water"; return out
        }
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
        // `resn hoh` was listed here and could not be reached; it is handled
        // with the other `resn` forms above, where the matching happens.
        case "solvent":                    out.noun = "the water"; return out
        case "hydro", "elem h":            out.noun = "hydrogens"; return out
        case "metals":                     out.noun = "metals"; return out
        case "sidechain":                  out.noun = "sidechains"; return out
        case "backbone":                   out.noun = "the backbone"; return out
        case "all", "everything":          out.noun = "atoms"; return out
        default: break
        }

        // `elem N`, `elem O`, `elem S` — claimed by this function's own header
        // comment since task 1.12 and implemented by nothing, so every one of
        // them threw. It comes AFTER the switch so `elem h` keeps answering
        // `hydrogens` rather than `atoms of element H`. The grammar
        // canonicalises `nitrogens` to `atoms of element N`, so the canonical
        // spelling is what is emitted.
        if let m = s.firstMatch(#"^elem\s+([A-Za-z]{1,2})$"#) {
            out.noun = "atoms of element \(m[1].uppercased())"; return out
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

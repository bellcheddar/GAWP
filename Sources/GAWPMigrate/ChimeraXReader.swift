import Foundation

/// **ChimeraX `.cxc` command files, translated to GAWP.**
///
/// `GAWPMigrate`'s own doc comment has said *"PyMOL (.pml) and ChimeraX
/// (.cxc) readers"* since Phase 3 and **only the PyMOL reader existed**. The
/// App Store description inherited the claim: *"the PyMOL and ChimeraX
/// command files you have already written"*. A `.cxc` handed to the PyMOL
/// reader does not fail — it skips every line it does not recognise, so the
/// user got an empty script and a list of skips.
///
/// Found by auditing the published listing against the code, which is an
/// angle none of the six earlier audits used.
///
/// **IT REFUSES TO GUESS, exactly as the PyMOL reader does.** ChimeraX's
/// selection language is its own (`/A:44-50@CA`, `#1/B`), and a half-right
/// translation of a selection produces a figure of the wrong atoms with no
/// sign anything went wrong. What it cannot translate it NAMES.
public struct ChimeraXReader {

    /// The extensions this reads. `DeclaredFormatTests` asks here rather
    /// than holding its own list.
    public static let readableExtensions = ["cxc"]

    public struct Result {
        public var script: String
        /// Commands with no GAWP equivalent, reported rather than dropped.
        public var skipped: [String]
        public var statementCount: Int
    }

    public init() {}

    /// ChimeraX representation words → GAWP styles.
    ///
    /// `surface` and `cartoon` carry across; `atoms` in ChimeraX means the
    /// atomic representation, which GAWP spells `sticks` by default.
    static let styles: [String: String] = [
        "cartoon": "cartoon", "ribbon": "cartoon",
        "surface": "surface", "sphere": "spheres", "spheres": "spheres",
        "stick": "sticks", "sticks": "sticks",
        "ball": "ball and stick", "atoms": "sticks",
    ]

    /// ChimeraX built-in target words → GAWP nouns.
    static let nouns: [String: String] = [
        "protein": "the protein", "polymer": "the protein",
        // `the water`, not `water`, since 2026-12-18: a reader EMITS canonical
        // GAWP, and the canonical spelling of this noun gained its article
        // on Marc's ruling. A reader that emits the other spelling writes a
        // line the canonicaliser rewrites, which `ChimeraXReaderTests` holds
        // it to.
        "ligand": "the ligand", "solvent": "the water", "water": "the water",
        "ions": "metals", "nucleic": "the nucleic acid",
        "nucleic-acid": "the nucleic acid", "all": "everything",
    ]

    public func convert(_ cxc: String) throws -> Result {
        var out: [String] = ["# gawp 0.1 · locale en-GB"]
        var skipped: [String] = []
        var count = 0

        for raw in cxc.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(raw).trimmingCharacters(in: .whitespaces)
            // ChimeraX comments.
            if let hash = line.firstIndex(of: "#"),
               line.distance(from: line.startIndex, to: hash) == 0 {
                continue
            }
            if line.isEmpty { continue }
            // A trailing comment after a command.
            if let semi = line.firstIndex(of: ";") {
                line = String(line[..<semi]).trimmingCharacters(in: .whitespaces)
            }
            let parts = line.split(separator: " ").map(String.init)
            guard let head = parts.first?.lowercased() else { continue }
            let rest = Array(parts.dropFirst())

            switch head {
            case "open":
                // `open 1ubq` or `open /path/x.cif`. ChimeraX's `format`
                // and `fromDatabase` options are dropped rather than
                // guessed at — they change where the thing comes from, and
                // GAWP's own `load` decides that for itself.
                guard let what = rest.first, !what.hasPrefix("-") else {
                    skipped.append(line); continue
                }
                out.append(what.contains("/") || what.contains(".")
                           ? "load \"\(what)\"" : "load \(what)")
                count += 1

            case "cartoon", "ribbon":
                guard let t = Self.target(rest) else { skipped.append(line); continue }
                out.append("show \(t) as cartoon")
                count += 1

            case "surface":
                guard let t = Self.target(rest) else { skipped.append(line); continue }
                out.append("show \(t) as surface")
                count += 1

            case "show", "display":
                // `show <spec> <representation>` — the representation is the
                // LAST word when it names one.
                if let style = rest.last.flatMap({ Self.styles[$0.lowercased()] }) {
                    guard let t = Self.target(Array(rest.dropLast())) else {
                        skipped.append(line); continue
                    }
                    out.append("show \(t) as \(style)")
                } else {
                    guard let t = Self.target(rest) else {
                        skipped.append(line); continue
                    }
                    out.append("show \(t)")
                }
                count += 1

            case "hide", "undisplay":
                let hideParts = rest.last.flatMap({ Self.styles[$0.lowercased()] }) != nil
                    ? Array(rest.dropLast()) : rest
                guard let t = Self.target(hideParts) else {
                    skipped.append(line); continue
                }
                out.append("hide \(t)")
                count += 1

            case "color", "colour":
                // `color <spec> <colour>` — the colour is the last word.
                guard let colour = rest.last?.lowercased(), !rest.isEmpty else {
                    skipped.append(line); continue
                }
                // `color bfactor` and friends are property ramps, not colours.
                if ["bfactor", "byattribute", "byhetero", "byhet",
                    "byelement", "bychain"].contains(colour) {
                    // **`byhetero` IS NOT `byelement`, and this said it
                    // was.** ChimeraX's own `color.py` filters the set it
                    // recolours with `atoms.element_numbers != 6`, so
                    // carbons keep the colour they had; mapping it to
                    // `element` repainted them too and quietly changed an
                    // imported figure. GAWP gained the matching colouring
                    // on 2026-12-18, so the import can now say what the
                    // session actually asked for.
                    let property = colour == "bfactor" ? "B-factor"
                        : colour == "byhetero" || colour == "byhet"
                            ? "heteroatom"
                        : colour == "byelement" ? "element"
                        : "chain"
                    guard let t = Self.target(Array(rest.dropLast())) else {
                        skipped.append(line); continue
                    }
                    out.append("colour \(t) by \(property)")
                } else {
                    guard let t = Self.target(Array(rest.dropLast())) else {
                        skipped.append(line); continue
                    }
                    out.append("colour \(t) in \(colour)")
                }
                count += 1

            case "delete", "close", "set", "lighting", "graphics", "camera",
                 "view", "turn", "move", "roll", "save", "preset", "style",
                 "select", "alias", "run", "remotecontrol", "ui", "windowsize":
                // **NAMED, NOT GUESSED AT.** Several of these have GAWP
                // equivalents in spirit — `view` is a camera move, `select`
                // takes a ChimeraX specifier — and translating a specifier
                // wrongly produces a figure of the wrong atoms with nothing
                // to show for it. A line the user can see and rewrite is
                // worth more than a line that is nearly right.
                skipped.append(line)

            default:
                skipped.append(line)
            }
        }
        return Result(script: out.joined(separator: "\n") + "\n",
                      skipped: skipped, statementCount: count)
    }

    /// A ChimeraX target spec → a GAWP noun, or `everything` when absent.
    ///
    /// Only the BUILT-IN words are translated. An atom specifier such as
    /// `/A:44-50@CA` is deliberately not parsed here: it is a language of
    /// its own, and a half-right translation selects the wrong atoms
    /// silently. Those lines are skipped and named instead.
    static func target(_ parts: [String]) -> String? {
        guard let first = parts.first?.lowercased() else { return "everything" }
        if let noun = nouns[first] { return noun }
        // **NIL, NOT "everything".** Falling back to everything is precisely
        // the silent wrong answer the comment above forbids: `color /A:44-50
        // red` would become `colour everything in red` — the whole structure
        // painted, the figure plausible, and nothing to show that a
        // specifier was dropped. The caller skips the line and names it.
        return nil
    }

    /// True when a line names atoms in ChimeraX's specifier language, which
    /// this does not translate.
    public static func isAtomSpecifier(_ word: String) -> Bool {
        word.contains("/") || word.contains(":") || word.contains("@")
            || word.hasPrefix("#")
    }
}

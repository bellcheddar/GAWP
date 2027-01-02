import Foundation
import GAWPGrammar

/// Task 1.12 — the PyMOL `.pml` reader.
///
/// Serves two purposes (GRAMMAR.md §10, LLM.md §4): it is the migration path that
/// collapses switching cost, and it is the Phase 3 training-data generator that
/// turns mined GitHub scripts into canonical GAWP.
///
/// Translation is two-pass. Pass one maps each PyMOL command to an intermediate
/// record; pass two runs peephole merges so the output is *idiomatic* canonical
/// GAWP rather than a verbose transliteration — `set cartoon_transparency` folds
/// into the preceding `show`, and `color X, sel and elem C` becomes
/// `with X carbons`.
public struct PymolReader {

    /// **The extensions this translator reads**, so nothing restates them.
    ///
    /// `DeclaredFormatTests` checks every type the bundle offers macOS
    /// against what the readers can actually open, and refuses to hold its
    /// own list because "a second copy of the formats is precisely the drift
    /// this suite exists to catch". The app's open dispatch asks here too, so
    /// the declaration, the dispatch and the test have ONE source.
    public static let readableExtensions = ["pml"]


    /// An emitted statement, still mergeable.
    struct Emitted {
        var verb: String
        var noun: String?
        var style: String?
        var colour: String?
        var carbonColour: String?
        var transparency: Int?
        var tail: [String] = []
        /// The PyMOL selection name this statement was built from, for merging.
        var selectionKey: String?

        func render() -> String {
            var p = [verb]
            if let noun { p.append(noun) }
            if let style { p.append("as \(style)") }
            if let colour { p.append("in \(colour)") }
            if let carbonColour { p.append("with \(carbonColour) carbons") }
            p.append(contentsOf: tail)
            var line = p.joined(separator: " ")
            if let t = transparency { line += ", \(t)% transparent" }
            return line
        }
    }

    public struct Result {
        public var script: String
        /// Commands with no GAWP equivalent, reported rather than silently dropped.
        public var skipped: [String]
        public var statementCount: Int
    }

    public init() {}

    public func convert(_ pml: String) throws -> Result {
        var names: [String: PymolSelection.Translated] = [:]
        var out: [Emitted] = []
        var skipped: [String] = []
        var comments: [String] = []
        /// The noun and entity most recently shown, for `those <entity>` references.
        var lastShownNoun: String?
        var lastShownEntity: String?
        var lastShownKey: String?

        for rawLine in pml.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") { comments.append(line); continue }

            let (cmd, args) = split(line)

            switch cmd {
            case "fetch", "load":
                out.append(Emitted(verb: "load", noun: args.first ?? ""))

            case "hide":
                // **THE BLANKET HIDE IS EMITTED, and dropping it was wrong on
                // a premise this file stated and GRAMMAR.md contradicted.**
                //
                // The line here read *"GAWP opens on an empty scene, so a
                // blanket hide is a no-op"* and skipped `hide everything`
                // entirely. `load` applies a DEFAULT PRESENTATION — the
                // protein, the small molecules as sticks, and the water — so
                // a script whose second line clears the scene was translated
                // into one that keeps every water the author asked to remove.
                // The translation parsed, read plausibly and drew a different
                // figure: R2's wrong answer, arriving silently.
                //
                // GRAMMAR.md's row of 2026-11-24 found this, said the premise
                // was false, verified that emitting `hide atoms` produces the
                // clean figure, and left it because it adds an eighth
                // statement to §12.1's canonical seven. The machinery it
                // needs was built in that same row: `SceneRenderer` walks the
                // script IN ORDER and visibility is last-one-wins per atom,
                // so `hide atoms` followed by `show the protein as cartoon`
                // shows the protein. Before that, it showed nothing.
                //
                // `fixtures/figure3.gawp` — the runnable demo of this very
                // section — has carried `hide water` since it was written, so
                // the figure was already agreed to need a hide. §12.1's prose
                // and this reader were the two copies that never caught up.
                //
                // `PymolSelection` already maps `everything` and `all` to the
                // noun `atoms`, so the faithful translation needs no special
                // case at all — only the deletion of the one that was here.
                guard let a = args.last else { continue }
                let t = try PymolSelection.translate(a, names: names)
                out.append(Emitted(verb: "hide", noun: t.resolvedNoun))

            case "show":
                guard args.count >= 1 else { continue }
                let style = pymolRep(args[0])
                let selExpr = args.count > 1 ? args[1] : "all"
                let t = try PymolSelection.translate(selExpr, names: names)
                // `and not name C+N+O` turns residues into sidechains, and the
                // selection carries that itself — see `Translated.resolvedNoun`,
                // which exists because this call site had the rule and the other
                // four did not.
                let noun = t.resolvedNoun
                var e = Emitted(verb: "show", noun: noun, style: style)
                e.selectionKey = key(selExpr, t)
                out.append(e)
                lastShownNoun = noun
                lastShownEntity = noun.split(separator: " ").first.map(String.init)
                lastShownKey = e.selectionKey

            case "color", "colour":
                guard args.count >= 2 else { continue }
                let colour = pymolColour(args[0])
                let t = try PymolSelection.translate(args[1], names: names)
                let k = key(args[1], t)
                if t.carbonsOnly {
                    // Fold into the matching `show`.
                    if let idx = out.lastIndex(where: { $0.verb == "show" && $0.selectionKey == k }) {
                        out[idx].carbonColour = colour
                        continue
                    }
                }
                if let idx = out.lastIndex(where: { $0.verb == "show" && $0.selectionKey == k }),
                   out[idx].colour == nil, !t.carbonsOnly {
                    out[idx].colour = colour
                    continue
                }
                // **CARBONS ONLY, WITH NO `show` TO FOLD INTO.** This fell
                // through to `colour <noun> in <colour>`: the whole of
                // what was named, oxygens and nitrogens and all, in a
                // colour the script gave to its carbons. The line PyMOL
                // users write most, widened without a word. The typed
                // route has always said it this way.
                let noun = t.carbonsOnly
                    ? "atoms of element C in \(t.resolvedNoun)"
                    : t.resolvedNoun
                out.append(Emitted(verb: "colour", noun: noun, colour: colour))

            case "set":
                guard let setting = args.first?.lowercased() else { continue }
                if setting.hasSuffix("_transparency") || setting == "transparency" {
                    let v = Double(args.count > 1 ? args[1] : "0") ?? 0
                    let pct = Int((v * 100).rounded())
                    let repName = setting.replacingOccurrences(of: "_transparency", with: "")
                    if let idx = out.lastIndex(where: { $0.verb == "show"
                        && ($0.style == repName || repName == "transparency") }) {
                        out[idx].transparency = pct
                        continue
                    }
                }
                skipped.append(line)

            case "select":
                // Selections are inlined, so nothing is emitted.
                guard args.count >= 2 else { continue }
                let t = try PymolSelection.translate(args[1], names: names)
                names[args[0]] = t

            case "distance":
                // distance <name>, <a>, <b>, <cutoff>, mode=2  →  hydrogen bonds
                guard args.count >= 3 else { skipped.append(line); continue }
                let a = try PymolSelection.translate(args[1], names: names)
                let b = try PymolSelection.translate(args[2], names: names)
                let isHBond = args.contains { $0.replacingOccurrences(of: " ", with: "") == "mode=2" }
                // Refer back with a pronoun when the operand is the thing just
                // shown — that is what a person would write, and it is what
                // GRAMMAR.md §12.1 records.
                var bText = b.resolvedNoun
                let bKey = key(args[2], b)
                if let lk = lastShownKey, lk == bKey, let ent = lastShownEntity {
                    bText = "those \(ent)"
                } else if b.resolvedNoun == lastShownNoun, let ent = lastShownEntity {
                    bText = "those \(ent)"
                }
                // `the distance`, not `distance`. Per-kind English:
                // `GrammarVocabulary.articledMeasureKinds` carries the definite
                // article for singular noun measurements (distance, angle,
                // dihedral, buried area, radius of gyration, centre of mass)
                // and not for plural or acronym ones (hydrogen bonds, contacts,
                // clashes, rmsd) — taken from `SYMMETRY_MAPS.md` §3's own
                // examples.
                //
                // Emitting `measure distance between …` cost generator ③
                // YIELD rather than correctness: `PymolCorpus` guards with
                // `guard t.clean`, so an affected script was silently DROPPED
                // from the corpus instead of entering it with a bad label. The
                // guard did its job; the converter was quietly lowering task
                // 3.4's "≥90% of scraped scripts convert cleanly".
                //
                // Read from the live table rather than hard-coded, so adding a
                // measurable cannot reintroduce this.
                let kind = isHBond ? "hydrogen bonds" : "distance"
                let article = GrammarVocabulary.measurablesTakingArticle
                    .contains(kind) ? "the " : ""
                out.append(Emitted(verb: "measure",
                                   noun: article + kind,
                                   tail: ["between \(a.resolvedNoun) and \(bText)"]))

            case "orient", "zoom", "center", "centre":
                guard let a = args.first, !a.isEmpty else {
                    out.append(Emitted(verb: "look at", noun: "the protein")); continue
                }
                let t = try PymolSelection.translate(a, names: names)
                out.append(Emitted(verb: "look at", noun: t.resolvedNoun))

            case "ray":
                if args.count >= 2 {
                    out.append(Emitted(verb: "export", tail: ["at \(args[0])x\(args[1])"]))
                } else {
                    out.append(Emitted(verb: "export"))
                }

            case "png":
                out.append(Emitted(verb: "export"))

            case "util.cbc", "util.color_chains":
                out.append(Emitted(verb: "colour", noun: "the protein", tail: ["by chain"]))

            case "dss", "rebuild", "sort", "delete", "deselect", "bg_color", "viewport":
                // Structural no-ops in GAWP, or figure-level settings handled elsewhere.
                skipped.append(line)

            default:
                skipped.append(line)
            }
        }

        // The stamp comes from `ScriptStamp`, not a literal, so the format
        // cannot drift from LLM.md §7. No model is named, and that is correct
        // here: a `.pml` conversion is deterministic, so the converted file
        // genuinely claims Tier 1 replay.
        var lines: [String] = [ScriptStamp(locale: .enGB).render()]
        lines.append(contentsOf: comments.map { $0 })
        lines.append(contentsOf: out.map { $0.render() })

        // Every emitted line must parse, or the reader produced nonsense (R2).
        for l in out.map({ $0.render() }) {
            do { _ = try Canon.statement(l) }
            catch { throw MigrateError.emittedUnparseable(l, String(describing: error)) }
        }

        return Result(script: lines.joined(separator: "\n"),
                      skipped: skipped, statementCount: out.count)
    }

    // MARK: helpers

    private func key(_ expr: String, _ t: PymolSelection.Translated) -> String {
        if let named = t.references.first { return named }
        // **WITHOUT THE CARBON CLAUSE, 2027-01-01.** `show sticks, resn
        // ATP` and `color yellow, resn ATP and elem C` are one selection
        // and a restriction on which of its atoms take the colour; keyed
        // on the raw text they were two, so the fold below happened only
        // for a NAMED selection and never for one written out.
        var e = expr
        if let r = e.range(of: #"\s+and\s+elem\s+[Cc]\b"#,
                           options: .regularExpression) {
            e.removeSubrange(r)
        }
        return e.trimmingCharacters(in: .whitespaces)
    }

    private func split(_ line: String) -> (String, [String]) {
        guard let sp = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
            return (line.lowercased(), [])
        }
        let cmd = String(line[line.startIndex..<sp]).lowercased()
        let rest = String(line[line.index(after: sp)...])
        let args = rest.components(separatedBy: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        return (cmd, args)
    }

    private func pymolRep(_ r: String) -> String {
        switch r.lowercased() {
        case "cartoon", "ribbon": return r.lowercased()
        case "sticks", "stick": return "sticks"
        case "spheres", "sphere", "nb_spheres": return "spheres"
        case "lines", "wire", "nonbonded": return "lines"
        case "surface": return "surface"
        case "mesh", "isomesh": return "mesh"
        case "dots": return "dots"
        case "putty": return "worm"
        default: return r.lowercased()
        }
    }

    private func pymolColour(_ c: String) -> String {
        PymolColours.map[c.lowercased()] ?? c.lowercased()
    }
}

/// PyMOL colour names → the systematic palette (STYLE.md §1).
enum PymolColours {
    static let map: [String: String] = [
        "grey90": "pale grey", "gray90": "pale grey",
        "grey80": "light grey", "gray80": "light grey",
        "grey70": "light grey", "gray70": "light grey",
        "grey50": "grey", "gray50": "grey",
        "grey30": "dark grey", "gray30": "dark grey",
        "grey20": "dark grey", "gray20": "dark grey",
        "white": "white", "black": "black", "grey": "grey", "gray": "grey",
        "red": "red", "green": "green", "blue": "blue", "yellow": "yellow",
        "orange": "orange", "cyan": "cyan", "magenta": "magenta", "pink": "pink",
        "teal": "teal", "violet": "violet", "purple": "violet", "lime": "lime",
        "salmon": "light pink", "deepsalmon": "deep pink", "smudge": "pale lime",
        "palecyan": "pale cyan", "paleyellow": "pale yellow",
        "lightblue": "light blue", "lightpink": "light pink",
        "slate": "light indigo", "firebrick": "dark red",
        "brightorange": "orange", "wheat": "pale orange", "marine": "deep blue",
        "olive": "dark lime", "density": "dark indigo",
        "tv_blue": "blue", "tv_red": "red", "tv_green": "green",
        "tv_yellow": "yellow", "tv_orange": "orange",
        // Added while driving the translator at scale for task 3.4: a 3,000
        // script run reported `forest` as unmappable, and an unmapped name is
        // passed through verbatim, which then emits invalid GAWP. These are the
        // remaining names from PyMOL's own default palette that a figure script
        // actually reaches for, each mapped to its nearest systematic step.
        "forest": "dark green", "limon": "pale lime", "limegreen": "green",
        "chartreuse": "lime", "greencyan": "deep teal", "aquamarine": "pale teal",
        "skyblue": "light blue", "deepblue": "dark blue", "deepteal": "deep teal",
        "deeppurple": "dark violet", "violetpurple": "deep violet",
        "hotpink": "deep pink", "ruby": "dark red", "chocolate": "dark orange",
        "brown": "dark orange", "sand": "pale orange", "dirtyviolet": "pale violet",
        "deepolive": "dark lime", "palegreen": "pale green",
        "lightorange": "light orange", "lightteal": "light teal",
        "lightmagenta": "light magenta", "bluewhite": "pale blue",
        "yelloworange": "light orange", "warmpink": "deep pink",
        "raspberry": "deep red", "darksalmon": "deep pink",
    ]
}

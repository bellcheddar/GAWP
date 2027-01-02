import Foundation

// **THE WORDS OF TWO OTHER VIEWERS.**
//
// On 2026-12-29 a second corpus was measured for the first time:
// `docs-775` (now the EN rows of `ml/eval/corpus.txt`), the tasks and the vocabulary of the PyMOL Wiki
// and the ChimeraX User Guide. `fable-323`, the corpus this grammar had
// been tuned on, scored 96.9% understood. The plain-English stratum of the
// new one scored **41.9%**.
//
// The failures were not exotic. Read down the list and they are the same
// few dozen habits, over and over, each of which already had a GAWP
// sentence waiting at the other end:
//
//     show the molecule as sticks        "the molecule" is everything
//     show the ligand in sphere style    a style, framed the ChimeraX way
//     color the carbons of ATP salmon    an element OF a thing
//     select the CA atoms of chain E     an atom name OF a thing
//     select chain E but not residue 125 PyMOL's `and not`
//     select the atoms around the ligand within 4 Å
//     store the current view             PyMOL's `view key, store`
//     rotate the model 90 degrees about y
//     recalculate the secondary structure
//
// So this file is a vocabulary, not a grammar. Every rule turns a phrasing
// into a sentence GAWP ALREADY takes and already executes — nothing here
// accepts a sentence by making it parse and leaving it inert, which is the
// failure the memory file calls *coverage rewards accepting*. Where a
// phrasing has no GAWP sentence behind it, it is left refused.
//
// **TUNED ON HALF.** The rules were written against the odd-numbered
// English sentences only. The even-numbered ones were never read for a
// rule, and `language-coverage.sh` reports the two halves on separate
// rows, so a rule family that only memorised its examples shows up as a
// gap between them. (They were SEEN once, in the first list of failures,
// before the split was made. That is recorded here rather than hidden.)
//
// It runs first among the rewrites: these are substitutions of words for
// words, and every later rule should see GAWP's own.

extension Parser {
    static func w(_ s: String) -> Token {
        Token(kind: .word, raw: s, lower: s.lowercased(), value: nil, unit: nil)
    }

    static func ws(_ s: String) -> [Token] {
        s.split(separator: " ").map { w(String($0)) }
    }

    fileprivate func has(_ phrase: [String], at k: Int) -> Bool {
        guard k >= 0, !phrase.isEmpty, k + phrase.count <= t.count else {
            return false
        }
        // An index loop, not `enumerated()`: unoptimised, the tuple it
        // yields asks the runtime for its type on every word, and this is
        // the innermost line of every rewrite in this file.
        var n = 0
        while n < phrase.count {
            if t[k + n].lower != phrase[n] { return false }
            n += 1
        }
        return true
    }

    fileprivate func find(_ phrase: [String], from start: Int) -> Int? {
        var k = max(start, 0)
        while k + phrase.count <= t.count {
            if has(phrase, at: k) { return k }
            k += 1
        }
        return nil
    }

    fileprivate mutating func swapAll(_ phrase: String, for replacement: String,
                                      from start: Int) {
        swapAll(words: phrase.split(separator: " ").map(String.init),
                with: Parser.ws(replacement), from: start)
    }

    /// Whether anything was swapped.
    @discardableResult
    fileprivate mutating func swapAll(words p: [String], with r: [Token],
                                      from start: Int) -> Bool {
        var k = start
        var swapped = false
        while let hit = find(p, from: k) {
            t.replaceSubrange(hit..<(hit + p.count), with: r)
            k = hit + r.count
            swapped = true
        }
        return swapped
    }

    /// `otherViewersPhrases`, split into words once.
    ///
    /// **THIS TABLE WAS 58% OF EVERY PARSE** (2027-01-01, `sample` on the
    /// constrained-decoding test: 15,595 of 26,132 samples under
    /// `parseStatement` were here). Each statement split every phrase
    /// into words again, built its replacement's tokens again, and walked
    /// the statement looking for it — some hundred and fifty times, for a
    /// table of which a sentence usually uses none. The words and tokens
    /// are made once now, and a phrase with a word the statement does
    /// not have is not looked for. The order the phrases are tried in,
    /// and what each one does, are what they were.
    static let otherViewersCompiled: [(words: [String], with: [Token])] =
        otherViewersPhrases.map {
            ($0.0.split(separator: " ").map(String.init), ws($0.1))
        }

    /// The table above, applied from `start` on.
    fileprivate mutating func swapOtherViewersPhrases(from start: Int) {
        func words() -> Set<String> {
            Set(t[min(max(start, 0), t.count)...].map(\.lower))
        }
        var present = words()
        for rule in Parser.otherViewersCompiled {
            // Every word, not the first: most of these begin with `the`.
            guard rule.words.allSatisfy(present.contains) else { continue }
            if swapAll(words: rule.words, with: rule.with, from: start) {
                present = words()
            }
        }
    }

    /// Phrases that are another viewer's name for something GAWP has.
    /// Longest first within a family, because `the main chain atoms` must
    /// be taken before `the main chain`.
    static let otherViewersPhrases: [(String, String)] = [
        // The ligand, by the names a tutorial gives it.
        ("the bound substrate", "the ligand"), ("the substrate", "the ligand"),
        ("the bound inhibitor", "the ligand"), ("the inhibitor", "the ligand"),
        ("the bound ligand", "the ligand"), ("the bound drug", "the ligand"),
        // PyMOL's `organic` and `inorganic`.
        ("the organic molecules", "the small molecules"),
        ("organic molecules", "the small molecules"),
        ("the inorganic atoms", "the metals"),
        ("the inorganic ions", "the metals"),
        ("inorganic atoms", "the metals"), ("inorganic ions", "the metals"),
        // Secondary structure and chain parts.
        ("the random coil", "loops"), ("the coils", "loops"),
        ("the coil", "loops"),
        ("the main chain atoms", "the backbone"),
        ("the main-chain atoms", "the backbone"),
        ("the mainchain atoms", "the backbone"),
        ("the main chain", "the backbone"), ("the main-chain", "the backbone"),
        ("the mainchain", "the backbone"),
        ("their backbone atoms", "the backbone"),
        ("the backbone atoms", "the backbone"),
        ("their side chain atoms", "sidechains"),
        ("the side chain atoms", "sidechains"),
        ("the side-chain atoms", "sidechains"),
        ("the sidechain atoms", "sidechains"),
        ("the phi and psi angles of", "the dihedral of"),
        ("the phi and psi of", "the dihedral of"),
        ("phi and psi of", "the dihedral of"),
        ("the backbone torsions of", "the dihedral of"),
        ("the backbone dihedrals of", "the dihedral of"),
        ("the nucleic acid polymer", "the nucleic acid"),
        ("the protein polymer", "the protein"),
        ("the active-site residues", "the active site"),
        ("the active site residues", "the active site"),
        ("the binding-site residues", "the active site"),
        ("the binding site residues", "the active site"),
        ("the active-site", "the active site"),
        ("the binding-site", "the active site"),
        // The lattice.
        ("the symmetry related molecules", "the symmetry mates"),
        ("the symmetry-related molecules", "the symmetry mates"),
        ("the symmetry related copies", "the symmetry mates"),
        ("the symmetry-related copies", "the symmetry mates"),
        ("the symmetry copies", "the symmetry mates"),
        ("the crystal packing", "the symmetry mates"),
        ("the crystal neighbours", "the symmetry mates"),
        ("the crystal neighbors", "the symmetry mates"),
        ("the biological unit", "the biological assembly"),
        ("the assembly from the file", "the biological assembly"),
        ("assembly 1", "the biological assembly"),
        // Properties.
        ("molecular lipophilicity potential", "hydrophobicity"),
        ("lipophilicity potential", "hydrophobicity"),
        ("lipophilicity", "hydrophobicity"),
        ("the coulombic potential", "electrostatics"),
        ("coulombic potential", "electrostatics"),
        ("the electrostatic potential", "electrostatics"),
        ("electrostatic potential", "electrostatics"),
        ("with a b-factor", "with B-factor"),
        ("with b-factors", "with B-factor"),
        ("b-factors", "B-factor"), ("bfactors", "B-factor"),
        ("bfactor", "B-factor"), ("b-values", "B-factor"),
        ("temperature factors", "B-factor"),
        ("temperature factor", "B-factor"),
        // The ground and the ink.
        ("background color", "background"),
        ("background colour", "background"),
        ("silhouette edges", "outlines"), ("silhouettes", "outlines"),
        // What is selected.
        ("the selected atoms", "the selection"),
        ("the selected residues", "the selection"),
        ("the current selection", "the selection"),
        // Atom names with a name of their own.
        ("the alpha carbon atoms", "atoms named CA"),
        ("the alpha carbons", "atoms named CA"),
        ("alpha carbons", "atoms named CA"),
        ("the c-alpha atoms", "atoms named CA"),
        ("the c-alphas", "atoms named CA"),
        ("c-alpha atoms", "atoms named CA"),
        // Distances, the long way round.
        ("farther than", "more than"), ("further than", "more than"),
        // Styles two viewers spell differently.
        ("nonbonded spheres", "spheres"), ("round tube", "tube"),
        // `residues` already means whole residues (§5), so the adjective
        // is true and adds nothing.
        ("the whole residues", "residues"), ("whole residues", "residues"),
        ("the complete residues", "residues"),
        ("complete residues", "residues"),
        ("the whole chains containing", "chains in"),
        ("the whole chain containing", "chains in"),
        ("the chains containing", "chains in"),
        ("the chain containing", "chains in"),
        ("the protein residues of", "the protein in"),
        ("the protein residues in", "the protein in"),
        // Additives a deposited structure carries, by their English names.
        ("the glycerol molecules", "GOL"), ("the glycerol", "GOL"),
        ("the sulfate ions", "SO4"), ("the sulphate ions", "SO4"),
        ("the sulfate", "SO4"), ("the sulphate", "SO4"),
        ("the phosphate ions", "PO4"), ("the phosphate ion", "PO4"),
        ("the heme group", "HEM"), ("the haem group", "HEM"),
        ("the heme", "HEM"), ("the haem", "HEM"),
    ]

    /// Nouns that mean the whole of what is loaded.
    static let wholeModelNouns: [[String]] = [
        ["the", "whole", "structure"], ["the", "entire", "structure"],
        ["the", "whole", "molecule"], ["the", "entire", "molecule"],
        ["the", "whole", "model"], ["the", "entire", "model"],
        ["the", "whole", "complex"], ["the", "entire", "complex"],
        ["all", "of", "the", "atoms"], ["all", "the", "atoms"],
        ["all", "the", "structure"], ["all", "the", "model"],
        ["all", "the", "molecule"], ["all", "the", "complex"],
        ["all", "of", "the", "structure"], ["all", "of", "the", "model"],
        ["all", "of", "the", "molecule"], ["all", "of", "the", "complex"],
        ["the", "molecule"], ["the", "molecules"], ["the", "model"],
        ["the", "structure"], ["the", "complex"],
        // PyMOL's word for what a file loads as. GAWP has one of them.
        ["the", "object"], ["the", "whole", "object"],
    ]

    /// Words after `the model` that show it was not the whole of anything:
    /// `show the model panel`, `show the structure factors`.
    static let notAWholeModel: Set<String> = [
        "panel", "panels", "name", "names", "file", "files", "factor",
        "factors", "id", "ids", "info", "information", "list", "tree",
        "window", "title", "of", "number", "numbers",
    ]

    static let styleFrameNouns: Set<String> = [
        "style", "mode", "representation", "representations", "rep", "form",
        "display",
    ]

    /// Atom names that are also compound codes are NOT taken as atom names:
    /// `the ATP atoms` means the atoms of ATP.
    fileprivate static let notAtomNames: Set<String> = [
        "HOH", "SO4", "PO4", "NAG", "NAD", "HEM", "SAH", "SAM", "PEG",
        "CO3", "NO3", "NH4", "HIS", "SER", "PRO", "PHE", "CYS", "HEC",
        "NAP", "NDP", "PLP", "SEP", "CSO", "HIP", "HID", "HIE", "PCA",
    ]

    /// `CA`, `NZ`, `OD1`, `O1B`, `C5'`: an element letter, then a position.
    fileprivate static func looksLikeAtomName(_ token: Token) -> Bool {
        let raw = token.raw
        guard token.kind == .word, (1...4).contains(raw.count),
              raw == raw.uppercased(),
              let first = raw.first, "CNOSPH".contains(first),
              raw.dropFirst().allSatisfy({
                  $0.isLetter || $0.isNumber || $0 == "'" || $0 == "*"
              }),
              !notAtomNames.contains(raw),
              Vocab.residueNameWords[raw.lowercased()] == nil
        else { return false }
        return true
    }

    /// `in the cysteines` → `in CYS`: a filter's target takes a compound
    /// code and not a noun phrase with a clause of its own (§5).
    fileprivate mutating func residueWordToCode(at k: Int) {
        guard k < t.count else { return }
        var at = k
        if t[at].lower == "the", at + 1 < t.count { at += 1 }
        guard let code = Vocab.residueNameWords[t[at].lower],
              t[at].raw != t[at].raw.uppercased() || t[at].raw.count > 3
        else { return }
        // A number after it is `lysine 72`, which is a residue, not a class.
        if at + 1 < t.count, t[at + 1].kind == .number { return }
        t.replaceSubrange(k...at, with: [Token(kind: .word, raw: code,
                                               lower: code.lowercased(),
                                               value: nil, unit: nil)])
    }

    private static let lightElements: Set<String> = ["C", "N", "O", "S", "P"]

    mutating func rewriteOtherViewersWords() throws {
        guard let first = cur, first.kind == .word else { return }
        let verb = first.lower
        let meaning = Vocab.verbSynonyms[verb] ?? verb
        let after = i + 1
        let selecting = ["show", "hide", "colour", "select", "label"]
            .contains(meaning)
            || ["color", "find", "highlight", "draw", "render"].contains(verb)

        // ── bare words and whole-sentence forms ─────────────────────────
        if after >= t.count {
            if verb == "dssp" {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("compute secondary structure"))
            }
            return
        }
        let rest = t[after...].map(\.lower)
        let restText = rest.joined(separator: " ")

        // **A NAME IS THE USER'S WORD AND IS NOT TRANSLATED.** `name chain
        // I the inhibitor peptide` came out as `call the selection the
        // ligand peptide`: the phrase table below knows `inhibitor` is
        // another viewer's word for the ligand, and does not know it is
        // standing inside a name. So the naming verbs leave before the
        // table runs; the half that is a selection is parsed again as its
        // own statement, and gets the table then.
        if ["name", "call"].contains(verb) {
            try splitNamingOfAnObject(after)
            return
        }

        // `deselect everything` is `select nothing`; `deselect` alone
        // already was, and the object it was given named nothing more.
        if verb == "deselect",
           ["everything", "all", "all atoms", "the selection",
            "all of it"].contains(restText) {
            t.replaceSubrange(i..<t.count, with: Parser.ws("select nothing"))
            return
        }

        // `recalculate the secondary structure`, `assign secondary
        // structure with DSSP`, `run dssp`. One computation, six verbs.
        if ["recalculate", "recompute", "assign", "determine", "calculate",
            "compute", "run", "define", "update", "redo"].contains(verb),
           rest.contains("dssp")
            || find(["secondary", "structure"], from: after) != nil {
            let only: Set<String> = ["the", "secondary", "structure", "with",
                                     "using", "by", "dssp", "again"]
            if rest.allSatisfy({ only.contains($0) }) {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("compute secondary structure"))
                return
            }
        }

        // **`extend the selection to whole residues` IS `select residues
        // in selection`.** Refused until 2026-12-29 on the reasoning that
        // GAWP's `residues` already means whole residues, "so there is
        // nothing to extend" — true of a selection WRITTEN as residues,
        // and not of one that is atoms: `select atoms named CA in chain E`
        // is 336 atoms, and its residues are 2,7xx. PyMOL's `byres` and
        // ChimeraX's `select up` are exactly this step. The refusal below
        // in `parseStatement` still answers the sentence that names no
        // selection, where there really is nothing to extend.
        if ["extend", "expand", "grow", "complete", "widen"].contains(verb),
           rest.first == "the" ? rest.dropFirst().first == "selection"
                               : rest.first == "selection" {
            let tail = Set(rest.drop(while: { $0 != "selection" }).dropFirst())
            let filler: Set<String> = ["to", "the", "whole", "complete",
                                       "full", "entire", "into", "by",
                                       "their", "its"]
            for (noun, unit) in [("residues", "residues"),
                                 ("residue", "residues"),
                                 ("chains", "chains"), ("chain", "chains")]
            where tail.contains(noun)
                && tail.subtracting(filler).subtracting([noun]).isEmpty {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("select \(unit) in selection"))
                return
            }
        }

        // **AN AREA IS COMPUTED, AND `get` IS NOT ALWAYS A FETCH.** `get
        // the area of the ligand` was `load the area of the ligand` — the
        // verb read as PyMOL's `fetch` — and the coverage check, seeing a
        // load that found nothing on a machine with no network, counted
        // the sentence as understood and unverifiable.
        if ["get", "report", "compute", "calculate", "measure", "find",
            "show", "print", "determine"].contains(verb) {
            for head in [["the", "solvent", "accessible", "surface", "area",
                          "of"],
                         ["the", "accessible", "surface", "area", "of"],
                         ["the", "solvent", "accessible", "area", "of"],
                         ["the", "surface", "area", "of"],
                         ["the", "area", "of"], ["the", "sasa", "of"]]
            where has(head, at: after) && after + head.count < t.count {
                let scope = Array(t[(after + head.count)...])
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("compute SASA of") + scope)
                return
            }
            // **AND SO IS A VOLUME.** `measure the volume of the surface`
            // is ChimeraX's `measure volume`: what the molecular surface
            // encloses. `the surface` there is the one GAWP draws when no
            // atoms are named, which covers the polymer and not its
            // solvent — so that is the scope written into the script,
            // where a reader can see it.
            //
            // Not after `show`: `show the volume of the map` is ChimeraX's
            // word for a density map, and that is not a number.
            for head in [["the", "solvent", "excluded", "volume", "of"],
                         ["the", "enclosed", "volume", "of"],
                         ["the", "molecular", "volume", "of"],
                         ["the", "volume", "enclosed", "by"],
                         ["the", "volume", "inside"],
                         ["the", "volume", "of"]]
            where verb != "show" && has(head, at: after)
                && after + head.count < t.count {
                var scope = Array(t[(after + head.count)...])
                if [["the", "surface"], ["the", "molecular", "surface"],
                    ["surface"]].contains(scope.map(\.lower)) {
                    scope = Parser.ws("the polymer")
                }
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("compute the volume of")
                                      + scope)
                return
            }
        }

        // A centre of mass and a radius of gyration are MEASURED. `compute`
        // has its own short list — SASA, secondary structure, Ramachandran,
        // hydrogens — and answered these two with that list.
        if ["compute", "calculate", "report", "find", "get", "determine"]
            .contains(verb) {
            var k = after
            if t[k].lower == "the", k + 1 < t.count { k += 1 }
            if has(["centre", "of", "mass"], at: k)
                || has(["center", "of", "mass"], at: k)
                || has(["radius", "of", "gyration"], at: k) {
                t[i] = Parser.w("measure")
                return
            }
        }

        // `stop the motion`, `stop rocking`. `stop spinning` was already
        // `spin nothing`; a viewer that turns on its own has five names
        // for the turning.
        if verb == "stop",
           ["the motion", "the rotation", "the rocking", "the spin",
            "the spinning", "rocking", "rotating", "moving", "turning",
            "the turning", "the movement"].contains(restText) {
            t.replaceSubrange(i..<t.count, with: Parser.ws("spin nothing"))
            return
        }

        // **THE CAMERA, ASKED TO TAKE IN EVERYTHING.** `zoom to show
        // everything` was `look at show everything`, `zoom to fit the
        // ligand` was `look at fit the ligand`, `fit everything in the
        // view` was an ALIGNMENT of `atoms in the view` that printed
        // nothing at all, and `orient the molecule` looked at something
        // called `the molecule`. Each parsed; none moved the camera.
        do {
            var object: [Token]?
            if verb == "zoom", rest.count > 2, rest[0] == "to",
               ["show", "fit", "see", "include", "frame"].contains(rest[1]) {
                object = Array(t[(after + 2)...])
            } else if ["fit", "frame", "put", "get"].contains(verb) {
                for tail in [["in", "the", "view"], ["into", "the", "view"],
                             ["in", "view"], ["into", "view"],
                             ["in", "the", "window"], ["in", "the", "frame"],
                             ["to", "the", "window"], ["on", "screen"],
                             ["on", "the", "screen"]]
                where rest.count > tail.count
                    && Array(rest.suffix(tail.count)) == tail {
                    object = Array(t[after..<(t.count - tail.count)])
                    break
                }
            } else if ["zoom", "center", "centre", "orient", "focus",
                       "frame"].contains(verb) {
                var k = after
                if has(["in", "on"], at: k) { k += 2 }
                else if ["on", "to", "onto"].contains(t[k].lower) { k += 1 }
                let named = t[k...].map(\.lower)
                // Only when what follows is the whole of what is loaded;
                // `zoom on the ligand` and `orient the protein` are
                // GAWP's own sentences and are read as themselves.
                let camera: Set<String> = ["the", "view", "camera", "whole",
                                           "entire", "model", "molecule",
                                           "structure", "complex", "scene",
                                           "everything", "all"]
                if k < t.count, !named.isEmpty,
                   named.allSatisfy({ camera.contains($0) }),
                   named != ["all"], named != ["the"] {
                    object = Array(t[k...])
                }
            }
            if let object, !object.isEmpty {
                let whole: Set<String> = ["it", "everything", "all", "the",
                                          "whole", "entire", "model",
                                          "molecule", "structure", "complex",
                                          "scene", "view", "camera", "of",
                                          "atoms", "them"]
                if object.allSatisfy({ whole.contains($0.lower) }) {
                    t.replaceSubrange(i..<t.count,
                                      with: Parser.ws("look at atoms"))
                } else {
                    t.replaceSubrange(i..<t.count,
                                      with: Parser.ws("look at") + object)
                }
                return
            }
        }

        // **A STYLE, WHERE IT IS NEAR SOMETHING.** `show the surface
        // within 8 Å of ATP` asked for a surface over the residues near
        // ATP and was read as a selection called `the surface`, filtered
        // by distance — which names no atoms. The residues are what is
        // near; the surface is how they are drawn.
        //
        // NOT with `only`: `show the surface only around the ligand` also
        // asks for the rest of the surface to go, which no single line
        // says, and drawing a second surface beside the first would be a
        // different figure from the one asked for.
        if ["show", "display", "draw"].contains(verb), rest.count > 3,
           rest[0] == "the",
           ["surface", "sticks", "spheres", "cartoon", "ribbon",
            "lines"].contains(rest[1]),
           ["within", "around", "near"].contains(rest[2]) {
            let style = t[after + 1]
            let where_ = Array(t[(after + 2)...])
            t.replaceSubrange(after..<t.count,
                              with: [Parser.w("residues")] + where_
                                  + [Parser.w("as"), style])
        }

        // `bring it back into view`, `bring everything into view`.
        if verb == "bring", rest.count >= 3,
           rest.suffix(2) == ["into", "view"] {
            // What is brought: the whole model, or the thing named.
            var object = Array(t[after..<(t.count - 2)])
            if object.last?.lower == "back" { object.removeLast() }
            let whole: Set<String> = ["it", "everything", "all", "the",
                                      "model", "molecule", "structure",
                                      "protein", "complex", "them"]
            if object.allSatisfy({ whole.contains($0.lower) })
                && object.map(\.lower) != ["the", "protein"] {
                t.replaceSubrange(i..<t.count, with: Parser.ws("look at atoms"))
            } else {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("look at") + object)
            }
            return
        }

        // ── the camera, by other names ──────────────────────────────────
        for prefix in [["center", "and", "zoom", "on"],
                       ["centre", "and", "zoom", "on"],
                       ["zoom", "and", "center", "on"],
                       ["zoom", "and", "centre", "on"],
                       ["focus", "the", "view", "on"],
                       ["focus", "the", "camera", "on"],
                       ["center", "the", "view", "on"],
                       ["centre", "the", "view", "on"],
                       ["center", "the", "camera", "on"],
                       ["centre", "the", "camera", "on"]]
        where has(prefix, at: i) && i + prefix.count < t.count {
            t.replaceSubrange(i..<(i + prefix.count),
                              with: Parser.ws("look at"))
            return
        }

        // NOT `spin`: `spin the protein about x` is GAWP's own sentence
        // and names what turns. This rule took it for a day and wrote
        // `spin x`; `DensityWordsTests` had the line that caught it.
        if ["rotate", "turn", "roll", "rock"].contains(verb) {
            var k = after
            if t[k].lower == "the", k + 1 < t.count { k += 1 }
            let things: Set<String> = ["model", "molecule", "structure",
                                       "camera", "protein", "scene",
                                       "complex", "figure", "image"]
            if things.contains(t[k].lower) {
                let tail = Array(t[(k + 1)...])
                let hasAngle = tail.contains {
                    $0.kind == .number || $0.kind == .measure
                }
                if hasAngle, ["rotate", "turn", "roll"].contains(verb) {
                    // `rotate the model 90 degrees about y` turns the VIEW:
                    // GAWP has one structure and moves the camera round it.
                    t.replaceSubrange(after...k, with: Parser.ws("the view"))
                } else if !hasAngle, verb != "turn" {
                    // No angle: it is asking for motion, which is `spin`.
                    let filler: Set<String> = ["back", "and", "forth",
                                               "continuously", "slowly"]
                    // `around y` names an axis, and `spin` says `about`.
                    let kept = tail.filter { !filler.contains($0.lower) }
                        .map { ["around", "round"].contains($0.lower)
                            ? Parser.w("about") : $0 }
                    // `spin the protein about x` is GAWP's own sentence
                    // and `rock`/`roll` have always reached it with the
                    // protein still in it. Only another viewer's word
                    // for everything is dropped.
                    let named = t[k].lower == "protein"
                        ? Parser.ws("the protein") : []
                    t.replaceSubrange(i..<t.count,
                                      with: [Parser.w("spin")] + named + kept)
                    return
                }
            }
        }

        // `set the style to sticks`: the style of everything, since the
        // sentence names nothing else. `back` is how it is said after a
        // change and adds nothing.
        if ["set", "change", "switch", "turn"].contains(verb),
           let at = find(["the", "style"], from: after), at == after {
            var k = at + 2
            if k < t.count, t[k].lower == "back" { k += 1 }
            if k + 1 == t.count - 1, t[k].lower == "to",
               Vocab.stylePhrases.contains(t[k + 1].lower)
                || Vocab.styleSynonyms[t[k + 1].lower] != nil {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("show atoms as")
                                      + [t[k + 1]])
                return
            }
        }

        // `superpose A onto B using the alpha carbons`. The clause GAWP
        // has is `by their CA atoms` — `AtomSelector` reads it and the
        // report says which atoms were fitted — so `using` is spelled as
        // that clause rather than dropped: what was said is then what the
        // line records.
        if ["align", "compare"].contains(meaning),
           let u = (after..<t.count).first(where: { t[$0].lower == "using" }) {
            var words = t[(u + 1)...].map(\.lower)
            while let w = words.first, ["the", "their", "only"].contains(w) {
                words.removeFirst()
            }
            let said = words.joined(separator: " ")
            let subset: String?
            switch said {
            case "alpha carbons", "ca atoms", "c-alpha atoms", "calpha atoms",
                 "alpha carbon atoms":
                subset = "CA atoms"
            case "backbone", "backbone atoms", "main chain atoms",
                 "main chain":
                subset = "backbone atoms"
            case "all atoms", "every atom":
                subset = "all atoms"
            default:
                subset = nil
            }
            if let subset {
                t.replaceSubrange(u..<t.count,
                                  with: Parser.ws("by their " + subset))
            }
        }

        // `half transparent` is 50%, said in a word.
        if let h = (after..<(t.count - 1)).first(where: {
            t[$0].lower == "half" && t[$0 + 1].lower == "transparent"
        }), let fifty = try? Lexer.tokenise("50%"), fifty.count == 1 {
            t.replaceSubrange(h...h, with: fifty)
        }

        // `the residue ATP` is ATP: a code is a noun phrase by itself, and
        // `residue` in front of one was read as the start of `residue 72`.
        if let r = (after..<(t.count - 1)).first(where: {
            t[$0].lower == "residue" && t[$0 + 1].kind == .word
                && t[$0 + 1].raw.count == 3
                && t[$0 + 1].raw == t[$0 + 1].raw.uppercased()
                && t[$0 + 1].raw.contains(where: \.isLetter)
        }), r + 2 == t.count || t[r + 2].kind != .number {
            let from = r > after && t[r - 1].lower == "the" ? r - 1 : r
            t.removeSubrange(from...r)
        }

        // `atoms named CA, CB, CG and CD`. A residue code is a noun phrase
        // and a list of them has always joined; an atom name is not one,
        // so the head is repeated for each. **ONLY WHEN THE LIST ENDS THE
        // SENTENCE**: `atoms named CA, CB in residue 72` would attach the
        // residue to the last name alone and select every CA in the
        // structure, which is wider than what was said and looks right.
        if let n = (after..<t.count).first(where: {
            t[$0].lower == "named" && $0 > 0
                && ["atoms", "atom"].contains(t[$0 - 1].lower)
        }) {
            func atomName(_ k: Int) -> Bool {
                k < t.count && (t[k].kind == .word || t[k].kind == .number)
                    && t[k].raw.count <= 4
                    && t[k].raw == t[k].raw.uppercased()
                    && t[k].raw.contains(where: \.isLetter)
            }
            var names: [Token] = []
            var k = n + 1
            if atomName(k) {
                names.append(t[k]); k += 1
                while k < t.count {
                    var j = k
                    if t[j].kind == .comma { j += 1 }
                    if j < t.count, ["and", "or"].contains(t[j].lower) {
                        j += 1
                    }
                    guard j > k, atomName(j) else { break }
                    names.append(t[j]); k = j + 1
                }
            }
            if names.count > 1, k == t.count {
                var joined: [Token] = []
                for (x, name) in names.enumerated() {
                    if x > 0 { joined += Parser.ws("and atoms named") }
                    joined.append(name)
                }
                t.replaceSubrange((n + 1)..<t.count, with: joined)
            } else if names.count > 1, verb == "select",
                      ["in", "of", "within"].contains(t[k].lower) {
                // **AND WITH A TAIL, THE TAIL GOES TO EVERY NAME —
                // 2026-12-31.** `select atoms named CA, CB in residue 72`
                // is `atoms named CA in residue 72 and atoms named CB in
                // residue 72`: said once, meant of each. Only under
                // `select`, which takes no clause after its object, so the
                // tail cannot be a colour or a style that belongs to the
                // statement rather than to the names.
                let tail = Array(t[k...])
                var joined: [Token] = []
                for (x, name) in names.enumerated() {
                    if x > 0 { joined += Parser.ws("and atoms named") }
                    joined.append(name)
                    joined += tail
                }
                t.replaceSubrange((n + 1)..<t.count, with: joined)
            }
        }

        // ── atoms written out: `save the selection as a PDB file` ───────
        //
        // The tail names a FORMAT that is written from atoms, so the
        // sentence is `export <those atoms> as <format>`. Before
        // 2026-12-31 `save the selection as a PDB file` was read by the
        // naming rule below as `call the selection a PDB file`, and it
        // named the selection “a PDB file”. `the sequence of chain E` is
        // chain E: the format says a sequence is what is written.
        var writesAtoms = false
        if ["save", "write", "export"].contains(verb), t.count - after >= 2 {
            var k = t.count - 1
            if ["file", "format"].contains(t[k].lower) { k -= 1 }
            if k > after,
               ["pdb", "cif", "mmcif", "fasta"].contains(t[k].lower) {
                let format = t[k].lower
                var p = k - 1
                if p > after, ["a", "an", "the"].contains(t[p].lower) { p -= 1 }
                if p >= after, ["to", "as", "in"].contains(t[p].lower) {
                    var what = Array(t[after..<p])
                    if let f = what.first, ["just", "only"].contains(f.lower) {
                        what.removeFirst()
                    }
                    if what.count > 3,
                       what.prefix(3).map(\.lower) == ["the", "sequence", "of"] {
                        what.removeFirst(3)
                    }
                    t.replaceSubrange(i..<t.count,
                                      with: Parser.ws("export") + what
                                          + Parser.ws("as " + format))
                    writesAtoms = true
                }
            }
        }

        // `save the selection`, and nothing after it: its atoms, to a
        // file. With a name after it the sentence names the selection
        // (below); with none there is nothing to name it, and what the
        // other viewers mean by it is the atoms written out — as `save
        // the molecule` is `export the structure`.
        if ["save", "write"].contains(verb), !writesAtoms {
            let rest = t[after...].map(\.lower)
            if rest == ["the", "selection"]
                || rest == ["the", "selection", "to", "a", "file"]
                || rest == ["the", "selected", "atoms"]
                || rest == ["the", "selected", "atoms", "to", "a", "file"] {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("export the selection as pdb"))
                writesAtoms = true
            }
        }

        // ── views: PyMOL's `view key, store` and `view key, recall` ─────
        let viewNouns: Set<String> = ["view", "scene", "orientation",
                                      "viewpoint"]
        if ["store", "remember", "keep", "record", "save"].contains(verb) {
            var k = after
            if ["the", "a", "this"].contains(t[k].lower), k + 1 < t.count {
                k += 1
            }
            if t[k].lower == "current", k + 1 < t.count { k += 1 }
            // `save` is GAWP's own verb, and `save the view as front` and
            // `save the session` are its own sentences. Only another
            // viewer's noun, or a name given with `called`, is rewritten.
            let another = verb != "save" || t[k].lower == "scene"
                || (k + 1 < t.count
                    && ["called", "named"].contains(t[k + 1].lower))
            if another, viewNouns.contains(t[k].lower) {
                var name = Array(t[(k + 1)...])
                if let f = name.first,
                   ["as", "called", "named"].contains(f.lower) {
                    name.removeFirst()
                }
                // No name: `stored`, and `Canon` says so on the line.
                if name.isEmpty { name = [Parser.w("stored")] }
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("save the view as") + name)
                return
            }
        }
        if ["restore", "recall"].contains(verb) {
            var k = after
            if t[k].lower == "the", k + 1 < t.count { k += 1 }
            var name: [Token]?
            if viewNouns.contains(t[k].lower) {
                var n = Array(t[(k + 1)...])
                if let f = n.first, ["named", "called"].contains(f.lower) {
                    n.removeFirst()
                }
                name = n.isEmpty ? [Parser.w("stored")] : n
            } else if let last = t.last, viewNouns.contains(last.lower),
                      k < t.count - 1 {
                name = Array(t[k..<(t.count - 1)])
            }
            if let name {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("use the") + name
                                      + [Parser.w("view")])
                return
            }
        }

        // ── a mutation, by its other verbs ──────────────────────────────
        if ["swap", "change", "replace", "substitute"].contains(verb),
           t[after].lower == "residue" || Vocab.residueNameWords[t[after].lower] != nil,
           let to = t.indices.last(where: {
               $0 > after + 1
                   && ["to", "with", "for", "by", "into"].contains(t[$0].lower)
           }), to + 1 == t.count - 1,
           Vocab.residueNameWords[t[to + 1].lower] != nil {
            t[i] = Parser.w("mutate")
            t[to] = Parser.w("to")
            return
        }

        // ── naming what is selected ─────────────────────────────────────
        if verb == "rename" || verb == "save", !writesAtoms,
           has(["the", "selection"], at: after), after + 2 < t.count {
            var name = Array(t[(after + 2)...])
            if let f = name.first, ["to", "as"].contains(f.lower) {
                name.removeFirst()
            }
            if !name.isEmpty {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("name the selection") + name)
                return
            }
        }

        // ── fetching ────────────────────────────────────────────────────
        if meaning == "load" {
            for filler in [["the", "coordinates", "from"],
                           ["the", "structure", "from"],
                           ["the", "model", "from"],
                           ["the", "pdb", "file"], ["the", "pdb", "entry"],
                           ["the", "pdb", "id"], ["the", "pdb", "code"],
                           ["pdb", "entry"], ["pdb", "file"], ["pdb", "id"],
                           ["pdb", "code"], ["the", "structure"],
                           ["structure"], ["the", "entry"], ["entry"],
                           ["the", "file"]]
            where has(filler, at: after) && after + filler.count < t.count {
                t.removeSubrange(after..<(after + filler.count))
                break
            }
            for tail in [["from", "the", "protein", "data", "bank"],
                         ["from", "protein", "data", "bank"],
                         ["from", "the", "rcsb", "pdb"],
                         ["from", "rcsb", "pdb"],
                         ["from", "the", "pdb", "database"]]
            where t.count > after + tail.count
                && has(tail, at: t.count - tail.count) {
                t.removeSubrange((t.count - tail.count)..<t.count)
                break
            }
            return
        }

        // ── everything below is about WHAT is being named ───────────────
        //
        // **NOT IN AN ALIGNMENT.** `align A to B by their alpha carbons`
        // has its own clause with its own three subsets (`AtomSelector`),
        // and this table turned `alpha carbons` into `atoms named CA` and
        // `backbone atoms` into `the backbone` inside it — so the clause
        // GAWP already had stopped parsing. Its operands are structures,
        // which this table has no words for.
        if !["align", "compare"].contains(meaning) {
            swapOtherViewersPhrases(from: after)
        }
        // `colour the protein surface by hydrophobicity`: the surface, of
        // which there is one. ONLY UNDER `colour` — `show the protein
        // surface` is `show the protein as surface`, a style said after
        // its noun, and `StyleFirstTests` holds that reading.
        if meaning == "colour" || verb == "color" {
            for noun in [["the", "protein", "surface"],
                         ["the", "molecular", "surface"],
                         ["the", "protein's", "surface"]]
            where has(noun, at: after) {
                t.replaceSubrange(after..<(after + noun.count),
                                  with: Parser.ws("the surface"))
                break
            }
        }

        // The decorations, switched ON. `turn on shadows` already worked;
        // `turn the shadows on`, `switch on outlines` and `enable
        // outlines` did not.
        //
        // **OFF IS NOT REWRITTEN, AND WAS FOR A DAY.** This wrote `show
        // atoms without shadows` for `turn off shadows`. That line parses;
        // run, it prints `decoration without shadows: not applied in v1`
        // and the figure is the same to the pixel (0.0000 changed, with
        // and without). `AddDecorationTests` and `SwitchAndAlgebraTests`
        // both say why the sentence is refused — no form expresses it —
        // and both failed on this rule. They were right.
        //
        // **AND OFF IS REWRITTEN AGAIN, 2026-12-30, because the form now
        // expresses it.** Marc's ruling: build `without <decoration>` for
        // real. `Scene` takes the pass out of the figure, both binaries
        // read that, and the coverage harness compares the figure with and
        // without. The refusal above was right about the sentence it had;
        // the sentence has since been given something to do.
        do {
            var words = t[after...].map(\.lower)
            var on: Bool?
            if verb == "turn", let f = words.first, ["on", "off"].contains(f) {
                on = f == "on"; words.removeFirst()
            } else if verb == "turn", let l = words.last,
                      ["on", "off"].contains(l) {
                on = l == "on"; words.removeLast()
            } else if ["enable", "disable"].contains(verb) {
                on = verb == "enable"
            } else if verb == "switch", let f = words.first,
                      ["on", "off"].contains(f) {
                on = f == "on"; words.removeFirst()
            }
            if words.first == "the" { words.removeFirst() }
            let decoration = words.joined(separator: " ")
            // Not `depth cue`: `show atoms with depth cue` is refused by
            // `UnknownClause` when it is run, so writing it here would be
            // a sentence that parses and is then told no.
            if on == true, ["shadows", "outlines",
                            "ambient occlusion"].contains(decoration) {
                t.replaceSubrange(
                    i..<t.count,
                    with: Parser.ws("show atoms with " + decoration))
                return
            }
            if on == false, ["shadows", "outlines",
                             "ambient occlusion"].contains(decoration) {
                t.replaceSubrange(
                    i..<t.count,
                    with: Parser.ws("show atoms without " + decoration))
                return
            }
        }

        // `set the contour level to 0.9`, `set the map level to 1.0`.
        if verb == "set" {
            for head in [["the", "contour", "level", "to"],
                         ["the", "map", "level", "to"],
                         ["the", "map", "contour", "to"],
                         ["the", "density", "level", "to"],
                         ["the", "contour", "to"]]
            where has(head, at: after) && after + head.count < t.count {
                var level = Array(t[(after + head.count)...])
                if level.count == 1, level[0].kind == .number {
                    level.append(Parser.w("sigma"))
                }
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("show the map at") + level)
                return
            }
        }

        // `render a 300 dpi image`: the page's resolution, said as an
        // adjective of the picture.
        if ["render", "make", "save", "write", "create", "produce",
            "export"].contains(verb) {
            var k = after
            if ["a", "an"].contains(t[k].lower), k + 1 < t.count { k += 1 }
            if let d = (k..<t.count).first(where: {
                t[$0].lower.hasSuffix("dpi")
            }), d <= k + 1, d + 1 == t.count - 1,
               ["image", "picture", "figure", "png", "render",
                "rendering"].contains(t[d + 1].lower),
               t[k].kind == .number || t[k].kind == .measure {
                t.replaceSubrange(i..<t.count,
                                  with: [Parser.w("export"), Parser.w("at")]
                                      + Array(t[k...d]))
                return
            }
        }

        // `generate the symmetry related molecules`, `build the unit
        // cell`: in GAWP the lattice is SHOWN, not made — the copies are
        // instances of the one structure (SYMMETRY_MAPS.md §1.2).
        if ["generate", "build", "create", "make", "reconstruct"]
            .contains(verb) {
            let object = t[after...].map(\.lower).joined(separator: " ")
            if ["the symmetry mates", "symmetry mates",
                "the biological assembly", "the unit cell",
                "the assembly"].contains(object) {
                t[i] = Parser.w("show")
            }
            return
        }

        // `save the molecule` writes coordinates. `save the session` and
        // `save the view` are GAWP's own and are not touched.
        if ["save", "write", "export"].contains(verb) {
            let object = Array(t[after...].map(\.lower))
            if Parser.wholeModelNouns.contains(object)
                || object == ["the", "coordinates"] {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("export the structure"))
                return
            }
            // `save the coordinates as a PDB file`. With a format after
            // it this was `export the coordinates as pdb`, which is not a
            // figure and not the structure, so nothing was written and
            // nothing said so.
            for noun in [["the", "coordinates"]] + Parser.wholeModelNouns
            where has(noun, at: after) && after + noun.count < t.count
                && ["as", "to", "in"].contains(t[after + noun.count].lower) {
                t.replaceSubrange(i..<(after + noun.count),
                                  with: Parser.ws("export the structure"))
                break
            }
            return
        }

        // `list the chains` — `count the chains` names them as well as
        // counting them, and that is the answer wanted.
        // Not `show`: `show the chains` draws them.
        if ["list", "name", "report", "print", "get", "what",
            "which"].contains(verb) {
            let words = t[after...].map(\.lower)
            if [["the", "chains"], ["chains"], ["the", "chain", "names"],
                ["the", "chain", "ids"], ["chain", "ids"],
                ["the", "chain", "identifiers"],
                ["chains", "are", "there"],
                ["the", "names", "of", "the", "chains"]].contains(words) {
                t.replaceSubrange(i..<t.count,
                                  with: Parser.ws("count the chains"))
                return
            }
        }

        // **A MEASUREMENT OF THE ATOMS THAT ARE SELECTED** (2027-01-02).
        // “Measure the angle between three atoms”, “report the torsion
        // angle”: both other viewers' manuals say it this way, because in
        // both you pick the atoms and then ask. The atoms are the
        // selection, so the sentence is `measure the angle of it`, and
        // what that does with a selection that is not three bonded atoms
        // is `MeasureDispatch`'s to say.
        let reporting = ["monitor", "report", "display", "print", "get",
                         "give", "calculate", "compute", "find", "show",
                         "measure"]
        if reporting.contains(verb) {
            func whole(_ pattern: String) -> Bool {
                restText.range(of: "^(the )?" + pattern + "$",
                               options: .regularExpression) != nil
            }
            let picked = "( between (the )?(selected|picked) atoms"
                + "| of the (selection|selected atoms))"
            var kind: String?
            if whole("(bond |valence )?angle( between (the )?(three|3) atoms"
                     + "|" + String(picked.dropFirst()))
                || (verb != "measure" && whole("(bond |valence )?angle")) {
                kind = "angle"
            } else if whole("(dihedral|torsion)( angle)?"
                            + "( between (the )?(four|4) atoms"
                            + "|" + String(picked.dropFirst()))
                || (verb != "measure"
                    && whole("(dihedral|torsion)( angle)?")) {
                kind = "dihedral"
            } else if whole("distance( between (the )?(two|2) atoms"
                            + "|" + String(picked.dropFirst())) {
                kind = "distance"
            }
            if let kind {
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "measure the \(kind) of it"))
                return
            }
            // `the dihedral angle of X` is the dihedral; `the bond angle
            // between A, B and C` is the angle.
            var k = after
            if t[k].lower == "the", k + 1 < t.count { k += 1 }
            if k + 2 < t.count {
                if ["dihedral", "torsion"].contains(t[k].lower),
                   t[k + 1].lower == "angle" {
                    t[k] = Parser.w("dihedral")
                    t.remove(at: k + 1)
                } else if ["bond", "valence"].contains(t[k].lower),
                          t[k + 1].lower == "angle" {
                    t.remove(at: k)
                }
            }
            if k + 1 < t.count, t[k].lower == "torsion",
               t[k + 1].lower == "of" {
                t[k] = Parser.w("dihedral")
            }
        }

        // A measurement, asked for with a reporting verb, and a distance
        // said `from A to B`.
        let measured: Set<String> = ["distance", "angle", "dihedral",
                                     "torsion", "rmsd"]
        if ["monitor", "report", "display", "print", "get", "give",
            "calculate", "compute", "find", "show", "measure"].contains(verb) {
            var k = after
            if t[k].lower == "the", k + 1 < t.count { k += 1 }
            if measured.contains(t[k].lower), k + 2 < t.count {
                if t[k + 1].lower == "from",
                   let to = (k + 2..<t.count).last(where: {
                       t[$0].lower == "to"
                   }), to + 1 < t.count {
                    t[k + 1] = Parser.w("between")
                    t[to] = Parser.w("and")
                }
                if ["between", "of"].contains(t[k + 1].lower),
                   verb != "measure" {
                    t[i] = Parser.w("measure")
                }
                // **AN RMSD BETWEEN TWO STRUCTURES IS `compare`.** `measure`
                // answered *GAWP does not compute an RMSD yet* while
                // `compare 1ubi to 1ubq` printed `RMSD 0.09 Å over 76 CA
                // atoms … reported only, coordinates unmoved` — the number
                // asked for, under a verb nobody asking for an RMSD says.
                if t[k].lower == "rmsd" {
                    t[i] = Parser.w("measure")
                    rewriteRMSDAsCompare()
                    return
                }
            }
        }

        // **A LIGHTING RIG, ASKED FOR AS A SETTING.** `STYLE.md` §6 names
        // five and they are decorations — `show atoms with flat lighting`.
        // ChimeraX's `lighting soft` is ambient light from every direction
        // and no key light, which is what GAWP calls ambient occlusion.
        if ["use", "set", "switch", "apply", "enable", "turn"].contains(verb),
           rest.contains("lighting") || rest.contains("lights") {
            let filler: Set<String> = ["the", "lighting", "lights", "to",
                                       "on", "mode", "preset", "a", "rig"]
            let named = rest.filter { !filler.contains($0) }
                .joined(separator: " ")
            let rigs = ["three point", "three-point", "flat", "rim",
                        "dramatic", "ambient only"]
            if named == "soft" || named == "ambient" {
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "show atoms with ambient occlusion"))
                return
            }
            // `STYLE.md` §6: three point is the rig a figure has until
            // one is named, so `the default lighting` names it.
            if ["default", "standard", "normal"].contains(named) {
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "show atoms with three point lighting"))
                return
            }
            // ChimeraX's `full` is the one with shadows and `simple` the
            // one without; said in English they are the same two answers
            // `ChimeraXDialect` gives the command.
            if named == "full" {
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "show atoms with shadows"))
                return
            }
            if named == "simple" {
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "show atoms without shadows"))
                return
            }
            if rigs.contains(named) {
                let rig = named == "three-point" ? "three point" : named
                t.replaceSubrange(i..<t.count, with: Parser.ws(
                    "show atoms with \(rig) lighting"))
                return
            }
        }

        // A rainbow, and a colour per chain.
        if verb == "rainbow" {
            var object = Array(t[after...])
            if let f = object.first, ["color", "colour"].contains(f.lower) {
                object.removeFirst()
            }
            if let f = object.first, f.lower == "by" { object = [] }
            object = Parser.rainbowObject(object)
            t.replaceSubrange(i..<t.count,
                              with: [Parser.w("colour")] + object
                                  + Parser.ws("by rainbow"))
            return
        }
        if ["color", "colour"].contains(verb) {
            for tail in [["as", "a", "rainbow"], ["in", "a", "rainbow"],
                         ["like", "a", "rainbow"], ["in", "rainbow", "colors"],
                         ["in", "rainbow", "colours"]] {
                guard let at = find(tail, from: after + 1) else { continue }
                // What follows can only say which end is which, and
                // GAWP's rainbow already runs N to C.
                let trailing = t[(at + tail.count)...].map(\.lower)
                let ends: Set<String> = ["from", "the", "n", "c", "to",
                                         "terminus", "n-terminus",
                                         "c-terminus", "blue", "red"]
                guard trailing.allSatisfy({ ends.contains($0) }) else { break }
                let object = Parser.rainbowObject(Array(t[after..<at]))
                t.replaceSubrange(after..<t.count,
                                  with: object + Parser.ws("by rainbow"))
                return
            }
            let said = t[after...].map(\.lower).joined(separator: " ")
            if ["each chain differently", "each chain separately",
                "each chain individually", "each chain a different color",
                "each chain a different colour", "the chains differently",
                "each chain in a different color",
                "each chain in a different colour",
                "the chains individually", "chains differently"]
                .contains(said) {
                t.replaceSubrange(after..<t.count,
                                  with: Parser.ws("the protein by chain"))
                return
            }
        }
        if ["assign", "give"].contains(verb) {
            let said = t[after...].map(\.lower).joined(separator: " ")
            for kind in ["single", "different", "unique", "separate",
                         "distinct"] {
                for spelling in ["color", "colour"]
                where said == "a \(kind) \(spelling) to each chain"
                    || said == "each chain a \(kind) \(spelling)" {
                    t.replaceSubrange(i..<t.count,
                                      with: Parser.ws("colour the protein by chain"))
                    return
                }
            }
        }

        guard selecting || verb == "contour" || verb == "measure"
                || verb == "count" else { return }

        // `the protein's secondary structure`, shown as something, is the
        // protein.
        if let s = find(["secondary", "structure"], from: after + 1),
           s + 2 < t.count, t[s + 2].lower == "as" {
            let owner = t[s - 1]
            for suffix in ["'s", "’s"] where owner.raw.hasSuffix(suffix) {
                let bare = String(owner.raw.dropLast(suffix.count))
                t.replaceSubrange((s - 1)...(s + 1), with: [Token(
                    kind: .word, raw: bare, lower: bare.lowercased(),
                    value: nil, unit: nil)])
                break
            }
        }

        // `the alternate conformation A` is `conformer A`, GAWP's own
        // noun — which includes the atoms every conformer shares, so the
        // chain it draws is whole (`ConformerTests`).
        //
        // **THIS WROTE `atoms with altloc A` FOR A DAY, AND TOOK `conformer
        // A` WITH IT.** No filter is called `altloc`; an unrecognised
        // `with` clause is read as a decoration, and the selection widened
        // to every atom — 843 of 1EJG's 843, where `conformer A` is 637.
        // The rule was checked on 1ATP, which has no alternate locations,
        // so the two answers were the same number. `ConformerTests` runs
        // on a structure that has them and failed 388 times.
        for noun in [["the", "alternate", "conformation"],
                     ["the", "alternate", "location"],
                     ["the", "alternative", "conformation"],
                     ["alternate", "conformation"],
                     ["alternate", "location"], ["altloc"]]
        where has(noun, at: after) && after + noun.count == t.count - 1 {
            t.replaceSubrange(after..<(after + noun.count),
                              with: [Parser.w("conformer")])
            return
        }

        // `the buried cavities`: every cavity is buried — that is what
        // makes it one — and `buried` is a filter of its own, which read
        // the phrase as the buried residues among the lining.
        for k in after..<max(after, t.count - 1)
        where t[k].lower == "buried"
            && ["cavities", "cavity"].contains(t[k + 1].lower) {
            t.remove(at: k)
            break
        }

        // The map, by the name of how it is drawn.
        for noun in [["the", "electron", "density", "mesh"],
                     ["the", "electron", "density", "map"],
                     ["the", "density", "mesh"], ["the", "density", "map"],
                     ["the", "mesh"]]
        where has(noun, at: after) {
            t.replaceSubrange(after..<(after + noun.count),
                              with: Parser.ws("the map"))
            break
        }

        // `the molecule`, `the model`, `the structure`: everything.
        if selecting {
            for noun in Parser.wholeModelNouns where has(noun, at: after) {
                let end = after + noun.count
                if end < t.count,
                   Parser.notAWholeModel.contains(t[end].lower) { break }
                t.replaceSubrange(after..<end, with: [Parser.w("atoms")])
                break
            }
            // `everything that is not selected`, `everything except X`.
            for head in [["everything", "that", "is", "not", "in"],
                         ["everything", "that", "is", "not"],
                         ["everything", "that", "isn't"],
                         ["everything", "except", "for"],
                         ["everything", "except"], ["everything", "but"],
                         ["everything", "other", "than"],
                         ["everything", "not", "in"],
                         ["all", "but"], ["all", "except"]]
            where has(head, at: after) && after + head.count < t.count {
                t.replaceSubrange(after..<(after + head.count),
                                  with: Parser.ws("atoms not in"))
                if t.count == after + 4, t[after + 3].lower == "selected" {
                    t[after + 3] = Parser.w(Vocab.selectionNoun)
                }
                break
            }
        }

        // `show the helices only` is `show only the helices`.
        if meaning == "show", t.count > after + 1, t[t.count - 1].lower == "only" {
            t.removeLast()
            t.insert(Parser.w("only"), at: after)
            return
        }

        // `in sphere style`, `in the cartoon representation`.
        var k = after
        while k < t.count {
            defer { k += 1 }
            guard t[k].lower == "in" else { continue }
            var x = k + 1
            if x < t.count, ["the", "a", "an"].contains(t[x].lower) { x += 1 }
            for length in [3, 2, 1] where x + length < t.count {
                let candidate = t[x..<(x + length)].map(\.lower)
                    .joined(separator: " ")
                guard Vocab.stylePhrases.contains(candidate)
                        || Vocab.styleSynonyms[candidate] != nil
                        || candidate == "ball",
                      Parser.styleFrameNouns.contains(t[x + length].lower)
                else { continue }
                let style = candidate == "ball" ? "spheres" : candidate
                t.replaceSubrange(k...(x + length),
                                  with: [Parser.w("as")] + Parser.ws(style))
                break
            }
        }

        // PyMOL's `and not`, said four ways.
        if selecting {
            for phrase in ["but not in", "and not in", "but not", "and not",
                           "excluding", "other than"] {
                swapAll(phrase, for: "not in", from: after + 1)
            }
            defer {
                // `the cysteines not in …`: the plural is a noun phrase
                // the parser turns into `residues named CYS` only when it
                // stands alone, so it is spelled out when a clause follows.
                var k = after
                if k < t.count, t[k].lower == "the" { k += 1 }
                if k + 1 < t.count, t[k + 1].lower == "not",
                   let code = Vocab.residueNameWords[t[k].lower] {
                    t.replaceSubrange(after...k,
                                      with: Parser.ws("residues named")
                                          + [Token(kind: .word, raw: code,
                                                   lower: code.lowercased(),
                                                   value: nil, unit: nil)])
                }
            }
            if ["select", "find", "hide"].contains(verb) || meaning == "select",
               let at = (after + 1..<t.count).first(where: {
                   t[$0].lower == "without"
               }), at + 1 < t.count,
               ["the", "their", "its"].contains(t[at + 1].lower)
                || t[at + 1].lower == "sidechains" {
                t[at] = Parser.w("not")
                t.insert(Parser.w("in"), at: at + 1)
                if ["their", "its"].contains(t[at + 2].lower) {
                    t[at + 2] = Parser.w("the")
                }
            }
        }

        rewriteDistanceTheLongWay(after)
        if selecting {
            rewriteElementOfThing(after)
            rewriteAtomNameOfThing(after)
            rewriteAtomsOfThing(after)
        }
    }

    /// `show the density around the ligand`, `show the map within 1.6 Å of
    /// ATP` → `show the map with 2 Å carve around the ligand`.
    ///
    /// **`within` ON A MAP WAS ACCEPTED AND IGNORED.** A map is not atoms,
    /// so a distance filter on it has nothing to filter: `show the map
    /// within 2 Å of the ligand` drew all 22,488 triangles of the whole
    /// map and said nothing about the clause. The carve is the form the
    /// volume renderer reads (`SceneRenderer`, "carveRadius"), and with it
    /// the same sentence draws 1,171.
    ///
    /// With no radius, 2 Å — `SYMMETRY_MAPS.md` §2.2's worked example, and
    /// already the renderer's own default — announced by `Canon`.
    mutating func rewriteMapCarve() {
        guard let first = cur else { return }
        let meaning = Vocab.verbSynonyms[first.lower] ?? first.lower
        guard meaning == "show" || first.lower == "contour" else { return }
        let mapWords: Set<String> = ["map", "maps", "density", "densities"]
        guard let at = (i + 1..<t.count).first(where: {
            ["around", "within", "near"].contains(t[$0].lower)
        }), at + 1 < t.count,
        t[(i + 1)..<at].contains(where: { mapWords.contains($0.lower) }),
        !t.contains(where: { $0.lower == "carve" }) else { return }
        if t[at].lower == "within" {
            // The distance is one token or two, as the lexer left it.
            guard let of = ((at + 2)...(at + 3)).first(where: {
                $0 < t.count && t[$0].lower == "of"
            }), of + 1 < t.count, t[at + 1].value != nil else { return }
            let radius = Array(t[(at + 1)..<of])
            t.replaceSubrange(at...of,
                              with: [Parser.w("with")] + radius
                                  + [Parser.w("carve"), Parser.w("around")])
        } else {
            // **THROUGH THE LEXER, not a token made by hand.** The first
            // version built `2 angstroms` itself; the statement rendered
            // `with 2 angstroms carve`, `SceneState` reads the radius by
            // stripping ` Å`, got zero, and carved nothing — a rewrite
            // that parsed and did not work, which is the one kind of
            // progress the coverage figure must not be allowed to count.
            guard let two = try? Lexer.tokenise("2 Å"), !two.isEmpty
            else { return }
            t.replaceSubrange(at...at,
                              with: [Parser.w("with")] + two
                                  + [Parser.w("carve"), Parser.w("around")])
        }
    }

    /// `measure [the] RMSD between A and B` is `compare A to B`.
    ///
    /// Its own function because the sentence arrives two ways: with a
    /// reporting verb, which `rewriteOtherViewersWords` turns into
    /// `measure`, and as a question, which `rewriteWhatIs` does — later.
    /// Called after each, it reads one shape.
    mutating func rewriteRMSDAsCompare() {
        guard let first = cur, first.lower == "measure" else { return }
        var k = i + 1
        if k < t.count, t[k].lower == "the" { k += 1 }
        // `the RMSD between the two structures`: one phrase for both
        // sides, which `LoadedByNumber` gives their names when exactly
        // two are loaded.
        if k + 1 < t.count, t[k].lower == "rmsd",
           ["between", "of", "for"].contains(t[k + 1].lower),
           LoadedByNumber.pairs.contains(
               t[(k + 2)...].map(\.lower).joined(separator: " ")) {
            t.replaceSubrange(i..<t.count,
                              with: [Parser.w("compare")] + t[(k + 2)...])
            return
        }
        guard k + 1 < t.count, t[k].lower == "rmsd",
              t[k + 1].lower == "between",
              let and = ((k + 2)..<t.count).first(where: {
                  t[$0].lower == "and"
              }), and > k + 2, and + 1 < t.count else { return }
        let a = Array(t[(k + 2)..<and])
        let b = Array(t[(and + 1)...])
        t.replaceSubrange(i..<t.count,
                          with: [Parser.w("compare")] + a
                              + [Parser.w("to")] + b)
    }

    /// What a rainbow is painted on. `the chain` and `each protein chain`
    /// name no chain, and a rainbow per chain is what `the protein by
    /// rainbow` draws.
    fileprivate static func rainbowObject(_ object: [Token]) -> [Token] {
        let said = object.map(\.lower).joined(separator: " ")
        if ["", "the chain", "the chains", "each chain", "each protein chain",
            "every chain", "chains", "the protein chain",
            "the protein chains", "the molecule", "the model",
            "the structure"].contains(said) {
            return ws("the protein")
        }
        return object
    }

    /// `the ligand atoms`, `the ATP atoms`, `the chain E atoms` →
    /// `atoms in the ligand`. Only for nouns that are things; `the
    /// selected atoms`, `the carbon atoms` and `the CA atoms` are
    /// adjectives and have rules of their own above.
    fileprivate mutating func rewriteAtomsOfThing(_ after: Int) {
        var k = after
        guard k < t.count else { return }
        let article = t[k].lower == "the"
        if article, k + 1 < t.count { k += 1 }
        guard let atoms = (k + 1..<min(t.count, k + 3)).first(where: {
            t[$0].lower == "atoms"
        }) else { return }
        let thing = Array(t[k..<atoms])
        let words = thing.map(\.lower)
        let isThing: Bool
        if words == ["ligand"] || words == ["protein"]
            || words == ["nucleic", "acid"] || words == ["water"] {
            isThing = article
        } else if words.count == 2, words[0] == "chain" {
            isThing = true
        } else if thing.count == 1, thing[0].raw.count == 3,
                  thing[0].raw == thing[0].raw.uppercased(),
                  thing[0].raw.contains(where: \.isLetter),
                  !Parser.looksLikeAtomName(thing[0])
                    || Parser.notAtomNames.contains(thing[0].raw) {
            isThing = true
        } else {
            isThing = false
        }
        guard isThing else { return }
        let target = (article && words[0] != "chain" && thing[0].raw.count != 3
                      ? [Parser.w("the")] : []) + thing
        t.replaceSubrange(after...atoms,
                          with: Parser.ws("atoms in") + target)
    }

    /// `around X within N`, `around X carved at N` → `within N of X`;
    /// `closer than N to X` → `within N of X`; `more than N away from X`.
    fileprivate mutating func rewriteDistanceTheLongWay(_ after: Int) {
        func measure(at k: Int) -> (tokens: [Token], end: Int)? {
            guard k < t.count,
                  t[k].kind == .measure || t[k].kind == .number else {
                return nil
            }
            if k + 1 < t.count, t[k + 1].kind == .unit {
                return ([t[k], t[k + 1]], k + 2)
            }
            return ([t[k]], k + 1)
        }
        if let a = find(["around"], from: after), a + 1 < t.count {
            var b: Int?
            var skip = 1
            if let within = find(["within"], from: a + 2) {
                b = within
            } else if let carved = find(["carved", "at"], from: a + 2) {
                b = carved; skip = 2
            }
            if let b, let m = measure(at: b + skip), m.end == t.count {
                let target = Array(t[(a + 1)..<b])
                t.replaceSubrange(a..<t.count,
                                  with: [Parser.w("within")] + m.tokens
                                      + [Parser.w("of")] + target)
            }
        }
        for head in [["closer", "than"], ["nearer", "than"]] {
            if let c = find(head, from: after),
               let m = measure(at: c + 2), m.end < t.count,
               t[m.end].lower == "to" {
                t.replaceSubrange(c...m.end,
                                  with: [Parser.w("within")] + m.tokens
                                      + [Parser.w("of")])
            }
        }
        if let away = find(["away", "from"], from: after), away > after {
            t.remove(at: away)
        }
    }

    /// `the carbons of the ligand`, `the ligand carbons`, `the cysteine
    /// sulfurs` → `atoms of element C in the ligand`.
    fileprivate mutating func rewriteElementOfThing(_ after: Int) {
        var k = after
        guard k < t.count else { return }
        if t[k].lower == "the", k + 1 < t.count { k += 1 }
        if let symbol = Vocab.elementWords[t[k].lower],
           Parser.lightElements.contains(symbol) {
            var end = k + 1
            if end < t.count, ["atom", "atoms"].contains(t[end].lower) {
                end += 1
            }
            guard end < t.count,
                  ["of", "in", "on", "from"].contains(t[end].lower)
            else { return }
            let head = Parser.ws("atoms of element") + [Parser.w(symbol),
                                                         Parser.w("in")]
            t.replaceSubrange(after...end, with: head)
            residueWordToCode(at: after + head.count)
            return
        }
        let breaks: Set<String> = ["of", "in", "within", "named", "by", "as",
                                   "with", "and", "or", "not", "to", "from"]
        var j = k + 1
        while j < t.count, j <= k + 3 {
            defer { j += 1 }
            guard let symbol = Vocab.elementWords[t[j].lower],
                  Parser.lightElements.contains(symbol) else { continue }
            var thing = Array(t[after..<j])
            guard !thing.isEmpty,
                  !thing.contains(where: { breaks.contains($0.lower) })
            else { return }
            // `the beta carbons` is an atom NAME by its Greek spelling —
            // `atoms named CB` — and not the carbons of something called
            // beta, which is what this rule wrote.
            let greek: Set<String> = ["alpha", "beta", "gamma", "delta",
                                      "epsilon", "zeta", "eta", "c-alpha",
                                      "c-beta"]
            if let last = thing.last, greek.contains(last.lower) { return }
            // `the ligand's carbon atoms`
            if let last = thing.last {
                for suffix in ["'s", "’s"] where last.raw.hasSuffix(suffix) {
                    let bare = String(last.raw.dropLast(suffix.count))
                    thing[thing.count - 1] = Token(
                        kind: .word, raw: bare, lower: bare.lowercased(),
                        value: nil, unit: nil)
                }
            }
            var end = j + 1
            if end < t.count, ["atom", "atoms"].contains(t[end].lower) {
                end += 1
            }
            // `all oxygen atoms`, `every carbon`: the thing is everything,
            // and `atoms of element O in atoms` selects nothing — which is
            // what this rule wrote for a sentence that had worked before
            // it, until the corpus it was not written for caught it.
            let whole: Set<String> = ["all", "every", "the", "of", "each"]
            if thing.allSatisfy({ whole.contains($0.lower) }) {
                t.replaceSubrange(after..<end,
                                  with: Parser.ws("atoms of element")
                                      + [Parser.w(symbol)])
                return
            }
            let head = Parser.ws("atoms of element") + [Parser.w(symbol),
                                                         Parser.w("in")]
            t.replaceSubrange(after..<end, with: head + thing)
            residueWordToCode(at: after + head.count)
            return
        }
    }

    /// `the CA atoms of chain E`, `atom NZ of residue 72 in chain E`,
    /// and `atoms named CA of chain E` once the phrase table has run.
    fileprivate mutating func rewriteAtomNameOfThing(_ after: Int) {
        var k = after
        guard k < t.count else { return }
        if t[k].lower == "the", k + 1 < t.count { k += 1 }
        // The phrase table wrote `atoms named CA`; an `of` after it is `in`.
        if has(["atoms", "named"], at: after), after + 3 < t.count,
           t[after + 3].lower == "of" {
            t[after + 3] = Parser.w("in")
            residueWordToCode(at: after + 4)
            return
        }
        guard k + 1 < t.count else { return }
        if ["atom", "atoms"].contains(t[k].lower),
           Parser.looksLikeAtomName(t[k + 1]) {
            var head = Parser.ws("atoms named") + [t[k + 1]]
            var end = k + 2
            if end < t.count, ["of", "in", "on"].contains(t[end].lower) {
                head.append(Parser.w("in")); end += 1
            }
            t.replaceSubrange(after..<end, with: head)
            // `residue 72 in chain E` is `residue 72 of chain E`.
            let from = after + head.count
            if let inAt = (from..<t.count).first(where: {
                t[$0].lower == "in"
            }), inAt + 1 < t.count, t[inAt + 1].lower == "chain" {
                t[inAt] = Parser.w("of")
            }
            residueWordToCode(at: from)
            return
        }
        if Parser.looksLikeAtomName(t[k]),
           ["atom", "atoms"].contains(t[k + 1].lower) {
            var head = Parser.ws("atoms named") + [t[k]]
            var end = k + 2
            if end < t.count, ["of", "in", "on"].contains(t[end].lower) {
                head.append(Parser.w("in")); end += 1
            }
            t.replaceSubrange(after..<end, with: head)
            residueWordToCode(at: after + head.count)
        }
    }

    /// `name residues 50 to 55 the glycine loop` is two statements: a
    /// selection, and a name for it. `call that the site` is untouched —
    /// its object is already the selection.
    fileprivate mutating func splitNamingOfAnObject(_ after: Int) throws {
        guard after + 2 < t.count else { return }
        let opener = t[after].lower
        guard !["that", "those", "it", "them", "this", "these",
                Vocab.selectionNoun].contains(opener),
              !has(["the", "selection"], at: after) else { return }
        let said = original.isEmpty
            ? t.map(\.raw).joined(separator: " ") : original
        func attempt(objectEnd: Int, nameStart: Int) throws {
            let object = t[after..<objectEnd].map(\.raw).joined(separator: " ")
            let name = t[nameStart...].map(\.raw).joined(separator: " ")
            guard !object.isEmpty, !name.isEmpty,
                  let selection = try? Canon.parse("select " + object),
                  selection.verb == .select else { return }
            throw GrammarError.meansTwoStatements(
                said, first: selection.render(),
                second: "call the selection the \(name)")
        }
        // The article before the name is the seam when there is one…
        if let the = t.indices.last(where: {
            $0 > after && t[$0].lower == "the"
        }), the + 1 < t.count {
            try attempt(objectEnd: the, nameStart: the + 1)
        }
        // …and otherwise the name is the last word.
        try attempt(objectEnd: t.count - 1, nameStart: t.count - 1)
    }
}

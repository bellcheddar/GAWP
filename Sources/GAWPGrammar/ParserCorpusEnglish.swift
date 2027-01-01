import Foundation

/// **SENTENCES FROM OTHER PEOPLE'S DOCUMENTATION, 2026-12-30.**
///
/// Each rule here takes one way of asking for something GAWP already
/// does, and writes it the way GAWP writes it — so the script records the
/// canonical sentence and the behaviour is the existing one, checked by
/// the existing check. None of them adds a behaviour. A sentence whose
/// behaviour does not exist is not given a rule: it stays refused, and
/// the refusal is the truth about it.
extension Parser {

    /// `the model disappeared, bring it back into view`: what went wrong
    /// is said first and what is wanted second. The complaint is not an
    /// instruction, and what follows it is read as though it stood alone
    /// — which is why this runs before any rule asks what the verb is.
    mutating func dropComplaintBeforeTheRequest() {
        guard let comma = t[i...].firstIndex(where: { $0.kind == .comma }),
              comma > i, comma + 1 < t.count,
              ["disappeared", "vanished", "gone"]
                  .contains(t[comma - 1].lower),
              ["bring", "zoom", "reset", "show", "centre", "center"]
                  .contains(t[comma + 1].lower) else { return }
        t.removeSubrange(i...comma)
    }

    /// **BEFORE THE OTHER VIEWERS' WORDS**, which read `set` as a
    /// setting and would take `set the center of rotation` for a colour.
    ///
    /// The projection a whole sentence asks for, or nil.
    /// The number in a sentence that sets the field of view and says
    /// nothing else: a setting verb, `field of view` (or `fov`), one
    /// number, and only filler besides.
    static func fieldOfViewAsked(_ low: [String]) -> String? {
        guard let lead = low.first,
              ["set", "use", "change", "make", "give"].contains(lead)
        else { return nil }
        var rest = Array(low.dropFirst())
        if let k = rest.firstIndex(of: "field"), k + 2 < rest.count,
           rest[k + 1] == "of", rest[k + 2] == "view" {
            rest.removeSubrange(k...(k + 2))
        } else if let k = rest.firstIndex(of: "fov") {
            rest.remove(at: k)
        } else {
            return nil
        }
        let filler: Set<String> = ["a", "an", "the", "to", "of", "with",
                                   "at", "be", "is", "camera", "camera's",
                                   "view", "it", "degree", "degrees", "°"]
        var numbers: [String] = []
        for w in rest where !filler.contains(w) {
            var n = w
            if n.hasSuffix("°") { n.removeLast() }
            guard !n.isEmpty, n.allSatisfy({ $0.isNumber || $0 == "." }),
                  Double(n) != nil else { return nil }
            numbers.append(n)
        }
        return numbers.count == 1 ? numbers[0] : nil
    }

    static func projectionAsked(_ low: [String]) -> String? {
        var w = low.filter { !["a", "an", "the", "to", "mode"].contains($0) }
        guard let lead = w.first else { return nil }
        let ortho: Set<String> = ["orthographic", "orthoscopic", "ortho",
                                  "orthogonal", "parallel"]
        let nouns: Set<String> = ["camera", "projection", "view"]
        var turnedOff = false
        guard !low.contains("style") else { return nil }
        switch lead {
        case "use", "enable", "set", "activate", "want":
            w.removeFirst()
        case "switch", "change", "go", "turn":
            w.removeFirst()
            if w.first == "into" { w.removeFirst() }
            // “turn off perspective”, “turn perspective off”, “switch on
            // orthographic mode”: this runs before those become `hide`
            // and `show`.
            if let k = w.firstIndex(where: { $0 == "off" || $0 == "on" }) {
                turnedOff = w[k] == "off"
                w.remove(at: k)
            } else if lead == "turn" {
                return nil
            }
        // “turn off perspective” is `hide perspective` by the time this
        // runs, and “turn on …” is `show …`.
        case "show":
            w.removeFirst()
        case "hide":
            w.removeFirst()
            turnedOff = true
        case "make":
            // “make the view orthographic”
            guard w.count == 3, nouns.contains(w[1]) else { return nil }
            if ortho.contains(w[2]) { return "orthographic" }
            return w[2] == "perspective" ? "perspective" : nil
        case "disable":
            w.removeFirst()
            turnedOff = true
        default:
            return nil
        }
        // What is left is the kind, and then perhaps the noun.
        guard let kind = w.first, w.count <= 2,
              w.count == 1 || nouns.contains(w[1]) else { return nil }
        let asked: String
        if ortho.contains(kind) {
            asked = "orthographic"
        } else if kind == "perspective" {
            asked = "perspective"
        } else {
            return nil
        }
        guard turnedOff else { return asked }
        return asked == "orthographic" ? "perspective" : "orthographic"
    }

    /// **“restore the original look”, “reset the display”, “go back to
    /// the default appearance”** — `use the opening look`, 2027-01-01.
    ///
    /// A whole sentence or nothing, as the projection is. Two things it
    /// must not take: a camera (“reset the view” is `look at atoms`, and
    /// stays), and a style sheet somebody named “default” — so a `style`
    /// is only the opening look when the verb can only mean going back.
    /// By the time this runs “restore” has become `use` and “reset” has
    /// become `look at`, so both spellings of each are read.
    static func openingLookAsked(_ low: [String]) -> Bool {
        guard !low.contains("view"), !low.contains("camera"),
              !low.contains("selection") else { return false }
        var w = low.filter { !["a", "an", "the", "to", "back", "its",
                               "my"].contains($0) }
        guard let lead = w.first else { return false }
        let goesBack: Set<String> = ["reset", "revert", "return", "go",
                                     "bring", "put", "recall", "restore"]
        let takes: Set<String> = ["use", "apply", "show"]
        var onlyBack = goesBack.contains(lead)
        if lead == "look", w.count > 1, w[1] == "at" {
            // What “reset …” has become.
            w.removeFirst(2)
            onlyBack = true
        } else if goesBack.contains(lead) || takes.contains(lead) {
            w.removeFirst()
        } else {
            return false
        }
        let first: Set<String> = ["original", "default", "initial",
                                  "opening", "starting", "first"]
        let looks: Set<String> = ["look", "appearance", "display",
                                  "representation", "representations",
                                  "rendering"]
        switch w.count {
        case 2:
            guard first.contains(w[0]) else { return false }
            if looks.contains(w[1]) { return true }
            return onlyBack && lead != "restore"
                && ["style", "styles"].contains(w[1])
        case 1:
            // “reset the look”: nothing to go back to but the first.
            return onlyBack && lead != "restore" && looks.contains(w[0])
        default:
            return false
        }
    }

    /// The camera turns about what it looks at, so the centre of rotation
    /// is `look at` — as ChimeraX's `cofr` is already read.
    // **THE TABLES BELOW ARE MADE ONCE.** They were array literals inside
    // `rewriteCentreOfRotation`, rebuilt for every statement, and that
    // function was 40% of a parse on 2027-01-01 (`sample`, 10,183 of
    // 25,728) for sentences that used none of them. What each matches is
    // what it matched.
    static let viewAlongLeads: [[String]] = [["orient", "the", "view", "along"],
                     ["align", "the", "view", "along"],
                     ["align", "the", "view", "with"],
                     ["look", "down"], ["view", "down"], ["view", "along"],
                     ["orient", "along"]]
    static let clipAroundLeads: [[String]] = [["set", "the", "clipping", "planes", "around"],
                     ["put", "the", "clipping", "planes", "around"],
                     ["place", "the", "clipping", "planes", "around"],
                     ["set", "the", "clip", "planes", "around"],
                     ["set", "the", "slab", "around"],
                     ["clip", "the", "view", "around"],
                     ["clip", "around"]]
    static let centreOfRotationLeads: [[String]] = [["set", "the", "center", "of", "rotation", "to"],
                     ["set", "the", "centre", "of", "rotation", "to"],
                     ["set", "the", "center", "of", "rotation", "on"],
                     ["set", "the", "centre", "of", "rotation", "on"]]
    static let rayTraceLeads: [[String]] = [["ray", "trace"], ["raytrace"], ["ray-trace"],
                     ["render"], ["ray", "trace", "the", "image"],
                     ["ray", "trace", "the", "scene"],
                     ["render", "the", "image"]]
    /// Ways of saying what is on show and what is not, longest first.
    /// Made once: this was built and sorted again for every statement.
    static let onShowSpellings: [([String], String)] = {
        let on = ["displayed", "visible", "shown"]
        var spellings: [([String], String)] = [
            (["the", "atoms", "on", "show"], "the visible atoms"),
            (["what", "is", "on", "show"], "the visible atoms"),
            (["everything", "on", "show"], "the visible atoms"),
            (["the", "atoms", "that", "are", "hidden"], "the hidden atoms"),
            (["the", "residues", "that", "are", "hidden"],
             "the hidden residues"),
        ]
        for word in on {
            spellings += [
                (["the", "atoms", "that", "are", "not", word],
                 "the hidden atoms"),
                (["the", "atoms", "not", word], "the hidden atoms"),
                (["the", "atoms", "that", "are", word], "the visible atoms"),
                (["the", "residues", "that", "have", "atoms", word],
                 "the visible residues"),
                (["the", "residues", "with", "atoms", word],
                 "the visible residues"),
                (["the", "residues", "with", word, "atoms"],
                 "the visible residues"),
                (["the", "residues", "that", "are", "not", word],
                 "the hidden residues"),
                (["the", "residues", "that", "are", word],
                 "the visible residues"),
            ]
        }
        // Longest first: `that are not displayed` before `that are …`.
        return spellings.sorted(by: { $0.0.count > $1.0.count })
    }()

    mutating func rewriteCentreOfRotation() {
        let low = t[i...].map(\.lower)
        if Self.openingLookAsked(low),
           let said = try? Lexer.tokenise("use the opening look") {
            t = Array(t[0..<i]) + said
            return
        }
        // **THE PROJECTION**, 2026-12-31: “use an orthographic camera”,
        // “switch to parallel projection”, “turn off perspective”. A
        // whole sentence or nothing, so “use the orthographic style” is
        // still a style sheet somebody named.
        if let projection = Self.projectionAsked(low),
           let said = try? Lexer.tokenise("use the \(projection) view") {
            t = Array(t[0..<i]) + said
            return
        }
        // “set the field of view to 40 degrees”, “use a 40° field of
        // view”: the same statement PyMOL's `set field_of_view` becomes.
        if let angle = Self.fieldOfViewAsked(low),
           let said = try? Lexer.tokenise("use the \(angle)° perspective view") {
            t = Array(t[0..<i]) + said
            return
        }
        // `show all distances shorter than 3.2 Å between the ligand and
        // the protein`: every pair of atoms within that distance, which
        // is `measure contacts between … within 3.2 Å`.
        // (`select`, because `find` is `select` by the time this runs.)
        if ["show", "find", "measure", "draw", "display", "list", "select"]
            .contains(low.first ?? "") {
            var k = 1
            if k < low.count, low[k] == "all" { k += 1 }
            if k < low.count, low[k] == "the" { k += 1 }
            if k < low.count, low[k] == "distances" {
                k += 1
                var lead = 0
                for words in [["shorter", "than"], ["less", "than"],
                              ["smaller", "than"], ["below"], ["under"],
                              ["within"], ["up", "to"]]
                where k + words.count < low.count
                    && Array(low[k..<(k + words.count)]) == words {
                    lead = words.count
                }
                let at = i + k + lead
                if lead > 0, at < t.count, let value = t[at].value,
                   t[at].kind == .measure || t[at].kind == .number {
                    var next = at + 1
                    if t[at].kind == .number, next < t.count,
                       t[next].kind == .unit
                        || ["angstroms", "angstrom"].contains(t[next].lower) {
                        next += 1
                    }
                    if next < t.count, t[next].lower == "between",
                       let head = try? Lexer.tokenise("measure contacts"),
                       let tail = try? Lexer.tokenise(
                           "within \(Parser.oneDecimal(value)) Å") {
                        t = Array(t[0..<i]) + head + Array(t[next...]) + tail
                        return
                    }
                }
            }
        }
        // `orient the view along the longest axis of the protein`, `look
        // down the long axis of chain I`: `look along the long axis of …`.
        for lead in Self.viewAlongLeads
        where low.count > lead.count + 3
            && low.starts(with: lead) {
            var k = lead.count
            if low[k] == "the" { k += 1 }
            if k + 2 < low.count,
               ["long", "longest", "principal", "main"].contains(low[k]),
               low[k + 1] == "axis", low[k + 2] == "of" {
                t = Array(t[0..<i]) + Parser.ws("look along the long axis of")
                    + Array(t[(i + k + 3)...])
                return
            }
        }
        // `set the clipping planes around the ligand`, `clip around the
        // ligand`: a slab that holds it. Here, before `set X …` is read
        // as a colouring and `around` as `within 5 Å of` — which made
        // this sentence “colour the clipping planes within 5 Å of the
        // ligand”.
        for lead in Self.clipAroundLeads
        where low.count > lead.count
            && low.starts(with: lead) {
            t = Array(t[0..<i]) + Parser.ws("clip the view to")
                + Array(t[(i + lead.count)...])
            return
        }
        for lead in Self.centreOfRotationLeads
        where low.count > lead.count
            && low.starts(with: lead) {
            t = Array(t[0..<i]) + Parser.ws("look at")
                + Array(t[(i + lead.count)...])
            return
        }

        // `set the window size to 1000 by 800`, `set the viewport to 1024
        // by 768`: GAWP has no window a script can size, and what the
        // other viewers size it FOR is the picture. `export at WxH` is
        // the statement that carries a figure's size; in the app it
        // writes nothing until ⌘E, which is what a window size does too.
        if low.count >= 6, low[0] == "set",
           low.contains(where: { ["window", "viewport", "canvas"]
               .contains($0) }) {
            var tail = low
            if let last = tail.last, ["pixels", "px"].contains(last) {
                tail.removeLast()
            }
            let k = tail.count
            if k >= 3, tail[k - 2] == "by" || tail[k - 2] == "x",
               let w = Int(tail[k - 3]), let h = Int(tail[k - 1]) {
                t = Array(t[0..<i]) + [Parser.w("export"), Parser.w("at"),
                                       Parser.w("\(w)x\(h)")]
                return
            }
        }

        // `ray trace at 2400 by 2400 pixels`: there is nothing to trace —
        // the figure is always fully rendered — and the size is the one
        // it is written at, as the PyMOL reader says of `ray 2400, 2400`.
        for lead in Self.rayTraceLeads
        where low.count > lead.count + 1
            && low.starts(with: lead)
            && low[lead.count] == "at"
            && Int(low[lead.count + 1].split(separator: "x").first ?? "")
                != nil {
            t = Array(t[0..<i]) + [Parser.w("export")]
                + Array(t[(i + lead.count)...])
            return
        }

        // **WHAT IS ON SHOW, in the words people use for it.** `the
        // atoms that are not displayed`, `the residues that have atoms
        // displayed`, `the atoms on show`. The engine's words are `the
        // visible atoms`, `the hidden atoms` and the same two for
        // residues (`SelectionEngine.visibility`); these are spliced in
        // token for token, so a number or a name elsewhere in the
        // sentence keeps the token it was read as.
        let present = Set(low)
        for (said, means) in Self.onShowSpellings
        where low.count >= said.count
            && said.allSatisfy(present.contains) {
            for at in 0...(low.count - said.count)
            where low[at..<(at + said.count)].elementsEqual(said) {
                t = Array(t[0..<(i + at)]) + Parser.ws(means)
                    + Array(t[(i + at + said.count)...])
                return
            }
        }

        if low.first == "select" {
            for lead in [["the", "neighbors", "of"], ["the", "neighbours", "of"],
                         ["neighbors", "of"], ["neighbours", "of"],
                         ["the", "atoms", "bonded", "to"],
                         ["atoms", "bonded", "to"]]
            where low.count > lead.count + 1
                && Array(low[1...lead.count]) == lead {
                let x = Array(t[(i + 1 + lead.count)...])
                let both = Parser.ws("not in") + x
                // Lexed, not split on spaces: `2 Å` is a measure, one
                // token with a value, and as two words it is not a
                // distance.
                guard let within = try? Lexer.tokenise("atoms within 2 Å of")
                else { break }
                t = Array(t[0...i]) + within + x + both
                return
            }
        }
        // One bond further out, and up to whole residues.
        let saidAll = low.joined(separator: " ")
        for verb in ["extend", "expand", "grow"]
        where saidAll == "\(verb) the selection by one bond"
            || saidAll == "\(verb) the selection by 1 bond" {
            guard let line = try? Lexer.tokenise(
                "select atoms within 2 Å of the selection") else { break }
            t = Array(t[0..<i]) + line
            return
        }
        if ["broaden the selection", "widen the selection"]
            .contains(saidAll) {
            // The sentence `extend the selection to whole residues` has
            // always been written as. Not `residues of the selection`,
            // which is the atoms of the selection and no more: `of`
            // narrows, and `in` here widens.
            //
            // My first version wrote `residues within 0 Å of the
            // selection` and took `extend the selection to whole
            // residues` with it — the same atoms, and a second spelling
            // of a sentence two committed tests already pinned.
            t = Array(t[0..<i]) + Parser.ws("select residues in selection")
            return
        }
        // `residues with 10 or more atoms`: the count is a filter's
        // property, and the filter has `above` and `below`, both strict.
        for at in low.indices where low[at] == "with" {
            let rest = Array(low[(at + 1)...])
            var means: (take: Int, comparator: String, bound: Int)?
            if rest.count >= 4, let n = Int(rest[0]), rest[1] == "or",
               rest[3] == "atoms" {
                if rest[2] == "more" { means = (4, "above", n - 1) }
                if rest[2] == "fewer" || rest[2] == "less" {
                    means = (4, "below", n + 1)
                }
            }
            if rest.count >= 4, rest[0] == "at", rest[3] == "atoms",
               let n = Int(rest[2]) {
                if rest[1] == "least" { means = (4, "above", n - 1) }
                if rest[1] == "most" { means = (4, "below", n + 1) }
            }
            if rest.count >= 4, rest[1] == "than", rest[3] == "atoms",
               let n = Int(rest[2]) {
                if rest[0] == "more" { means = (4, "above", n) }
                if rest[0] == "fewer" || rest[0] == "less" {
                    means = (4, "below", n)
                }
            }
            guard let m = means, let clause = try? Lexer.tokenise(
                "with atom count \(m.comparator) \(m.bound)")
            else { continue }
            t = Array(t[0..<(i + at)]) + clause
                + Array(t[(i + at + 1 + m.take)...])
            return
        }

        // **A FIGURE WITH NO GROUND, however it is asked for.** `render
        // the image with a transparent background`, `save a transparent
        // background image`, `make the background transparent`, `use a
        // transparent background`. One thing, and GAWP has one sentence
        // for it: the ground a figure is WRITTEN on is the export's, so
        // it is `export with a transparent background` — which in the app
        // writes nothing until ⌘E and in a script is how the figure is
        // written. Before this the first became `show the image with a
        // transparent background`, a decoration nobody draws, and the
        // third `colour the background in transparent`, a colour nobody
        // has.
        //
        // Only when the sentence says NOTHING ELSE. `export as png at
        // 1200x900 with a transparent background` is already the grammar
        // and is left alone, and so is anything that names a file or a
        // selection: a rule that took those would drop the rest of the
        // sentence and call it read.
        if low.first != "export", low.contains("transparent"),
           low.contains(where: { ["background", "ground"].contains($0) }),
           low.allSatisfy({ Self.transparentGroundFiller.contains($0) }) {
            t = Array(t[0..<i])
                + Parser.ws("export with a transparent background")
        }
    }

    /// Every word a request for a transparent ground may be made of. A
    /// word outside it means the sentence asks for something more.
    static let transparentGroundFiller: Set<String> = [
        "transparent", "background", "ground",
        "use", "set", "make", "give", "show", "turn", "render", "save",
        "write", "colour", "color", "ray", "trace", "raytrace", "want",
        "a", "an", "the", "it", "to", "in", "as", "with", "and", "on",
        "be", "is", "i", "please", "image", "picture", "figure", "scene",
        "png",
    ]

    mutating func rewriteCorpusEnglish() {
        guard let first = cur else { return }
        let low = t[i...].map(\.lower)
        let said = low.joined(separator: " ")
        func put(_ sentence: String, then tail: [Token] = []) {
            t = Array(t[0..<i]) + Parser.ws(sentence) + tail
        }
        let styles: Set<String> = ["dots", "sticks", "spheres", "lines",
                                   "surface", "mesh", "cartoon", "ribbon"]
        let showing: Set<String> = ["show", "display", "draw"]

        // `the N-terminal ten residues`, `the first ten residues`: the
        // ends of a chain are its first and last residues, and a count
        // may be spelled. Rewritten in place, on the tokens, so a chain's
        // letter after it keeps its case.
        let spelled = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                       "six": 6, "seven": 7, "eight": 8, "nine": 9,
                       "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15,
                       "twenty": 20, "thirty": 30, "fifty": 50]
        for j in low.indices where j + 1 < low.count {
            var end: String?
            var from = j
            switch low[j] {
            case "first", "last": end = low[j]
            case "n-terminal", "n-terminus": end = "first"
            case "c-terminal", "c-terminus": end = "last"
            case "terminal" where j >= 2 && low[j - 1] == "-":
                if low[j - 2] == "n" { end = "first"; from = j - 2 }
                if low[j - 2] == "c" { end = "last"; from = j - 2 }
            default: break
            }
            guard let end, from >= 1, low[from - 1] == "the" else { continue }
            let next = low[j + 1]
            let count = spelled[next] ?? Int(next)
            let nounAt = count == nil ? j + 1 : j + 2
            guard nounAt < low.count,
                  ["residues", "residue", "amino"].contains(low[nounAt])
            else { continue }
            // Nothing to do for `the first 10 residues` as written.
            if from == j, spelled[next] == nil, low[j] == end,
               low[nounAt] != "amino" { continue }
            var after = nounAt + 1
            if low[nounAt] == "amino", after < low.count,
               ["acids", "acid"].contains(low[after]) { after += 1 }
            let noun = (count ?? 1) == 1 && count == nil ? "residue" : "residues"
            // The count is a NUMBER token: built from words it would be a
            // name, and the phrase read as something called "the first 10
            // residues".
            var phrase = [Parser.w(end)]
            if let count {
                phrase.append(Token(kind: .number, raw: String(count),
                                    lower: String(count),
                                    value: Double(count), unit: nil))
            }
            phrase.append(Parser.w(noun))
            t = Array(t[0..<(i + from)]) + phrase
                + Array(t[(i + after)...])
            return
        }

        // `measure the RMSD without fitting`: a comparison, which reports
        // and moves nothing. Of the two structures, because none is named.
        if ["measure the rmsd without fitting", "report the rmsd without fitting",
            "calculate the rmsd without fitting",
            "measure the rmsd without superposition"].contains(said) {
            put("compare the two structures")
            return
        }

        // `show the backbone atoms along with the ribbon`: the cartoon
        // stays, and the backbone is drawn as atoms beside it.
        // (Matched on its ends: the other viewers' words have already
        // been through the middle.)
        if low.count >= 5, low[0] == "show", low.contains("backbone"),
           ["ribbon", "ribbons", "cartoon"].contains(low[low.count - 1]),
           low[low.count - 2] == "the",
           low.contains("along") || low.contains("alongside")
            || said.contains("as well as"),
           !low.contains("sidechains"), !low.contains("in") {
            put("show the backbone as sticks")
            return
        }

        // `color the residues by their B-factors with a blue white red
        // spectrum`: the scale's colours, said as a palette. Written as
        // `by B-factor from blue to white to red`. The noun at the end is
        // required, so `with a red outline` is nobody's ramp.
        if first.lower == "colour" || first.lower == "color",
           let by = t[i...].firstIndex(where: { $0.lower == "by" }),
           let w = t[by...].firstIndex(where: {
               $0.lower == "with" || $0.lower == "using"
           }), w + 3 < t.count,
           ["spectrum", "ramp", "gradient", "scale", "palette"]
               .contains(t[t.count - 1].lower) {
            var k = w + 1
            if ["a", "an", "the"].contains(t[k].lower) { k += 1 }
            var hues: [Token] = []
            var allColours = true
            while k < t.count - 1 {
                if t[k].kind == .comma || ["to", "and"].contains(t[k].lower) {
                    k += 1
                    continue
                }
                var p = self
                p.i = k
                if (try? p.matchColour()) != nil, p.i == k + 1 {
                    hues.append(t[k])
                } else {
                    allColours = false
                }
                k += 1
            }
            if allColours, (2...5).contains(hues.count) {
                var head = Array(t[0..<w])
                if by + 1 < head.count, head[by + 1].lower == "their" {
                    head.remove(at: by + 1)
                }
                var tail: [Token] = Parser.ws("from")
                for (n, h) in hues.enumerated() {
                    if n > 0 { tail += Parser.ws("to") }
                    tail.append(h)
                }
                t = head + tail
                return
            }
        }

        // `show the density fit along the chain`: the real-space
        // correlation of each residue with the map, which is a colouring.
        if ["show the density fit along the chain",
            "show the fit to density along the chain",
            "show the density fit per residue"].contains(said) {
            put("colour the protein by RSCC")
            return
        }

        // `measure the solvent accessible surface area excluding the
        // solvent`: of everything that is not water.
        if low.count >= 4, Array(low.suffix(3)) == ["excluding", "the", "solvent"]
            || Array(low.suffix(2)) == ["excluding", "solvent"],
           low.contains("area") || low.contains("sasa") {
            put("compute SASA of atoms not in the water")
            return
        }

        // `color by chainbows`: PyMOL's word for a rainbow along each
        // chain, which is what its `util.chainbow` is already read as.
        if ["colour by chainbows", "color by chainbows", "chainbows",
            "colour by chainbow", "color by chainbow"].contains(said) {
            put("colour chain by rainbow")
            return
        }

        // `show the B-factor putty`: the tube whose width is the
        // B-factor, which GAWP calls a worm.
        if showing.contains(first.lower),
           ["the b-factor putty", "b-factor putty", "the putty",
            "the b factor putty", "the b-factor putty representation"]
               .contains(low.dropFirst().joined(separator: " ")) {
            put("show the protein as worm")
            return
        }

        // `open the sequence viewer for chain E`.
        if ["open", "show", "display"].contains(first.lower),
           low.count >= 4,
           Array(low[1...3]) == ["the", "sequence", "viewer"] {
            let rest = Array(t[(i + 4)...])
            if rest.isEmpty {
                put("show the sequence")
            } else if ["for", "of"].contains(rest[0].lower), rest.count > 1 {
                put("show the sequence of", then: Array(rest.dropFirst()))
            }
            return
        }

        // `find the crystal contacts`: the copies the lattice puts beside
        // this one, which `show the symmetry mates` draws.
        if ["find the crystal contacts", "show the crystal contacts",
            "display the crystal contacts",
            "find the crystal packing contacts"].contains(said) {
            put("show the symmetry mates")
            return
        }

        // `use the cartoon ray trace mode with black outlines`: PyMOL's
        // ray_trace_mode 1, whose whole effect is the outline.
        if low.contains("ray"), low.contains("trace"), low.contains("mode"),
           low.last == "outlines" {
            put("show atoms with outlines")
            return
        }

        // `measure the distance between atom NZ of residue 72 and atom
        // O1B of ATP`: one atom, named, and where it is — which GAWP
        // writes `atoms named NZ in residue 72`, as `select` already does.
        if first.lower == "measure" {
            var k = i + 1
            var changed = false
            while k + 2 < t.count {
                if t[k].lower == "atom", t[k + 2].lower == "of",
                   t[k + 1].kind == .word,
                   t[k + 1].raw == t[k + 1].raw.uppercased() {
                    t.replaceSubrange(k...(k + 2), with:
                        Parser.ws("atoms named") + [t[k + 1]]
                        + [Parser.w("in")])
                    changed = true
                    k += 4
                } else {
                    k += 1
                }
            }
            if changed { return }
        }

        // `the atoms within 4.8 Å of the ligand or the ions`: near either.
        // `… of the ligand and the ions` is a different selection — the
        // neighbourhood of the ligand, and the ions — so each side is
        // given its own neighbourhood, at the one distance that was said.
        if ["select", "show", "hide", "colour", "color"]
            .contains(first.lower),
           let within = t[i...].firstIndex(where: { $0.lower == "within" }),
           let of = t[within...].firstIndex(where: { $0.lower == "of" }),
           of > within + 1, of - within <= 3 {
            let ors = t[of...].indices.filter { t[$0].lower == "or" }
            let ands = t[of...].contains { $0.lower == "and" }
            if ors.count == 1, !ands, let or = ors.first,
               or > of + 1, or + 1 < t.count {
                let distance = Array(t[(within + 1)..<of])
                let a = Array(t[(of + 1)..<or])
                let b = Array(t[(or + 1)...])
                t = Array(t[..<within]) + [Parser.w("within")] + distance
                    + [Parser.w("of")] + a + Parser.ws("and atoms within")
                    + distance + [Parser.w("of")] + b
                return
            }
        }

        // `… near the ions but not the ions themselves`: the reflexive
        // adds nothing a selection can use.
        if low.count > 4, ["themselves", "itself"].contains(low.last ?? ""),
           low.contains("not") {
            t.removeLast()
            return
        }

        // `save just the waters to a file`: a structure file of those
        // atoms, which is `export` with an object.
        if ["save", "write"].contains(first.lower), low.count >= 4,
           ["just", "only"].contains(low[1]) {
            var what = Array(t[(i + 2)...])
            let tail = what.map(\.lower).suffix(3)
            if Array(tail) == ["to", "a", "file"] { what.removeLast(3) }
            // `as pdb`, because a file of atoms is what was asked for
            // and without a format this is `export the water`, which is
            // a PICTURE: the sentence was scored as done for months on a
            // PNG of the whole figure arriving.
            let formatted = what.contains {
                ["pdb", "cif", "mmcif", "fasta"].contains($0.lower)
            }
            if !what.isEmpty {
                put("export", then: what
                    + (formatted ? [] : Parser.ws("as pdb")))
                return
            }
        }

        // `set the label color to black`: PyMOL's `set label_color` in
        // words, and GAWP's `colour the labels in black`.
        // `set X to Y` is `colour X in Y` by the end, which left a thing
        // called `the label color` to be looked for among the atoms —
        // so both shapes are taken, whichever this runs before.
        if ["colour", "color", "set", "make", "change"]
            .contains(first.lower), low.count >= 6,
           low[1] == "the", ["label", "labels"].contains(low[2]),
           ["color", "colour"].contains(low[3]),
           ["in", "to"].contains(low[4]) {
            put("colour the labels in", then: Array(t[(i + 5)...]))
            return
        }

        // `select the nucleic acid backbone`, `… the protein backbone`.
        if low.count >= 3, low.last == "backbone",
           ["select", "show", "hide", "colour", "color"]
               .contains(first.lower) {
            let owner = low[1..<(low.count - 1)].joined(separator: " ")
            if ["the nucleic acid", "the protein", "the dna", "the rna",
                "the peptide"].contains(owner) {
                let verb = first.lower == "color" ? "colour" : first.lower
                put("\(verb) the backbone of \(owner)")
                return
            }
        }

        guard showing.contains(first.lower) else { return }
        var rest = Array(t[(i + 1)...])

        // `show the interfaces between the chains`: with nothing named,
        // every interface there is, which is `the interface`.
        if ["the interfaces between the chains",
            "the interface between the chains", "the interfaces",
            "the chain interfaces"]
            .contains(rest.map(\.lower).joined(separator: " ")) {
            put("show the interface")
            return
        }

        // `show the difference map at 3 sigma in green and red`: green
        // above and red below is how GAWP draws a difference map, asked
        // or not (`SceneRenderer`, §2.2 decision 2), so the clause states
        // what the statement does. Any other pair is left to be refused.
        if rest.map(\.lower).starts(with: ["the", "difference", "map"]),
           rest.count >= 7,
           Array(rest.map(\.lower).suffix(4)) == ["in", "green", "and", "red"] {
            t = Array(t[0..<i]) + [Parser.w("show")] + rest.dropLast(4)
            return
        }

        // `show dots on the ligand`: a style, and then what wears it.
        if rest.count >= 3, styles.contains(rest[0].lower),
           ["on", "for"].contains(rest[1].lower) {
            let style = rest[0].lower == "ribbon" ? "cartoon" : rest[0].lower
            t = Array(t[0..<i]) + [Parser.w("show")] + rest.dropFirst(2)
                + Parser.ws("as \(style)")
            return
        }

        // `show the polar contacts of ATP`: one side named, as `find polar
        // contacts to ATP` is.
        if rest.map(\.lower).starts(with: ["the", "polar", "contacts", "of"]),
           rest.count > 4 {
            put("measure polar contacts to", then: Array(rest.dropFirst(4)))
            return
        }

        // `show the surface only around the ligand`: the style is said
        // first and the atoms after it. `around` here is `near`, which is
        // 5 Å and is written down as that.
        if rest.first?.lower == "the" { rest.removeFirst() }
        if rest.count >= 3, styles.contains(rest[0].lower),
           rest[0].lower != "ribbon" {
            var k = 1
            if rest[k].lower == "only" { k += 1 }
            if k < rest.count, ["around", "near"].contains(rest[k].lower),
               k + 1 < rest.count {
                t = Array(t[0..<i]) + Parser.ws("show atoms near")
                    + rest[(k + 1)...] + Parser.ws("as \(rest[0].lower)")
                return
            }
        }

        // `show the density only near the model`: a carve, at the
        // distance `Canon` supplies and says it supplied.
        if rest.count >= 4, ["density", "map"].contains(rest[0].lower),
           rest[1].lower == "only",
           ["near", "around"].contains(rest[2].lower) {
            var what = Array(rest[3...])
            // `the model` is every atom there is, and `the atoms` is how
            // `show the map within 2 Å of the atoms` already writes it.
            if ["the model", "the structure", "the molecule"]
                .contains(what.map(\.lower).joined(separator: " ")) {
                what = Parser.ws("the atoms")
            }
            // 2 Å is the carve the renderer uses when none is said, and
            // `with carve around the atoms` alone is not applied.
            put("show the map with 2 Å carve around", then: what)
            return
        }

        // `show the protein only in cartoon mode`: an atom wears one
        // style at a time, so `only` is already true of every `show`.
        if let only = rest.firstIndex(where: { $0.lower == "only" }),
           only >= 1, only + 2 < rest.count,
           ["in", "as"].contains(rest[only + 1].lower),
           styles.contains(rest[only + 2].lower) {
            let tail = rest[(only + 3)...].map(\.lower)
            if tail.isEmpty || tail == ["mode"]
                || tail == ["representation"] {
                let style = rest[only + 2].lower == "ribbon"
                    ? "cartoon" : rest[only + 2].lower
                t = Array(t[0..<i]) + [Parser.w("show")] + rest[..<only]
                    + Parser.ws("as \(style)")
            }
        }
    }
}

import Foundation

// **ChimeraX'S COMMANDS, READ AS GAWP SENTENCES.**
//
// `command [specifier] [options]`. A command is claimed when the line has
// a command word English does not have (`mmaker`, `hbonds`, `cofr`), or a
// specifier character (`#`, `/`, `:`, `@`, `&`, `|`, `~`), or when EVERY
// word after a shared verb is ChimeraX's own (`hide atoms`, `select
// clear`, `color sel gold`). `hide the protein` has an article in it and
// is English.
enum ChimeraXDialect {

    static func refuse(_ why: String) -> ForeignRefusal {
        ForeignRefusal(why: why)
    }

    struct Reader {
        var t: [String]
        var i = 1
        var notes: [String] = []
        var steps: [String] = []
        var evidence = false
        var unknown: [String] = []

        var cur: String? { i < t.count ? t[i] : nil }
        var low: String? { cur?.lowercased() }
        var rest: [String] { Array(t[min(i, t.count)...]) }
        var atEnd: Bool { i >= t.count }

        /// The specifier at the cursor, or nil when there is none.
        mutating func spec(names: Bool = false) throws -> FSel? {
            var p = ChimeraXSpec(tokens: t, from: i)
            guard let s = try p.parse(allowNames: names) else { return nil }
            i = p.i
            if p.evidence { evidence = true }
            unknown += p.unknownWords
            return s
        }

        mutating func phrase(_ s: FSel?) throws -> String {
            guard let s else { return "everything" }
            let e = try ForeignEmitter.emit(s)
            if !e.steps.isEmpty {
                guard steps.isEmpty else {
                    throw ForeignRefusal(why: "it needs two compound "
                        + "specifiers selected first, and GAWP names one "
                        + "step at a time")
                }
                steps = e.steps
                notes.append("The inner set is selected first, so this "
                    + "line changes the selection.")
            }
            return e.phrase
        }

        mutating func plain(_ s: FSel?) throws -> String {
            let before = steps
            let p = try phrase(s)
            guard steps == before else {
                throw ForeignRefusal(why: "a compound specifier is an "
                    + "argument here; `select` it and `call that` "
                    + "something first")
            }
            return p
        }

        /// Skip `key value` option pairs GAWP has no use for.
        mutating func skipOptions(_ keys: Set<String>) {
            while let k = low, keys.contains(k) {
                i += min(2, t.count - i)
            }
        }
    }

    /// Commands no English sentence begins with.
    static let chimeraOnly: Set<String> = [
        "mmaker", "matchmaker", "hbonds", "cofr", "addh", "swapaa",
        "altlocs", "2dlab", "2dlabels", "scalebar", "windowsize", "molmap",
        "vol", "mousemode", "usage", "nuc", "mlp", "coulombic", "kvfinder",
        "changechains",
        "dssp", "crystalcontacts", "unitcell", "alphafold",
        "~label", "~select", "~show", "~cartoon", "~ribbon", "~surface",
        "~hbonds", "~contacts", "~clashes", "~clip", "~2dlab",
    ]

    /// Second words that make a shared first word ChimeraX's: `lighting
    /// soft`, `material shiny`, `split chains`. The first word alone is
    /// also how an English sentence begins.
    static let shapes: [String: Set<String>] = [
        "lighting": ["soft", "flat", "full", "simple", "gentle", "default",
                     "shadows"],
        "light": ["soft", "flat", "full", "simple", "gentle", "default",
                  "shadows"],
        "material": ["shiny", "dull", "default"],
        "graphics": ["silhouettes"],
        "cartoon": ["style", "suppress", "tether", "byattribute", "hide"],
        "ribbon": ["style", "suppress", "tether", "byattribute", "hide"],
        "preset": ["sticks", "original", "ribbons", "cartoons", "surfaces",
                   "publication", "ghost"],
        "camera": ["ortho", "mono", "perspective", "sbs", "crosseye",
                   "walleye", "tb", "360"],
        "info": ["chains", "residues", "atoms", "models", "polymers"],
        "log": ["clear", "show", "hide"],
        "movie": ["record", "stop", "encode", "reset", "status"],
        "volume": ["hide", "show", "zone"],
        "nucleotides": ["stubs", "ladder", "slab", "fill", "atoms", "tube",
                        "tube/slab"],
        "sym": ["clear"],
        "select": ["clear", "up", "down"],
        "view": ["list", "name", "orient", "initial", "matrix", "delete"],
        "label": ["delete", "height", "size", "offset", "font"],
        "color": ["list", "name", "delete", "show"],
        "colour": ["list"],
        "clip": ["off", "near", "far", "front", "back", "list", "model"],
    ]

    static let styles: [String: String] = [
        "stick": "sticks", "sticks": "sticks", "sphere": "spheres",
        "spheres": "spheres", "ball": "ball and stick",
    ]

    static func read(_ line: String) throws -> ForeignOutput? {
        var tokens = ChimeraXSpec.tokens(line)
        guard !tokens.isEmpty else { return nil }
        // `~label` arrives as `~`, `label`.
        if tokens[0] == "~", tokens.count > 1 {
            tokens.replaceSubrange(0...1, with: ["~" + tokens[1]])
        }
        let name = tokens[0].lowercased()
        var r = Reader(t: tokens)
        // A specifier character anywhere after the command word is
        // evidence, whether or not the specifier then reads.
        let specCharacters = tokens.dropFirst().contains { tok in
            guard let f = tok.first else { return false }
            if tok == "&" || tok == "|" || tok == "~" { return true }
            if f == "#" || f == "@" || f == ":" { return tok.count > 1 }
            // `/E`, `/E:72` — not a path like `~/Desktop/x.png`.
            return f == "/" && tok.count > 1
                && tok.dropFirst().allSatisfy { $0 != "/" && $0 != "." }
        }
        var strong = chimeraOnly.contains(name) || specCharacters
        if let second = tokens[safe: 1]?.lowercased(),
           shapes[name]?.contains(second) == true {
            strong = true
        }
        // Whole lines that are ChimeraX and nothing else.
        if tokens.count == 1, ["tile", "mlp", "clip"].contains(name) {
            strong = true
        }
        if name == "style", let last = tokens.last?.lowercased(),
           styles[last] != nil, tokens.count >= 2,
           tokens.dropFirst().dropLast().allSatisfy({
               ChimeraXSpec.builtins[$0] != nil
           }) {
            strong = true
        }
        if tokens.count == 1, ["surface", "stop", "version"].contains(name) {
            strong = true
        }
        if name == "transparency", tokens.count == 2,
           Double(tokens[1]) != nil {
            strong = true
        }
        if name == "key", tokens.count > 1, tokens.dropFirst().allSatisfy({
            $0.contains(":") && !$0.hasPrefix(":")
        }) {
            strong = true
        }
        let body: [String]?
        do {
            body = try handle(name, &r)
        } catch let refusal as ForeignRefusal {
            if strong || r.evidence { throw refusal }
            return nil
        }
        guard let sentences = body else { return nil }
        // **A SHARED VERB WITH NO EVIDENCE IS GAWP'S.** `hide atoms`,
        // `show atoms` and `select ions` are sentences GAWP writes into
        // its own scripts, and §1 makes the script the state: a line
        // GAWP wrote cannot come back meaning what ChimeraX means by it.
        // The unit suite found all three the first time this file ran.
        guard strong || r.evidence else { return nil }
        return ForeignOutput(sentences: r.steps + sentences, notes: r.notes)
    }

    static func colourWord(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "_", with: " ")
    }

    static func flag(_ s: String?) -> Bool? {
        switch s?.lowercased() {
        case "true", "on", "1", "yes": return true
        case "false", "off", "0", "no": return false
        default: return nil
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func handle(_ name: String, _ r: inout Reader) throws -> [String]? {
        switch name {

        // MARK: what is drawn

        case "show", "hide", "~show":
            let hiding = name != "show"
            let s = try r.spec()
            var target = ""
            if let w = r.low {
                switch w {
                case "atoms", "a", "bonds", "b": target = "atoms"
                case "cartoons", "cartoon", "ribbons", "ribbon", "c", "r":
                    target = "cartoon"
                case "surfaces", "surface", "s": target = "surface"
                case "models", "m": target = ""
                case "target":
                    r.i += 1
                    guard let what = r.low, !what.isEmpty,
                          what.allSatisfy({ "abcrspm".contains($0) })
                    else { return nil }
                    target = ""
                    r.evidence = true
                default: return nil
                }
                r.i += 1
            }
            guard r.atEnd else { return nil }
            if s == nil, target.isEmpty { return nil }
            let p = try r.phrase(s)
            switch (hiding, target) {
            case (false, ""): return ["show \(p)"]
            case (false, "atoms"):
                return s == nil ? ["show everything as sticks"]
                                : ["show \(p) as sticks"]
            case (false, _): return ["show \(p) as \(target)"]
            case (true, ""): return ["hide \(p)"]
            case (true, _):
                return s == nil ? ["hide the \(target)"]
                                : ["hide the \(target) of \(p)"]
            }

        case "style":
            let s = try r.spec()
            guard let w = r.low, let style = styles[w] else {
                throw refuse("`style` wants stick, sphere or ball")
            }
            r.i += 1
            guard r.atEnd else { return nil }
            return ["show \(try r.phrase(s)) as \(style)"]

        case "cartoon", "ribbon", "~cartoon", "~ribbon":
            if name.hasPrefix("~") {
                let s = try r.spec()
                guard r.atEnd else { return nil }
                return s == nil ? ["hide the cartoon"]
                    : ["hide the cartoon of \(try r.phrase(s))"]
            }
            if let w = r.low, ["style", "suppress", "tether", "byattribute"]
                .contains(w) {
                throw refuse("`\(name) \(w)` reshapes ChimeraX's ribbon; "
                    + "GAWP's cartoon has one shape, and `show … as "
                    + "tube` or `as ribbon` are its other backbones")
            }
            if r.low == "hide" {
                r.i += 1
                let s = try r.spec()
                return s == nil ? ["hide the cartoon"]
                    : ["hide the cartoon of \(try r.phrase(s))"]
            }
            let s = try r.spec()
            guard r.atEnd else { return nil }
            return ["show \(try r.phrase(s)) as cartoon"]

        case "surface", "~surface":
            if name == "~surface" || r.low == "hide" || r.low == "close" {
                return ["hide the surface"]
            }
            if r.low == "zone" {
                r.i += 1
                _ = try r.spec()
                guard r.low == "near" else {
                    throw refuse("`surface zone` wants `near` a specifier")
                }
                r.i += 1
                let near = try r.plain(try r.spec())
                var dist = "5"
                while let k = r.low {
                    r.i += 1
                    if k == "dist" || k == "distance", let v = r.cur {
                        dist = v
                    }
                    r.i += 1
                }
                guard let d = Double(dist) else {
                    throw refuse("`\(dist)` is not a distance")
                }
                return ["show the surface within "
                        + "\(ForeignEmitter.number(d)) Å of \(near)"]
            }
            let s = try r.spec()
            guard r.atEnd else {
                throw refuse("`surface \(r.rest.joined(separator: " "))` "
                    + "sets a surface option GAWP does not have")
            }
            return ["show \(try r.phrase(s)) as surface"]

        case "transparency":
            let s = try r.spec()
            guard let v = r.cur, let pct = Double(v), pct >= 0, pct <= 100
            else { throw refuse("`transparency` wants a percentage") }
            r.i += 1
            var layer = "surface"
            if let w = r.low {
                switch w {
                case "target":
                    r.i += 1
                    switch r.low {
                    case "c", "r": layer = "cartoon"
                    case "a": layer = "spheres"
                    case "s": layer = "surface"
                    default:
                        throw refuse("that `transparency` target is "
                            + "several layers at once; GAWP sets one: "
                            + "`make the cartoon 50% transparent`")
                    }
                case "cartoons", "ribbons": layer = "cartoon"
                case "surfaces": layer = "surface"
                case "atoms": layer = "spheres"
                default: throw refuse("`\(w)` is not a layer GAWP fades")
                }
            }
            if s != nil {
                r.notes.append("GAWP fades a whole layer, so the "
                    + "specifier was not used.")
            }
            return ["make the \(layer) \(Int(pct))% transparent"]

        case "size":
            let s = try r.spec()
            guard let what = r.low, let v = r.t.last, let d = Double(v),
                  r.t.count == r.i + 2 else {
                throw refuse("`size` wants a property and a number")
            }
            if s != nil {
                r.notes.append("GAWP sets a size for the whole figure, "
                    + "so the specifier was not used.")
            }
            switch what {
            case "stickradius", "stickrad":
                return ["set the stick radius to \(ForeignEmitter.number(d))"]
            case "ballscale":
                return ["set the sphere scale to \(ForeignEmitter.number(d))"]
            default:
                throw refuse("`size \(what)` is not a size GAWP sets")
            }

        // `changechains I P`, and `changechains /I P`: one chain, one
        // new name. ChimeraX also takes two lists and a specifier that
        // spans chains; each of those is several of GAWP's lines.
        case "changechains":
            // Two bare names first: `I` alone is also how a specifier
            // spells iodine, and read as one this was "the atoms of
            // element I".
            func bare(_ w: String) -> Bool {
                !w.isEmpty && w.allSatisfy { $0.isLetter || $0.isNumber }
            }
            var s: FSel?
            var words = r.rest
            var from: String?
            if words.count == 2, bare(words[0]), bare(words[1]) {
                from = "chain \(words.removeFirst())"
            } else {
                s = try r.spec()
                words = r.rest
                guard s != nil else {
                    throw refuse("GAWP renames one chain a line: "
                        + "`changechains I P`")
                }
            }
            guard words.count == 1, let to = words.first,
                  !to.contains(","), !(from ?? "").contains(",") else {
                throw refuse("GAWP renames one chain a line: "
                    + "`changechains I P`")
            }
            let what = try from ?? r.phrase(s)
            return ["rename \(what) to chain \(to)"]

        case "nuc", "nucleotides":
            // **THIS REFUSED UNTIL 2027-01-01, SAYING GAWP DRAWS A
            // NUCLEIC ACID "AS CARTOON, STICKS OR SURFACE ONLY".** It
            // had drawn three of ChimeraX's four since `Style.swift`'s
            // table was written, and that table names this command in
            // every row. The refusal was older than the feature.
            let s = try r.spec()
            guard let what = r.low else {
                throw refuse("`nucleotides` wants a style: ladder, stubs, "
                    + "fill, slab or atoms")
            }
            r.i += 1
            let option: String
            switch what {
            case "ladder": option = "with a base ladder"
            case "stubs": option = "with base stubs"
            case "fill": option = "with filled bases"
            case "slab":
                option = "with base blocks"
                // `shape box` is the one GAWP draws.
                if r.low == "shape" {
                    r.i += 1
                    guard r.low == "box" else {
                        throw refuse("GAWP's base block is a box, and "
                            + "`shape \(r.cur ?? "")` is another shape")
                    }
                    r.i += 1
                } else {
                    r.notes.append("ChimeraX's slab is an ellipsoid "
                        + "unless told otherwise; GAWP's is a box.")
                }
            case "atoms":
                option = "without bases"
                r.notes.append("ChimeraX's `atoms` leaves the bases to "
                    + "their atoms; here the cartoon draws no base, and "
                    + "the atoms show if a statement shows them.")
            default:
                throw refuse("`nucleotides \(what)` is not one of the "
                    + "base drawings GAWP has: ladder, stubs, fill, "
                    + "slab or atoms")
            }
            guard r.atEnd else {
                throw refuse("GAWP's base drawings take no options, and "
                    + "this gives `\(r.rest.joined(separator: " "))`")
            }
            if s != nil {
                r.notes.append("GAWP draws every base of the figure one "
                    + "way, so the specifier was not used.")
            }
            return ["show the nucleic acid as cartoon \(option)"]

        case "preset":
            // **THIS SAID "`use the default style` goes back" UNTIL
            // 2026-12-31, AND NO SUCH SHEET EXISTS.** I went to read
            // `preset original` as that sentence, ran it, and the CLI
            // answered NOT FOUND — no style sheet called 'default'. A
            // sheet's lines are applied over the scene; nothing takes
            // them off again. So the refusal no longer names a sentence
            // that does not work, and the PyMOL reader's `preset.default`
            // no longer writes one.
            //
            // **AND SINCE 2027-01-01 ONE DOES.** ChimeraX's “original
            // look” is the look a model opened in, and `use the opening
            // look` is GAWP's: every style, colour, label and hide taken
            // back and the defaults applied again. Not ChimeraX's own
            // opening look — GAWP opens a structure its own way — and
            // the note says so. The other presets are still ChimeraX's.
            let named = r.rest.joined(separator: " ").lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if ["original", "original look", "orig"].contains(named) {
                r.i = r.t.count
                r.notes.append("This goes back to the look GAWP opened "
                    + "the structure in, which is not ChimeraX's.")
                return ["use the opening look"]
            }
            throw refuse("ChimeraX's presets are its own looks. GAWP's "
                + "are style sheets — `use the press style`, `use the "
                + "ink style`, `use the wash style` — and `use the "
                + "opening look` goes back to the one a structure "
                + "opened in.")

        // MARK: colour

        case "color", "colour":
            if r.low == "list" {
                r.i += 1
                guard r.atEnd else { return nil }
                return ["show the colours"]
            }
            let schemes: [String: String] = [
                "byhetero": "by heteroatom", "byhet": "by heteroatom",
                "byelement": "by element", "byatom": "by element",
                "bychain": "by chain", "bfactor": "by B-factor",
                "bypolymer": "by chain", "random": "by chain",
                "bynucleotide": "by residue type",
                "byidentity": "by chain",
            ]
            if let w = r.low, let how = schemes[w] {
                r.i += 1
                let s = try r.spec()
                r.skipOptions(["palette", "range", "target"])
                guard r.atEnd else { return nil }
                return ["colour \(try r.phrase(s)) \(how)"]
            }
            let s = try r.spec()
            guard s != nil, let w = r.low else { return nil }
            r.i += 1
            if let how = schemes[w] {
                r.skipOptions(["palette", "range", "target"])
                guard r.atEnd else { return nil }
                return ["colour \(try r.phrase(s)) \(how)"]
            }
            if w == "fromatoms" {
                // **ANSWERED, NOT REFUSED** (2027-01-02). The refusal
                // said GAWP already does this, which is the rule for a
                // setting GAWP is already in: it is answered and writes
                // nothing, as PyMOL's `set antialias` has been since
                // December. Refusing a request for the state the figure
                // is in sent it on to the model with nothing to do.
                guard (try? r.phrase(s)) != nil else { return nil }
                r.notes.append(EnglishSteps.surfaceFollowsAtoms)
                return []
            }
            var colour = colourWord(w)
            // `light blue`, `dark green`.
            if ["light", "dark", "pale", "deep"].contains(colour),
               let more = r.low {
                colour += " " + more
                r.i += 1
            }
            var p = try r.phrase(s)
            if let target = r.low {
                r.i += 1
                var what = target
                if target == "target" { what = r.low ?? ""; r.i += 1 }
                switch what {
                case "cartoons", "ribbons", "c", "r":
                    guard s == .all || s == nil else {
                        throw refuse("it colours part of the ribbon "
                            + "apart from its atoms; GAWP's cartoon takes "
                            + "its residues' colours")
                    }
                    p = "the cartoon"
                case "surfaces", "s": p = "the surface"
                case "atoms", "a": break
                default: return nil
                }
            }
            guard r.atEnd else { return nil }
            return ["colour \(p) in \(colour)"]

        case "rainbow":
            let s = try r.spec()
            let level = r.low ?? "residues"
            if !r.atEnd { r.i += 1 }
            guard r.atEnd else { return nil }
            switch level {
            case "chain", "chains", "polymer", "polymers":
                return ["colour \(try r.phrase(s)) by chain"]
            case "residue", "residues":
                return ["colour \(try r.phrase(s)) by rainbow"]
            default: return nil
            }

        case "mlp":
            throw refuse("it colours a surface by lipophilicity potential "
                + "(MLP), a calculation GAWP does not do. Its nearest is "
                + "`colour the surface by hydrophobicity`.")

        case "coulombic":
            // **REFUSED UNTIL 2026-12-31 for wanting "charges and a
            // calculation GAWP does not do yet".** It does now:
            // `Coulomb.swift`. ChimeraX makes the surface and colours it
            // in the one command, and `show … as surface by …` is the
            // one sentence that does both.
            let s = try r.spec()
            var range: String?
            var key = true
            while let k = r.low {
                r.i += 1
                guard let v = r.cur else {
                    throw refuse("`\(k)` is given no value")
                }
                r.i += 1
                switch k {
                case "key":
                    key = ["true", "t", "1", "on", "yes"]
                        .contains(v.lowercased())
                case "range":
                    let ends = v.split(separator: ",").compactMap {
                        Double($0)
                    }
                    guard ends.count == 2, ends[0] < ends[1] else {
                        throw refuse("`range` wants two numbers, low then "
                            + "high")
                    }
                    range = " from \(ForeignEmitter.number(ends[0])) to "
                          + ForeignEmitter.number(ends[1])
                default:
                    throw refuse("`\(k)` changes how the potential is "
                        + "worked out or drawn, and GAWP's is one "
                        + "calculation — formal charges, ε = 4d, 1.4 Å "
                        + "above the atoms, red to white to blue")
                }
            }
            let who = try r.plain(s)
            let what = s == nil ? "the protein" : who
            r.notes.append("GAWP's potential is Coulomb's law over formal "
                + "charges — acidic and basic side chains, phosphates, "
                + "termini, ions — where ChimeraX assigns partial charges "
                + "to every atom. The pattern is the same; the numbers "
                + "are not.")
            var out = ["show \(what) as surface by electrostatics"
                       + (range ?? "")]
            if !key { out.append("hide the legend") }
            return out

        case "key":
            // **A KEY AS LISTED**, 2027-01-02: `key red:-10 white:0
            // blue:10`. Refused until GAWP's legend could be stated.
            // Colour and value pairs only: ChimeraX's placement, font
            // and border options have no counterpart, since the legend
            // is placed by the figure.
            var stops: [String] = []
            for pair in r.rest {
                let parts = pair.split(separator: ":",
                                       omittingEmptySubsequences: false)
                guard parts.count == 2, !parts[0].isEmpty,
                      let v = Double(parts[1]) else {
                    throw refuse("GAWP's stated key is colours and the "
                        + "values they stand for and nothing else, so "
                        + "`\(pair)` has nowhere to go: `show the legend "
                        + "with red at -10, white at 0 and blue at 10`")
                }
                stops.append("\(Self.colourWord(String(parts[0]))) at "
                             + ForeignEmitter.number(v))
            }
            guard stops.count >= 2 else {
                throw refuse("a key wants two colours at least: `show the "
                    + "legend with red at -10 and blue at 10`")
            }
            r.evidence = true
            r.notes.append("ChimeraX draws a continuous bar; GAWP's legend "
                + "is a swatch a colour, each with its value, and it "
                + "stands in place of the legend the figure would have "
                + "written for itself.")
            return ["show the legend with "
                    + stops.dropLast().joined(separator: ", ")
                    + " and " + (stops.last ?? "")]

        // MARK: selections

        case "select", "~select":
            if name == "~select" || r.low == "clear" {
                if r.low == "clear" { r.i += 1 }
                guard r.atEnd else { return nil }
                return ["select nothing"]
            }
            if r.low == "up", r.t.count == 2 {
                r.notes.append("ChimeraX's `select up` widens one level "
                    + "each time; this is the first, atoms to residues.")
                return ["select residues touching the selection"]
            }
            if r.low == "down", r.t.count == 2 {
                r.evidence = true
                throw refuse("it steps the selection back down a "
                    + "hierarchy ChimeraX remembers; GAWP's selection is "
                    + "the set itself, and `undo` takes the last one back")
            }
            guard let s = try r.spec(names: true), r.atEnd else {
                return nil
            }
            return ["select \(try r.phrase(s))"]

        case "name":
            if r.low == "frozen" { r.i += 1 }
            guard let n = r.cur, ChimeraXSpec.isName(n) else { return nil }
            r.i += 1
            guard let s = try r.spec(), r.atEnd else { return nil }
            return ["select \(try r.phrase(s))", "call that \(n)"]

        case "delete":
            guard let s = try r.spec(), r.atEnd else { return nil }
            return ["delete \(try r.phrase(s))"]

        // MARK: camera

        case "view":
            if r.low == "list", r.t.count == 2 {
                return ["show the views"]
            }
            if r.low == "name" {
                guard r.t.count == 3 else { return nil }
                return ["save the view as \(r.t[2])"]
            }
            guard let s = try r.spec() else { return nil }
            r.skipOptions(["clip", "pad", "frames"])
            guard r.atEnd else { return nil }
            return ["look at \(try r.phrase(s))"]

        case "cofr":
            if r.low == "frontcenter" || r.low == "centerofview" {
                throw refuse("it changes how ChimeraX picks its pivot; "
                    + "GAWP pivots on what you `centre on`")
            }
            guard let s = try r.spec(), r.atEnd else { return nil }
            return ["centre on \(try r.phrase(s))"]

        case "turn":
            guard let ax = r.low, ["x", "y", "z"].contains(ax) else {
                return nil
            }
            r.i += 1
            var degrees = 90.0
            if let v = r.cur, let d = Double(v) { degrees = d; r.i += 1 }
            guard r.atEnd || r.low == "models" || r.low == "center"
                || r.low == "coordinatesystem" else { return nil }
            guard !r.atEnd || r.t.count > 2 else { return nil }
            if r.low == "models" {
                r.notes.append("With one model, turning the model is the "
                    + "same picture as turning the view.")
                r.evidence = true
            }
            return ["turn the view \(ForeignEmitter.number(degrees)) "
                    + "degrees about \(ax)"]

        case "move":
            guard r.t.count == 3, let ax = r.low,
                  ["x", "y", "z"].contains(ax), let d = Double(r.t[2])
            else { return nil }
            // An axis letter and a bare number is this viewer's shape;
            // English says `move 5 Å along x`.
            r.evidence = true
            // **THE SIGN IS TURNED ROUND.** This command moves the model
            // across the screen; GAWP's sentence moves the view, and says
            // in its report which way the figure went.
            return ["pan the view by \(ForeignEmitter.number(-d)) angstroms "
                    + "along \(ax)"]

        case "stop":
            // **ChimeraX's `stop` IS `spin nothing`, SINCE 2026-12-31.** It
            // halts whatever is moving, and in GAWP the only motion is a
            // spin. This refused, with a message naming the sentence to
            // type instead — while `stop the motion`, the same request in
            // English, had been read as that sentence all along. The
            // PARSER still has no verb `stop`: `stop the ligand` and `stop
            // the export` are refused, as `FamiliarSpellingsTests` pins,
            // and only the bare command is read here.
            guard r.atEnd else { return nil }
            return ["spin nothing"]

        case "clip", "~clip":
            if name == "~clip" || r.low == "off" {
                return ["clip nothing"]
            }
            guard r.atEnd else {
                throw refuse("`clip \(r.rest.joined(separator: " "))` "
                    + "places one clipping plane; GAWP reads `clip` and "
                    + "`clip off`")
            }
            return ["clip the view"]

        case "camera":
            switch r.low {
            case "ortho":
                r.i += 1
                guard r.atEnd else { return nil }
                return ["use the orthographic view"]
            case "mono", "perspective":
                // `mono` is ChimeraX's ordinary camera: perspective, one
                // eye.
                r.i += 1
                guard r.atEnd else { return nil }
                return ["use the perspective view"]
            default:
                throw refuse("`camera \(r.low ?? "")` is a stereo or "
                    + "headset mode; GAWP has orthographic and "
                    + "perspective views")
            }

        // MARK: analysis

        case "hbonds", "contacts", "clashes":
            let s = try r.spec()
            let options: Set<String> = [
                "reveal", "log", "makepseudobonds", "color", "radius",
                "dashes", "showdist", "restrict", "interModel",
                "intermodel", "intramol", "intrares", "select", "name",
            ]
            r.skipOptions(options)
            guard r.atEnd else {
                throw refuse("`\(name)` has an option GAWP does not "
                    + "read: \(r.rest.joined(separator: " "))")
            }
            let what = name == "hbonds" ? "hydrogen bonds" : name
            return s == nil ? ["show \(what)"]
                : ["show \(what) to \(try r.plain(s))"]

        case "~hbonds": return ["hide hydrogen bonds"]
        case "~contacts": return ["hide contacts"]
        case "~clashes": return ["hide clashes"]

        case "distance", "angle", "torsion":
            var points: [String] = []
            while let s = try r.spec() { points.append(try r.plain(s)) }
            guard r.atEnd else { return nil }
            let want = name == "distance" ? 2 : name == "angle" ? 3 : 4
            guard points.count == want else {
                if name == "distance", points.count == 1 {
                    return ["measure the distance between \(points[0])"]
                }
                return nil
            }
            let what = name == "torsion" ? "dihedral" : name
            let list = points.dropLast().joined(separator: ", ")
                + " and " + points[points.count - 1]
            return ["measure the \(what) between \(list)"]

        case "measure":
            guard let what = r.low else { return nil }
            r.i += 1
            switch what {
            case "sasa":
                let s = try r.spec()
                guard r.atEnd else { return nil }
                return s == nil ? ["compute SASA"]
                    : ["compute SASA of \(try r.phrase(s))"]
            case "buriedarea":
                guard let a = try r.spec(), r.low == "with" else {
                    return nil
                }
                r.i += 1
                guard let b = try r.spec(), r.atEnd else { return nil }
                return ["measure the buried area between "
                        + "\(try r.plain(a)) and \(try r.plain(b))"]
            case "center", "centre":
                guard let s = try r.spec(), r.atEnd else { return nil }
                // ChimeraX's `measure center` is mass-weighted unless
                // told otherwise, which is the measurement GAWP has.
                return ["measure the centre of mass of \(try r.phrase(s))"]
            default:
                return nil
            }

        case "mmaker", "matchmaker", "align", "rmsd":
            guard let a = try r.spec(), r.low == "to" else { return nil }
            r.i += 1
            guard let b = try r.spec(), r.atEnd else { return nil }
            func model(_ s: FSel) throws -> String {
                // `#2@ca` superposes on alpha carbons, which is what
                // GAWP's `align` does anyway.
                if case .and(let parts) = s,
                   let m = parts.first(where: {
                       if case .model = $0 { return true }
                       return false
                   }) {
                    return try r.plain(m)
                }
                return try r.plain(s)
            }
            let m = try model(a), t = try model(b)
            return name == "rmsd"
                ? ["measure the RMSD between \(m) and \(t)"]
                : ["align \(m) to \(t)"]

        case "fit":
            throw refuse("it fits a model into a map by optimisation, "
                + "which GAWP does not do; it draws the map and the "
                + "model where their files put them")

        case "sym":
            _ = try r.spec()
            if r.low == "assembly", r.i + 1 < r.t.count {
                let id = r.t[r.i + 1]
                return ["show assembly \(id)"]
            }
            guard r.atEnd else { return nil }
            return ["show the assemblies"]

        case "interfaces":
            throw refuse("it draws a network diagram of chain contacts, "
                + "which GAWP does not draw. `measure the buried area "
                + "between chain E and chain I` gives one interface.")

        case "crystalcontacts":
            _ = try r.spec()
            return ["show the crystal contacts"]

        case "unitcell":
            return ["show the unit cell"]

        case "addh":
            let s = try r.spec()
            guard r.atEnd else { return nil }
            return s == nil ? ["add hydrogens"]
                : ["add hydrogens to \(try r.phrase(s))"]

        case "swapaa":
            guard let s = try r.spec(), let aa = r.cur else { return nil }
            r.i += 1
            guard r.atEnd else { return nil }
            return ["mutate \(try r.plain(s)) to \(aa.uppercased())"]

        case "altlocs":
            return ["show the alternate locations"]

        case "info":
            switch r.low {
            case "chains": return ["list the chains"]
            case "residues": return ["count residues"]
            case "atoms": return ["count atoms"]
            default:
                throw refuse("`info \(r.low ?? "")` reports something "
                    + "GAWP has no report for; it has `list the chains`, "
                    + "`count residues`, `count atoms`")
            }

        case "kvfinder":
            return ["select the pocket"]

        case "dssp":
            return ["compute secondary structure"]

        case "seq", "sequence":
            guard r.low == "chain" else { return nil }
            r.i += 1
            guard let s = try r.spec(), r.atEnd else { return nil }
            return ["show the sequence of \(try r.phrase(s))"]

        // MARK: labels and furniture

        case "label", "~label":
            if name == "~label" || r.low == "delete" || r.low == "off" {
                return ["hide the labels"]
            }
            if r.low == "height" {
                // **THE SAME QUANTITY NOW**, 2027-01-02. ChimeraX's
                // height is in ångströms of the scene. Until GAWP had a
                // label height this was refused, since writing `height
                // 1.0` as a label size of 1 would have carried a number
                // across a change of unit, and 1 pt is no label at all.
                r.i += 1
                guard let said = r.cur, let h = Double(said), h > 0,
                      r.i + 1 >= r.t.count else {
                    throw refuse("`label height` wants one height in "
                        + "ångströms, such as `label height 1.5`")
                }
                r.evidence = true
                return ["show atoms with label height "
                        + ForeignEmitter.number(h)]
            }
            guard let s = try r.spec() else { return nil }
            var level = ""
            if let w = r.low, ["residues", "atoms", "models"].contains(w) {
                level = w
                r.i += 1
            }
            var text: String?
            if r.low == "text", let v = r.t[safe: r.i + 1] {
                text = ForeignCommand.unquote(v)
                r.i += 2
            }
            guard r.atEnd else { return nil }
            let p = try r.phrase(s)
            if let text { return ["label \(p) as \"\(text)\""] }
            return [level == "atoms" ? "label \(p) by name" : "label \(p)"]

        case "2dlab", "2dlabels":
            if r.low == "text" || r.low == "create" {
                while let w = r.low, w != "text" { r.i += 1; _ = w }
                guard let v = r.t[safe: r.i + 1] else { return nil }
                // A 2D label is text on the page, and GAWP's page has one
                // place for that: the title. Canonical since 2026-12-30.
                return ["label the figure as \"\(ForeignCommand.unquote(v))\""]
            }
            throw refuse("GAWP reads `2dlab text '…'` only")

        case "~2dlab":
            return ["hide the title"]

        case "scalebar":
            if r.low == "off" { return ["hide the scale bar"] }
            // Canonical GAWP since 2026-12-30, when the scale bar became a
            // thing a script shows; before that these were written with
            // `add`, a verb GAWP has not got, and so were declined.
            guard let v = r.cur, let d = Double(v) else {
                return ["show the scale bar"]
            }
            return ["show a \(ForeignEmitter.number(d)) Å scale bar"]

        // MARK: light and material

        case "lighting", "light":
            guard let w = r.low else { return nil }
            switch w {
            case "soft", "flat", "gentle":
                guard r.t.count == 2 else { return nil }
                return ["use \(w == "gentle" ? "soft" : w) lighting"]
            case "full":
                // ChimeraX's `full` is its lamps plus shadows and
                // occlusion; in GAWP that is the traced figure.
                guard r.t.count == 2 else { return nil }
                return ["show atoms with shadows"]
            case "simple":
                // …and `simple` is the same lamps with neither.
                guard r.t.count == 2 else { return nil }
                return ["show atoms with three point lighting",
                        "show atoms without shadows"]
            case "default":
                return ["use the default lighting"]
            case "shadows":
                guard let on = flag(r.t[safe: 2]) else { return nil }
                return [on ? "add shadows"
                           : "show atoms without shadows"]
            default:
                throw refuse("`\(name) \(w)` sets one lamp; GAWP's "
                    + "lighting is chosen whole: soft, flat, full or "
                    + "simple")
            }

        case "material":
            switch r.low {
            case "shiny": return ["colour atoms in glossy"]
            case "dull": return ["colour atoms in matte"]
            default:
                throw refuse("GAWP's materials are named — matte, "
                    + "glossy, metallic, glass, waxy, clay — and said "
                    + "with a colour: `colour the protein in glossy grey`")
            }

        case "graphics":
            if r.low == "silhouettes", let on = flag(r.t[safe: 2]) {
                return [on ? "add outlines"
                           : "show atoms without outlines"]
            }
            throw refuse("`graphics \(r.rest.joined(separator: " "))` is "
                + "a renderer setting GAWP does not have")

        case "set":
            if r.low == "silhouettes", let on = flag(r.t[safe: 2]) {
                r.evidence = true
                return [on ? "add outlines"
                           : "show atoms without outlines"]
            }
            return nil

        case "windowsize":
            guard r.t.count == 3, let w = Int(r.t[1]), let h = Int(r.t[2])
            else { return nil }
            return ["set the window size to \(w) by \(h)"]

        // MARK: files

        case "open":
            guard r.t.count == 4, r.t[2].lowercased() == "from" else {
                return nil
            }
            switch r.t[3].lowercased() {
            case "emdb":
                r.evidence = true
                return ["load the EMDB map \(r.t[1])"]
            case "eds", "edsdiff":
                r.evidence = true
                return ["fetch the map for \(r.t[1])"]
            case "alphafold":
                r.evidence = true
                return ["load the AlphaFold model for \(r.t[1])"]
            default: return nil
            }

        case "alphafold":
            guard r.low == "fetch", r.t.count == 3 else {
                throw refuse("GAWP reads `alphafold fetch` and a UniProt "
                    + "accession only")
            }
            return ["load the AlphaFold model for \(r.t[2])"]

        case "close":
            guard r.t.count == 2, let s = try r.spec(), r.evidence,
                  case .model(let m) = s else { return nil }
            return ["close \(m)"]

        case "save":
            guard r.t.count >= 2 else { return nil }
            let file = r.t[1]
            r.i = 2
            if file.lowercased().hasSuffix(".cxs") {
                let stem = file.dropLast(4)
                r.notes.append("A ChimeraX session file is ChimeraX's; "
                    + "GAWP's session is its script, saved as "
                    + "\(stem).gawp.")
                r.evidence = true
                return ["save the session as \(stem).gawp"]
            }
            guard !r.atEnd else { return nil }
            var s = "export \(file)"
            var transparent = false
            while let k = r.low {
                guard let v = r.t[safe: r.i + 1] else { return nil }
                switch k {
                case "supersample":
                    r.notes.append("GAWP's export is always supersampled; "
                        + "the factor was not used.")
                case "transparentbackground":
                    transparent = flag(v) ?? false
                case "width":
                    s += " \(v) pixels wide"
                case "height":
                    break
                default: return nil
                }
                r.i += 2
            }
            r.evidence = true
            if transparent { s += " with a transparent background" }
            return [s]

        // `movie record` … `movie encode`: ChimeraX records whatever is
        // drawn between the two. GAWP's movie is the figure turning, so
        // the one that starts the recording is the export, and says so;
        // the rest of the recorder has nothing left to do.
        case "movie":
            let what = r.low
            if what == "record", r.rest.count == 1 {
                r.evidence = true
                r.notes.append("ChimeraX records what is drawn until "
                    + "`movie encode`. GAWP's movie is the figure "
                    + "turning — one whole turn, or the `spin for N "
                    + "seconds` the script names — and this writes it.")
                return ["export a spin movie"]
            }
            throw refuse("GAWP has no movie recorder to stop, encode or "
                + "reset: `movie record` is read as `export a spin "
                + "movie`, which writes the whole movie.")

        // MARK: maps

        case "volume", "vol":
            if r.low == "hide" { return ["hide the map"] }
            if r.low == "show" { return ["show the map"] }
            if r.low == "zone" {
                r.i += 1
                _ = try r.spec()
                guard r.low == "near" else { return nil }
                r.i += 1
                let near = try r.spec()
                var range = 2.0
                if r.low == "range", let v = r.t[safe: r.i + 1],
                   let d = Double(v) {
                    range = d
                }
                var p = try r.plain(near)
                if case .model = near { p = "the model" }
                return ["show the map within "
                        + "\(ForeignEmitter.number(range)) Å of \(p)"]
            }
            _ = try r.spec()
            guard let k = r.low, let v = r.t[safe: r.i + 1] else {
                return nil
            }
            switch k {
            case "style":
                guard ["mesh", "surface"].contains(v.lowercased()) else {
                    throw refuse("GAWP draws a map as mesh or surface")
                }
                return ["show the map as \(v.lowercased())"]
            case "sdlevel", "rmslevel":
                guard let d = Double(v) else { return nil }
                return ["show the map at \(ForeignEmitter.number(d)) sigma"]
            case "level":
                throw refuse("`level` is an absolute density, and GAWP "
                    + "contours in sigma so that a figure says the same "
                    + "thing for every map: `show the map at 1.5 sigma` "
                    + "(ChimeraX's `sdLevel`)")
            case "transparency":
                guard let p = ForeignCommand.percent(v) else { return nil }
                return ["make the map \(p) transparent"]
            default:
                throw refuse("`volume … \(k)` is a map setting GAWP does "
                    + "not have")
            }

        case "molmap":
            throw refuse("it simulates a density map from a model, which "
                + "GAWP does not do; it draws maps it is given")

        // MARK: the program

        case "log":
            throw refuse("GAWP has no log window to clear or show; what "
                + "it did is the script, and what it measured is under "
                + "the statement that measured it")
        case "mousemode":
            throw refuse("GAWP's mouse has one assignment, listed in "
                + "Help; it is not set by command")
        case "usage":
            guard r.t.count == 2 else { return nil }
            return ["help \(r.t[1])"]
        case "version":
            return ["show the version"]
        case "rename":
            guard r.t.count == 3, let s = try r.spec(),
                  case .model(let m) = s, let new = r.cur else {
                return nil
            }
            // **A NAME, NOT A RENAMING.** GAWP keeps the name a structure
            // was loaded under — a script's `load` line has to go on
            // meaning what it says — and gives its atoms a second one,
            // which is what the rest of a ChimeraX script wants from the
            // new name: something to say.
            r.notes.append("GAWP keeps the name a structure was loaded "
                + "under; `\(new)` now names its atoms as well.")
            return ["select \(m)", "call the selection \(new)"]
        case "tile":
            // **THIS SAID "GAWP's side-by-side is a figure with panels"
            // UNTIL 2027-01-01, AND GAWP HAS NO FIGURE WITH PANELS.** Found
            // by going to propose panels as the answer and looking for
            // them: no statement, no exporter, no spec. The second refusal
            // in two days to name something that is not there (see
            // `preset`, above). Whether there should be one is asked of
            // Marc on the decisions page.
            // (Kept for the record of what this said. Since Marc's
            // decision the same day, `tile` is a sentence.)
            guard r.atEnd else {
                throw refuse("`tile` with options lays the models out to "
                    + "a column count or spacing, and GAWP's `tile` "
                    + "chooses its own grid")
            }
            return ["tile"]

        default:
            return nil
        }
    }
}

extension Array {
    subscript(safe k: Int) -> Element? {
        k >= 0 && k < count ? self[k] : nil
    }
}

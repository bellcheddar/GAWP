import Foundation

// **PyMOL'S COMMANDS, READ AS GAWP SENTENCES.**
//
// `command arg, arg, key=value` — and the Python spellings the Wiki uses
// beside it, `util.cbac('resn ATP')` and `print cmd.get_fastastr('chain
// E')`. A command is claimed only with EVIDENCE that the line is PyMOL: a
// command word English does not have (`show_as`, `dss`, `util.cbc`), a
// comma-separated argument list whose first argument is one bare token, a
// keyword argument, or a selection word English does not have (`resn`,
// `byres`, a `/…/` macro). `show the ligand as sticks` has none of these
// and is left to the English parser.
enum PyMOLDialect {

    struct Call {
        var name: String
        var args: [String]
        var kw: [String: String]
        var callForm: Bool
        var hasComma: Bool
    }

    static func call(_ line: String) -> Call? {
        var s = line.trimmingCharacters(in: .whitespaces)
        var python = false
        if s.lowercased().hasPrefix("print ") {
            s = String(s.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            python = true
        } else if s.lowercased().hasPrefix("print("), s.hasSuffix(")") {
            s = String(s.dropFirst(6).dropLast())
            python = true
        }
        if s.hasPrefix("cmd.") { s = String(s.dropFirst(4)); python = true }
        var name = ""
        var rest = Substring(s)
        while let ch = rest.first,
              ch.isLetter || ch.isNumber || ch == "_" || ch == "." {
            name.append(ch)
            rest = rest.dropFirst()
        }
        guard !name.isEmpty, name.first!.isLetter else { return nil }
        var body = String(rest).trimmingCharacters(in: .whitespaces)
        var callForm = false
        if rest.first == "(", body.hasSuffix(")"), name.contains(".")
            || python {
            body = String(body.dropFirst().dropLast())
            callForm = true
        } else if let f = rest.first, f != " " && f != "\t" {
            return nil
        } else if python {
            return nil
        }
        var args = body.isEmpty ? [] : ForeignCommand.splitTopLevel(body, on: ",")
        let hasComma = args.count > 1
        var kw: [String: String] = [:]
        args = args.filter { a in
            guard let eq = a.firstIndex(of: "=") else { return true }
            let key = a[a.startIndex..<eq]
            guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0 == "_" })
            else { return true }
            kw[String(key).lowercased()] = ForeignCommand.unquote(
                String(a[a.index(after: eq)...]))
            return false
        }
        if callForm { args = args.map(ForeignCommand.unquote) }
        return Call(name: name.lowercased(), args: args, kw: kw,
                    callForm: callForm, hasComma: hasComma)
    }

    /// Commands no English sentence begins with.
    static let pymolOnly: Set<String> = [
        "as", "dss", "mplay", "mstop", "mset", "draw", "png", "ray",
        "isomesh", "isosurface", "isodot", "super", "cealign", "symexp",
        "enable", "disable", "remove", "spectrum", "cartoon", "orient",
        "reinitialize", "deselect", "iterate", "alter", "viewport",
        "rebuild", "refresh", "unset", "pseudoatom", "create", "extract",
        "stereo", "rock", "mview", "frame", "intra_fit", "fit", "pair_fit",
        "sort", "bond", "unbond", "valence", "fab", "smooth", "morph",
    ]

    /// PyMOL commands that are also the first word of an English
    /// sentence — `draw the protein as ribbons`, `remove the waters`,
    /// `orient the protein`, `rock`. The word alone proves nothing; the
    /// arguments have to.
    static let englishToo: Set<String> = [
        "draw", "orient", "remove", "rock", "fit", "sort", "smooth",
        "create", "extract", "frame", "bond", "enable", "disable",
        "stereo", "morph", "refresh", "rebuild", "ray",
    ]

    struct Reader {
        var notes: [String] = []
        var steps: [String] = []
        var evidence = false

        mutating func phrase(_ s: String?) throws -> String {
            let text = (s ?? "").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty,
                  let (sel, p) = try PyMOLSelection.parse(text) else {
                return "everything"
            }
            if p.evidence { evidence = true }
            if p.mixedWithoutParentheses {
                notes.append("`\(text)` mixes `and` with `or` and has no "
                    + "parentheses; it was read with `and` binding tighter.")
            }
            let e = try ForeignEmitter.emit(sel)
            if !e.steps.isEmpty {
                guard steps.isEmpty else {
                    throw ForeignRefusal(why: "it needs two compound "
                        + "selections selected first, and GAWP names one "
                        + "step at a time: `select` each and `call that` "
                        + "something")
                }
                steps = e.steps
                notes.append("The inner set is selected first, so this "
                    + "line changes the selection.")
            }
            return e.phrase
        }

        /// A phrase that must be a single plain set: an argument of a
        /// measurement, where a step would not survive the next argument.
        mutating func plain(_ s: String) throws -> String {
            let before = steps
            let p = try phrase(s)
            guard steps == before else {
                throw ForeignRefusal(why: "`\(s)` is a compound selection "
                    + "as an argument; `select` it and `call that` "
                    + "something first")
            }
            return p
        }
    }

    static let reps: [String: String] = [
        "sticks": "sticks", "stick": "sticks", "licorice": "sticks",
        "spheres": "spheres", "sphere": "spheres",
        "nb_spheres": "spheres", "nonbonded": "spheres",
        "lines": "lines", "line": "lines", "wire": "lines",
        "cartoon": "cartoon", "ribbon": "ribbon", "surface": "surface",
        "mesh": "mesh", "dots": "dots",
    ]

    static let cartoonKinds: [String: String] = [
        "tube": "tube", "loop": "tube", "putty": "worm",
        "automatic": "cartoon", "rectangle": "cartoon", "oval": "cartoon",
        "arrow": "cartoon", "dumbbell": "cartoon",
    ]

    static let carbonColours: [Character: String] = [
        "g": "green", "c": "cyan", "m": "magenta", "y": "yellow",
        "s": "salmon", "w": "white", "b": "slate", "o": "orange",
        "p": "purple", "k": "pink",
    ]

    static func colour(_ raw: String) -> String {
        let c = ForeignCommand.unquote(raw).lowercased()
        switch c {
        case "carbon": return "green"
        case "nitrogen": return "blue"
        case "oxygen": return "red"
        case "hydrogen": return "white"
        case "sulfur": return "yellow"
        default: break
        }
        for stem in ["grey", "gray"] where c.hasPrefix(stem) {
            if let n = Int(c.dropFirst(4)) {
                return n >= 70 ? "light grey" : n <= 30 ? "dark grey" : "grey"
            }
        }
        if c.hasPrefix("0x"), c.count == 8 {
            return "#" + c.dropFirst(2).uppercased()
        }
        return c.replacingOccurrences(of: "_", with: " ")
    }

    static func axis(_ s: String) -> String? {
        let a = s.lowercased()
        return ["x", "y", "z"].contains(a) ? a : nil
    }

    /// One bare word: a name, a file, a colour.
    static func isToken(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy {
            $0.isLetter || $0.isNumber || "_.-~/".contains($0)
        } && !(s.hasPrefix("/") && s.contains(":"))
    }

    /// A PyMOL object or selection name.
    static func isName(_ s: String) -> Bool {
        guard let f = s.first, f.isLetter || f.isNumber || f == "_" else {
            return false
        }
        return s.allSatisfy { $0.isLetter || $0.isNumber || "_.-".contains($0) }
    }

    static func on(_ v: String) -> Bool? {
        switch v.lowercased() {
        case "1", "on", "true", "yes": return true
        case "0", "off", "false", "no": return false
        default: return nil
        }
    }

    static func read(_ line: String) throws -> ForeignOutput? {
        if line.hasPrefix("@") {
            let file = String(line.dropFirst())
                .trimmingCharacters(in: .whitespaces)
            guard isToken(file) else { return nil }
            return ForeignOutput(sentences: ["load \(file)"])
        }
        guard let c = call(line) else { return nil }
        var r = Reader()
        let strong = c.callForm || !c.kw.isEmpty || c.name.contains("_")
            || c.name.contains(".")
            || (pymolOnly.contains(c.name) && !englishToo.contains(c.name))
        let body: [String]?
        do {
            body = try handle(c, &r, strong: strong)
        } catch let refusal as ForeignRefusal {
            // A comma alone is not evidence: `colour red, the protein`
            // is English with a comma in it, and GAWP reads it.
            if strong || r.evidence { throw refusal }
            return nil
        }
        guard let sentences = body else { return nil }
        return ForeignOutput(sentences: r.steps + sentences, notes: r.notes)
    }

    static func refuse(_ why: String) -> ForeignRefusal {
        ForeignRefusal(why: why)
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func handle(_ c: Call, _ r: inout Reader,
                       strong: Bool) throws -> [String]? {
        let a = c.args
        let n = a.count
        func arg(_ k: Int) -> String? { k < n ? a[k] : nil }

        switch c.name {

        // MARK: what is drawn

        case "show", "as", "show_as":
            guard let first = arg(0), n <= 2 else { return nil }
            let rep = first.lowercased()
            let always = c.name != "show"
            if let style = reps[rep] {
                guard always || c.hasComma else { return nil }
                return ["show \(try r.phrase(arg(1))) as \(style)"]
            }
            guard c.hasComma else { return nil }
            switch rep {
            case "everything": return ["show \(try r.phrase(arg(1)))"]
            case "labels": return ["label \(try r.phrase(arg(1)))"]
            case "cell": return ["show the unit cell"]
            default: return nil
            }

        case "hide":
            guard let first = arg(0), n <= 2 else { return nil }
            let rep = first.lowercased()
            if let style = reps[rep] {
                guard c.hasComma else { return nil }
                return ["hide the \(style) of \(try r.phrase(arg(1)))"]
            }
            if c.hasComma {
                switch rep {
                case "everything": return ["hide \(try r.phrase(arg(1)))"]
                case "labels": return ["hide the labels"]
                case "cell": return ["hide the unit cell"]
                default: return nil
                }
            }
            let p = try r.phrase(first)
            guard r.evidence else { return nil }
            return ["hide \(p)"]

        case "cartoon":
            guard let kind = arg(0), n <= 2 else { return nil }
            if kind.lowercased() == "skip" {
                return ["hide the cartoon of \(try r.phrase(arg(1)))"]
            }
            guard let style = cartoonKinds[kind.lowercased()] else {
                // ChimeraX has a `cartoon` command too.
                guard c.hasComma else { return nil }
                throw refuse("`cartoon \(kind)` is not a cartoon type "
                    + "GAWP reads")
            }
            if kind.lowercased() == "loop" {
                r.notes.append("PyMOL's `cartoon loop` is GAWP's `tube`.")
            }
            return ["show \(try r.phrase(arg(1))) as \(style)"]

        case "enable", "disable":
            // `1atp`, `mesh1` — an object name, which English `enable
            // shadows` is not.
            guard n == 1, isName(a[0]),
                  a[0].contains(where: \.isNumber) else { return nil }
            return [(c.name == "enable" ? "show " : "hide ") + a[0]]

        // MARK: colour

        case "color", "colour":
            guard let first = arg(0), n <= 2, c.hasComma, isName(first)
            else { return nil }
            // `color blue, mesh1`: the name `isomesh mesh1, map, 1.0` gave
            // its mesh. GAWP's map is not a named object — `isomesh` says
            // so when it drops the name — so a bare name that begins
            // `mesh` is the contour, which is the one mesh there is.
            if let name = arg(1)?.lowercased(),
               name.range(of: #"^(iso)?mesh[a-z0-9_]*$"#,
                          options: .regularExpression) != nil {
                r.notes.append("`\(name)` is read as the map's contour: "
                    + "GAWP's map is not a named object.")
                return ["colour the map in \(colour(first))"]
            }
            return ["colour \(try r.phrase(arg(1))) in \(colour(first))"]

        case "bg_color", "bg_colour":
            guard n == 1, isToken(a[0]) else { return nil }
            return ["colour the background in \(colour(a[0]))"]

        case "util.cbc":
            return ["colour \(try r.phrase(arg(0))) by chain"]
        case "util.cnc":
            return ["colour \(try r.phrase(arg(0))) by heteroatom"]
        case "util.chainbow":
            guard n == 0 || a[0] == "all" else {
                throw refuse("a chainbow of part of the structure has no "
                    + "GAWP sentence; `colour each chain by rainbow` does "
                    + "all of it")
            }
            return ["colour each chain by rainbow"]
        case "util.rainbow":
            return ["colour \(try r.phrase(arg(0))) by rainbow"]
        case "util.ss":
            return ["colour \(try r.phrase(arg(0))) by secondary structure"]

        case let name where name.hasPrefix("util.cba") && name.count == 9:
            guard let carbon = carbonColours[name.last!] else {
                throw refuse("`\(name)` is not one of PyMOL's "
                    + "colour-by-atom schemes GAWP reads")
            }
            // `with <colour> carbons` is the clause the scene reads —
            // the carbons in that colour and the rest by element, which
            // is the whole of what `util.cbaX` does. Until 2026-12-30
            // this wrote `by element with carbons in cyan`, which parses
            // as three clauses of which the middle one is a decoration
            // nobody reads: 0.0000% of the figure changed.
            return ["colour \(try r.phrase(arg(0))) with "
                    + "\(carbon) carbons"]

        case "spectrum":
            let what = (arg(0) ?? "count").lowercased()
            let palette = (arg(1) ?? "rainbow").lowercased()
            let p = try r.phrase(arg(2))
            let by: String
            switch what {
            case "b": by = "B-factor"
            case "count", "resi": by = "rainbow"
            case "q": by = "occupancy"
            default:
                throw refuse("`spectrum \(what)` colours by a property "
                    + "GAWP does not colour by")
            }
            if palette == "rainbow" || by == "rainbow" {
                if by != "rainbow", palette != "rainbow" {
                    return nil
                }
                return ["colour \(p) by \(by)"]
            }
            let stops = palette.split(separator: "_").map(String.init)
            guard stops.count >= 2 else {
                throw refuse("`\(palette)` is not a palette GAWP reads")
            }
            return ["colour \(p) by \(by) from "
                    + stops.joined(separator: " to ")]

        case "set_color", "set_colour":
            // **A COLOUR, NAMED**, 2027-01-02: `set_color sky, [0.2, 0.4,
            // 0.8]` is `use #3366CC as sky`. Refused until GAWP had
            // names for colours. The commas inside the brackets are the
            // list's, so the numbers are read from what follows the name.
            guard n >= 2, isName(a[0]) else {
                throw refuse("`set_color` wants a name and three numbers: "
                    + "`set_color sky, [0.2, 0.4, 0.8]`")
            }
            let list = a.dropFirst().joined(separator: ",")
            let parts = list
                .trimmingCharacters(in: CharacterSet(charactersIn: "[]() "))
                .split(whereSeparator: { ", ".contains($0) })
                .map(String.init)
            let values = parts.compactMap(Double.init)
            guard parts.count == 3, values.count == 3,
                  values.allSatisfy({ $0 >= 0 && $0 <= 255 }) else {
                throw refuse("a colour is three numbers, red, green and "
                    + "blue, each from 0 to 1 or from 0 to 255: "
                    + "`set_color sky, [0.2, 0.4, 0.8]`")
            }
            // PyMOL's rule: any component above 1 makes all three 0–255.
            let of255 = values.contains { $0 > 1 }
            let hex = values.map { v -> String in
                let byte = Int((of255 ? v : v * 255).rounded())
                return String(format: "%02X", min(max(byte, 0), 255))
            }.joined()
            r.evidence = true
            let name = a[0].replacingOccurrences(of: "_", with: " ")
            r.notes.append("[\(parts.joined(separator: ", "))] is #\(hex)"
                + (of255 ? ", read as 0 to 255" : "") + ".")
            return ["use #\(hex) as \(name)"]

        // MARK: selections

        case "select":
            if n == 2, isName(a[0]) {
                // `select NAME, …` with a NAME GAWP has no meaning for is
                // PyMOL's shape. With one it has — `select ligand, water`
                // — the line is as likely a list, and the selection has
                // to prove itself.
                if Vocab.entitySynonyms[a[0].lowercased()] == nil {
                    r.evidence = true
                }
                let p = try r.phrase(a[1])
                guard r.evidence else { return nil }
                return ["select \(p)", "call that \(a[0])"]
            }
            guard n == 1 else { return nil }
            let p = try r.phrase(a[0])
            guard r.evidence else { return nil }
            return ["select \(p)"]

        case "deselect":
            guard n == 0 else { return nil }
            return ["select nothing"]

        case "remove":
            guard n == 1 else { return nil }
            let p = try r.phrase(a[0])
            guard r.evidence else { return nil }
            r.notes.append("GAWP hides where PyMOL removes: the atoms "
                + "are out of the figure and still in the structure.")
            return ["hide \(p)"]

        case "ray":
            // The Wiki's recipe is `ray 2400, 2400` then `png`. GAWP's
            // window is already the finished render, so there is nothing
            // to trace, and the size belongs to the export.
            guard n == 0 || (n == 2 && Int(a[0]) != nil && Int(a[1]) != nil)
            else { return nil }
            r.evidence = true
            // With a size it is no longer nothing: since 2026-12-31 a
            // script's pixels are the size its figure is written at.
            if n == 2 {
                r.notes.append("GAWP's figure is always fully rendered, so "
                    + "there is nothing to ray-trace; the size is the one "
                    + "the figure is written at.")
                return ["export at \(a[0])x\(a[1])"]
            }
            r.notes.append("GAWP's figure is always fully rendered, so "
                + "there is nothing to ray-trace; `export` writes it.")
            return []

        case "count_atoms":
            guard n <= 1 else { return nil }
            return n == 0 ? ["count atoms"]
                : ["count atoms in \(try r.phrase(a[0]))"]

        case "get_chains":
            return ["list the chains"]

        case "get_fastastr":
            guard n <= 1 else { return nil }
            return n == 0 ? ["show the sequence"]
                : ["show the sequence of \(try r.phrase(a[0]))"]

        // `alter chain I, chain='B'`: the one expression that is a
        // sentence, 2027-01-01. Everything else `alter` can say is
        // Python, and is refused below as it was.
        case "alter" where n == 1 && c.kw.count == 1
                && c.kw["chain"] != nil:
            let value = (c.kw["chain"] ?? "")
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            guard (1...4).contains(value.count),
                  value.allSatisfy({ $0.isLetter || $0.isNumber }) else {
                throw refuse("`chain=\(c.kw["chain"] ?? "")` does not give a chain a name GAWP "
                    + "can use: one to four letters or digits, in quotes")
            }
            return ["rename \(try r.phrase(a[0])) to chain \(value)"]

        case "iterate", "alter", "iterate_state", "alter_state":
            throw refuse("it runs a Python expression over atoms, which "
                + "GAWP does not do. To read values use `label … by "
                + "name`, `count`, or `show the sequence`; to change a "
                + "residue use `mutate residue 72 in chain E to ALA`; "
                + "to rename a chain or renumber it, `rename chain I to "
                + "chain P` and `renumber chain I from 1`.")

        // MARK: camera

        case "zoom", "orient", "center", "centre":
            guard n <= 2 || c.kw["complete"] != nil else { return nil }
            let verb = c.name == "zoom" ? "look at"
                : c.name == "orient" ? "orient" : "centre on"
            if n == 0 {
                guard strong else { return nil }
                return ["\(verb) everything"]
            }
            let p = try r.phrase(a[0])
            guard strong || c.hasComma || r.evidence else { return nil }
            if n == 2, Double(a[1]) == nil { return nil }
            return ["\(verb) \(p)"]

        case "turn", "rotate":
            guard n >= 2, let ax = axis(a[0]), let deg = Double(a[1])
            else { return nil }
            if c.name == "rotate" {
                if n > 2 {
                    throw refuse("it rotates part of the model about an "
                        + "axis, and GAWP moves the camera, never the "
                        + "atoms")
                }
                r.notes.append("PyMOL's `rotate` turns the model; with "
                    + "one model that is the same picture as turning the "
                    + "view.")
            }
            return ["turn the view \(ForeignEmitter.number(deg)) degrees "
                    + "about \(ax)"]

        case "move":
            guard n == 2, let ax = axis(a[0]), let d = Double(a[1])
            else { return nil }
            // **THE SIGN IS TURNED ROUND.** This command moves the model
            // across the screen; GAWP's sentence moves the view, and says
            // in its report which way the figure went.
            return ["pan the view by \(ForeignEmitter.number(-d)) angstroms "
                    + "along \(ax)"]

        case "clip":
            guard n == 2, let d = Double(a[1]) else { return nil }
            switch a[0].lowercased() {
            case "slab":
                // GAWP's clip IS a slab: one thickness, centred on
                // what the camera looks at.
                return ["clip the view to "
                        + "\(ForeignEmitter.number(d)) angstroms"]
            default:
                throw refuse("`clip \(a[0])` moves one clipping plane; "
                    + "GAWP reads `clip slab` only")
            }

        case "get_view":
            return ["show the view matrix"]

        case "view", "scene":
            guard n == 2, isToken(a[0]) else { return nil }
            switch a[1].lowercased() {
            case "store":
                if c.name == "scene" {
                    r.notes.append("A PyMOL scene also keeps colours and "
                        + "what is shown; GAWP's saved view is the camera.")
                }
                return ["save the view as \(a[0])"]
            case "recall":
                return ["restore the view \(a[0])"]
            default:
                throw refuse("`\(c.name) …, \(a[1])` is not store or "
                    + "recall")
            }

        case "viewport":
            guard n == 2, let w = Int(a[0]), let h = Int(a[1]) else {
                return nil
            }
            return ["set the window size to \(w) by \(h)"]

        // MARK: measurement

        case "distance":
            guard n >= 2, isName(a[0]) else { return nil }
            let polar = c.kw["mode"] == "2" || arg(4) == "2"
            // **A CUTOFF GAWP DOES NOT TAKE IS SAID, NOT DROPPED**,
            // 2027-01-01. `distance hb, resn ATP, chain E, 3.2, mode=2`
            // became the hydrogen-bond measurement with its own 3.5 Å and
            // its angle test, and nothing said the 3.2 had gone.
            if polar, let cutoff = c.kw["cutoff"] ?? arg(3),
               Double(cutoff) != nil {
                r.notes.append("PyMOL's cutoff of \(cutoff) Å is not "
                    + "carried over: GAWP's hydrogen bonds have one rule, "
                    + "donor–acceptor within 3.5 Å and an angle test, and "
                    + "the measurement prints it.")
            }
            if n == 2 {
                let p = try r.plain(a[1])
                return [polar ? "show hydrogen bonds in \(p)"
                              : "measure the distance in \(p)"]
            }
            let p1 = try r.plain(a[1]), p2 = try r.plain(a[2])
            return [polar ? "show hydrogen bonds between \(p1) and \(p2)"
                          : "measure the distance between \(p1) and \(p2)"]

        case "angle":
            guard n == 4, isName(a[0]) else { return nil }
            return ["measure the angle between \(try r.plain(a[1])), "
                    + "\(try r.plain(a[2])) and \(try r.plain(a[3]))"]

        case "dihedral":
            guard n == 5, isName(a[0]) else { return nil }
            return ["measure the dihedral between \(try r.plain(a[1])), "
                    + "\(try r.plain(a[2])), \(try r.plain(a[3])) and "
                    + "\(try r.plain(a[4]))"]

        case "phi_psi":
            guard n <= 1 else { return nil }
            return ["measure phi and psi of \(try r.phrase(arg(0)))"]

        case "get_area":
            guard n <= 1 else { return nil }
            return n == 0 ? ["compute SASA"]
                : ["compute SASA of \(try r.phrase(a[0]))"]

        case "align", "super", "cealign", "rms_cur", "rms":
            guard n == 2 else { return nil }
            var mobile = try r.plain(a[0]), target = try r.plain(a[1])
            guard strong || c.hasComma else { return nil }
            if c.name == "cealign" { swap(&mobile, &target) }
            if c.name.hasPrefix("rms") {
                return ["measure the RMSD between \(mobile) and \(target)"]
            }
            return ["align \(mobile) to \(target)"]

        case "dss":
            return ["compute secondary structure"]

        case "symexp":
            guard n == 4, let d = Double(a[3]) else { return nil }
            return ["show the symmetry mates within "
                    + "\(ForeignEmitter.number(d)) Å"]

        case "h_add":
            guard n <= 1 else { return nil }
            return n == 0 ? ["add hydrogens"]
                : ["add hydrogens to \(try r.phrase(a[0]))"]

        // MARK: labels

        case "label":
            guard n == 2 else { return nil }
            let p = try r.phrase(a[0])
            let e = a[1].trimmingCharacters(in: .whitespaces)
            if e.hasPrefix("\""), e.hasSuffix("\""), e.count >= 2,
               !e.contains("%") {
                return ["label \(p) as \(e.dropFirst().dropLast())"]
            }
            switch e.lowercased().filter({ $0 != " " }) {
            case "name": return ["label \(p) by atom name"]
            case "resn": return ["label \(p) by residue name"]
            case "resi": return ["label \(p) by number"]
            case "b": return ["label \(p) by B-factor"]
            case "chain": return ["label \(p) by chain"]
            case "resn+resi", "\"%s-%s\"%(resn,resi)",
                 "\"%s%s\"%(resn,resi)", "'%s-%s'%(resn,resi)",
                 "'%s%s'%(resn,resi)":
                return ["label \(p)"]
            default:
                throw refuse("the label is a Python expression GAWP does "
                    + "not read. GAWP labels `by name`, `by residue "
                    + "name`, `by number`, `by B-factor`, or `as \"your "
                    + "words\"`.")
            }

        // MARK: files

        case "fetch":
            guard n == 1, isToken(a[0]), strong else { return nil }
            return ["fetch \(a[0])"]

        case "load":
            guard n == 2, isToken(a[0]), isToken(a[1]) else { return nil }
            return ["load \(a[0]) as \(a[1])"]

        case "save":
            guard n >= 1, n <= 2, isToken(a[0]) else { return nil }
            let file = a[0]
            if file.lowercased().hasSuffix(".pse") {
                let stem = file.dropLast(4)
                r.notes.append("A PyMOL session file is PyMOL's; GAWP's "
                    + "session is its script, saved as \(stem).gawp.")
                return ["save the session as \(stem).gawp"]
            }
            guard n == 2 else { return nil }
            return ["export \(try r.phrase(a[1])) to \(file)"]

        case "png":
            guard n >= 1, isToken(a[0]) else { return nil }
            guard strong, c.hasComma || !c.kw.isEmpty else { return nil }
            var s = "export \(a[0])"
            if let w = c.kw["width"] ?? arg(1) {
                if let px = Int(w) {
                    if let h = (c.kw["height"] ?? arg(2)).flatMap({ Int($0) }) {
                        s += " at \(px) by \(h) pixels"
                    } else {
                        s += " \(px) pixels wide"
                    }
                } else if let m = w.firstRange(of: /^[0-9.]+/) {
                    let unit = w[m.upperBound...]
                    s += " \(w[m]) \(unit) wide"
                }
            }
            if let dpi = c.kw["dpi"] ?? arg(3), Double(dpi) != nil {
                s += " at \(dpi) dpi"
            }
            return [s]

        case "draw":
            guard n == 0 else { return nil }
            r.evidence = true
            throw refuse("GAWP has no separate draw step: the window is "
                + "always the figure, and `export` writes it.")

        // **A TIMELINE, AS FAR AS GAWP HAS ONE.** 2027-01-01. GAWP's
        // one motion is the turn, and a script says it: `spin for 4
        // seconds` is a length, `spin` plays it in the window, and
        // `export a spin movie` writes it. So a timeline of one state
        // held for N frames is a turn of that length, at PyMOL's 30
        // frames a second; playing it is spinning; stopping it is
        // `spin nothing`. Each says what it was read as.
        case "mplay":
            guard n == 0 else { return nil }
            r.evidence = true
            r.notes.append("PyMOL plays its timeline. GAWP's one motion "
                + "is the turn, so this spins the view; `export a spin "
                + "movie` writes it.")
            return ["spin"]

        case "mstop":
            guard n == 0 else { return nil }
            r.evidence = true
            return ["spin nothing"]

        case "mset":
            // `mset 1 x120`: state 1, 120 times. Anything else is a
            // timeline of several states, which is frames of a
            // trajectory and not a turn.
            let spec = a.joined(separator: " ")
                .split(separator: " ").map(String.init)
            guard spec.count == 2, Int(spec[0]) != nil,
                  spec[1].lowercased().hasPrefix("x"),
                  let frames = Int(spec[1].dropFirst()), frames >= 2 else {
                throw refuse("GAWP's movie is one figure turning, and "
                    + "this timeline is of several states. `mset 1 "
                    + "x120` — one state held — is read as a turn of "
                    + "that length; `export a spin movie` writes it.")
            }
            r.evidence = true
            let seconds = Double(frames) / 30
            let said = seconds == seconds.rounded()
                ? String(Int(seconds)) : String(format: "%.1f", seconds)
            r.notes.append("\(frames) frames at PyMOL's 30 a second is "
                + "\(said) seconds. GAWP's one motion is the turn, so "
                + "this is a turn of that length; `export a spin movie` "
                + "writes it.")
            return ["spin for \(said) seconds"]

        case "mview":
            throw refuse("GAWP has no keyframes to store or interpolate. "
                + "Its movie is one figure turning: `spin for 4 seconds` "
                + "says how long and `export a spin movie` writes it.")

        case "isomesh", "isosurface":
            guard n >= 3, let level = Double(a[2]) else { return nil }
            var s = "show the map at \(ForeignEmitter.number(level)) sigma "
                + "as \(c.name == "isomesh" ? "mesh" : "surface")"
            if let sel = arg(3), !sel.isEmpty {
                s = "show the map around \(try r.plain(sel)) at "
                    + "\(ForeignEmitter.number(level)) sigma as "
                    + "\(c.name == "isomesh" ? "mesh" : "surface")"
                if let carve = c.kw["carve"] ?? arg(6),
                   let d = Double(carve) {
                    s += " carved at \(ForeignEmitter.number(d)) Å"
                }
            }
            r.notes.append("GAWP's map is not a named object, so "
                + "`\(a[0])` is not kept as a name.")
            return [s]

        case "split_chains":
            // GAWP has its own answer to this, in its own words — and
            // since 2027-01-01 the answer is yes. PyMOL also names each
            // new object; GAWP's are addressed as the chains they are.
            r.notes.append("Each chain is an object, addressed as the "
                + "chain it is (`chain A`), not under a new name.")
            return ["split atoms by chain"]

        case "set_name":
            guard n == 2, isToken(a[0]), isToken(a[1]) else { return nil }
            // A name, not a renaming: see ChimeraX's `rename`.
            r.notes.append("GAWP keeps the name a structure was loaded "
                + "under; `\(a[1])` now names its atoms as well.")
            // `atoms of 1atp`, not `1atp`: a structure's name alone
            // names the structure, and it is its atoms that get the name.
            return ["select atoms of \(a[0])",
                    "call the selection \(a[1])"]

        // MARK: presets

        case "preset.publication", "preset.pretty":
            r.notes.append("PyMOL's `\(c.name)` is a look; GAWP's nearest "
                + "is its press style.")
            return ["use the press style"]
        case "preset.ball_and_stick":
            return ["show \(try r.phrase(c.kw["selection"] ?? arg(0))) "
                    + "as ball and stick"]
        case "preset.default":
            // This returned `use the default style`, which names a style
            // sheet GAWP does not have: the CLI answered NOT FOUND and the
            // translation was reported as read. See the ChimeraX reader's
            // `preset`. Since 2027-01-01 there is a sentence that goes
            // back — to GAWP's opening look, not PyMOL's, and the note
            // says which.
            r.notes.append("This goes back to the look GAWP opened the "
                + "structure in, which is not PyMOL's.")
            return ["use the opening look"]
        case "preset.simple":
            throw refuse("it is one of PyMOL's own looks. GAWP's looks "
                + "are style sheets (`use the press style`), and `use "
                + "the opening look` goes back to the one a structure "
                + "opened in")

        case "set":
            guard n >= 2, isToken(a[0]) else { return nil }
            // `set name, value` — the comma after one bare word is
            // PyMOL's; `set the background to white` has none.
            r.evidence = true
            return try setting(a[0].lowercased(), a[1], arg(2), &r)
        case "unset":
            guard n >= 1, isToken(a[0]) else { return nil }
            return try setting(a[0].lowercased(), "0", arg(1), &r)

        default:
            return nil
        }
    }

    /// `set name, value` — PyMOL's several hundred settings, of which
    /// these are the ones the Wiki's figure recipes use.
    static func setting(_ name: String, _ value: String, _ sel: String?,
                        _ r: inout Reader) throws -> [String]? {
        let v = ForeignCommand.unquote(value)
        func flag() throws -> Bool {
            guard let b = on(v) else {
                throw refuse("`set \(name), \(v)` wants 0 or 1")
            }
            return b
        }
        func percent(_ layer: String) throws -> [String] {
            guard let p = ForeignCommand.percent(v) else {
                throw refuse("`set \(name), \(v)` wants a number from "
                    + "0 to 1")
            }
            return ["make the \(layer) \(p) transparent"]
        }
        func length(_ what: String) throws -> [String] {
            guard let d = Double(v), d > 0 else {
                throw refuse("`set \(name), \(v)` wants a positive number")
            }
            return ["set the \(what) to \(ForeignEmitter.number(d))"]
        }
        switch name {
        case "cartoon_transparency": return try percent("cartoon")
        case "transparency": return try percent("surface")
        case "sphere_transparency": return try percent("spheres")
        case "stick_transparency": return try percent("sticks")
        case "surface_color", "surface_colour":
            return ["colour the surface in \(colour(v))"]
        case "cartoon_color", "cartoon_colour":
            return ["colour the cartoon in \(colour(v))"]
        case "label_color", "label_colour":
            return ["colour the labels in \(colour(v))"]
        case "bg_rgb":
            return ["colour the background in \(colour(v))"]
        case "stick_radius": return try length("stick radius") 
        case "sphere_scale": return try length("sphere scale")
        case "label_size": return try length("label size")
        case "mesh_width":
            // PyMOL counts in its own lines, of which 1 is the usual.
            // GAWP's usual is a quarter of a point, so `0.5` is half of
            // that and not half a point, which would be twice as heavy.
            guard let d = Double(v), d > 0 else {
                throw refuse("`set \(name), \(v)` wants a positive number")
            }
            let points = d * FigureSize.meshWidth.usual
            r.notes.append("PyMOL's mesh width is in its own lines, 1 "
                + "being the usual; GAWP's is in points and its usual is "
                + "\(FigureSize.meshWidth.usual), so \(v) is read as "
                + "\(ForeignEmitter.number(points)) pt")
            return ["set the mesh width to \(ForeignEmitter.number(points))"]
        case "line_width": return try length("line width")
        case "field_of_view":
            // PyMOL's view is in perspective unless `orthoscopic` is on,
            // so its field of view is a perspective's, and the statement
            // that sets one says so (`ViewStatements`).
            guard let angle = Double(v), angle > 0 else {
                return try length("field of view")
            }
            let text = angle == angle.rounded()
                ? String(Int(angle)) : String(angle)
            return ["use the \(text)° perspective view"]
        case "orthoscopic", "ortho":
            // **TRANSLATED SINCE 2026-12-31, WHEN THE SENTENCE BECAME
            // TRUE.** `use the orthographic view` was written for this on
            // 2026-12-30 and taken out the same day: the camera had the
            // flag and the path tracer overrode it, so the default figure
            // was in perspective whatever the script said. The tracer
            // draws what the script states now — two equal atoms 60 Å
            // apart in depth come out 42 px and 42 px — so it is said.
            return [try flag() ? "use the orthographic view"
                               : "use the perspective view"]
        case "ray_opaque_background", "opaque_background":
            // The ground a figure is written on is the export's. Off is
            // a figure with none; on is what a figure already is, and
            // there is no sentence that puts a ground back because no
            // script needs one — it never took it away.
            if try flag() {
                r.notes.append("A GAWP figure is written on its ground "
                    + "unless an export asks otherwise, so this is "
                    + "already so.")
                return []
            }
            return ["export with a transparent background"]
        case "ray_shadows", "ray_shadow":
            return [try flag() ? "add shadows"
                               : "show atoms without shadows"]
        case "depth_cue", "fog":
            // GAWP draws no fog, so off is what the figure already
            // is, and on is something it cannot be.
            if try flag() {
                throw refuse("GAWP draws no depth cueing — no fog — so "
                    + "there is none to switch on")
            }
            r.notes.append("GAWP draws no depth cueing, so the figure "
                + "is already without it.")
            return []
        case "ray_trace_mode":
            switch v {
            case "0": return ["show atoms without outlines"]
            case "1": return ["add outlines"]
            default:
                throw refuse("`ray_trace_mode \(v)` is a black-and-white "
                    + "or posterised render; GAWP's nearest is `use the "
                    + "ink style`")
            }
        case "specular", "spec_reflect":
            guard let d = Double(v) else {
                throw refuse("`set \(name), \(v)` wants a number")
            }
            // GAWP's materials are named, and these two are the pair.
            return [d == 0 ? "colour atoms in matte"
                           : "colour atoms in glossy"]
        case "seq_view":
            return [try flag() ? "show the sequence" : "hide the sequence"]
        case "antialias":
            r.notes.append("GAWP always antialiases; there is nothing "
                + "to switch.")
            return []
        case "dot_solvent":
            r.notes.append("GAWP's `compute SASA` is always the "
                + "solvent-accessible area, so there is nothing to set.")
            return []
        case "cartoon_fancy_helices", "cartoon_highlight_color",
             "cartoon_flat_sheets", "cartoon_smooth_loops":
            throw refuse("`\(name)` restyles PyMOL's cartoon; GAWP's "
                + "cartoon has one shape, and its looks are style sheets: "
                + "`use the press style`")
        case "ambient", "direct", "reflect", "light_count", "ray_trace_gain":
            throw refuse("`\(name)` is one lamp of PyMOL's lighting; "
                + "GAWP's lighting is chosen whole: `use soft lighting`, "
                + "`use flat lighting`")
        default:
            throw refuse("GAWP has no setting called `\(name)`")
        }
    }
}

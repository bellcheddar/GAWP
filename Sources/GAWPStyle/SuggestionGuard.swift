import Foundation
import GAWPGrammar

/// **WHAT STANDS BETWEEN THE MODEL'S SENTENCE AND THE USER — 2027-01-02.**
///
/// Marc's ruling of 2026-12-30, on the decision page (`model-guard`:
/// *"Do it, and check the words survived"*): a suggestion is shown only if
/// GAWP does it, every identifier in the request is still in it, and the
/// verb class has not flipped.
///
/// It was asked for because of what the measurement of 2026-12-29 found
/// (`LLM.md` §9): the model's wrong answers are not near misses. Asked to
/// restore the view named side it wrote a sentence that SAVES the view
/// under that name, which overwrites it. Asked to save the waters to a
/// file it hid them. Each parses, and a parse was all that was asked of
/// it. This is the part that can be asked without a structure; the
/// resolving and the doing are the caller's, because they need one.
///
/// **IT CAN ONLY TAKE A SUGGESTION AWAY.** Nothing here rewrites one, and
/// a request with no identifier and no verb it knows is passed untouched.
public enum SuggestionGuard {

    /// nil when the suggestion may be offered; otherwise the reason, in
    /// words a person could be shown.
    public static func objection(request: String,
                                 suggestion: [Statement]) -> String? {
        guard !suggestion.isEmpty else { return nil }
        let said = suggestion.map { $0.render() }.joined(separator: " ")
        let have = tokens(said)
        for id in identifiers(in: request) where !have.contains(id) {
            return "the request names `\(id)` and the suggestion does not"
        }
        if let asked = requestClass(request) {
            let offered = suggestion.compactMap { verbClass($0) }
            if !offered.isEmpty, !offered.contains(asked) {
                return "the request is to \(asked.rawValue) and the "
                    + "suggestion would \(offered[0].rawValue)"
            }
        }
        return nil
    }

    /// A line the parser has rendered, or nil when the guard objects to
    /// it; `say` is told why. For a caller whose validator is a single
    /// expression.
    public static func offered(_ rendered: String?, for request: String,
                               say: (String) -> Void = { _ in }) -> String? {
        guard let rendered, let st = try? Canon.parse(rendered) else {
            return nil
        }
        if let why = objection(request: request, suggestion: [st]) {
            say("`\(rendered)` not offered: \(why)")
            return nil
        }
        return rendered
    }

    // MARK: doing

    /// The verbs whose whole effect is on the scene, so that a copy of
    /// the scene can answer for them. A measurement, a load, a camera
    /// move and an export happen elsewhere, and are not asked.
    static let sceneVerbs: Set<Verb> = [.show, .hide, .colour, .label,
                                        .select]

    /// Whether the statement would change what the scene shows, tried on
    /// a copy. True for a verb this cannot answer for.
    public static func changes(_ st: Statement, in scene: SceneState) -> Bool {
        guard sceneVerbs.contains(st.verb) else { return true }
        var trial = scene
        trial.apply(st)
        return trial.whatShows != scene.whatShows
    }

    // MARK: identifiers

    /// Words that are capitals by convention and name nothing in a file.
    static let notIdentifiers: Set<String> = [
        "dna", "rna", "pdb", "cif", "mmcif", "rmsd", "rmsf", "sasa", "pae",
        "gawp", "id", "ids", "2d", "3d", "ok", "i", "a", "png", "pdf",
        "svg", "tiff", "jpg", "jpeg", "mp4", "fasta", "ph", "uv", "nmr",
        "em", "xray", "cpk", "dssp", "plddt", "uniprot",
    ]

    /// A number as one spelling: `4`, `4.0` and `04` are the same.
    static func number(_ s: String) -> String? {
        guard let d = Double(s), s.first?.isNumber == true else { return nil }
        return d == d.rounded() ? String(Int(d)) : String(d)
    }

    /// Every token of a sentence, lower-cased, numbers in one spelling.
    /// A range `50-60` is both its ends; a prime stays in an atom's name.
    static func tokens(_ text: String) -> Set<String> {
        var out: Set<String> = []
        for piece in pieces(text) {
            let low = piece.lowercased()
            out.insert(number(low) ?? low)
            // `300dpi`, `5å`: the number is also there by itself.
            if let m = low.range(of: #"^\d+(\.\d+)?(?=[a-zåμ]+$)"#,
                                 options: .regularExpression),
               let n = number(String(low[m])) {
                out.insert(n)
            }
            // `lys72`, `k72`: the number is also there by itself.
            if let m = low.range(of: #"^[a-z]{1,3}(\d+)$"#,
                                 options: .regularExpression) {
                let digits = low[m].drop { !$0.isNumber }
                out.insert(String(digits))
            }
        }
        return out
    }

    static func pieces(_ text: String) -> [String] {
        var out: [String] = []
        var cur = ""
        func flush() { if !cur.isEmpty { out.append(cur); cur = "" } }
        let chars = Array(text)
        for (i, c) in chars.enumerated() {
            if c.isLetter || c.isNumber || c == "'" || c == "′" || c == "×" {
                cur.append(c == "′" ? "'" : c)
            } else if c == ".", !cur.isEmpty, cur.last!.isNumber,
                      i + 1 < chars.count, chars[i + 1].isNumber {
                cur.append(c)          // a decimal point inside a number
            } else {
                flush()
            }
        }
        flush()
        var split: [String] = []
        for piece in out {
            let p = piece.hasPrefix("'") && piece.count > 1
                ? String(piece.dropFirst()) : piece
            // `2400x2400` is two numbers, as `2400 by 2400` is.
            if p.range(of: #"^\d+[xX×]\d+$"#,
                       options: .regularExpression) != nil {
                split.append(contentsOf: p.split {
                    !$0.isNumber }.map(String.init))
            } else {
                split.append(p)
            }
        }
        return split
    }

    /// What in a request names a particular thing: a number, a chain's
    /// letter, a code in capitals (`ATP`, `NZ`, `O1B`, `C5'`), an
    /// accession (`1atp`), and the number in `Lys72`.
    public static func identifiers(in request: String) -> [String] {
        var out: [String] = []
        func add(_ s: String) { if !out.contains(s) { out.append(s) } }
        let words = pieces(request)
        for (i, w) in words.enumerated() {
            let low = w.lowercased()
            if let n = number(low) { add(n); continue }
            if notIdentifiers.contains(low) { continue }
            let letters = w.filter(\.isLetter)
            let hasDigit = w.contains(where: \.isNumber)
            // The letter after `chain`, and the ones listed after it.
            if w.count <= 2, i > 0, letters == letters.uppercased() || w.count == 1 {
                var k = i - 1
                while k > 0, ["and", "or"].contains(words[k].lowercased())
                        || (words[k].count <= 2 && k != i - 1
                            && words[k] == words[k].uppercased()) {
                    k -= 1
                }
                if ["chain", "chains"].contains(words[k].lowercased()),
                   !["and", "or", "to", "in", "as", "of", "is", "by"]
                       .contains(low) {
                    add(low); continue
                }
            }
            // `Lys72`, `K72`: the number.
            if let m = low.range(of: #"^[a-z]{1,3}(\d+)$"#,
                                 options: .regularExpression),
               w != w.uppercased() || letters.count == 1 {
                add(String(low[m].drop { !$0.isNumber })); continue
            }
            // An accession: a digit and three more, with a letter in them.
            if w.count == 4, w.first!.isNumber, !letters.isEmpty {
                add(low); continue
            }
            // A code: two or more characters, every letter a capital.
            if w.count >= 2, !letters.isEmpty, letters == letters.uppercased(),
               letters.count >= 2 || hasDigit {
                add(low)
            }
        }
        return out
    }

    // MARK: the verb's class

    public enum VerbClass: String, Sendable {
        case write = "write something out"
        case read = "bring something back"
        case show = "show something"
        case hide = "hide something"
        case select = "select something"
    }

    static let requestWords: [String: VerbClass] = [
        "save": .write, "export": .write, "write": .write, "output": .write,
        "dump": .write, "store": .write,
        "restore": .read, "load": .read, "open": .read, "fetch": .read,
        "recall": .read, "import": .read, "retrieve": .read, "read": .read,
        "show": .show, "display": .show, "draw": .show, "reveal": .show,
        "unhide": .show,
        "hide": .hide, "conceal": .hide, "remove": .hide, "delete": .hide,
        "erase": .hide,
        "select": .select, "pick": .select, "choose": .select,
    ]

    /// The class of what is being asked, from its first verb; nil when
    /// the request opens with a word this has no opinion about.
    static func requestClass(_ request: String) -> VerbClass? {
        var words = pieces(request).map { $0.lowercased() }
        let polite: Set<String> = ["please", "can", "could", "you", "now",
                                   "then", "just", "i", "want", "to", "would",
                                   "like", "lets", "let's", "and"]
        while let w = words.first, polite.contains(w) { words.removeFirst() }
        guard let first = words.first else { return nil }
        if ["turn", "switch"].contains(first), words.count > 1 {
            if words[1] == "on" || words.last == "on" { return .show }
            if words[1] == "off" || words.last == "off" { return .hide }
            return nil
        }
        if first == "enable" { return .show }
        if first == "disable" { return .hide }
        return requestWords[first]
    }

    static func verbClass(_ st: Statement) -> VerbClass? {
        // `turn off the shadows` is canonically `show atoms without
        // shadows`: a `show` that takes something away. Which of the two
        // it is depends on what the request meant by the thing, so this
        // has no opinion.
        if st.verb == .show, st.render().contains(" without ") {
            return nil
        }
        switch st.verb.canonical {
        case "export", "save": return .write
        case "load", "use": return .read
        case "show": return .show
        case "hide": return .hide
        case "select": return .select
        default: return nil
        }
    }
}

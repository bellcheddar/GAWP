// SequenceSearch.swift — ⌥⌘F, Fable step 4.
//
// "⌥⌘F searches by number ("170"), name ("E170") or motif ("DFG",
// "GxGxxG"); matches are outlined and Return selects them."
//
// **IT ANSWERED THREE SHAPES AND READ EVERYTHING ELSE AS A PEPTIDE.**
//
// Marc, 2026-12-11: *"Fix the 'find a residue, name or motif' box as it
// doesn't seem to find anything."* Measured before anything was written:
// this file classified a query as a bare number, one-or-two chain letters
// plus digits, or a motif over the chain's ONE-LETTER sequence — and
// everything that was not one of the first two fell into the third. So
// `PHE129`, `PHE-129`, `129PHE` and `PHENYLALANINE 129` were all compiled
// as one-letter patterns and missed.
//
// **THAT IT "FOUND NOTHING" WAS LUCK.** Against all 30 committed fixtures
// `PHE`, `ATP`, `LEU`, `SER` and `LIGAND` happen to miss everywhere — but
// `GLY` is the tripeptide Gly-Leu-Tyr and MATCHED in 1n8z, 1ppn and 9pap,
// outlined and offered for selection with nothing to say the box had
// understood the word differently. `DFG` and `GxGxxG` worked, because a
// kinase motif is what the box was built for. The README publishes
// `silently wrong: 0` for the grammar; that figure is true and never
// covered this box, which was the one place in the app that answered a
// question it had misunderstood without saying so.
//
// **SO EVERY READING NAMES ITSELF.** A `Reading` is one way of
// understanding the query, `readings(_:)` lists them in order of
// specificity, and the summary says which one answered. A pattern match
// now reads "1 match as a sequence pattern" rather than "1 match", and a
// query nothing could answer says what was tried.
//
// **AND THE GRAMMAR ALREADY KNEW ALL OF IT.** Measured with `gawp-cli`
// before a line was written: `select all PHE` canonicalises to `select
// residues named PHE`, `select PHE-129` and `select PHENYLALANINE 129`
// both to `select residue 129 named PHE`, and `select ATP`, `select the
// ligand`, `select the small molecules`, `select the water`, `select the
// metal` and `select the heteroatoms` all resolve against 1ATP. The box
// was not missing a vocabulary; it was refusing to ask. What is left here
// is the normalisation that turns what a user types into the sentence the
// grammar already takes, plus the columns to outline — which the grammar
// cannot give, because a column index is not a residue index.
//
// **AND THE ANSWER IS A SENTENCE.** Return submits `select …` through the
// grammar, exactly as the annotation rows and the sites markers do, so a
// search result is a selection the user could have typed and the script
// records what was actually asked for rather than "the search result".
import Foundation
import GAWPData

public enum SequenceSearch {

    /// What a query matched: the ribbon columns to outline, and the
    /// statement Return submits.
    public struct Result: Sendable, Equatable {
        public let columns: [Int]
        /// Nil when the matches cannot be said as one phrase, in which case
        /// they are still outlined but Return does nothing — an outline is
        /// an observation and a selection is a claim.
        public let statement: String?
        /// What to tell the user: "3 matches", "no match".
        public let summary: String
        /// **TRUE WHEN NOTHING HERE COULD READ IT.**
        ///
        /// Marc asked for free English in this box — *"It should also allow
        /// common words using the language model"*. The library does not
        /// own a model, so it says when it has run out of readings and
        /// leaves the routing to the caller. A flag rather than silence,
        /// because "no match" and "I did not understand the words" are
        /// different answers and a user can act on only one of them.
        public let askTheModel: Bool

        public init(columns: [Int], statement: String?, summary: String,
                    askTheModel: Bool = false) {
            self.columns = columns
            self.statement = statement
            self.summary = summary
            self.askTheModel = askTheModel
        }
    }

    /// **ONE WAY OF UNDERSTANDING THE QUERY.**
    ///
    /// Several can apply to the same string and the order they come back in
    /// is the order they are tried: `GLY` is glycine before it is the
    /// tripeptide Gly-Leu-Tyr, and `E170` is chain E residue 170 before it
    /// is glutamate 170, because that is how the person typing it meant it
    /// in each case. What makes this safe is not the order — it is that
    /// whichever reading answers is named in the summary.
    public enum Kind: Equatable, Sendable {
        /// `170`. Any residue with that author number.
        case number(Int)
        /// `E170` — chain E, residue 170. The spelling every structural
        /// biologist uses, which is why it outranks glutamate.
        case named(chain: String, number: Int)
        /// `PHE129`, `129PHE`, `PHENYLALANINE 129`, `F129` — a residue
        /// TYPE with a number. Nil number means every one of them:
        /// `PHE`, `all phenylalanine`.
        case residue(code: String, number: Int?)
        /// A chemical component by its PDB id: `ATP`, `HEM`, `GOL`. Not in
        /// the protein chain, so it outlines nothing and selects by name.
        case component(String)
        /// A generic noun the grammar already owns: `the ligand`, `the
        /// water`, `the metal`, `the small molecules`, `the heteroatoms`.
        /// Carried as the canonical phrase, not as the word typed.
        case generic(String)
        /// A motif a database named, as carried on the ribbon's own
        /// columns: `DFG`, `G1 box`, `switch II`.
        case annotated(String)
        /// A pattern over the chain's one-letter sequence, `x` for any
        /// residue, as PROSITE writes it: `GxGxxG`.
        case motif(String)
    }

    // MARK: - Reading the query

    /// Words a person puts in front of the thing they are looking for.
    ///
    /// Marc's own example is *"Find all PHE"*, and a find box that cannot
    /// read the word `find` is a joke at the user's expense. Stripped in a
    /// loop so `find all the PHE` reduces the same way, and only while
    /// something is left afterwards — `select` alone is not a query for
    /// nothing.
    static let leadingWords: Set<String> = [
        "find", "show", "select", "highlight", "locate", "where", "is",
        "are", "go", "to", "zoom", "look", "at", "all", "every", "each",
        "the", "a", "an", "me",
        // **AND THE NOUN ITSELF.** Marc's instruction was "all
        // combinations of numbering", and a bare `129` resolved while
        // `residue 129` — the way a person says it out loud — found
        // nothing, because "residue" was read as the residue's NAME and
        // no amino acid is called that. Measured on 1ATP, 2026-12-12.
        "residue", "residues", "res", "position", "number", "no",
    ]

    /// Generic nouns, mapped to the phrase the GRAMMAR uses for them.
    ///
    /// The right-hand side is canonical — verified with `gawp-cli canon`
    /// and resolved against 1ATP — so this table cannot drift into
    /// inventing nouns. Plurals and singulars both appear on the left
    /// because a user types whichever, and because the grammar itself is
    /// inconsistent here: `select every ligand` resolves and `select the
    /// ligands` does not.
    ///
    /// **`nucleotide` IS DELIBERATELY ABSENT.** The grammar refuses it,
    /// with a reason: *"`the nucleotide` means a bound nucleotide in one
    /// structure and a base of the chain in another"*. Marc listed it
    /// among the words this box should know, and the honest way to know it
    /// is to pass it through and show that refusal, which names the
    /// component to ask for instead. Mapping it here would make this file
    /// the second opinion about an ambiguity the grammar has already
    /// decided.
    static let genericNouns: [String: String] = [
        "ligand": "the ligand", "ligands": "the ligand",
        "small molecule": "the small molecules",
        "small molecules": "the small molecules",
        "water": "the water", "waters": "the water",
        "ion": "the metal", "ions": "the metal",
        "metal": "the metal", "metals": "the metal",
        "heteroatom": "the heteroatoms", "heteroatoms": "the heteroatoms",
        "hetero": "the heteroatoms",
    ]

    /// Strips the words a request is wrapped in and squeezes the spaces.
    static func normalise(_ raw: String) -> String {
        var words = raw.lowercased()
            .replacingOccurrences(of: "?", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
        while let first = words.first, words.count > 1,
              leadingWords.contains(first) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    /// **EVERY WAY THIS STRING COULD BE READ, most specific first.**
    ///
    /// Takes no structure, so it is the part that can be checked
    /// exhaustively without one. `run` is what decides which reading
    /// actually answers, because that needs the chain and its columns.
    public static func readings(_ raw: String) -> [Kind] {
        let q = normalise(raw)
        guard !q.isEmpty else { return [] }
        var out: [Kind] = []

        // A generic noun is tried first and alone: `the ligand` has no
        // other reading, and `water` as a one-letter pattern would be a
        // joke.
        if let phrase = genericNouns[q] { return [.generic(phrase)] }

        let bare = q.replacingOccurrences(of: " ", with: "")
        if let n = Int(bare) { return [.number(n)] }

        // **LETTERS AND DIGITS, IN EITHER ORDER, WITH ANY SEPARATOR.**
        //
        // Marc: *"all combinations of numbering, for example PHE-129,
        // PHE129, 129PHE, PHENYLALANINE 129, etc etc"*. So the separator is
        // thrown away and the two halves are read by what they are rather
        // than by where they sit.
        let stripped = bare.replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "_", with: "")
        let letters = String(stripped.filter { $0.isLetter })
        let digits = String(stripped.filter { $0.isNumber })
        let onlyLettersAndDigits = stripped.allSatisfy {
            $0.isLetter || $0.isNumber
        }
        // **THE FULL ENGLISH NAMES CONTAIN A SPACE** — "aspartic acid" —
        // so a name is looked up on the query with its digits and
        // separators taken out and its spaces KEPT, not on the squeezed
        // string. `asparticacid129` finds nothing in the table; `aspartic
        // acid` is in it.
        let nameText = String(q.map { $0.isLetter ? $0 : " " })
            .split(separator: " ").joined(separator: " ")

        if !digits.isEmpty, !letters.isEmpty, onlyLettersAndDigits,
           let n = Int(digits) {
            // A CHAIN FIRST, when it can be one: `E170` is how a paper
            // writes chain E residue 170, and one or two letters in front
            // of a number is that spelling. `run` falls through to the
            // residue reading when the chain is not the one on screen,
            // which is what makes `E170` find glutamate 170 on a
            // single-chain file instead of saying "no match in chain A".
            if letters.count <= 2, stripped.first?.isLetter == true {
                out.append(.named(chain: letters.uppercased(), number: n))
            }
            if let code = residueCode(letters) {
                out.append(.residue(code: code, number: n))
            }
        } else if !digits.isEmpty, !letters.isEmpty,
                  let n = Int(digits), let code = residueCode(nameText) {
            // `PHENYLALANINE 129`: a name with a space in it.
            out.append(.residue(code: code, number: n))
        }

        if digits.isEmpty, !letters.isEmpty {
            // **A TYPE WITH NO NUMBER MEANS ALL OF THEM.** Marc: *"'Find
            // all PHE', which should select all PHENYLALANINE residues"*.
            if let code = residueCode(nameText) {
                out.append(.residue(code: code, number: nil))
            }
            // A motif a database named. Checked against the ribbon in
            // `run`, since only the columns know what was loaded.
            out.append(.annotated(q))
            // A three-or-four letter uppercase token that is not an amino
            // acid is very often a component id — ATP, HEM, NAD, GOL.
            // Offered after the annotated motif because `DFG` is a motif
            // name before it is anything else.
            if letters.count >= 2, letters.count <= 5,
               residueCode(letters) == nil, letters == stripped {
                out.append(.component(letters.uppercased()))
            }
        }

        // **THE PATTERN READING IS LAST, AND IT SAYS SO.** It is the one
        // that used to swallow everything.
        if !letters.isEmpty, letters == stripped {
            out.append(.motif(letters.uppercased()))
        }
        return out
    }

    /// Three-letter, one-letter or full English, to a three-letter code.
    ///
    /// **ONE LETTER IS ACCEPTED HERE AND REFUSED BY THE GRAMMAR**, on
    /// purpose. The 2026-11-26 decision kept one-letter codes out of
    /// `residues named …` because `C` is cysteine, carbon and chain C, and
    /// a script line that could mean three things is worse than one that
    /// refuses. That argument is about the SCRIPT. This box has the chain
    /// in hand, names the reading it used, and expands the letter to the
    /// three-letter code before any sentence is written — so the line that
    /// reaches the script is `residues named CYS` and is not ambiguous at
    /// all. Marc asked for single-letter names in this box specifically.
    static func residueCode(_ name: String) -> String? {
        let t = name.uppercased().trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if t.count == 1, let c = t.first,
           let three = ResidueColouring.threeLetter[c] {
            return three
        }
        if let code = AminoAcidGeometry.code(for: t) { return code }
        // **A PLURAL ENGLISH NAME, AND ONLY WHEN IT IS SAFE.** Marc asked
        // for "common words using the language model, for example 'Find
        // all PHE'". `all PHE` and `lysine` both resolved; `tyrosines`,
        // `phenylalanines` and `all the glycines` found nothing, which is
        // the same request in the words most people would use.
        //
        // **THE TRAILING S CANNOT SIMPLY BE DROPPED.** LYS, HIS and CYS
        // are three-letter codes that END IN S, and trimming theirs would
        // turn three amino acids into nothing. So the trim is attempted
        // only after the whole name has already failed to resolve — LYS
        // never reaches this line — and it is accepted only when what is
        // left is itself a name, which `LY`, `HI` and `CY` are not.
        if t.count > 3, t.hasSuffix("S") {
            return AminoAcidGeometry.code(for: String(t.dropLast()))
        }
        return nil
    }

    /// **CONTIGUOUS STRETCHES, SO A MATCH DRAWS AS ONE BOX.**
    ///
    /// A six-residue motif at five points per column drew six adjacent
    /// dashed boxes that merged into a solid white block — less legible
    /// than no outline at all, and it hid the residues it was pointing at.
    ///
    /// In the library rather than in the view for the reason the capsule's
    /// width is: logic only the view can see is logic nothing checks, and
    /// no test in this package can reach a type in the app target.
    public static func runs(of columns: Set<Int>) -> [ClosedRange<Int>] {
        let sorted = columns.sorted()
        guard var lo = sorted.first else { return [] }
        var hi = lo
        var out: [ClosedRange<Int>] = []
        for c in sorted.dropFirst() {
            if c == hi + 1 { hi = c; continue }
            out.append(lo...hi)
            lo = c; hi = c
        }
        out.append(lo...hi)
        return out
    }

    // MARK: - Running it

    /// Resolve a query against one chain's ribbon.
    ///
    /// Takes the columns rather than the structure, because the panel is
    /// what a search result has to be drawn on and a column index is not a
    /// residue index — assuming they are the same number is a bug this
    /// file's neighbours have already had twice.
    ///
    /// **THE FIRST READING THAT ANSWERS WINS, AND THE SUMMARY NAMES IT.**
    /// A reading that matches nothing is not an answer, so the search
    /// falls through to the next one; when none of them match, the summary
    /// lists what was tried rather than saying "no match" as if there had
    /// been one question.
    /// `components` is the set of chemical component ids the STRUCTURE
    /// actually holds — `ATP`, `HEM`, `MG`, `HOH`.
    ///
    /// **WITHOUT IT, `ATP` AND `DFG` CANNOT BE TOLD APART.** Both are
    /// three letters, both are legal one-letter peptides (Ala-Thr-Pro and
    /// Asp-Phe-Gly), and in the file Marc opens most often, 1ATP, one of
    /// them is a bound nucleotide and the other is a kinase motif. No rule
    /// written on the string alone decides that: the original bug was a
    /// rule that read both as peptides, and reading both as components
    /// would be the same mistake facing the other way. So the question is
    /// asked of the structure, and a component reading answers only when
    /// the component is there. Empty by default, which means "this caller
    /// does not know" and not "there are none" — a caller that knows
    /// passes the set.
    public static func run(_ raw: String,
                           columns: [RibbonColumn],
                           chain: String,
                           components: Set<String> = []) -> Result {
        let q = normalise(raw)
        let all = readings(raw)
        guard !all.isEmpty else {
            // **"NO MATCH" RATHER THAN SILENCE.** A query with neither a
            // letter nor a digit in it — a stray `[`, a lone hyphen — has
            // no reading at all, and an empty summary under a field with
            // text in it reads as the search not having run. An empty
            // QUERY is different: there the field's own prompt is the
            // message and a count beside it would be noise.
            return Result(columns: [], statement: nil,
                          summary: q.isEmpty ? "" : "no match")
        }
        var tried: [String] = []
        for kind in all {
            if let hit = answer(kind, columns: columns, chain: chain,
                                components: components) {
                return hit
            }
            tried.append(describe(kind, chain: chain))
        }
        // **"I DID NOT UNDERSTAND THE WORDS" IS A DIFFERENT ANSWER FROM
        // "IT IS NOT HERE", and only one of them is worth a model.**
        //
        // A query that could legitimately be a PROSITE pattern — every
        // letter a one-letter code or the `x` wildcard — and missed, has
        // been understood and has genuinely missed: `GxGxxG` on a protein
        // with no glycine-rich loop is a real no. A query containing
        // letters that are not residue codes at all, like `nucleotide`
        // (U and O are neither), was never a pattern and was never
        // anything else this file knows; so is anything with a space left
        // in it after the leading words have gone. Those are the two
        // cases where asking the model is the next honest step, and where
        // the grammar's own refusal — which for `nucleotide` names the
        // component to ask for instead — is the answer the user needs.
        let plausiblePattern = q.uppercased().allSatisfy { ch in
            ch == "X" || ResidueColouring.threeLetter[ch] != nil
        }
        let onlyWords = all.allSatisfy {
            if case .motif = $0 { return true }
            if case .annotated = $0 { return true }
            return false
        }
        var seen = Set<String>()
        let unique = tried.filter { seen.insert($0).inserted }
        return Result(columns: [], statement: nil,
                      summary: "no match: tried "
                        + unique.joined(separator: ", "),
                      askTheModel: onlyWords
                        && (!plausiblePattern || q.contains(" ")))
    }

    /// What one reading finds, or nil when it finds nothing.
    private static func answer(_ kind: Kind, columns: [RibbonColumn],
                               chain: String,
                               components: Set<String>) -> Result? {
        switch kind {
        case .number(let n):
            let hits = columns.filter { $0.authorNumber == n }
            guard !hits.isEmpty else { return nil }
            return finish(hits, phrase: "residue \(n) of chain \(chain)",
                          reading: nil)

        case .named(let c, let n):
            // The chain must be THIS chain, or the panel is showing a
            // different one. It is no longer an ANSWER, though: it is a
            // reading that did not apply, and `run` tries the next.
            guard c == chain.uppercased() else { return nil }
            let hits = columns.filter { $0.authorNumber == n }
            guard !hits.isEmpty else { return nil }
            return finish(hits, phrase: "residue \(n) of chain \(chain)",
                          reading: nil)

        case .residue(let code, let n):
            let one = oneLetter(of: code)
            var hits = columns.filter { $0.oneLetter == one }
            if let n { hits = hits.filter { $0.authorNumber == n } }
            guard !hits.isEmpty else { return nil }
            if let n {
                return finish(hits,
                              phrase: "residue \(n) named \(code)",
                              reading: nil)
            }
            // **ONE PHRASE FOR MANY RESIDUES, WHICH IS WHY THIS CAN
            // SELECT.** The motif path refuses to pick between several
            // matches because two occurrences of DFG are two different
            // answers to one question. `residues named PHE` is not that:
            // it is one answer that happens to have many members, and it
            // is exactly what Marc asked Return to do with `Find all PHE`.
            return finish(hits,
                          phrase: "residues named \(code) of chain \(chain)",
                          reading: nil)

        case .component(let id):
            // **ONLY IF THE STRUCTURE HAS ONE.** See `run`: this is the
            // single question that separates `ATP` from `DFG`, and it is
            // asked of the file rather than of the spelling. A reading
            // that does not apply is not an answer, so the search falls
            // through to the pattern — which then says it is a pattern.
            guard components.contains(id) else { return nil }
            // Not in the protein chain, so there is nothing to outline.
            // The statement still stands: the structure has somewhere to
            // look even when this panel has not.
            return Result(columns: [], statement: "select \(id)",
                          summary: "\(id) is not in chain \(chain)'s "
                            + "sequence — Return looks for it in the "
                            + "structure")

        case .generic(let phrase):
            return Result(columns: [], statement: "select \(phrase)",
                          summary: "not in chain \(chain)'s sequence — "
                            + "Return selects \(phrase)")

        case .annotated(let name):
            let want = name.lowercased()
            let hits = columns.filter {
                $0.motif?.lowercased() == want
            }
            guard !hits.isEmpty else { return nil }
            guard let a = hits.first?.authorNumber,
                  let b = hits.last?.authorNumber else { return nil }
            let phrase = a == b
                ? "residue \(a) of chain \(chain)"
                : "residues \(a) to \(b) of chain \(chain)"
            return finish(hits, phrase: phrase,
                          reading: "the \(hits[0].motif ?? name) motif")

        case .motif(let pattern):
            return motif(pattern, columns: columns, chain: chain)
        }
    }

    /// How to refer to a reading that did not answer.
    private static func describe(_ kind: Kind, chain: String) -> String {
        switch kind {
        case .number(let n): "residue \(n)"
        case .named(let c, let n): "chain \(c) residue \(n)"
        case .residue(let code, let n):
            n.map { "\(code) \($0)" } ?? "residues named \(code)"
        case .component(let id): "a component called \(id)"
        case .generic(let phrase): phrase
        case .annotated(let name): "a motif called \(name)"
        case .motif(let p): "\(p) as a sequence pattern"
        }
    }

    private static func oneLetter(of code: String) -> Character {
        for (one, three) in ResidueColouring.threeLetter where three == code {
            return one
        }
        return "?"
    }

    private static func finish(_ hits: [RibbonColumn], phrase: String,
                               reading: String?) -> Result {
        let n = hits.count
        var summary = "\(n) match\(n == 1 ? "" : "es")"
        if let reading { summary += " as \(reading)" }
        return Result(columns: hits.map(\.column),
                      statement: "select \(phrase)",
                      summary: summary)
    }

    /// A motif over the chain's one-letter sequence, `x` matching anything.
    ///
    /// **THE PATTERN IS ESCAPED BEFORE IT IS COMPILED.** A user typing
    /// `C(2)` or `[` means those characters, not a regular expression they
    /// did not ask for, and an unbalanced bracket would otherwise make the
    /// whole search silently stop working. Only `x` is special, and it is
    /// special because PROSITE made it so.
    private static func motif(_ pattern: String,
                              columns: [RibbonColumn],
                              chain: String) -> Result? {
        let letters = String(columns.map(\.oneLetter))
        let rx = pattern.map { ch -> String in
            ch == "X" ? "." : NSRegularExpression.escapedPattern(for: String(ch))
        }.joined()
        guard let re = try? NSRegularExpression(pattern: rx) else {
            return nil
        }
        let ns = letters as NSString
        let ms = re.matches(in: letters,
                            range: NSRange(location: 0, length: ns.length))
        guard !ms.isEmpty else { return nil }
        var cols: [Int] = []
        for m in ms {
            for i in m.range.location..<(m.range.location + m.range.length)
            where i >= 0 && i < columns.count {
                cols.append(columns[i].column)
            }
        }
        // **ONE MATCH SELECTS; SEVERAL ONLY OUTLINE.** Two occurrences of
        // DFG are two different answers to "where is the DFG", and picking
        // one of them silently is the kind of confident wrong answer R2
        // forbids. The outlines show both; the user narrows the query.
        var phrase: String?
        if ms.count == 1, let m = ms.first {
            let lo = m.range.location
            let hi = lo + m.range.length - 1
            if lo < columns.count, hi < columns.count,
               let a = columns[lo].authorNumber,
               let b = columns[hi].authorNumber {
                phrase = a == b
                    ? "select residue \(a) of chain \(chain)"
                    : "select residues \(a) to \(b) of chain \(chain)"
            }
        }
        let n = ms.count
        // **AND IT SAYS WHAT IT DID.** This read "\(n) matches", which is
        // what made `GLY` in 1n8z a confident wrong answer: three glycines
        // is a sensible thing for a box to report, and the box had in fact
        // found a Gly-Leu-Tyr tripeptide. Naming the reading is the whole
        // difference between a wrong answer and an answer to another
        // question.
        return Result(columns: cols, statement: phrase,
                      summary: "\(n) match\(n == 1 ? "" : "es") "
                        + "as a sequence pattern")
    }
}

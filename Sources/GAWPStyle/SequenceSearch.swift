// SequenceSearch.swift — ⌥⌘F, Fable step 4.
//
// "⌥⌘F searches by number ("170"), name ("E170") or motif ("DFG",
// "GxGxxG"); matches are outlined and Return selects them."
//
// **THREE QUERY SHAPES, TOLD APART BY WHAT THEY LOOK LIKE**, because a
// structural biologist types whichever is shortest and should not have to
// say which kind it was. The order below is the order of specificity: a
// query that is all digits can only be a number, one that is a chain letter
// followed by digits can only be a name, and anything else is read as a
// motif over the one-letter sequence.
//
// **AND THE ANSWER IS A SENTENCE.** Return submits `select …` through the
// grammar, exactly as the annotation rows and the sites markers do, so a
// search result is a selection the user could have typed and the script
// records what was actually asked for rather than "the search result".
import Foundation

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

        public init(columns: [Int], statement: String?, summary: String) {
            self.columns = columns
            self.statement = statement
            self.summary = summary
        }
    }

    public enum Kind: Equatable, Sendable {
        case number(Int)
        case named(chain: String, number: Int)
        case motif(String)
    }

    /// **WHAT KIND OF QUERY IS THIS?**
    ///
    /// All digits is a number. A letter or two followed by digits is a
    /// name — the letters are the chain, because `E170` is how every
    /// structural biologist writes chain E residue 170. Everything else is
    /// a motif.
    ///
    /// A motif may use `x` for any residue, as PROSITE does, so `GxGxxG`
    /// is the glycine-rich loop. Case is ignored for the letters and
    /// honoured for nothing, because residue codes have no case.
    public static func classify(_ raw: String) -> Kind? {
        let q = raw.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return nil }
        if let n = Int(q) { return .number(n) }
        // A name: leading letters, then digits, and nothing after.
        let letters = q.prefix { $0.isLetter }
        let rest = q.dropFirst(letters.count)
        if !letters.isEmpty, !rest.isEmpty, let n = Int(rest),
           letters.count <= 2 {
            return .named(chain: String(letters).uppercased(), number: n)
        }
        return .motif(q.uppercased())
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

    /// Resolve a query against one chain's ribbon.
    ///
    /// Takes the columns rather than the structure, because the panel is
    /// what a search result has to be drawn on and a column index is not a
    /// residue index — assuming they are the same number is a bug this
    /// file's neighbours have already had twice.
    public static func run(_ raw: String,
                           columns: [RibbonColumn],
                           chain: String) -> Result {
        guard let kind = classify(raw) else {
            return Result(columns: [], statement: nil, summary: "")
        }
        switch kind {
        case .number(let n):
            let hits = columns.filter { $0.authorNumber == n }
            return finish(hits, chain: chain,
                          phrase: hits.isEmpty ? nil
                            : "residue \(n) of chain \(chain)")

        case .named(let c, let n):
            // The chain must be THIS chain, or the panel is showing a
            // different one and the honest answer is no match here.
            guard c == chain.uppercased() else {
                return Result(columns: [], statement: nil,
                              summary: "no match in chain \(chain)")
            }
            let hits = columns.filter { $0.authorNumber == n }
            return finish(hits, chain: chain,
                          phrase: hits.isEmpty ? nil
                            : "residue \(n) of chain \(chain)")

        case .motif(let pattern):
            return motif(pattern, columns: columns, chain: chain)
        }
    }

    private static func finish(_ hits: [RibbonColumn], chain: String,
                               phrase: String?) -> Result {
        Result(columns: hits.map(\.column),
               statement: phrase.map { "select \($0)" },
               summary: hits.isEmpty ? "no match"
                 : "\(hits.count) match\(hits.count == 1 ? "" : "es")")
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
                              chain: String) -> Result {
        let letters = String(columns.map(\.oneLetter))
        let rx = pattern.map { ch -> String in
            ch == "X" ? "." : NSRegularExpression.escapedPattern(for: String(ch))
        }.joined()
        guard let re = try? NSRegularExpression(pattern: rx) else {
            return Result(columns: [], statement: nil,
                          summary: "not a motif")
        }
        let ns = letters as NSString
        let ms = re.matches(in: letters,
                            range: NSRange(location: 0, length: ns.length))
        guard !ms.isEmpty else {
            return Result(columns: [], statement: nil, summary: "no match")
        }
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
        return Result(columns: cols, statement: phrase,
                      summary: "\(n) match\(n == 1 ? "" : "es")")
    }
}

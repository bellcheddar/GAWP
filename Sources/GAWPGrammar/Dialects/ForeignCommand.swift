import Foundation

// **A LINE IN ANOTHER VIEWER'S LANGUAGE, READ AS GAWP.**
//
// `show sticks, resn ATP` and `color /E:72@NZ red` are not GAWP and are
// not going to be. But the people GAWP is for have typed them for twenty
// years, and until 2026-12-30 GAWP answered 13 in 100 of the PyMOL lines
// and 16 in 100 of the ChimeraX lines in `docs-775` — some refused, and
// some worse: `select /E` PARSED, as a thing called "/E", and selected
// nothing.
//
// So a line is offered to the two interpreters before the English parser
// sees it. Each one claims a line only when it reads ALL of it as its own
// dialect — a closed vocabulary, full consumption — and what it returns
// is GAWP TEXT: one sentence or several, which then go through the
// ordinary parser like anything else. Three things follow from that:
//
//   1. The echo and the script hold GAWP's sentence. A figure made by
//      typing PyMOL is replayed by a script with no PyMOL in it.
//   2. Nothing is accepted by being made to parse. If the dialect has a
//      command GAWP has no sentence for, the line is REFUSED, naming the
//      command and what it does there — not passed to the English parser
//      to be misread.
//   3. Every sentence an interpreter emits is parsed here before it is
//      returned, so a translation GAWP cannot say is a refusal too.

/// A foreign line, read.
public struct ForeignReading: Equatable, Sendable {
    /// `PyMOL` or `ChimeraX`.
    public let dialect: String
    /// The GAWP sentences, in order. Empty when the line needs nothing
    /// done in GAWP and `notes` says why.
    public let sentences: [String]
    /// What the user should be told about how it was read.
    public let notes: [String]
}

/// A line recognised as a dialect's and refused.
public struct ForeignLineRefused: Error, Equatable, Sendable,
                                  CustomStringConvertible {
    public let dialect: String
    public let line: String
    public let why: String

    public var description: String {
        "`\(line)` is \(dialect), and \(why)"
    }
}

public enum ForeignCommand {

    /// Read `line` as PyMOL or ChimeraX. nil when it is neither, which is
    /// the common case and means: parse it as GAWP.
    public static func read(_ line: String) throws -> ForeignReading? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        // `a; b` is two commands in both dialects.
        let parts = splitTopLevel(trimmed, on: ";")
        if parts.count > 1 {
            var all: [ForeignReading] = []
            for p in parts {
                // A bare `show` after a `;` is ChimeraX's "show the
                // atoms"; alone on a line it is an unfinished sentence.
                let chained: [String: String] = [
                    "show": "show everything as sticks",
                    "show atoms": "show everything as sticks",
                    "hide atoms": "hide the atoms",
                    "show cartoons": "show everything as cartoon",
                    "show ribbons": "show everything as cartoon",
                    "show ribbon": "show everything as cartoon",
                    "hide cartoons": "hide the cartoon",
                    "hide ribbons": "hide the cartoon",
                    "hide ribbon": "hide the cartoon",
                    "show surfaces": "show everything as surface",
                    "hide surfaces": "hide the surface",
                ]
                if let s = chained[p.lowercased()] {
                    all.append(ForeignReading(dialect: "ChimeraX",
                                              sentences: [s], notes: []))
                    continue
                }
                guard let r = try readOne(p) else { return nil }
                all.append(r)
            }
            let dialects = Set(all.map(\.dialect))
            return ForeignReading(
                dialect: dialects.count == 1 ? all[0].dialect : "PyMOL",
                sentences: all.flatMap(\.sentences),
                notes: all.flatMap(\.notes))
        }
        return try readOne(trimmed)
    }

    static func readOne(_ line: String) throws -> ForeignReading? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        // A line one dialect recognises and cannot read may still be the
        // other's: `color :lys,arg blue` has PyMOL's comma and is
        // ChimeraX. So the first refusal is kept, and thrown only if
        // nobody claims the line.
        var firstRefusal: ForeignLineRefused?
        for (dialect, reader) in [("PyMOL", PyMOLDialect.read),
                                  ("ChimeraX", ChimeraXDialect.read),
                                  // English that is several statements.
                                  ("English", EnglishSteps.read)] {
            let out: ForeignOutput?
            do {
                out = try reader(trimmed)
            } catch let r as ForeignRefusal {
                if firstRefusal == nil {
                    firstRefusal = ForeignLineRefused(
                        dialect: dialect, line: trimmed, why: r.why)
                }
                continue
            }
            guard let o = out else { continue }
            var unsayable: ForeignLineRefused?
            for s in o.sentences {
                do {
                    _ = try Parser.statement(s)
                } catch GrammarError.refusedWithAdvice(_, let because,
                                                       let instead) {
                    // GAWP has its own considered answer to the
                    // sentence; it is better than "cannot say yet".
                    unsayable = ForeignLineRefused(
                        dialect: dialect, line: trimmed,
                        why: "it reads as `\(s)`: \(because) \(instead)")
                    break
                } catch {
                    unsayable = ForeignLineRefused(
                        dialect: dialect, line: trimmed,
                        why: "it reads as `\(s)`, which GAWP cannot say "
                            + "yet")
                    break
                }
            }
            if let u = unsayable {
                if firstRefusal == nil { firstRefusal = u }
                continue
            }
            return ForeignReading(dialect: dialect, sentences: o.sentences,
                                  notes: o.notes)
        }
        if let r = firstRefusal { throw r }
        return nil
    }

    /// Split at `separator` outside quotes, parentheses and brackets.
    static func splitTopLevel(_ s: String, on separator: Character)
        -> [String] {
        var out: [String] = []
        var cur = ""
        var depth = 0
        var quote: Character?
        for ch in s {
            if let q = quote {
                cur.append(ch)
                if ch == q { quote = nil }
                continue
            }
            switch ch {
            case "\"":
                quote = ch
                cur.append(ch)
            case "'":
                // An apostrophe inside a word is a prime: `C5'`.
                if let last = cur.last, last.isLetter || last.isNumber {
                    cur.append(ch)
                } else {
                    quote = ch
                    cur.append(ch)
                }
            case "(", "[":
                depth += 1
                cur.append(ch)
            case ")", "]":
                depth -= 1
                cur.append(ch)
            default:
                if ch == separator, depth <= 0 {
                    out.append(cur.trimmingCharacters(in: .whitespaces))
                    cur = ""
                } else {
                    cur.append(ch)
                }
            }
        }
        out.append(cur.trimmingCharacters(in: .whitespaces))
        return out
    }

    static func unquote(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2, let f = t.first, f == t.last,
              f == "\"" || f == "'" else { return t }
        return String(t.dropFirst().dropLast())
    }

    /// `0.5` of a PyMOL setting as GAWP's percentage.
    static func percent(_ s: String) -> String? {
        guard let d = Double(s), d >= 0, d <= 1 else { return nil }
        return String(Int((d * 100).rounded())) + "%"
    }
}

/// What one interpreter returns for one command.
struct ForeignOutput: Equatable {
    var sentences: [String]
    var notes: [String] = []
}

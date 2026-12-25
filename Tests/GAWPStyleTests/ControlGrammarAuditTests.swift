import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPGrammar
@testable import GAWPData

/// **THE AUDIT BUILD.md §4 ITEM 1 ASKS FOR**: *"Every control in the panel
/// and the margin gets a sentence that does the same thing, and the audit
/// is the deliverable — a table of button → sentence → does it parse →
/// does it resolve, with the dead ones fixed."*
///
/// `VocabularyMatrixTests` crosses the vocabulary with itself. This
/// crosses the UI with the vocabulary, which nothing did.
///
/// **THE LIST IS READ OUT OF THE SOURCE, NOT TYPED HERE.** A hand-kept
/// table is a snapshot of the day it was written, and a button added next
/// month would never appear in it. Every string literal handed to
/// `submit(...)` in the app is a sentence a control writes, so that is
/// the list. A new button with a dead sentence fails this on the build it
/// lands in — which a typed table could not do.
///
/// `RulerStatementTests` already proves each ruler sentence is its own
/// canonical form, so this does not repeat that. What it adds is the half
/// the item names and nothing measured: **does it resolve.**
@Suite("every control's sentence parses and resolves")
struct ControlGrammarAuditTests {
    static func fixture(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// Every `submit("…")` literal in the app, with concatenated runs
    /// joined and interpolated ones skipped — an interpolation is not a
    /// fixed sentence and has no single answer to audit.
    static func submitted() -> [String] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPApp")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil)) ?? []
        var found: Set<String> = []
        for file in files where file.pathExtension == "swift" {
            guard let src = try? String(contentsOf: file, encoding: .utf8)
            else { continue }
            for body in Self.callBodies(src, of: "submit") {
                for run in Self.literalRuns(body) where run.contains(" ") {
                    found.insert(run)
                }
            }
        }
        return found.sorted()
    }

    /// The text between `name(` and its matching `)`, skipping over
    /// string literals so a bracket inside one does not close the call.
    static func callBodies(_ src: String, of name: String) -> [String] {
        var out: [String] = []
        let chars = Array(src)
        let needle = Array(name + "(")
        var i = 0
        while i + needle.count < chars.count {
            guard Array(chars[i..<(i + needle.count)]) == needle else {
                i += 1
                continue
            }
            var j = i + needle.count
            let start = j
            var depth = 1
            while j < chars.count, depth > 0 {
                let c = chars[j]
                if c == "\"" {
                    j += 1
                    while j < chars.count, chars[j] != "\"" {
                        j += chars[j] == "\\" ? 2 : 1
                    }
                } else if c == "(" {
                    depth += 1
                } else if c == ")" {
                    depth -= 1
                    if depth == 0 { break }
                }
                j += 1
            }
            if depth == 0, j > start {
                out.append(String(chars[start..<j]))
            }
            i = j
        }
        return out
    }

    /// Adjacent literals joined by `+` are one sentence written over
    /// several lines; separate literals are separate sentences.
    ///
    /// **ONLY THE CALL'S OWN LEVEL.** `submit(...)` may wrap another
    /// call, and `replacingOccurrences(of: "the protein", …)` puts a
    /// fragment inside the parentheses that is not a statement and
    /// never reaches the grammar. A literal nested one bracket deeper
    /// is an argument to something else; a literal at depth zero --
    /// including both arms of `cond ? "…" : "…"` -- is what the control
    /// actually submits.
    static func literalRuns(_ body: String) -> [String] {
        var out: [String] = []
        var current = ""
        var inString = false
        var interpolated = false
        var sawPlusSinceClose = false
        var depth = 0
        var chars = Array(body)[...]
        while let c = chars.first {
            chars = chars.dropFirst()
            if inString {
                if c == "\\" {
                    // **`\\(` IS AN INTERPOLATION, NOT AN ESCAPE.**
                    // Eating it as one turned `colour \\(phrase) by
                    // element` into the literal `colour phrase) by
                    // element`, which of course does not parse -- the
                    // audit's first three failures were its own reader.
                    if chars.first == "(" { interpolated = true }
                    chars = chars.dropFirst()
                    continue
                }
                if c == "\"" {
                    inString = false
                    sawPlusSinceClose = false
                    continue
                }
                current.append(c)
            } else if c == "\"" {
                if !current.isEmpty, !sawPlusSinceClose {
                    if !interpolated, depth == 0 { out.append(current) }
                    current = ""
                    interpolated = false
                }
                inString = true
            } else if c == "(" {
                depth += 1
            } else if c == ")" {
                depth -= 1
            } else if c == "+" {
                sawPlusSinceClose = true
            } else if !c.isWhitespace {
                if !current.isEmpty {
                    if !interpolated, depth == 0 { out.append(current) }
                    current = ""
                    interpolated = false
                }
                sawPlusSinceClose = false
            }
        }
        if !current.isEmpty, !interpolated, depth == 0 {
            out.append(current)
        }
        return out
    }

    /// **WHAT COUNTS AS ALIVE, AND WHY IT IS ONLY ONE CASE.**
    ///
    /// `the map` and `the surface` are not atom selections and say so.
    /// That refusal is the engine working, and the app acts on it
    /// elsewhere, so `notAnAtomSelection` passes.
    ///
    /// **`couldNotResolveHere` DELIBERATELY DOES NOT.** It was on this
    /// list, and a positive control showed what that cost: a button
    /// changed to write `show the flux capacitor as surface` passed the
    /// whole audit, because an invented name and the pronoun `the
    /// selection` raise exactly the same error against a bare
    /// structure. A check that cannot tell those apart cannot fail.
    ///
    /// The pronouns are BOUND instead, the way the app binds them
    /// before resolving — see `named` in `resolver(for:)`. `look at the
    /// selection` then resolves for real, `the flux capacitor` does
    /// not, and the audit has teeth again.
    static func alive(_ error: SelectionError) -> Bool {
        switch error {
        case .notAnAtomSelection, .needsDensityMap:
            return true
        default:
            return false
        }
    }

    /// The engine with the app's pronouns already bound. A control that
    /// writes `the selection` is only ever shown when something IS
    /// selected, so resolving it against a structure with nothing bound
    /// measures a state the reader could not have been in.
    static func resolver(for s: Structure) throws -> SelectionEngine {
        let bare = SelectionEngine(structure: s)
        var named: [String: Selection] = [:]
        if let obj = try? Canon.parse("select the ligand").object,
           let lig = try? bare.resolve(obj) {
            // **THE KEY IS THE REFERENT, NOT THE WORDS — 2026-12-25.**
            //
            // This read `named["the selection"] = lig`, and passed, because
            // `look at the selection` parsed as a LITERAL carrying its own
            // article: the resolver asked what the structure calls "the
            // selection" and this line answered. Once the parser read the
            // phrase as the referent it has been since 2026-12-24, the key
            // stopped matching and the audit reported the real refusal —
            // *nothing is selected, so `the selection` names nothing* — as
            // a dead control.
            //
            // The test was holding the defect's spelling in place. Keyed on
            // `selectionNoun` now, which is what `binding(selectionTo:)`
            // writes, so the two cannot drift apart again.
            named[SelectionEngine.selectionNoun] = lig
            named["the interactions"] = lig
        }
        return SelectionEngine(structure: s, named: named)
    }

    @Test("every sentence a control writes parses")
    func allParse() throws {
        var lines = SequenceColouring.allCases
            .compactMap(\.structureStatement)
        lines += Self.submitted()
        // **AND THE SENTENCES A CONTROL RETURNS RATHER THAN SUBMITS.**
        //
        // `submitted()` greps `Sources/GAWPApp` for `submit("…")` literals,
        // so a control whose sentence moved into a decidable type vanishes
        // from the census while the control itself still writes it. That
        // happened on 2026-12-17: the surface chip's two literals went into
        // `SurfaceToggle` when its second click became a withdrawal, and
        // this audit went red on its own `>= 14` floor — a count over source
        // text, which is the failure mode `tests-that-measure-the-source`
        // records four of.
        //
        // Asked as VALUES, like `SequenceColouring` above, which is strictly
        // better than the grep: a sentence a type can produce is in the
        // census whether or not any view spells it out.
        lines.append(SurfaceToggle.hideSentence)
        if case .show(let line) = SurfaceToggle.next(
            styles: [:], lines: [], subject: "the protein") {
            lines.append(line)
        }
        let thin = "the audit found almost no controls, which means "
                 + "it stopped reading them"
        #expect(lines.count >= 14, "\(thin)")
        for line in lines {
            let parsed = try? Canon.parse(line)
            let dead = "a control writes `\(line)`, which does not parse"
            #expect(parsed != nil, "\(dead)")
        }
    }

    @Test("every sentence a control writes resolves, or says why not")
    func allResolve() throws {
        let s = try Self.fixture("1hvr.cif")
        var lines = SequenceColouring.allCases
            .compactMap(\.structureStatement)
        lines += Self.submitted()
        // **AND THE SENTENCES A CONTROL RETURNS RATHER THAN SUBMITS.**
        //
        // `submitted()` greps `Sources/GAWPApp` for `submit("…")` literals,
        // so a control whose sentence moved into a decidable type vanishes
        // from the census while the control itself still writes it. That
        // happened on 2026-12-17: the surface chip's two literals went into
        // `SurfaceToggle` when its second click became a withdrawal, and
        // this audit went red on its own `>= 14` floor — a count over source
        // text, which is the failure mode `tests-that-measure-the-source`
        // records four of.
        //
        // Asked as VALUES, like `SequenceColouring` above, which is strictly
        // better than the grep: a sentence a type can produce is in the
        // census whether or not any view spells it out.
        lines.append(SurfaceToggle.hideSentence)
        if case .show(let line) = SurfaceToggle.next(
            styles: [:], lines: [], subject: "the protein") {
            lines.append(line)
        }
        for line in lines {
            guard let st = try? Canon.parse(line) else { continue }
            let refusal = UnknownClause.refusal(for: st)
            let no = "a control writes `\(line)`, which the app "
                   + "refuses: \(refusal ?? "")"
            #expect(refusal == nil, "\(no)")
            // **A MEASUREMENT'S OBJECT IS A KIND, NOT A SELECTION.**
            //
            // `measure the interactions between the protein and the ligand`
            // is what the interactions control writes, and resolving its
            // object asks the engine whether anything is CALLED
            // "interactions" — which nothing is, and should not be. The
            // selections in that sentence are the `between` operands.
            //
            // **This audit only looked correct because the sentence did not
            // parse.** `interactions` was absent from `Vocab.measureKinds`
            // until 2026-12-19, so `try? Canon.parse` returned nil and the
            // `continue` above skipped the line in silence — a control whose
            // sentence the grammar did not know, passing an audit whose
            // whole subject is that every control's sentence works. Adding
            // the kind made it parse, and the audit failed on the first run
            // after.
            if st.verb == .measure {
                for operand in st.modifiers
                    .filter({ $0.kind == .betweenAnd })
                    .flatMap(\.operands) {
                    // Through a real sentence, so the operand is parsed by
                    // the grammar rather than by a second reader of it.
                    guard let side = (try? Canon.parse("select \(operand)"))?
                            .object else {
                        Issue.record("`\(line)`: operand `\(operand)` does not parse")
                        continue
                    }
                    #expect(throws: Never.self,
                            "`\(line)`: operand `\(operand)` does not resolve") {
                        _ = try Self.resolver(for: s).resolve(side)
                    }
                }
                continue
            }
            guard let obj = st.object else { continue }
            do {
                _ = try Self.resolver(for: s).resolve(obj)
            } catch let e as SelectionError {
                let why = "a control writes `\(line)`, which neither "
                        + "resolves nor is a declared non-selection: \(e)"
                #expect(Self.alive(e), "\(why)")
            } catch {
                let why = "a control writes `\(line)`, which failed "
                        + "with \(error)"
                #expect(Bool(false), "\(why)")
            }
        }
    }
}

import Testing
import Foundation
@testable import GAWPGrammar

/// R1 — THE EXAMPLES WIN, ENFORCED ACROSS EVERY SPEC DOCUMENT.
///
/// R1 says a phrase the spec writes in backticks must parse and resolve. That
/// was swept by hand during the build and the findings were fixed, but **a
/// sweep is not a guard.** Nothing stopped a new example being written that
/// does not parse, and nothing noticed when a documented limitation was
/// lifted and its decision-log entry went stale. GRAMMAR.md's own log is
/// where this project records that distinction: *a decision log records what
/// was decided; it is not evidence of what was built.*
///
/// So: every backticked example in all ten spec documents must parse, or be
/// named below with its reason.
///
/// ### What counts as an example
///
/// A GRAMMAR PRODUCTION IS NOT AN EXAMPLE. `colour NOUN in COLOUR` and
/// `show <noun phrase> and <noun phrase>` describe the SHAPE of a statement,
/// so phrases carrying metavariables, angle brackets or ellipses are
/// excluded. So are bare verb fragments cited in prose — `call that`,
/// `show at`, `unalign` — by requiring three words. That leaves 36 phrases
/// that genuinely assert "this is GAWP you can type".
@Suite("R1 — every backticked spec example parses")
struct SpecExampleTests {

    static let specs = ["ANNOTATION.md", "BUILD.md", "DATASOURCES.md",
                        "GRAMMAR.md", "INTERFACE.md", "LLM.md", "README.md",
                        "RENDERER.md", "STYLE.md", "SYMMETRY_MAPS.md"]

    /// Examples that deliberately do NOT parse, each with where it is recorded.
    ///
    /// Two kinds. Documented grammar limitations, which GRAMMAR.md §14's log
    /// carries as "Observation, no change" or as an open item for the author;
    /// and deliberate NEGATIVE examples, written to show a refusal.
    ///
    /// Every entry is asserted to still fail below, so this list cannot
    /// outlive its reason — the same guard shape as `fromDirection`'s.
    static let knownUnparsable: [String: String] = [
        // **A COLOUR-TO-COLOUR RAMP.** PyMOL spells this `spectrum count,
        // blue_red`. GAWP has named ramps (`by rainbow`, `by pLDDT`) but no
        // two-colour ramp built from a pair the author names, so there is
        // nothing to canonicalise this into. Quoted in the 2026-12-19 log as
        // the control proving `rewriteNToCTerminus` does not claim every
        // `from … to …`.
        //
        // **DELETE THIS ENTRY** the day a two-colour ramp exists.
        "colour the protein from blue to red":
            "GAWP has named ramps but no author-named two-colour ramp, so "
            + "there is nothing to canonicalise this into — GRAMMAR.md log "
            + "2026-12-19",

        // **A CONJUNCT WITH NOTHING IN FRONT OF IT.** `nearby` takes its
        // referent from the conjunct before it, and here there is none, so
        // there is nothing to be near. Refuses with *Statement ended while
        // expecting a name*. Deliberate: inventing a referent would choose
        // the figure for the author. See `SelectionWordsTests`.
        "show and nearby residues":
            "`nearby` has no referent with nothing in front of it, so the "
            + "sentence is left refused — GRAMMAR.md log 2026-12-19",
        // **A REPEATED HEAD NOUN, AND A GAP THIS RULE DID NOT CAUSE.**
        // Found by a control that was written wrong: it refused before
        // `rewriteNearbyConjunct` existed too. `chains A and B` parses, and
        // so does `chain A and B` — what GAWP does not take is the head
        // noun repeated in the second conjunct. Not in the corpus, so
        // recorded rather than fixed; same shape as the `with` list and the
        // comma list.
        //
        // **DELETE THIS ENTRY** when the conjunction takes a repeated head.
        "show chain A and chain B as cartoon":
            "a repeated head noun in the second conjunct is not taken; "
            + "`chains A and B` is the spelling that works — GRAMMAR.md log "
            + "2026-12-19",

        // **A CARVED MAP, QUOTED IN THE ROW THAT SAYS WHY IT WAS REVERTED.**
        //
        // `GRAMMAR.md`, 2026-12-19: the rewrite to `show the map with carve
        // 2 angstroms around the ligand` was written and taken back out.
        // That form PARSES and, run against 1CRN and its calculated map,
        // reports *decoration with carve 2 angstroms around the protein: not
        // applied in v1* — the statement is not applied at all and no figure
        // changes. The carve clause is recognised by the grammar and listed
        // in the refusal message as a decoration GAWP draws; the v1 renderer
        // does not draw it.
        //
        // **DELETE THIS ENTRY the day the volume renderer carves**, and
        // `exceptionsStillFail` will say so the moment the sentence parses.
        "show the density around the ligand":
            "a carved map parses but is `not applied in v1`, so the sentence "
            + "is left refused rather than made to parse and do nothing — "
            + "GRAMMAR.md log 2026-12-19",

        // **A SENTENCE THAT IS DELIBERATELY UNFINISHED**, quoted in the row
        // that contrasts it with `flip the view`.
        //
        // `GRAMMAR.md`, 2026-12-19: a bare `flip the view` IS a half turn,
        // because flipping is inherently one. A bare `turn the view` is a
        // person who has not said how far yet, and choosing an angle for
        // them is the plausible wrong answer — Marc's default-not-refusal
        // ruling is about an object nobody named, not about the quantity at
        // the heart of the request.
        "turn the view":
            "a turn with no angle is unfinished, not defaulted; `flip the "
            + "view` is the half turn — GRAMMAR.md log 2026-12-19",

        // **A THREE-POINT ANGLE, quoted in the row that says why it was not
        // built.**
        //
        // `GRAMMAR.md`, 2026-12-19: an angle needs three points and the
        // `between` clause takes two. Adding the third operand would have
        // moved this sentence out of the refused band and into one that
        // parses and then answers *GAWP does not compute an angle yet* —
        // `angle` is a grammar term with no computation behind it. The row
        // cites the sentence because the decision not to build it is the
        // point.
        //
        // **This entry should be DELETED the day an angle is computed**, and
        // `exceptionsStillFail` is what will say so: the moment three
        // operands parse, this table is wrong.
        "measure the angle between residue 45, residue 72 and residue 184":
            "an angle needs three points and the clause takes two; GAWP does "
            + "not compute angles yet, so the grammar was left alone — "
            + "GRAMMAR.md log 2026-12-19",

        // **A ZOOM OUT ONTO A NAMED OBJECT, quoted in the row that says it
        // stays refused.**
        //
        // `GRAMMAR.md`, 2026-12-19: Marc's ruling made `zoom in` resolve to
        // `zoom the view by 0.8`, and `zoom in chain A` frame chain A. This
        // is the case that does NEITHER — you cannot zoom out onto a thing
        // — and the row cites it because the boundary is the point of the
        // row. `pan left` beside it is two words and never reaches R1's
        // three-word filter; this one does.
        //
        // The table is the guard: if the grammar ever gains a reading for
        // it, `exceptionsStillFail` says so.
        "zoom out chain A":
            "a zoom away from a named object is not English for anything; "
            + "the closer words frame and the further words do not",

        // **A SENTENCE THE ANNOTATIONS PANEL GUESSED AT, quoted in the
        // decision-log row that says it was a defect.**
        //
        // `INTERFACE.md`, 2026-11-29: the first margin annotations panel
        // wrote this for its metal-site chip. It reads like English and
        // `the metal sites` is not in §5's vocabulary, so the chip drew
        // live and would have answered *nothing in this structure is called
        // "the metal sites"*. The chips carry residue phrases now.
        //
        // Backticked in the log on purpose, by the same argument as
        // `turn on shadows` below: unbackticking the sentence would hide
        // the thing the entry is about. And this table is the guard — if §5
        // ever gains the noun, `exceptionsStillFail` says so.
        //
        // **ITS SIBLING IS NOT HERE, AND THAT IS THE INTERESTING HALF.**
        // `select the modified residues` PARSES: `consumeName` takes it as
        // a literal name, and it fails at RESOLUTION instead, with the same
        // message. A table of unparsable sentences cannot hold it, which is
        // why the panel's own guard (`LivePanelTests`) resolves what every
        // live chip would submit rather than only parsing it.
        // **THE BROKEN OUTPUT OF A REWRITE, quoted in the row that says it
        // was broken.**
        //
        // `GRAMMAR.md`, 2026-12-01: the bare-property shorthand's first
        // version rewrote `colour chain E` into this, stranding the `E`, and
        // four tests in `FamiliarSpellingsTests` caught it. The row quotes
        // the wrong output so a reader can see what the guard prevents.
        //
        // Backticked on purpose, by the same argument as the two entries
        // below: unbackticking it would hide the thing the row is about. It
        // is here rather than reworded because the shorthand now refuses to
        // produce it, and `exceptionsStillFail` will say so if that ever
        // stops being true.
        // **A PHRASE QUOTED BECAUSE IT DOES NOT PARSE, in the row that
        // says so.**
        //
        // `ANNOTATION.md`, 2026-12-06: the nuclear receptor family refuses
        // `H12` and `AF-2` by name, and `FamilyMotifs.unplaceable` once
        // carried a third entry for `helix 12` — which could never fire,
        // because the grammar rejects the phrase before the engine sees it
        // (*Expected end of statement, found "12"*). The decision-log row
        // names the sentence, so the sentence has to be quotable.
        //
        // **IF THE GRAMMAR EVER TAKES IT, THIS GOES RED,** and the entry
        // deleted here comes back — the refusal would then be reachable and
        // its absence would be the defect. That is `exceptionsStillFail`
        // doing the job the `unplaceable` row could not.
        // Quoted in GRAMMAR.md's row of 2026-12-14 **as the statement
        // that produced the useless message**: a script with this in it
        // was refused with "is not a valid GAWP script" and nothing more.
        // The row is about saying WHICH line and WHY, so the phrase has
        // to be one that does not parse, and `exceptionsStillFail` holds
        // it to that.
        // Quoted in GRAMMAR.md's row of 2026-12-17 **as the statement that
        // was accepted and then silently dropped**: the named-axis clause
        // took any token at all, so this parsed, canonicalised to itself,
        // and then moved nothing because `Camera.axis` returns nil for it.
        // The row is about closing that, so the phrase has to be one that
        // does NOT parse, and `exceptionsStillFail` is what holds the fix
        // in place — if the axis ever stops being checked, this goes red.
        "turn the view 22.9 degrees about banana":
            "the axis is part of the closed vocabulary: only `x`, `y`, `z` "
            + "and the general `about the axis a b c` form are read, and "
            + "anything else is refused at parse rather than accepted and "
            + "dropped by the renderer",
        "show residue K 403 as spheres":
            "`K` here is the residue's three-letter code, not a chain, "
            + "and the grammar takes no code before the number; "
            + "`residue 403 of chain A` is the spelling that works, and "
            + "`the potassium` is the one a reader would write",
        // **QUOTED IN STYLE.md'S ROW OF 2026-12-18 AS THE SENTENCE THAT
        // SHOULD NOT HAVE PARSED, and on that day it stopped.**
        //
        // It is the example the whole open-property-slot change is about:
        // it parsed, canonicalised unchanged, was written into the script
        // and coloured nothing. The row quotes it so a reader can see what
        // the guard prevents, which is the same argument as the three
        // entries above — and the entry has to exist because R1 otherwise
        // reads a backticked sentence in a spec as one that must parse.
        //
        // `exceptionsStillFail` is the half that matters: if the refusal is
        // ever weakened, this goes red rather than quietly passing.
        "colour the protein by bananas":
            "a `by` that will decide a colour has to name a colouring; "
            + "the slot stays open for `compare ... by RMSD` and for "
            + "`show the top 5 ... by ipTM`, where the count makes it a "
            + "ranking rather than a colouring",
        "select helix 12":
            "the grammar stops at the bare number; H12 is the spelling "
            + "that reaches the engine",
        // Quoted in ANNOTATION.md's row of 2026-12-06 **as the thing
        // that does not work.** `zinc` is an element token, so the
        // phrase dies at `module`; two alias entries were written for it
        // before anything noticed, and the row exists to say so. A row
        // explaining an unparsable phrase has to be able to spell it.
        "select the zinc module":
            "the subject of the annotation that reports it as broken; "
            + "`zinc` is an element token and the phrase that works is "
            + "`the cross-brace zinc module`",
        // **A SWIFT SOURCE LITERAL AND THE WRONG READING OF IT**, both
        // quoted in GRAMMAR.md's row of 2026-12-15 because the row is
        // about an extractor that could not tell them apart.
        //
        // `colour \(phrase) by element` is what the app's own source
        // says; `\(` there is an interpolation, and the audit's first
        // reader ate it as an escape and produced the second. Neither is
        // a sentence anybody types — the first still carries its
        // interpolation, the second is what is left when the `\(` is
        // swallowed and the `)` is not. The row has to be able to spell
        // both, or it cannot say what went wrong.
        "colour \\(phrase) by element":
            "a Swift source literal, interpolation and all, quoted in "
            + "GRAMMAR.md's row of 2026-12-15 — the audit reads these out "
            + "of `submit(...)` and must not hand one to the parser",
        "colour phrase) by element":
            "what eating `\\(` as an escape leaves behind; quoted in the "
            + "same row as the extraction defect it names",

        "colour atoms by chain E":
            "the stranded-object output the bare-property shorthand no "
            + "longer produces; quoted in GRAMMAR.md's row of 2026-12-01",

        "select the metal sites":
            "not in §5's vocabulary; the annotations panel guessed it and "
            + "the chip is residue phrases now (INTERFACE.md, 2026-11-29)",

        // **A SENTENCE THE COMMAND BAR ACCEPTS AND THE PARSER CANNOT.**
        //
        // `show only the binding site` is in README.md because it is
        // something a user can type and it works. It is not ONE statement:
        // it means hide everything else AND show that, and `Canon.parse`
        // returns one statement by construction, so `CommandLayer` expands
        // it into two lines before the parser ever sees it (GRAMMAR.md §14,
        // 2026-11-27).
        //
        // Declared here rather than removed from the README, because the
        // README is written for somebody using the app and the sentence is
        // true for them. `gawp-cli parse --as-typed` is the spelling that
        // shows it: it answers with both lines.
        "show only the binding site":
            "two statements: `CommandLayer.showOnly` expands it into "
            + "`hide atoms not in …` and `show …` before the parser runs",

        // **A PAIRED COLOURING, THE SECOND SENTENCE OF THAT SHAPE.** Same
        // reason as the entry above, and it arrived the same way:
        // `CommandLayer.pairedColouring` returns `colour the helices in red`
        // and `colour the sheets in yellow` before the parser runs. What
        // reaches the parser is a SCRIPT FILE, where there is no command
        // layer, and there it throws `meansTwoStatements` — the error that
        // names both lines to write (GRAMMAR.md log 2026-12-19).
        //
        // Not "unparsable" in the sense the others here are: the app does
        // it, measured at 118 atoms for the helices and 217 for the sheets
        // on 1UBQ. It is listed because `Canon.parse` alone cannot, which is
        // the question this table asks.
        "colour the helices red and the sheets yellow":
            "two statements: `CommandLayer.pairedColouring` expands it into "
            + "two colourings before the parser runs, and a script file is "
            + "told to write both",

        // **A SENTENCE GAWP DELIBERATELY REFUSES, QUOTED IN THE ENTRY THAT
        // SAYS WHY.**
        //
        // `turn on shadows` is in GRAMMAR.md's log of 2026-11-27, as the
        // example of a switch that CANNOT be rewritten: it names a
        // decoration and GAWP cannot guess the object to attach it to —
        // `show WHAT with shadows?` — so attaching it to whatever happened
        // to be loaded would be the plausible wrong answer R2 exists to
        // prevent. The sentence reaches the on-device model instead, which
        // can ask.
        //
        // Writing it unbackticked in the log would hide the thing the entry
        // is about, which is the same argument as the `-50 A^2` entry below.
        // **ONE SENTENCE, TWO STATEMENTS.** `show only X` is quoted in
        // GRAMMAR.md's log of 2026-11-27 as the example of exactly that: a
        // request the COMMAND LAYER answers with two canonical lines, and
        // which a single `Statement` cannot be. The parser refuses it by
        // name and prints both lines, so a script written by hand is told
        // what to write rather than told no.
        "show only X":
            "GRAMMAR.md log 2026-11-27: two statements, expanded in CommandLayer and refused by the parser with both lines named",
        // **`turn on shadows` REMOVED ON 2026-12-19.** Its entry read: *a
        // decoration switch has no object to attach to, so it is refused
        // and reaches the model* — the 2026-11-27 reasoning that attaching
        // it to whatever happened to be loaded was R2's plausible wrong
        // answer. **Marc's ruling of 2026-12-16 answers that question
        // directly**: unless an object is named, default to everything and
        // say a specific object was not named. The refusal was right under
        // the old rule and is superseded by the new one; `Canon` supplies
        // the note, and `show atoms with ambient occlusion` is a form that
        // already drew.
        // **TWO ENTRIES REMOVED ON 2026-12-18**, when Marc ruled
        // `compute-then-filter`: `colour the pocket of 1ubq in red` and
        // `show the interface in chain A as surface` were declared here
        // because a derived entity took no scope, and both parse now. An
        // entry left behind would be this list claiming the grammar cannot
        // read a sentence it reads — which is the same stale claim
        // `StaleClaimsTests` exists for, in the one file whose job is to
        // say what does not parse.
        // **A DELIBERATELY WRONG SPELLING, QUOTED IN A DECISION-LOG ENTRY
        // THAT IS ABOUT ITS BEING WRONG.**
        //
        // The entry records that both binaries refuse `-50 A^2` (the grammar
        // wants `−50 Å²`) and that they then do different things with the
        // nineteen statements around it: the CLI abandons the script, the
        // app loses only that line. Writing it correctly in the log would
        // hide the very thing the entry is about, so it is declared here —
        // which is what this list is for, and is the honest half of R1.
        "sharpen the map by -50 A^2":
            "GRAMMAR.md log: the ASCII spelling, quoted BECAUSE it is refused "
            + "— the grammar wants `−50 Å²`",
        "show the protein as banana":
            "a deliberate NEGATIVE example — the §5.2 refusal message is tested on it",
        "select sidechains without bananas":
            "a deliberate NEGATIVE example — GRAMMAR.md's log cites it as the "
            + "statement that WRONGLY parsed when `without` claimed any noun, "
            + "and PymolCorpusTests asserts it still throws",
        "show residues , spheres in pale lime":
            "LLM.md log: an adversarial eval mangling, `as cartoon` → `, cartoon`",
        // FOUND BY THIS TEST, not by the hand sweep that preceded it. My
        // ad-hoc extractor stripped fenced blocks with a single regex and an
        // unbalanced fence in GRAMMAR.md swallowed the span holding this one.
        // The committed extractor toggles per line and found it.
        "show the protein as nonsense-style":
            "GRAMMAR.md log: `as <name>` belongs to `load` alone — cited as the "
            + "phrase that WRONGLY parsed before every other verb required a real style",
    ]

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// Backticked phrases across the spec that open with a verb.
    static func examples() -> Set<String> {
        let verbs = Verb.allCases.map(\.canonical)
        var out = Set<String>()
        for name in specs {
            guard let text = try? String(
                contentsOf: root.appendingPathComponent(name),
                encoding: .utf8) else { continue }
            // Fenced blocks hold scripts and shell, not single statements.
            var stripped = ""
            var inFence = false
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if line.hasPrefix("```") { inFence.toggle(); continue }
                if !inFence { stripped += line + "\n" }
            }
            var rest = Substring(stripped)
            while let open = rest.firstIndex(of: "`") {
                let after = rest.index(after: open)
                guard let close = rest[after...].firstIndex(of: "`") else { break }
                let phrase = String(rest[after..<close])
                    .trimmingCharacters(in: .whitespaces)
                rest = rest[rest.index(after: close)...]
                guard !phrase.contains("\n"), phrase.count >= 4,
                      phrase.split(separator: " ").count >= 3 else { continue }
                let low = phrase.lowercased()
                guard verbs.contains(where: { low.hasPrefix($0 + " ") }) else { continue }
                // Metavariables and placeholders describe a shape, not an example.
                //
                // **`____` IS ONE OF THEM, and is now a feature.**
                // Proposal 5's fill-in templates put a half-written line
                // in the command bar with the cursor in the gap, so a
                // spec row explaining one quotes `select residues with
                // B-factor above ____` — a shape, by this guard's own
                // rule, and not an example that should parse. What must
                // hold of the real templates is held by
                // `MenuTreeTests.everyTemplateCompletes`: filling the
                // blank makes a sentence.
                guard !phrase.contains("<"), !phrase.contains("…"),
                      !phrase.contains("..."), !phrase.contains("____"),
                      phrase.range(of: "[A-Z]{2,}", options: .regularExpression) == nil
                else { continue }
                out.insert(phrase)
            }
        }
        return out
    }

    /// THE EXTRACTOR MUST FIND THINGS. Without this, a change to the spec's
    /// formatting that broke extraction would turn the whole suite green by
    /// finding nothing to check — a vacuous pass of exactly the kind this
    /// project spent a day removing.
    @Test("the extractor finds the spec's examples")
    func extractorWorks() throws {
        let found = Self.examples()
        // THIRTY-NINE, MEASURED — and I wrote `>= 30` yesterday, which is
        // the same defect I had just finished diagnosing elsewhere: a floor
        // set well below the real number passes while most of what it guards
        // is gone. Nine examples could have stopped being extracted.
        #expect(found.count >= 39,
                "found only \(found.count) backticked examples across the spec")
    }

    @Test("every backticked spec example parses, or is a declared exception")
    func everyExampleParses() throws {
        var broken: [String] = []
        for phrase in Self.examples().sorted() {
            if Self.knownUnparsable[phrase] != nil { continue }
            if (try? Canon.parse(phrase)) == nil { broken.append(phrase) }
        }
        #expect(broken.isEmpty,
                "R1 — spec examples that do not parse: \(broken)")
    }

    /// And each declared exception still fails, so a limitation that gets
    /// lifted cannot leave a stale entry — and a stale entry cannot quietly
    /// excuse a real regression.
    @Test("every declared exception still fails to parse")
    func exceptionsStillFail() throws {
        var nowParsing: [String] = []
        for (phrase, _) in Self.knownUnparsable {
            if (try? Canon.parse(phrase)) != nil { nowParsing.append(phrase) }
        }
        let why = "these now parse — remove them from knownUnparsable and "
        #expect(nowParsing.isEmpty, "\(why)\(nowParsing)")
    }

    /// The exceptions must be phrases the spec actually contains. A typo in
    /// the list would silently excuse nothing while looking like it excused
    /// something.
    @Test("every declared exception is a phrase the spec really writes")
    func exceptionsAreReal() throws {
        let found = Self.examples()
        var absent: [String] = []
        for (phrase, _) in Self.knownUnparsable where !found.contains(phrase) {
            absent.append(phrase)
        }
        #expect(absent.isEmpty,
                "declared exceptions not found in any spec document: \(absent)")
    }
}

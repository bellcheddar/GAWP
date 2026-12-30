import Testing
import Foundation
@testable import GAWPGrammar

/// **The vocabulary crossed with itself, kept as a test.**
///
/// On 2026-12-01 `colour white` worked and `colour rainbow` did nothing. The
/// missing rule was fixed that morning; the defect was the ASYMMETRY — two
/// shorthands that look alike to the person typing, one of which worked.
/// That afternoon every verb was crossed with every entity, style, colour,
/// property and decoration, 34,098 sentences, and the asymmetries it found
/// are fixed in `ParserSymmetry.swift`.
///
/// A cross-product run once from a scratchpad finds what is wrong today.
/// This suite is the same cross-product read from `Vocab` at test time, so a
/// style, a colour, a property or a verb synonym added tomorrow is crossed
/// with every frame here without anyone remembering to.
///
/// Each test names the sentence that failed before its fix, and each was run
/// with its fix removed and seen to fail.
@Suite("the vocabulary matrix")
struct VocabularyMatrixTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    // MARK: What GAWP writes is a fixed point

    /// Every sentence in the matrix that parses.
    static func matrix() -> [String] {
        var out: [String] = []
        let verbs = Array(Set(Vocab.verbSynonyms.keys).union(
            Vocab.verbPhrases.map(\.0))).sorted()
        let objects = [
            "the protein", "chain E", "it", "everything", "residue 72", "",
            "the protein as cartoon", "the protein red", "the ligand in red",
            "the protein by chain", "the protein to the ligand", "water",
            "the view", "sticks", "red", "rainbow", "all",
        ]
        for v in verbs {
            for o in objects {
                out.append(o.isEmpty ? v : "\(v) \(o)")
            }
        }
        let styles = Vocab.stylePhrases + Vocab.styleSynonyms.keys.sorted()
        for s in styles {
            for f in ["show the protein as %@", "show %@", "show the %@",
                      "hide %@", "hide the %@", "turn on %@", "turn off %@",
                      "display %@", "show %@ for the protein",
                      "show the protein in %@", "make the protein %@",
                      "show only %@"] {
                out.append(f.replacingOccurrences(of: "%@", with: s))
            }
        }
        let colours = Vocab.hues + Vocab.neutrals
            + Vocab.legacyColours.keys.sorted()
            + Vocab.hueSynonyms.keys.sorted()
            + ["dark grey", "light blue", "grey 40%", "#ff0000", "darkred"]
        for c in colours {
            for f in ["colour the protein in %@", "colour the protein %@",
                      "colour %@", "colour in %@", "colour with %@",
                      "colour the protein with %@", "colour the protein as %@",
                      "colour %@ the protein", "colour %@, chain E",
                      "c %@", "paint %@", "set colour %@",
                      "show the protein as cartoon coloured %@",
                      "show the %@ cartoon", "make it %@"] {
                out.append(f.replacingOccurrences(of: "%@", with: c))
            }
        }
        let properties = ColourProperty.names
            + ColourProperty.synonyms.keys.sorted() + Vocab.properties
        for p in properties {
            for f in ["colour the protein by %@", "colour by %@", "colour %@",
                      "colour the protein %@", "colour the protein in %@",
                      "colour the protein with %@",
                      "colour the protein using %@",
                      "colour the protein according to %@",
                      "colour the protein based on %@",
                      "colour the protein by its %@", "col %@",
                      "show the protein as cartoon coloured by %@",
                      "show the protein coloured by %@",
                      "show the protein by %@",
                      "label the protein with %@"] {
                out.append(f.replacingOccurrences(of: "%@", with: p))
            }
        }
        for (phrase, _) in Vocab.entityPhrases {
            for f in ["select %@", "show %@ as sticks", "colour %@ red",
                      "hide all %@", "select all the %@",
                      "select %@ in chain E",
                      "select %@ within 5 of the ligand",
                      "select residues within 5 of %@",
                      "measure the distance between %@ and the ligand"] {
                out.append(f.replacingOccurrences(of: "%@", with: phrase))
            }
        }
        out += [
            "measure the angle between residues 72, 80 and 91",
            "measure hydrogen bonds between residues 72, 80 and 91",
            "select residues 72 through 80", "select lys 72",
            "select Lys-72", "select aspartic acid",
            "select magnesium ions", "select water molecules",
            "select residues that are charged",
        ]
        return out
    }

    /// **A LINE GAWP WRITES MUST READ BACK AS ITSELF.**
    ///
    /// GRAMMAR.md §1: the script IS the state. So whatever `render()`
    /// produces has to parse, and has to render the same again — otherwise
    /// the session that wrote a line and the script that replays it mean
    /// different things by it.
    ///
    /// Before 2026-12-01 this held for the corpus and not for the language.
    /// The matrix found three ways it broke:
    ///
    ///   - `c red` wrote `colour red`, which re-reads as `colour atoms in
    ///     red` — a different sentence the second time;
    ///   - `select the active site in chain E` wrote `select the pocket in
    ///     chain E`, which the parser REFUSES to read back at all;
    ///   - `measure … between residues 72, 80 and 91` wrote a line with two
    ///     `and`s that splits somewhere else on the way back in, and fails.
    @Test("every line the parser writes parses back as itself")
    func everyWrittenLineIsAFixedPoint() throws {
        var unstable: [String] = []
        var parsed = 0
        for said in Self.matrix() {
            guard let st = try? Canon.parse(said) else { continue }
            parsed += 1
            let written = st.render()
            guard let again = try? Canon.parse(written) else {
                unstable.append("`\(said)` wrote `\(written)`, which does not parse")
                continue
            }
            if again.render() != written {
                unstable.append("`\(said)` wrote `\(written)`, which re-reads as `\(again.render())`")
            }
        }
        // The matrix is only evidence if most of it is being read.
        #expect(parsed > 2000, "only \(parsed) matrix sentences parsed")
        #expect(unstable.isEmpty,
                "\(unstable.count) written lines are not fixed points: \(unstable.prefix(12))")
    }

    // MARK: A verb's synonym is that verb

    /// `col rainbow` was *nothing in this structure is called 'rainbow'* —
    /// the morning's bug, reached through the abbreviation §2 advertises.
    @Test("a synonym of show or colour takes every shorthand the verb takes")
    func verbSynonymsTakeTheShorthands() throws {
        var differ: [String] = []
        for (synonym, verb) in Vocab.verbSynonyms.sorted(by: { $0.key < $1.key })
        where verb == "show" || verb == "colour" {
            for tail in ["red", "rainbow", "by chain", "sticks", "cartoon",
                         "the protein red", "spectrum", "in red"] {
                let a = try? render("\(synonym) \(tail)")
                let b = try? render("\(verb) \(tail)")
                if a != b {
                    differ.append("`\(synonym) \(tail)` is \(a ?? "refused"), `\(verb) \(tail)` is \(b ?? "refused")")
                }
            }
        }
        #expect(differ.isEmpty, "a synonym and its verb disagree: \(differ)")
        #expect(try render("col rainbow") == "colour atoms by rainbow")
        #expect(try render("c red") == "colour atoms in red")
        #expect(try render("display sticks") == "show atoms as sticks")
        #expect(try render("set colour red") == "colour atoms in red")
    }

    /// `turn on sticks` became `show sticks` AFTER the style-first rule had
    /// run, and was written that way.
    @Test("turn on a style is show that style")
    func switchesTakeTheStyleShorthand() throws {
        for style in Vocab.stylePhrases where style != "ball and stick" {
            #expect(try render("turn on \(style)") == "show atoms as \(style)",
                    "turn on \(style)")
        }
        #expect(try render("turn on stick") == "show atoms as sticks")
    }

    // MARK: Colours

    /// One colour, every frame, one line.
    @Test("every way of saying a colour writes `in <colour>`")
    func colourFramesAgree() throws {
        var wrong: [String] = []
        let colours = Vocab.hues + Vocab.neutrals + ["dark grey", "pale blue"]
        for c in colours {
            let want = "colour the protein in \(c)"
            for f in ["colour the protein in %@", "colour the protein %@",
                      "colour the protein with %@", "colour the protein as %@",
                      "colour the protein to %@", "colour %@ the protein",
                      "colour %@, the protein", "paint the protein %@",
                      "make the protein %@"] {
                let said = f.replacingOccurrences(of: "%@", with: c)
                let got = try? render(said)
                if got != want { wrong.append("`\(said)` -> \(got ?? "refused")") }
            }
            for f in ["colour %@", "colour in %@", "colour with %@", "c %@"] {
                let said = f.replacingOccurrences(of: "%@", with: c)
                let got = try? render(said)
                if got != "colour atoms in \(c)" {
                    wrong.append("`\(said)` -> \(got ?? "refused")")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) colour frames disagree: \(wrong.prefix(10))")
        // The one that wrote nonsense: `with dark in grey`.
        #expect(try render("colour the protein with dark gray")
                == "colour the protein in dark grey")
        // PyMOL's order, which was a selection named "red chain A".
        #expect(try render("colour red chain A") == "colour chain A in red")
        // And a decoration that happens to hold a colour is not a colour.
        #expect(try render("show the ligand as sticks with yellow carbons")
                == "show the ligand as sticks with yellow carbons")
    }

    /// STYLE.md §1 promises legacy names on input. `purple`, `brown` and
    /// `navy` were refused, and `in purple` was read as a scope.
    @Test("a legacy colour name canonicalises into the palette")
    func legacyColoursLandInThePalette() throws {
        var outside: [String] = []
        for (name, value) in Vocab.legacyColours {
            // The VALUE must itself be a colour the grammar writes.
            var p = Parser(try Lexer.tokenise(value))
            let read = try p.matchColour()
            if read != value || !p.done { outside.append("\(name) -> \(value)") }
            if (try? render("colour the protein \(name)"))
                != "colour the protein in \(value)" {
                outside.append("`colour the protein \(name)`")
            }
        }
        #expect(outside.isEmpty, "legacy names that leave the palette: \(outside)")
        #expect(try render("colour the protein purple")
                == "colour the protein in violet")
        #expect(try render("colour the protein in dark purple")
                == "colour the protein in dark violet")
        #expect(try render("colour the protein darkred")
                == "colour the protein in dark red")
        #expect(try render("colour the protein in navy")
                == "colour the protein in dark blue")
        #expect(try render("colour the protein brown")
                == "colour the protein in deep orange")
    }

    // MARK: Properties

    @Test("every colour-property synonym names one of the fourteen")
    func synonymsStayInsideTheClosedList() {
        for (said, means) in ColourProperty.synonyms {
            #expect(ColourProperty.names.contains(means),
                    "\(said) -> \(means), which is not a colour property")
            #expect(said == said.lowercased(), "\(said) is not lowercase")
            #expect(!ColourProperty.names.map { $0.lowercased() }.contains(said),
                    "\(said) is already a canonical name")
        }
    }

    /// One property, every frame, one line. Before: five outcomes.
    @Test("every way of saying a colour property writes `by <property>`")
    func propertyFramesAgree() throws {
        var wrong: [String] = []
        for p in ColourProperty.names {
            let want = "colour the protein by \(p)"
            var frames = ["colour the protein by %@",
                          "colour the protein in %@",
                          "colour the protein with %@",
                          "colour the protein using %@",
                          "colour the protein according to %@",
                          "colour the protein based on %@",
                          "colour the protein by its %@"]
            // `chain` is a noun as often as a property, so the bare form
            // after an object is left alone for it.
            if p != "chain" { frames.append("colour the protein %@") }
            for f in frames {
                let said = f.replacingOccurrences(of: "%@", with: p)
                let got = try? render(said)
                if got != want { wrong.append("`\(said)` -> \(got ?? "refused")") }
            }
            // The list is closed, so capitals are not part of the name.
            let shouted = "colour the protein by \(p.uppercased())"
            if (try? render(shouted)) != want { wrong.append("`\(shouted)`") }
            for f in ["colour %@", "colour by %@", "col %@", "paint by %@"] {
                let said = f.replacingOccurrences(of: "%@", with: p)
                let got = try? render(said)
                if got != "colour atoms by \(p)" {
                    wrong.append("`\(said)` -> \(got ?? "refused")")
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) property frames disagree: \(wrong.prefix(10))")
    }

    /// `colour by spectrum` was written down as typed and then not drawn.
    @Test("a property's other names are read as the name GAWP writes")
    func propertySynonymsCanonicalise() throws {
        for (said, means) in ColourProperty.synonyms {
            #expect(try render("colour the protein by \(said)")
                    == "colour the protein by \(means)", "by \(said)")
        }
        #expect(try render("colour spectrum") == "colour atoms by rainbow")
        #expect(try render("colour bfactor") == "colour atoms by B-factor")
        #expect(try render("colour by Rainbow") == "colour atoms by rainbow")
        #expect(try render("show the protein as cartoon coloured by ss")
                == "show the protein as cartoon by secondary structure")
        // Every OTHER verb keeps the open slot: these name data the
        // fourteen do not own.
        #expect(try render("label them with ipTM") == "label them with ipTM")
        #expect(try render("compare the mutant to wild type by RMSD")
                == "compare the mutant to wild type by RMSD")
        // And a word from the closed property list is written in the
        // list's spelling whatever capitals it was typed with.
        #expect(try render("compare the mutant to wild type by Flexibility")
                == "compare the mutant to wild type by flexibility")
        #expect(try render("show the protein by secondary structure")
                == "show the protein by secondary structure")
    }

    /// The rewrites must not reach into sentences that are about something
    /// else. Each of these was right before and must stay exactly as it was.
    @Test("a chain, a noun or a name is not mistaken for a property")
    func propertyRewritesLeaveNounsAlone() throws {
        #expect(try render("colour chain B") == "colour chain B")
        #expect(try render("colour chain Q") == "colour chain Q")
        #expect(try render("colour chain E") == "colour chain E")
        #expect(try render("colour the first chain") == "colour the first chain")
        #expect(try render("colour atom") == "colour atom")
        #expect(try render("colour chain E red") == "colour chain E in red")
        #expect(try render("colour residues by chain") == "colour residues by chain")
        #expect(try render("colour them red") == "colour them in red")
    }

    // MARK: Styles after hide

    /// `show licorice` drew sticks and `hide licorice` answered *nothing in
    /// this structure is called 'licorice'* — 33 of 54 spellings.
    @Test("hide reads a style under every name show reads it under")
    func hideReadsEveryStyleName() throws {
        var dead: [String] = []
        for (synonym, style) in Vocab.styleSynonyms {
            // A plural of a canonical name already worked and is written as
            // typed; see `rewriteHideStyle`.
            if synonym.hasSuffix("s"),
               Vocab.stylePhrases.contains(String(synonym.dropLast())) { continue }
            let got = try? render("hide \(synonym)")
            if got != "hide \(style)" { dead.append("`hide \(synonym)` -> \(got ?? "refused")") }
        }
        #expect(dead.isEmpty, "style names hide does not read: \(dead)")
        #expect(try render("hide ball and stick") == "hide ball and stick")
        #expect(try render("turn off licorice") == "hide sticks")
        // What already worked is written exactly as it was.
        #expect(try render("hide the surface") == "hide the surface")
        #expect(try render("hide cartoons") == "hide cartoons")
        #expect(try render("hide sticks") == "hide sticks")
    }

    /// `hide sticks for the protein` hid every stick in the figure and wrote
    /// the clause down as though it had been honoured.
    @Test("a hide of a style refuses a clause it cannot honour")
    func scopedHideOfAStyleIsRefused() {
        for said in ["hide sticks for the protein", "hide the sticks for the ligand",
                     "hide cartoons for chain E", "hide licorice for the ligand"] {
            #expect(throws: GrammarError.self, "\(said)") { try Canon.parse(said) }
        }
        // And hiding THINGS with a clause is untouched.
        #expect((try? Canon.parse("hide water within 5 of the ligand")) != nil)
    }

    // MARK: Entities

    /// **EVERY ENTRY IN THE ENTITY TABLE CAN BE REACHED BY A SENTENCE.**
    ///
    /// `het atoms` and `the active-site` were in the table and resolved to
    /// nothing on every structure: an earlier rule read `het` as an atom
    /// name, and the article was consumed before the two-token phrase could
    /// match. A vocabulary entry no sentence can reach is a check that
    /// cannot fail, in the shape of a word.
    @Test("every entity phrase in the vocabulary parses to its entity")
    func everyEntityPhraseIsReachable() throws {
        var unreachable: [String] = []
        for (phrase, entity) in Vocab.entityPhrases where phrase != "ball and stick" {
            guard let st = try? Canon.parse("select \(phrase)"),
                  case .noun(let np)? = st.object, np.entity == entity else {
                // The two derived nouns are read as names and resolved by
                // the engine's own table; `TargetSymmetryTests` holds that.
                if ["the pocket", "the interface"].contains(phrase) { continue }
                // `save the session` is the session's only sentence.
                if phrase == "the session" { continue }
                unreachable.append(phrase)
                continue
            }
        }
        #expect(unreachable.isEmpty, "entity phrases no sentence reaches: \(unreachable)")
    }

    /// `select all residues` worked and `select all the residues` was a
    /// syntax error — for 114 of 162 entity spellings.
    @Test("all the, and all of the, read as the")
    func allBeforeAnArticle() throws {
        #expect(try render("select all the residues") == "select the residues")
        #expect(try render("hide all the waters") == "hide the water")
        #expect(try render("show all of the protein") == "show the protein")
        #expect(try render("select every residue") == render("select residue"))
        // The bare form is unchanged.
        #expect(try render("select all residues") == "select residues")
    }

    /// **THE SAME TEST, INVERTED, AFTER MARC'S RULING OF 2026-12-18.**
    ///
    /// It asserted that every spelling of a derived noun REFUSES a scope,
    /// which was the right assertion for the state it was written in: the
    /// synonyms accepted one, the canonical nouns did not, and a synonym
    /// that wrote a line the parser then rejects is a script that cannot be
    /// reloaded. The fix made them agree by refusing.
    ///
    /// `derived: compute-then-filter` makes them agree the other way. What
    /// the test is FOR has not changed — nine spellings of one noun must
    /// behave identically, and whatever they produce must parse back — so
    /// the loop is kept and the expectation turned over. An entry deleted
    /// here would have left the agreement unguarded in exactly the edit
    /// that changed it.
    @Test("a pocket by another name takes the same scope the pocket does")
    func derivedNounsAgreeAboutScope() throws {
        for noun in ["the pocket", "the active site", "the binding site",
                     "binding pocket", "the interface"] {
            let scoped = try Canon.parse("select \(noun) in chain E")
            #expect(try Canon.parse(scoped.render()).render()
                    == scoped.render(),
                    "`select \(noun) in chain E` wrote \(scoped.render()), which does not parse back as itself")
            let of = try Canon.parse("show \(noun) of 1atp as sticks")
            #expect(try Canon.parse(of.render()).render() == of.render(),
                    "`show \(noun) of 1atp as sticks` wrote \(of.render()), which does not parse back as itself")
        }
        // And every spelling of the pocket still writes the ONE canonical
        // noun, scope or no scope.
        #expect((try? Canon.parse("show the active site as sticks"))?.render()
                == "show the pocket as sticks")
        #expect((try? Canon.parse("select the binding site in chain E"))?
                    .render() == "select the pocket in chain E")
    }

    // MARK: Numbers and names

    /// The only sentence in the matrix that gave a WRONG answer rather than
    /// none: object `residues 72`, modifier `through 80`, one residue of nine.
    @Test("through between two residue numbers is a range")
    func throughIsARange() throws {
        #expect(try render("select residues 72 through 80")
                == "select residues from 72 to 80")
        #expect(try render("show residues 10 thru 20 as sticks")
                == "show residues from 10 to 20 as sticks")
        // And the plane of a slice is still a plane.
        #expect(try render("slice the map through ATP") == "slice the map through ATP")
    }

    @Test("a residue, an ion and a water under their full names")
    func fullNames() throws {
        #expect(try render("select aspartic acid") == render("select aspartate"))
        #expect(try render("select glutamic acids") == render("select glutamate"))
        #expect(try render("select lys 72") == render("select lys72"))
        #expect(try render("select Lys-72") == render("select lys72"))
        #expect(try render("select lysine 72") == render("select lys72"))
        #expect(try render("select magnesium ions") == render("select magnesium"))
        #expect(try render("select the zinc ion") == render("select the zinc"))
        #expect(try render("select water molecules") == "select the water")
        // `ions` with no element before it is still the entity it was.
        #expect(try render("select ions") == "select metal")
        #expect(try render("select residues that are charged") == "select residues charged")
        #expect(try render("select residues which are not buried") == "select residues not buried")
    }

    /// `unalign the mutant with outlines` was `unalign the mutant`: the four
    /// verbs that take a bare name returned without looking at what
    /// followed it, so the rest of the sentence was dropped in silence.
    @Test("a verb that takes a name refuses what it cannot use after it")
    func nameVerbsReadToTheEnd() throws {
        for said in ["use the Elora style as sticks",
                     "re-resolve the binding site as trajectory",
                     "unalign the mutant with outlines",
                     "call that the rim in red",
                     "call those the open frames as cartoon"] {
            #expect(throws: GrammarError.self, "\(said)") { try Canon.parse(said) }
        }
        #expect(try render("use the Elora style") == "use the Elora style")
        #expect(try render("re-resolve the binding site") == "re-resolve the binding site")
        #expect(try render("unalign the mutant") == "unalign the mutant")
        #expect(try render("call that the rim") == "call that the rim")
        #expect(try render("call those the open frames") == "call those the open frames")
    }

    /// A line with two `and`s that reads back differently is refused, not
    /// written.
    ///
    /// **AN ANGLE LEFT THIS RULE ON 2026-12-29**, when `between` learned
    /// that an angle is among three things and a dihedral among four. The
    /// line it writes now reads back as itself, which is the property this
    /// test is about, so that is what is asserted for it — and a DISTANCE,
    /// which is between two, is still refused for the same list.
    @Test("between refuses a first operand it could not read back")
    func betweenRefusesAnAmbiguousList() throws {
        let angle = "measure the angle between residues 72, 80 and 91"
        let written = try Canon.parse(angle).render()
        #expect(try Canon.parse(written).render() == written,
                "`\(angle)` wrote `\(written)`, which does not read back as itself")
        #expect(throws: GrammarError.self) {
            try Canon.parse("measure the distance between residues 72, 80 and 91")
        }
        #expect((try? Canon.parse("measure the distance between residue 72 and residue 184")) != nil)
        #expect((try? Canon.parse("measure hydrogen bonds between chains E and I")) != nil)
    }

    // MARK: The binary, not only the parser

    /// **`gawp-cli run` SAID "ok" FOR A LINE THE SAME BINARY REFUSES.** A
    /// `with …` GAWP neither draws nor computes is refused when a script is
    /// executed, because applied as written it styles everything. A plain
    /// `run` — the check that needs no figure, and the one people use to
    /// find out whether a script is sound — never asked, and answered "ok —
    /// 2 statements". Run through the real binary, because the notice is
    /// printed by `main.swift` and a test of the rule alone would pass with
    /// the call deleted.
    @Test("a plain run reports the clause an executed script would refuse")
    func aPlainRunReportsARefusedClause() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gawp-matrix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("banana.gawp")
        try "load 1atp\nshow the protein as sticks with banana\nshow the ligand as sticks with outlines\n"
            .write(to: script, atomically: true, encoding: .utf8)
        let r = HelpAndErrorTests.run(["run", script.path])
        #expect(r.out.contains("not applied") && r.out.contains("with banana"),
                "a plain run said nothing about `with banana`: \(r.out)")
        // And a decoration GAWP does draw is not reported: one notice, for
        // the one line. (The refusal's own text names `with outlines` as an
        // example, so the sentence is counted rather than searched for.)
        let notices = r.out.components(separatedBy: "not applied").count - 1
        #expect(notices == 1, "expected one notice and found \(notices): \(r.out)")
    }
}

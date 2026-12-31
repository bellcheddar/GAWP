import Testing
import Foundation
@testable import GAWPGrammar

/// **THE SMALL SYNTAX EVERY OTHER TOOL HAS.** Fable's E.3 #10, sixteen
/// corpus sentences, each a spelling of something GAWP already understands
/// in a different arrangement of the same words. What was missing was the
/// English, not the capability.
@Suite("familiar spellings")
struct FamiliarSpellingsTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a hyphenated range is a range")
    func ranges() throws {
        #expect(try render("select residues 40-50")
                == "select residues from 40 to 50")
        #expect(try render("select residues 40-50 of chain A")
                == "select residues from 40 to 50 of chain A")
        // The spelled-out form still works, and means the same thing.
        #expect(try render("select residues 40 to 50")
                == "select residues from 40 to 50")
    }

    /// **THIS TEST ASSERTED THE DEFECT, 2026-11-27 TO 2026-12-01.** It
    /// read "greater than and less than are over and under" and expected
    /// `with B factor over 50`. That line parses as a `with` clause GAWP
    /// does not know and a span of frames: `gawp-cli select` returned every
    /// atom of the structure for it, and a script refused it. The rewrite
    /// did what the test said and the test never asked the engine. The
    /// comparators are `above` and `below` (GRAMMAR.md §5.1), and
    /// `TargetSymmetryTests.comparisonsResolve` now resolves these sentences.
    @Test("greater than and less than are above and below")
    func comparators() throws {
        #expect(try render("select residues with B factor greater than 50")
                == "select residues with B-factor above 50")
        #expect(try render("select residues with B factor less than 20")
                == "select residues with B-factor below 20")
        #expect(try render("select residues with B factor higher than 50")
                == "select residues with B-factor above 50")
        #expect(try render("select residues with B-factor over 50")
                == "select residues with B-factor above 50")
        #expect(try render("select residues with pLDDT under 70")
                == "select residues with pLDDT below 70")
        // `over` is still the frame scope it always was.
        #expect(try render("colour residues by RMSF over the trajectory")
                == "colour residues by RMSF over the trajectory")
        #expect(try render("compute the average structure over frames 1 to 500")
                == "compute the average structure over frames 1 to 500")
    }

    /// **PyMOL AND CHIMERAX WRITE THE BROAD SCOPE FIRST; GAWP WRITES THE
    /// NARROW ONE.** `chain E residue 45` against `residue 45 of chain E`.
    @Test("chain then residue is residue of chain")
    func scopeOrder() throws {
        #expect(try render("select chain A residue 76")
                == "select residue 76 of chain A")
        // **AND ONLY THE SELECTION MOVES.** The first version appended `of
        // chain E` at the end of the statement, which took the colour with
        // it: `colour residue 45 red of chain E`.
        #expect(try render("colour chain E residue 45 red")
                == "colour residue 45 of chain E in red")
    }

    /// **`colour rainbow` MEANT NOTHING, WHILE `colour white` MEANT
    /// SOMETHING.**
    ///
    /// Marc, 2026-12-01: loaded 1atp, typed `color white`, then `color
    /// rainbow`, and the figure stayed white. `white` is a colour, so the
    /// bare-colour shorthand gave `colour atoms in white`; `rainbow` is a
    /// PROPERTY, so it was read as the name of a selection and the statement
    /// resolved to nothing. The CLI said "nothing in this structure is
    /// called 'rainbow'"; the app showed an unchanged figure. Two shorthands
    /// that look alike, one of which works, is worse than neither working.
    ///
    /// **AND ONLY WHEN THE PROPERTY IS THE WHOLE TAIL.** `chain` and
    /// `element` name properties AND entities, so the first version rewrote
    /// `colour chain E` to `colour atoms by chain E` and left the `E`
    /// stranded: four tests in this suite and a backticked spec example
    /// caught it. A shorthand is what someone types instead of a sentence.
    @Test("a bare property colours by it, and only when nothing follows")
    func bareProperty() throws {
        #expect(try render("colour rainbow") == "colour atoms by rainbow")
        #expect(try render("color rainbow") == "colour atoms by rainbow")
        #expect(try render("colour chain") == "colour atoms by chain")
        #expect(try render("colour secondary structure")
                == "colour atoms by secondary structure")
        // Already a sentence: untouched.
        #expect(try render("colour chain E") == "colour chain E")
        #expect(try render("colour chain E residue 45 red")
                == "colour residue 45 of chain E in red")
        // Still a colour, not a property.
        #expect(try render("colour white") == "colour atoms in white")
    }

    @Test("except is a negated scope")
    func except() throws {
        #expect(try render("select everything except water")
                == "select atoms not in water")
        #expect(try render("show everything except the ligand as cartoon")
                == "show atoms not in the ligand as cartoon")
    }

    /// `and` joins selections everywhere in GAWP, so this is the one verb
    /// where it means `to` — which is why the rewrite is conditioned on the
    /// verb rather than applied to the word.
    @Test("compare A and B, without breaking and elsewhere")
    func compareAnd() throws {
        #expect(try render("compare 1ubq and 1ubi") == "compare 1ubq to 1ubi")
        #expect(try render("select the protein and the ligand")
                == "select the protein and the ligand")
    }

    /// A verbless measurement is PyMOL's own `distance` command, and the way
    /// a person says it out loud.
    @Test("a measurement needs no verb")
    func verblessMeasurements() throws {
        #expect(try render("distance between CA 10 and CA 20")
                == "measure the distance between CA 10 and CA 20")
        // RMSD renders without the article and in capitals, which is §3's
        // own spelling of that kind — so the expectation is what the
        // grammar says, not what the rewrite inserted.
        #expect(try render("rmsd between 1ubq and 1ubi")
                == "measure RMSD between 1ubq and 1ubi")
        // **`between A and B` KEEPS ITS `and`.** A rewrite turning it into
        // `to` broke the very sentence it was added for: §3 spells a
        // measurement `between A and B`, and only `from A to B` takes `to`.
        #expect(try render("measure the distance between CA 10 and CA 20")
                == "measure the distance between CA 10 and CA 20")
    }

    /// The automaton has to be able to FORM what the parser accepts, or the
    /// fine-tuned model can never emit a sentence a user can type. The
    /// verbless openings were added to its start state for that reason, and
    /// `AutomatonSyncTests` is what caught the asymmetry.
    @Test("the verbless openings are reachable through the automaton")
    func automatonCanOpenWithThem() {
        let a = Automaton.build()
        let start = a.states.first { $0.name == a.start } ?? a.states[0]
        let openings = Set(start.transitions.map(\.symbol))
        for word in ["distance", "angle", "dihedral", "rmsd"] {
            #expect(openings.contains(word),
                    "the automaton cannot open with `\(word)`, which the parser accepts")
        }
    }
}

/// **A BARE COLOUR MEANS EVERYTHING**, because `colour by chain` already
/// does and the two are the same sentence with a different complement.
///
/// `colour red` used to parse as `colour` a thing called "red" — resolving
/// to nothing, and saying so only since this session's dead-end reporter.
/// `colour everything red` has always worked, and that is the form this
/// supplies. Found in fable's corpus as `color red`.
@Suite("a bare colour")
struct BareColourTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a colour with no object colours everything")
    func bareColour() throws {
        #expect(try render("colour red") == "colour atoms in red")
        #expect(try render("color red") == "colour atoms in red")
        #expect(try render("colour light blue") == "colour atoms in light blue")
        // Which is exactly what the spelled-out form gives.
        #expect(try render("colour everything red") == "colour atoms in red")
    }

    /// **AND A BARE `colour BY` IS THE SAME SENTENCE**, 2026-11-27.
    ///
    /// `colour by chain` was asserted below as "untouched" — in the test
    /// for colours that HAVE an object, which this one does not. Nothing
    /// was untouched about it: it parsed, carried a modifier and no object,
    /// resolved to nothing, and changed the figure not at all while saying
    /// nothing. `gawp-cli render` calls that *selects nothing*.
    ///
    /// Measured against fable's 323 sentences, eight of the 51 dead ends
    /// were this one shape — the largest single group in the band, and the
    /// band whose whole character is silence.
    ///
    /// The sibling above had already decided what a bare colour means.
    /// This makes the two agree.
    @Test("a bare colour BY a property colours everything too")
    func bareColourByProperty() throws {
        #expect(try render("colour by chain") == "colour atoms by chain")
        #expect(try render("color by element") == "colour atoms by element")
        #expect(try render("color by b-factor") == "colour atoms by B-factor")
        // The spelled-out form, which gives the same line.
        #expect(try render("colour everything by chain")
                == "colour atoms by chain")
    }

    @Test("a colour with an object is untouched")
    func withAnObject() throws {
        #expect(try render("colour the protein red")
                == "colour the protein in red")
        #expect(try render("colour the protein by chain")
                == "colour the protein by chain")
        // **REVERSED 2026-11-28, ON A FACT THE EARLIER REASONING HAD
        // WRONG.** This read:
        //
        //   A TYPO IS NOT A BARE COLOUR. `colour bychain` is a sentence
        //   about a thing called "bychain", and nothing in any structure is
        //   called that. It belongs with the refusals, where the model can
        //   ask what was meant, rather than being guessed into a rewrite.
        //
        // `bychain` is not a typo. It is ChimeraX's own keyword — `color
        // bychain` — which is why it is in fable's corpus at all: that
        // corpus was written by reading PyMOL's `keywords.py`, ChimeraX's
        // command index and Mol*'s query language. Refusing a real keyword
        // from a real viewer is not the same thing as refusing a slip of
        // the fingers.
        //
        // The risk the earlier decision named — guessing silently — is
        // answered by the canonical form rather than by refusing: the user
        // sees `colour atoms by chain` written back, which is GAWP saying
        // what it understood. See `rewriteJoinedModifiers`.
        #expect(try render("colour bychain") == "colour atoms by chain")
        #expect(try render("colour chain E blue") == "colour chain E in blue")
    }
}

/// **`but` IS CLAIMED BY THE GRAMMAR ALREADY.**
///
/// §5's filter conjunction is `present in X but missing from Y`, and mapping
/// `but` to a negation everywhere turned a spec sentence into `… present in
/// wild type not in missing from the mutant`. The whole parity sweep went
/// with it: `gawp-cli run` refuses a script on one bad line, so it reported
/// "the cli reported nothing" and measured neither binary — which that
/// corpus's own header comment had predicted.
///
/// The fifth word this session to need a context rather than a table line,
/// after `around`, `present`, `bonds` and `the solvent`.
@Suite("but, in both its meanings")
struct ButTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("after a determiner it negates")
    func afterADeterminer() throws {
        #expect(try render("select everything but water")
                == "select atoms not in water")
        #expect(try render("select all but the ligand")
                == "select atoms not in the ligand")
    }

    @Test("inside a comparison it is the grammar's own conjunction")
    func insideAComparison() throws {
        let line = "show waters present in wild type but missing from the mutant"
        #expect((try? Canon.parse(line)) != nil,
                "`\(line)` was broken by the negation rule again")
    }

    /// Every parity corpus must parse line for line, because one refusal
    /// costs the whole sweep. This is the check that would have caught it
    /// before a twenty-minute gate did.
    @Test("every parity corpus parses, line for line")
    func parityCorporaParse() throws {
        let fm = FileManager.default
        let dir = fm.currentDirectoryPath + "/fixtures/scripts"
        let names = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
        var broken: [String] = []
        var checked = 0
        for name in names.sorted() where name.hasPrefix("parity-") {
            let text = (try? String(contentsOfFile: dir + "/" + name,
                                    encoding: .utf8)) ?? ""
            for line in text.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") { continue }
                checked += 1
                if (try? Canon.parse(t)) == nil {
                    broken.append("\(name): \(t)")
                }
            }
        }
        #expect(checked > 100,
                "only \(checked) parity lines found; the corpora moved")
        #expect(broken.isEmpty,
                "parity corpus lines that no longer parse, each of which costs the whole sweep: \(broken)")
    }
}

/// **`Asp184` — THE WAY THE FIELD WRITES A RESIDUE.**
///
/// Three-letter code against the number, no space. It is in every paper,
/// every figure legend and every email about a structure, and GAWP answered
/// *nothing in this structure is called 'Asp184'*. Measured against fable's
/// 323 sentences on 2026-11-27, where it sat in the refused band with its
/// one-letter sibling.
@Suite("a residue written the way a paper writes it")
struct ResidueCodeAndNumberTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a three-letter code and a number name a residue")
    func threeLetterCode() throws {
        #expect(try render("select Asp184") == "select residue 184 named ASP")
        #expect(try render("select ASP184") == "select residue 184 named ASP")
        #expect(try render("select asp184") == "select residue 184 named ASP")
        #expect(try render("show Lys72 as sticks")
                == "show residue 72 named LYS as sticks")
    }

    /// **THE CODE IS KEPT, NOT DROPPED**, and this is the test that says
    /// why.
    ///
    /// Rewriting to a bare `residue 184` would be shorter and would be the
    /// plausible wrong answer R2 exists to prevent: someone who types
    /// `Asp184` believes residue 184 is an aspartate, and if the file is
    /// numbered differently they would be handed a glutamate without being
    /// told. Measured on 1ATP, where 184 IS an aspartate: `select Asp184`
    /// selects 8 atoms and `select Glu184` matches nothing and says so.
    @Test("the code survives the rewrite, so a wrong one cannot pass")
    func theCodeIsCarried() throws {
        let line = try render("select Glu184")
        #expect(line.contains("named GLU"),
                "the rewrite produced `\(line)`, which no longer says which residue type was asked for")
        #expect(line != "select residue 184")
    }

    /// **ONE-LETTER CODES ARE LEFT ALONE, DELIBERATELY.**
    ///
    /// `D184` means Asp184 to one reader and chain D residue 184 to
    /// another, and both conventions are in daily use. A rewrite would have
    /// to choose, silently, in a sentence about an atom someone is going to
    /// publish. It stays refused, where the model can ask which was meant.
    @Test("a one-letter code is not guessed at")
    func oneLetterIsNotGuessed() throws {
        #expect(try render("select D184") == "select D184")
        #expect(try render("select A100") == "select A100")
    }

    /// Words that merely end in digits are not residues.
    @Test("an ordinary word with a number is untouched")
    func notEveryWordWithDigits() throws {
        #expect(try render("select chain A") == "select chain A")
        #expect(try render("select residue 184") == "select residue 184")
        // `cys` is a code; `cysx` is not, and neither is a four-letter stem.
        #expect(try render("select Cys199") == "select residue 199 named CYS")
    }

    /// **FOUR WAYS TO NAME A FORMAT**, three of which were refused while
    /// the capability behind them had shipped in 1.3. See
    /// `rewriteFormatTail`.
    @Test("an article, the word file, and a filename all name a format")
    func formatTails() throws {
        #expect(try render("save the image as figure.png")
                == "export the figure as png")
        #expect(try render("export the structure as a PDB file")
                == "export the structure as pdb")
        #expect(try render("export the structure as pdb file")
                == "export the structure as pdb")
        #expect(try render("save the structure as pdb")
                == "export the structure as pdb")
        #expect(try render("export the figure as a png")
                == "export the figure as png")
        // The two forms that already worked still mean what they meant.
        #expect(try render("export the figure as png")
                == "export the figure as png")
        #expect(try render("save figure.png") == "export the figure as png")
    }

    /// **AN EXPORT PRESET IS NOT A FORMAT**, and the first version of the
    /// rewrite above stripped the article before checking, which broke two
    /// lines of the committed parity corpus. Here as well as there, because
    /// a corpus test says WHICH line broke and a unit test says why.
    @Test("as a poster still names a preset")
    func presetsKeepTheirArticle() throws {
        #expect(try render("export as a poster") == "export as a poster")
        #expect(try render("export as a Cell double column")
                == "export as a Cell double column")
    }

    /// **AND `save the view` / `save the session` KEEP THEIR OWN VERB.**
    ///
    /// §1's argument for sessions is that saving one is not exporting
    /// anything: the tail is a NAME, not a format. If the rewrite above
    /// ever reaches them, `save the session as yesterday` becomes an export
    /// of a figure called yesterday.
    @Test("the view and the session are saved, not exported")
    func savingIsNotExporting() throws {
        #expect(try render("save the view as closed")
                == "save the view as closed")
        #expect(try render("save the session as yesterday")
                == "save the session as yesterday")
    }

    /// **`stop spinning` IS `spin nothing`**, which the app's own note
    /// tells the user and the grammar did not accept.
    @Test("a spin can be stopped in the words people use")
    func stopSpinning() throws {
        for line in ["stop spinning", "stop the spin", "stop rotating",
                     "freeze spinning", "halt the spin"] {
            #expect(try render(line) == "spin nothing",
                    "`\(line)` did not stop the spin")
        }
        #expect(try render("spin nothing") == "spin nothing")
        #expect(try render("spin the protein") == "spin the protein")
    }

    /// **AND `stop` ON ITS OWN STAYS REFUSED.** §4 is a closed verb list,
    /// and a rewrite that turns any `stop …` into a spin statement would
    /// answer `stop the ligand` by stopping a spin nobody started.
    ///
    /// **THE BARE COMMAND LEFT THIS LIST ON 2026-12-31.** `stop` alone is
    /// ChimeraX's command for halting whatever is moving, the ChimeraX
    /// reader takes it, and GAWP's only motion is a spin — so it is `spin
    /// nothing`, as `stop the motion` already was. With an object it is
    /// still nobody's verb.
    @Test("stop is not a verb for anything else")
    func stopIsNotAVerb() throws {
        for line in ["stop the ligand", "stop the export"] {
            #expect((try? render(line)) == nil,
                    "`\(line)` was given a meaning")
        }
        #expect(try render("stop") == "spin nothing")
        #expect(try ForeignCommand.read("stop")?.dialect == "ChimeraX")
        #expect(try ForeignCommand.read("stop the ligand") == nil)
    }

    /// **A JOINED MODIFIER AND A NEGATED NOUN**, both read as names before.
    @Test("bychain and non-protein are the words they join up")
    func joinedModifiers() throws {
        #expect(try render("color bychain") == "colour atoms by chain")
        #expect(try render("colour byelement") == "colour atoms by element")
        #expect(try render("select non-protein atoms")
                == "select atoms not in the protein")
        #expect(try render("select nonprotein atoms")
                == "select atoms not in the protein")
        // The article follows the table, and the table changed on
        // 2026-12-18: `the water` is what GAWP writes for the entity, so the
        // filter's target is written with it too. The spelling TYPED is
        // untouched — `non-water` still works, as does `nonwater`.
        #expect(try render("hide non-water atoms")
                == "hide atoms not in the water")
        // **AND `byres` IS NOT IN THE LIST.** In PyMOL it expands a
        // selection to whole residues and colours nothing, so reading it as
        // `by residue` would answer a different question with a figure that
        // looks plausible.
        #expect((try? render("colour byres")) != "colour atoms by residue")
    }

    /// **THE ORDER, which was the defect and not the rule.** `color
    /// bychain` is one token until `rewriteJoinedModifiers` runs, so with
    /// that rewrite placed after `rewriteBareColourBy` the result was
    /// `colour by chain` — a modifier with no object, which resolves to
    /// nothing. The fourth time this file's rewrite order has been the bug.
    @Test("a joined modifier still gets its object")
    func joinedModifiersKeepTheirObject() throws {
        for line in ["color bychain", "colour byelement", "colour by chain"] {
            let out = try render(line)
            #expect(out.hasPrefix("colour atoms by"),
                    "`\(line)` lost its object: \(out)")
        }
    }

    /// `sidechain atoms` and the rest: a noun with "atoms" after it.
    @Test("a noun with atoms after it is still that noun")
    func nounsWithAtoms() throws {
        #expect(try render("select sidechain atoms") == "select sidechains")
        #expect(try render("select backbone atoms") == "select the backbone")
        #expect(try render("select main chain atoms") == "select the backbone")
    }

    /// PyMOL's own spellings of the ground, which three of fable's 323 use.
    @Test("bgColor is the background")
    func pymolsBackground() throws {
        for line in ["set bgColor white", "set bg white",
                     "set the background to white"] {
            #expect(try render(line) == "colour the background in white",
                    "`\(line)` did not reach the ground")
        }
    }

    /// **`superpose this ON that` DID NOTHING, AND SAID NOTHING — 2026-12-20.**
    ///
    /// `onto`, `against`, `with` and `versus` all reached `align`; the bare
    /// `on` did not. The statement PARSED, the verb resolved to `align`, and
    /// the modifier was simply absent — so the run printed no alignment line
    /// and no refusal. Measured before the fix: a figure carrying
    /// `superpose 1crn on 1ubq` and one without it differ by **0 pixels of
    /// 1,104,250**, where two renders of one binary differ by 1. After it,
    /// the run reports `RMSD 12.58 Å over 46 atoms, chains A→A`, which is the
    /// same number the `to` spelling has always given.
    ///
    /// Silence is the worst of the three outcomes. A refusal tells the user
    /// to rephrase; nothing tells them it worked.
    ///
    /// **It took edits to TWO tables.** `prepositionSynonyms` says what a
    /// preposition is rewritten to, and `targetSynonyms` says which words are
    /// recognised as a target head at all. A word in the first but not the
    /// second is never offered for translation. Adding `on` to
    /// `prepositionSynonyms` alone changed nothing — the canonical form still
    /// read `on` — which is how the second table was found. This test holds
    /// both halves: the rewrite, and that it reaches the verb.
    @Test("superpose A on B is align A to B")
    func superposeOn() throws {
        for line in ["superpose 1crn on 1ubq", "align 1crn on 1ubq",
                     "superpose 1crn onto 1ubq", "align 1crn against 1ubq"] {
            let got = try render(line)
            #expect(got == "align 1crn to 1ubq",
                    "`\(line)` rendered as `\(got)`")
        }
        #expect(try render("compare 1crn on 1ubq") == "compare 1crn to 1ubq")
        // **`on` MUST NOT HAVE LEAKED TO ANY OTHER VERB**, and the control
        // for that is a REFUSAL, not a different rendering. Only `.align` and
        // `.compare` are in `takesTarget`, so `show` never offers `on` for
        // translation and `show the waters on the ligand` is refused with
        // *Expected end of statement, found "on"* — exactly as it was before
        // this change.
        //
        // The first version of this check asserted that the sentence RENDERED
        // as something other than `show the waters to the ligand`. It threw
        // instead of rendering, so the test failed on its own control while
        // the product was right. `around` is the proximity spelling that
        // works here; `on` is not one, and that is unchanged.
        #expect(throws: (any Error).self,
                "`on` reached a verb that does not take a target") {
            _ = try render("show the waters on the ligand")
        }
        #expect(try render("show the waters around the ligand")
                == "show the water within 5 Å of the ligand",
                "the proximity spelling that does work here stopped working")
    }
}

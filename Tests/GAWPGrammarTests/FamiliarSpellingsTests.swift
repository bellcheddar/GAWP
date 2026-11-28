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

    @Test("greater than and less than are over and under")
    func comparators() throws {
        #expect(try render("select residues with B factor greater than 50")
                == "select residues with B factor over 50")
        #expect(try render("select residues with B factor less than 20")
                == "select residues with B factor under 20")
        #expect(try render("select residues with B factor higher than 50")
                == "select residues with B factor over 50")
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
        // **A TYPO IS NOT A BARE COLOUR.** `colour bychain` is a sentence
        // about a thing called "bychain", and nothing in any structure is
        // called that. It belongs with the refusals, where the model can
        // ask what was meant, rather than being guessed into a rewrite.
        #expect(try render("colour bychain") == "colour bychain")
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
}

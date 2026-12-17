import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("`of` and `in` name the same things")
struct OfEntityTests {

    /// **`residues of the protein` threw** — with *"nothing in this structure
    /// is called 'the protein'"*, about a protein that is plainly there.
    ///
    /// `.ofStructure` required its operand to be a structure NAME and threw
    /// otherwise; `.inScope` fell back to the general resolver. So
    /// `residues IN the protein` worked and `residues OF the protein` did
    /// not, for no reason a user could guess, and the error said the opposite
    /// of the truth.
    ///
    /// Found by running `gawp-cli compare` with a phrase I would naturally
    /// type, not by a test.
    @Test("of and in agree on an entity")
    func ofAndInAgree() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        for entity in ["the protein", "the ligand"] {
            let a = try engine.resolve(
                Canon.parse("select residues of \(entity)").object!)
            let b = try engine.resolve(
                Canon.parse("select residues in \(entity)").object!)
            #expect(a.count == b.count,
                    "\(entity): of \(a.count) vs in \(b.count)")
            #expect(a.count > 0, "\(entity) selected nothing")
        }
    }

    /// **The article, added or omitted.** `atoms of water` canonicalises its
    /// operand to "the water", which the target table does not list — while
    /// `water` and `waters` are both there. A user cannot be expected to know
    /// which spelling a clause will produce.
    @Test("an entity resolves with or without its article")
    func articleIsOptional() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        var counts: Set<Int> = []
        for phrase in ["atoms of water", "atoms of the water",
                       "residues of waters"] {
            let sel = try engine.resolve(Canon.parse("select \(phrase)").object!)
            counts.insert(sel.count)
        }
        #expect(counts.count == 1, "three spellings gave \(counts)")
        // 1ATP's waters — the same 103 the bond inference reports as oxygens
        // with no bonded neighbour.
        #expect(counts.first == 103, "\(counts)")
    }

    /// **The literal lookup wins.** Stripping articles unconditionally is
    /// what broke `call that the pocket` once before, so the article
    /// fallback is tried only after the exact phrase fails — and phrases that
    /// live in the table WITH their article still match themselves.
    @Test("a phrase that includes its article still matches itself")
    func literalPhrasesStillMatch() throws {
        let s = try OfEntityTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        // **THE SUBJECT CHANGED ON 2026-11-28, NOT THE RULE.** This read
        // `residues of the pocket`, chosen because the pocket was the
        // article-carrying phrase that could not resolve — so a wrong
        // article lookup would show up as a wrong ANSWER rather than as a
        // refusal. The pocket resolves now (`BindingSiteTests`), so the
        // probe is a term that still has no resolver. The rule under test
        // is unchanged: the exact phrase is tried before the article is
        // stripped.
        #expect(throws: SelectionError.self) {
            _ = try engine.resolve(
                Canon.parse("select residues of the catalytic triad").object!)
        }
        // And the canonicaliser is untouched.
        #expect(try Canon.parse("call that the pocket").render()
                == "call that the pocket")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

@Suite("GRAMMAR.md §6 vague terms say what is true")
struct VagueTermTests {

    /// **"Nothing in this structure is called 'the catalytic triad'" is false
    /// about every kinase ever deposited.**
    ///
    /// §6 lists the vague terms verbatim — `the binding site`, `the pocket`,
    /// `the interface`, `the catalytic triad`, `the hinge`, `the HRD motif`,
    /// `the oxyanion hole` — as terms *requiring resolvers*. Five of them
    /// reached the generic unresolved-reference error, which tells a user
    /// their structure lacks a feature it plainly has.
    ///
    /// The truth is that GAWP has no detector. Saying so is the difference
    /// between a missing feature and a wrong answer about the data.
    @Test("a vague term with no resolver says so")
    func vagueTermsAreHonest() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        // **`the binding site` LEFT THIS LIST ON 2026-11-28**, because §6
        // asks for a resolver and it has one: it is the same noun as `the
        // pocket` and resolves to the protein residues lining what is
        // bound, frozen into the script in §6's own format. The other five
        // have no detector and still say so. See `BindingSiteTests`.
        for term in ["the catalytic triad", "the hinge",
                     "the HRD motif", "the oxyanion hole"] {
            let object = try #require(
                Canon.parse("select \(term)").object)
            var thrown: Error?
            do { _ = try engine.resolve(object) } catch { thrown = error }
            let message = "\(thrown.map { "\($0)" } ?? "no error")"
            #expect(message.contains("vague term"),
                    "\(term) → \(message)")
            // And it must NOT claim the structure lacks the thing.
            #expect(!message.contains("nothing in this structure"),
                    "\(term) still denies the feature exists")
        }
    }

    /// **Two of §6's seven have real answers and must keep them.**
    ///
    /// `the interface` is computed from inter-chain contacts — a real answer
    /// rather than a guess — and `the pocket` refuses through its own path
    /// with its own message. Neither should be swallowed by the vague-term
    /// list, which would turn working behaviour into a refusal.
    @Test("the interface still resolves")
    func interfaceStillResolves() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select the interface").object!)
        // The kinase–inhibitor interface: real contacts, not the whole file.
        #expect(sel.count > 100, "\(sel.count)")
        #expect(sel.count < s.atomCount / 2,
                "\(sel.count) of \(s.atomCount) is not an interface")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

/// **`D184` NAMES TWO THINGS, AND THE REFUSAL SAYS BOTH.**
///
/// 1.42 restricted the `Asp184` → `residue 184 named ASP` rewrite to
/// three-letter codes, and the comment recording that decision said `D184`
/// *"stays refused, where the model can ask which was meant"*. It did not:
/// it parsed as a name and came back *"nothing in this structure is called
/// 'D184'"*, which is false of 1ATP — chain E residue 184 is an aspartate,
/// and D184 is what the paper calls it.
///
/// The decision stands. GAWP still refuses to choose between a residue code
/// and a chain id. What is new is that it names both readings and the
/// sentence for each.
@Suite("a one-letter code names two things and says so")
struct OneLetterCodeTests {

    private func refusal(_ phrase: String) throws -> String {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        do {
            let n = try engine.resolve(Canon.parse("select \(phrase)").object!)
                .count
            return "resolved to \(n) atoms"
        } catch let e as SelectionError {
            return e.description
        }
    }

    /// **`D184` IS ASP184.** Marc's ruling of 2026-11-29: *"D184 means
    /// Asp184 and NOT chain D residue 184, D184 is the correct nomenclature
    /// for the residue and not the chain."*
    ///
    /// This test used to assert the opposite — that GAWP names both readings
    /// and chooses neither — which was a defensible rule and the wrong one:
    /// it is how a paper writes a residue, and a chain is written `chain D`
    /// when it is meant. The assertion is inverted rather than deleted,
    /// because the behaviour still needs holding in place.
    @Test("a one-letter code and a number is the residue")
    func oneLetterCodeIsTheResidue() throws {
        let said = try refusal("D184")
        #expect(said == "resolved to 8 atoms",
                "D184 did not resolve to ASP184 of 1ATP: \(said)")
    }

    /// And when the structure has no such residue it says what it read the
    /// word as, rather than offering a choice it is no longer making.
    @Test("a one-letter code that names nothing says what it read")
    func oneLetterCodeThatNamesNothing() throws {
        let said = try refusal("D9999")
        #expect(said.contains("means ASP9999"),
                "the reading is not stated: \(said)")
        #expect(said.contains("residue 9999 of chain D"),
                "the chain form is not offered to someone who meant it: \(said)")
    }

    /// **AND WHICH THREE-LETTER CODE IT PICKS IS NOT UP TO THE HASH SEED.**
    ///
    /// `K` maps from LYS and from KCX, MLY, M3L and ALY, the modified
    /// lysines the alignment table carries. The lookup was
    /// `oneLetterTable.first(where:)` — a search over a DICTIONARY — and on
    /// 1ATP it picked MLY, so `select K72` refused about a structure whose
    /// catalytic LYS72 is one of the most written-about residues in the
    /// kinase literature. The same binary could have answered differently
    /// on the next launch.
    @Test("the standard residue wins a shared one-letter code")
    func standardCodeWinsFirst() throws {
        let said = try refusal("K72")
        #expect(said == "resolved to 9 atoms",
                "K72 did not resolve to LYS72 of 1ATP: \(said)")
        let codes = SelectionEngine.oneLetterCodesAndNumber("K72")?.0 ?? []
        #expect(codes.first == "LYS",
                "the standard residue is not tried first: \(codes)")
        #expect(codes.contains("MLY"),
                "the modified forms are no longer reachable: \(codes)")
    }

    /// Every letter that is an amino acid, and none that is not.
    @Test("a letter that is not a residue code stays an ordinary refusal")
    func onlyRealCodes() throws {
        // Each is read AS A RESIDUE now, whether or not 1ATP has one
        // there. What matters is that the letter was understood as a code.
        for p in ["K72", "W12", "Y5"] {
            let said = try refusal(p)
            #expect(said.contains("resolved to") || said.contains("means"),
                    "`\(p)` was not read as a residue code: \(said)")
        }
        // B, J, O, U, X and Z are not amino-acid letters in this table's
        // three-letter range, so they are names like any other.
        for p in ["X7", "J40", "B2"] {
            let said = try refusal(p)
            #expect(said.contains("nothing in this structure is called"),
                    "`\(p)` was read as a residue: \(said)")
        }
    }

    /// **AND THE THREE-LETTER FORM STILL RESOLVES**, which is the capability
    /// the message above points at. Eight atoms: ASP184 of 1ATP.
    @Test("the sentence the refusal recommends actually works")
    func theRecommendedSentenceWorks() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let sel = try engine.resolve(
            Canon.parse("select residue 184 named ASP").object!)
        #expect(sel.count == 8, "ASP184 of 1ATP is \(sel.count) atoms")
    }
}

/// **THE MESSAGE FOR A FILTER TARGET §5 WILL NOT NEST.**
///
/// `select residues within 4 Å of residues named ASP` parses as two filters
/// on the outer phrase, because a filter's target may not take a filter of
/// its own — §5's grammar is flat, and the flag that keeps it flat is what
/// stops `within 4 Å of ATP that moved more than 2 Å` giving `that moved` to
/// ATP.
///
/// So the target arrives at the engine as the bare word `residues`, and
/// "nothing in this structure is called 'residues'" is true and useless.
/// §1.4's reference register is the spec's own answer, and the message names
/// it.
@Suite("a described target that cannot nest says what to do")
struct FlatFilterMessageTests {

    @Test("the refusal names the register, not the word")
    func theRefusalNamesTheWayRound() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        do {
            // **A CLAUSE, not `named X`.** `of residues named ASP` resolves
            // now — a target may describe WHICH atoms it is — and a clause
            // is the case §5 still keeps flat, because it is as likely to
            // belong to the thing being selected.
            let n = try engine.resolve(Canon.parse(
                "select residues within 4 Å of residues when the pocket is open")
                .object!).count
            Issue.record("it resolved to \(n) atoms")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("call that"),
                    "the refusal does not name the register: \(said)")
            #expect(said.contains("flat"),
                    "the refusal does not say why: \(said)")
            #expect(said.contains("named X") && said.contains("describe"),
                    "the refusal does not say which targets DO work: \(said)")
            #expect(!said.contains("nothing in this structure is called"),
                    "the old message came back: \(said)")
        }
    }

    /// **AND THE TWO DESCRIBING FILTERS NEED NONE OF IT.** The message
    /// says so, and this is the check that it is true.
    @Test("a described target resolves without being named first")
    func describedTargetsResolve() throws {
        let s = try VagueTermTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        for phrase in ["select residues within 4 Å of residues named ASP",
                       "select residues within 2.8 Å of atoms of element MN"] {
            let n = try engine.resolve(Canon.parse(phrase).object!).count
            #expect(n > 0, "`\(phrase)` resolved to nothing")
        }
    }

    /// **AND THE RECIPE IT GIVES WORKS**, which is the part a message like
    /// this is usually wrong about.
    @Test("naming it first and using the name resolves")
    func theRecipeWorks() throws {
        let s = try VagueTermTests.structure("1atp")
        var engine = SelectionEngine(structure: s)
        let asps = try engine.resolve(
            Canon.parse("select residues named ASP").object!)
        #expect(asps.count > 0)
        engine.named["the aspartates"] = asps
        let near = try engine.resolve(Canon.parse(
            "select residues within 4 Å of the aspartates").object!)
        #expect(near.count > asps.count,
                "\(near.count) atoms near \(asps.count) aspartate atoms")
    }
}

/// **THE LAST OF THE FALSE REFUSALS.**
///
/// *"Nothing in this structure is called 'the unit cell'"* is false of any
/// crystal structure, in exactly the way the metal, the cofactor, the heme
/// and `D184` were false — and 1ATP carries its assembly and its symmetry
/// operations, which `Structure` has read since Phase 1. What is missing is
/// the ability to BUILD the copies, which is the `SYMMETRY_MAPS.md` work.
///
/// R2's own distinction: a missing feature said out loud is not a wrong
/// answer about the data.
@Suite("symmetry is in the file and GAWP says what it cannot do")
struct SymmetryMessageTests {

    private func refusal(_ phrase: String) throws -> String {
        let s = try VagueTermTests.structure("1atp")
        do {
            let n = try SelectionEngine(structure: s)
                .resolve(Canon.parse("select \(phrase)").object!).count
            return "resolved to \(n) atoms"
        } catch let e as SelectionError {
            return e.description
        }
    }

    /// **THE ASSEMBLY LEFT THIS LIST ON 2026-11-28**, and this test failed
    /// when it did, which was right. One message answered all three
    /// spellings and claimed GAWP "does not BUILD the copies yet" — false
    /// for 1ATP, whose assembly generator is the identity over two asym ids
    /// already in the file, and false the other way for a structure whose
    /// assembly does generate copies, since those have been drawn since the
    /// gap in `SceneRenderer`'s own comment was closed.
    ///
    /// The lattice is the question that remains genuinely unbuilt, so this
    /// is the lattice's test. `AssemblyAnswerTests` covers the other two
    /// cases against the fixture built to reach them.
    @Test("the lattice says GAWP cannot build it, not that the file lacks it")
    func itNamesWhatIsMissing() throws {
        // **`symmetry mates` LEFT THIS LIST on 2026-11-28**, when it became
        // `Entity.symmetryMates` and stopped taking the lattice path — and
        // this test failed, which is right.
        //
        // **`the unit cell` LEFT IT ON 2026-12-13**, the same way and for
        // the same reason: it became `Entity.unitCell` and is drawn, so it
        // answers as a decoration rather than as the lattice's refusal.
        // The refusal it used to give had outlived its own limitation
        // twice over — `show the symmetry mates` places 8 copies of 1ATP,
        // and a cell BOX never needed the operators, only the six numbers
        // that refusal printed back to the reader while declining to use
        // them.
        //
        // `symmetry` itself still takes this path and still means the
        // lattice, which is what keeps this test about something.
        for phrase in ["symmetry"] {
            let said = try refusal(phrase)
            // **AND IT STATES THE OPERATORS IT KNOWS.** The table is
            // carried now, so "needs a table GAWP does not carry" became
            // false the moment it was generated — the fifth message tonight
            // to need correcting because the code underneath it moved.
            #expect(said.contains("4 operators"),
                    "`\(phrase)` does not say how many operators: \(said)")
            #expect(said.contains("The operators are known"),
                    "`\(phrase)`: \(said)")
            #expect(!said.contains("GAWP does not carry"),
                    "`\(phrase)` still claims the table is missing: \(said)")
            #expect(!said.contains("nothing in this structure is called"),
                    "`\(phrase)` still denies the data exists: \(said)")
            // And it names what this file actually carries.
            #expect(said.contains("assembl"), "`\(phrase)`: \(said)")
            // **AND IT DOES NOT CONFLATE THE TWO.** Conflating them is the
            // defect this split exists to fix.
            #expect(said.contains("separate thing"),
                    "`\(phrase)` does not distinguish the assembly: \(said)")
        }
    }

    /// **AND IT IS NOT WRAPPED IN A SECOND REASON.** The first version
    /// threw `unsupportedEntity`, which quotes its argument as a noun's
    /// name and appends "needs data GAWP has not computed yet" — the same
    /// mistake the apo pocket's first message made, eight hours earlier.
    @Test("the refusal is one sentence, not a quoted one inside another")
    func oneReasonNotTwo() throws {
        let said = try refusal("the unit cell")
        #expect(!said.contains("needs data GAWP has not computed"),
                "two reasons: \(said)")
    }

    /// **AND THE SEQUENCE PANEL SAYS WHICH OF THE TWO IT IS.** Typing it
    /// opens the panel; a script cannot, because chrome is not part of the
    /// figure — and a file that names it now learns the rule rather than
    /// the symptom.
    @Test("a script that names the sequence panel is told why")
    func theSequencePanelInAScript() throws {
        let said = try refusal("the sequence")
        #expect(said.contains("part of the window"), said.isEmpty ? "" : "\(said)")
        #expect(!said.contains("nothing in this structure is called"), "\(said)")
    }
}

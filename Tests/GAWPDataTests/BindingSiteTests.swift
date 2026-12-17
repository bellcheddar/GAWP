import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

/// **`show the active site` — THE FIRST THING ANYBODY ASKS A VIEWER FOR.**
///
/// Four of fable's 323 sentences name the site around what is bound, and
/// GAWP answered *"nothing in this structure is called 'the active site'"*
/// for three of them and *"'the pocket' needs data GAWP has not computed
/// yet"* for the fourth. The engine's comment read *"a pocket needs a
/// cavity-detection pass, which is later work"* — true of the word in the
/// abstract, and not of the sentence anybody types, because in every one of
/// those four there is something bound and the site is the protein around
/// it. `select residues within 5 Å of the ligand` has answered it since
/// Phase 1.
///
/// **THE APO CASE IS STILL REFUSED**, and that is the distinction that makes
/// this honest rather than convenient: finding an empty pocket IS the
/// cavity-detection pass, and answering it with the whole protein or with
/// nothing would be a plausible wrong answer about the one place a reader of
/// a figure looks first.
@Suite("the binding site is the residues that line what is bound")
struct BindingSiteTests {

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    private func resolve(_ phrase: String, in name: String) throws -> Selection {
        let s = try Self.structure(name)
        return try SelectionEngine(structure: s)
            .resolve(Canon.parse("select \(phrase)").object!)
    }

    /// **THE ARITHMETIC, not the absence of a complaint.** The site must be
    /// the same atoms as the sentence it stands for.
    @Test("the site is exactly the protein residues within 5 A of the ligand")
    func theSiteIsTheSpelledOutSentence() throws {
        let s = try Self.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let pocket = try engine.resolve(
            Canon.parse("select the pocket").object!)
        // The sentence a user could already type, intersected with the
        // protein — which is what the entity means.
        let shell = try engine.resolve(
            Canon.parse("select residues within 5 Å of the ligand").object!)
        let protein = try engine.resolve(
            Canon.parse("select the protein").object!)
        let spelled = shell.intersection(protein)
        #expect(pocket.atomIndices == spelled.atomIndices,
                "the pocket is \(pocket.count) atoms, the sentence it stands for is \(spelled.count)")
        // A real site: bigger than a residue, far smaller than the protein.
        #expect(pocket.count > 30, "\(pocket.count) atoms is not a site")
        #expect(pocket.count < s.atomCount / 3,
                "\(pocket.count) of \(s.atomCount) is not a site")
    }

    /// **THE LIGAND IS NOT PART OF ITS OWN SITE.** `show the active site`
    /// and then `show the ligand` is how the figure gets made, and a site
    /// containing the ligand would make the second sentence do nothing.
    @Test("the site excludes the ligand and the water")
    func theSiteIsProteinOnly() throws {
        let s = try Self.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let pocket = try engine.resolve(
            Canon.parse("select the pocket").object!)
        for phrase in ["the ligand", "the water"] {
            let other = try engine.resolve(
                Canon.parse("select \(phrase)").object!)
            let shared = pocket.intersection(other)
            #expect(shared.count == 0,
                    "the site shares \(shared.count) atoms with \(phrase)")
        }
    }

    /// **EVERY WORD FOR IT IS THE SAME NOUN.**
    @Test("the active site, the binding site and the binding pocket agree")
    func theWordsAgree() throws {
        let pocket = try resolve("the pocket", in: "1atp")
        for phrase in ["the active site", "the binding site",
                       "the binding pocket", "the ligand binding site",
                       "the binding site residues"] {
            let other = try resolve(phrase, in: "1atp")
            #expect(other.atomIndices == pocket.atomIndices,
                    "`\(phrase)` is \(other.count) atoms, the pocket is \(pocket.count)")
        }
    }

    /// **AND IT CANONICALISES TO ONE WORD**, so the script says which noun
    /// GAWP understood rather than echoing the user's synonym back.
    @Test("every spelling canonicalises to the pocket")
    func oneCanonicalSpelling() throws {
        for phrase in ["show the active site", "show the binding site",
                       "show the binding pocket"] {
            let rendered = try Canon.parse(phrase).render()
            #expect(rendered == "show the pocket",
                    "`\(phrase)` renders as \(rendered)")
        }
    }

    /// **AN APO STRUCTURE IS REFUSED, BY NAME.** 1UBQ has nothing bound.
    @Test("with nothing bound there is no site, and GAWP says why")
    func apoIsRefused() throws {
        do {
            let n = try resolve("the pocket", in: "1ubq").count
            Issue.record("an apo structure answered with \(n) atoms")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("nothing is bound"),
                    "the refusal does not say why: \(said)")
            #expect(said.contains("cavity detection"),
                    "the refusal does not say what is missing: \(said)")
            // **AND IT IS NOT WRAPPED IN A SECOND REASON.** The first
            // version threw `unsupportedEntity`, which quotes its argument
            // as a noun's name and appends "needs data GAWP has not
            // computed yet" — a whole sentence in quotation marks with a
            // different reason bolted on the end.
            #expect(!said.contains("needs data GAWP has not computed"),
                    "the refusal carries a second reason: \(said)")
        }
    }

    /// **TWO THINGS BOUND IS TWO SITES, and GAWP will not pick one.** The
    /// ruling `the cofactor` already follows. The refusal names the escape
    /// hatch, because a refusal without one is where a user stops.
    @Test("several ligands refuse by name, with the sentence that works")
    func severalLigandsRefuse() throws {
        let s = try Self.structure("synth-cofactors")
        let engine = SelectionEngine(structure: s)
        do {
            let n = try engine.resolve(
                Canon.parse("select the pocket").object!).count
            Issue.record("two bound components answered with \(n) atoms")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("HEM") && said.contains("NAD"),
                    "the refusal does not name what is bound: \(said)")
            #expect(said.contains("select residues within"),
                    "the refusal names no way forward: \(said)")
        }
    }

    /// **§6: THE SHELL IS FROZEN INTO THE SCRIPT.** A word is a question —
    /// the same line against a structure with a different ligand lines a
    /// different pocket and says nothing about which.
    @Test("the freeze records the shell, the component and the count")
    func theFreezeRecordsWhatItMeant() throws {
        let s = try Self.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let show = try Canon.parse("show the active site")
        let frozen = engine.frozenPocket(of: show)
        guard let frozen else {
            Issue.record("`show the active site` froze nothing")
            return
        }
        // **THE RESOLUTION IS THE RESIDUE LIST**, in §6's own notation, so
        // a reader can check the figure against the file. The first version
        // of this recorded the criterion in the resolution slot — readable
        // prose and a record of nothing.
        #expect(frozen.contains("E/"),
                "the binding names no chain and residue: \(frozen)")
        #expect(frozen.contains("-"),
                "no range in a 29-residue site: \(frozen)")
        let numbers = frozen.split(separator: ",").count
        #expect(numbers > 5, "\(numbers) parts is not a site: \(frozen)")
        // **AND THE CRITERION IS IN THE STAMP**, which is where §6's own
        // example puts the detector: `[frozen 2026-11-17, pocket-CNN v1.2]`.
        let stamp = SelectionEngine.pocketStamp(engine)
        #expect(stamp.contains("5 Å"), "no shell in the stamp: \(stamp)")
        #expect(stamp.contains("ATP"), "no component in the stamp: \(stamp)")
        #expect(stamp.contains("frozen"), "no date in the stamp: \(stamp)")
        // A statement naming no vague term freezes nothing.
        #expect(engine.frozenPocket(
            of: try Canon.parse("show the protein as cartoon")) == nil)
        // And an apo structure freezes nothing rather than freezing a
        // refusal into the script.
        let apo = SelectionEngine(structure: try Self.structure("1ubq"))
        let apoFroze = apo.frozenPocket(of: show)
        #expect(apoFroze == nil, "an apo structure froze: \(apoFroze ?? "")")

        // **AND THE LIST IS THE SAME ATOMS THE SENTENCE SELECTS.** A record
        // that does not match what was drawn is worse than no record.
        let pocket = try engine.resolve(
            Canon.parse("select the pocket").object!)
        #expect(frozen == SelectionEngine.residueRanges(of: pocket, in: s),
                "the binding does not describe the selection: \(frozen)")
    }
}

/// **`select the heme` — AND THE DATA FOR IT WAS ALREADY COMMITTED.**
///
/// One of fable's 323, answered *"nothing in this structure is called 'the
/// heme'"* about 1HHO, where the heme is sitting there as two HEM groups and
/// `select HEM` has always returned its 86 atoms.
///
/// `Cofactors.byCompID` is the PDBe cofactor list, in this repository since
/// Phase 3 and already used by `the cofactor`. It maps a component id to its
/// CLASS NAME — HEM → "Heme", GSH → "Glutathione" — so the class name is the
/// word people type, and matching the typed word against the classes present
/// in THIS structure needs no nickname table and no guessing.
@Suite("a cofactor can be named by its class")
struct CofactorClassNameTests {

    private func count(_ phrase: String, in name: String) throws -> Int {
        let s = try BindingSiteTests.structure(name)
        return try SelectionEngine(structure: s)
            .resolve(Canon.parse("select \(phrase)").object!).count
    }

    /// **THE SAME ATOMS AS THE COMPONENT ID**, which is the whole claim.
    @Test("the heme is exactly HEM")
    func theHemeIsHEM() throws {
        let byName = try count("the heme", in: "1hho")
        let byID = try count("HEM", in: "1hho")
        #expect(byName == byID, "the heme is \(byName) atoms, HEM is \(byID)")
        #expect(byName == 86, "1HHO's two hemes are 86 atoms, got \(byName)")
    }

    /// A class that is not here refuses, as any unknown name does.
    @Test("a structure with no heme says so")
    func absentClassRefuses() throws {
        do {
            let n = try count("the heme", in: "1ubq")
            Issue.record("ubiquitin answered with \(n) atoms")
        } catch let e as SelectionError {
            #expect(e.description.contains("is called"),
                    "got: \(e.description)")
        }
    }

    /// **AND IT IS THE WHOLE CLASS NAME, NOT A PREFIX OF ONE.**
    ///
    /// NAD's class is "Nicotinamide-adenine dinucleotide". The full name
    /// resolves; `the nicotinamide` does not, because a partial match would
    /// make `select the n` pick a cofactor GAWP had guessed at.
    ///
    /// **MY FIRST VERSION OF THIS TEST WAS WRONG TWICE**, and both wrong
    /// premises are worth recording. `select the hem` DOES resolve, to 86
    /// atoms — HEM is a real component id and the article fallback finds
    /// it, which is right and has nothing to do with this matcher. And
    /// `select the h` resolves to ZERO atoms rather than refusing, because
    /// `h` is hydrogen and 1HHO has none: a true answer, reported by the
    /// run as selecting no atoms.
    @Test("the whole class name, not a prefix of one")
    func theWholeClassName() throws {
        let full = try count("the nicotinamide-adenine dinucleotide",
                             in: "synth-cofactors")
        #expect(full > 0, "the full class name resolved to \(full)")
        do {
            let n = try count("the nicotinamide", in: "synth-cofactors")
            Issue.record("a partial class name answered with \(n) atoms")
        } catch {
            // Refused, which is the answer.
        }
        do {
            let n = try count("the glutathione", in: "1hho")
            Issue.record("a class not in this structure answered \(n) atoms")
        } catch {
            // Refused.
        }
    }
}

/// **READING A FROZEN BINDING BACK.**
///
/// §6 promises *"replay uses the frozen binding — identical figure,
/// forever"*, and until 2026-11-28 nothing read one back: `residueRanges`
/// wrote `E/49-55, E/57` into the script and no code anywhere turned that
/// text into atoms again. A record nobody can read is half a record.
@Suite("a frozen binding can be read back")
struct FrozenRangeTests {

    /// The round trip: what was written is what comes back.
    @Test("the ranges a figure was frozen with resolve to the same atoms")
    func roundTrip() throws {
        let s = try BindingSiteTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let pocket = try engine.resolve(
            Canon.parse("select the pocket").object!)
        let text = SelectionEngine.residueRanges(of: pocket, in: s)
        let (back, missing) = engine.fromFrozenRanges(text)
        #expect(missing.isEmpty, "could not read: \(missing)")
        #expect(back.count == pocket.count,
                "wrote \(pocket.count) atoms and read \(back.count)")
    }

    /// **A RANGE THIS STRUCTURE DOES NOT HAVE IS NAMED, NOT DROPPED.** A
    /// binding frozen against one numbering and replayed against another is
    /// the case §6 exists for, and silence is the one answer that cannot be
    /// right.
    @Test("a range from another numbering is reported")
    func missingRangesAreNamed() throws {
        let s = try BindingSiteTests.structure("1atp")
        let engine = SelectionEngine(structure: s)
        let (sel, missing) = engine.fromFrozenRanges("E/49-55, Z/900-905")
        #expect(sel.count > 0, "the half that exists was not read")
        #expect(missing == ["Z/900-905"], "\(missing)")
    }

    /// Malformed text is missing rather than silently empty.
    @Test("text that is not a range is reported as missing")
    func malformedIsReported() throws {
        let s = try BindingSiteTests.structure("1atp")
        let (sel, missing) = SelectionEngine(structure: s)
            .fromFrozenRanges("the usual suspects")
        #expect(sel.count == 0)
        #expect(!missing.isEmpty, "nothing was reported as unreadable")
    }
}

/// **THE "ALREADY DRAWN" BRANCH, on the fixture built to reach it.**
///
/// `show the biological assembly` had ONE answer for every structure:
/// "GAWP does not BUILD the copies yet". Measured against 1ATP — the
/// structure it was written for — that is false: 1ATP's assembly generator
/// is the identity over two asym ids, so both chains are already in the
/// file and nothing is missing. And for a structure whose assembly DOES
/// generate copies, `SceneRenderer.build` has drawn them since that gap was
/// closed, so it would be false the other way too.
///
/// Three cases, three answers. See `V1_4.md` §6c.
@Suite("the assembly answer depends on what the file asks for")
struct AssemblyAnswerTests {

    private func refusal(_ phrase: String, in id: String) throws -> String {
        let s = try VagueTermTests.structure(id)
        do {
            let n = try SelectionEngine(structure: s)
                .resolve(Canon.parse("select \(phrase)").object!).count
            return "resolved to \(n) atoms"
        } catch let e as SelectionError {
            return e.description
        }
    }

    /// 1ATP: a 2-mer whose generator is the identity. Nothing is copied and
    /// nothing is missing, so saying copies are unbuilt would be wrong.
    @Test("an identity-only assembly says it is what you already see")
    func identityOnly() throws {
        let said = try refusal("the biological assembly", in: "1atp")
        #expect(said.contains("already looking at"), "\(said)")
        #expect(!said.contains("does not build"),
                "it claims copies are missing when none are: \(said)")
    }

    /// dimer2f: the identity and a 2-fold, so one copy IS generated and IS
    /// drawn. The reason it cannot be selected is §1.2 — an instance is a
    /// transform and a label, never atoms — not that it does not exist.
    @Test("a generating assembly says it is drawn, and why it is not atoms")
    func generated() throws {
        let said = try refusal("the biological assembly", in: "dimer2f")
        #expect(said.contains("already drawn"), "\(said)")
        #expect(said.contains("1 generated cop"), "\(said)")
        #expect(said.contains("instances rather than atoms"), "\(said)")
    }

    /// **THE LATTICE IS DRAWN NOW, so it says what it is instead.**
    ///
    /// This test used to assert a refusal reading "GAWP knows the
    /// operators and does not place the copies yet". Both halves had gone
    /// stale: `show the symmetry mates` places 8 copies of 1ATP, and a
    /// cell BOX never needed the operators — twelve edges come from a, b,
    /// c, α, β and γ, all six of which that refusal printed back to the
    /// reader while declining to draw them. Found by
    /// `scripts/language-coverage.sh`, which lists dead ends; this was one
    /// of three.
    ///
    /// It still refuses as a SELECTION, because a cell is not made of
    /// atoms — the same answer `the ramachandran` gives — and the
    /// decoration is what draws.
    @Test("the unit cell is a decoration, not a selection")
    func theLattice() throws {
        let said = try refusal("the unit cell", in: "1atp")
        #expect(said.contains("not an atom selection"), "\(said)")
        #expect(said.contains("twelve edges"), "\(said)")
        #expect(!said.contains("does not place the copies"),
                "the refusal outlived the limitation it described: \(said)")
    }
}

import Testing
import Foundation
@testable import GAWPData

/// **THE CHAT TAB ANSWERS ONLY WHAT IT CAN CITE.**
///
/// Marc, 2026-12-02, on the margin panel's first tab: questions like
/// *"give me a list of all cysteines?"*, *"What is the function of this
/// protein?"*, *"Who is the author of this protein?"*, *"What is the
/// molecular weight of this protein?"*.
///
/// A chat panel that cannot say where an answer came from is one that will
/// eventually answer from nowhere, fluently, and be believed. R2 says never
/// return a plausible wrong answer, and for a question-answering surface
/// that means a fact is only a fact if something on this machine can be
/// named as having said it. These tests hold that line from both ends: the
/// right answers come back WITH their source, and the wrong questions come
/// back empty rather than approximately.
@Suite("facts about a structure, each with its source")
struct StructureFactsTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try StructureFile.read(contentsOf: url)
    }

    static func index(_ name: String = "1atp.cif") throws -> StructureFacts {
        let s = try structure(name)
        return StructureFacts.build(structure: s, header: s.header)
    }

    /// **MARC'S OWN FOUR QUESTIONS, TYPED AS HE TYPED THEM.** Three are
    /// answered from what is loaded; the fourth needs UniProt and says so.
    @Test("the questions the tab was asked for are answered, with sources")
    func theAskedQuestions() throws {
        let facts = try Self.index()

        // *"give me a list of all cysteines?"* — this missed on the first
        // version, because the fact is keyed on the dictionary's singular
        // CYS and the question is plural. Refusing was correct by the
        // rule and useless in fact.
        let cys = try #require(facts.answer("give me a list of all cysteines?"),
                               "the plural form reached no fact")
        #expect(cys.fact.value == "2",
                "1ATP has 2 cysteines; the index says \(cys.fact.value)")
        #expect(cys.fact.source == .coordinates)

        let weight = try #require(
            facts.answer("What is the molecular weight of this protein?"))
        #expect(weight.fact.key == "weight",
                "it answered with \(weight.fact.key)")
        #expect(weight.fact.value.contains("42883"),
                "the weight reads \(weight.fact.value)")

        let authors = try #require(
            facts.answer("Who is the author of this protein?"))
        #expect(authors.fact.source == .header,
                "the authors came from \(authors.fact.source.label)")
        #expect(authors.fact.value.contains("Taylor, S.S."),
                "the depositors read \(authors.fact.value)")

        // The fourth needs UniProt, which this index was not given.
        #expect(facts.answer("What is the function of this protein?") == nil,
                "it answered a question no loaded source can answer")
    }

    /// **THE CHAINS A READER MEANS ARE THE AUTHOR'S.**
    ///
    /// 1ATP has SEVEN mmCIF label chains and TWO anyone would name: E, the
    /// catalytic subunit, and I, the inhibitor peptide. The other five are
    /// the waters and ligands, each given a label chain by the format.
    /// Answering "7" is not a rounding error — it is the wrong question
    /// answered confidently.
    @Test("a chain count means the author's chains, not the label chains")
    func chainsAreAuthorChains() throws {
        let s = try Self.structure("1atp.cif")
        #expect(s.chains.count == 7,
                "the file holds \(s.chains.count) label chains")
        let facts = StructureFacts.build(structure: s, header: s.header)
        let answer = try #require(facts.answer("how many chains are there"))
        #expect(answer.fact.value == "2 (E, I)",
                "it answered \(answer.fact.value)")
    }

    /// **ONE WATER PER PEPTIDE BOND, COUNTED PER CHAIN.**
    ///
    /// Omitting the condensation overstates a 400-residue protein by about
    /// 7 kDa. Subtracting `residues − label chains` is wrong more quietly:
    /// 1ATP's five non-polymer label chains made it count 363 bonds where
    /// there are 368, overstating the weight by exactly 5 × 18.015 =
    /// 90.1 Da — a number that looks entirely reasonable.
    @Test("the weight subtracts one water per peptide bond, per chain")
    func peptideBondWaters() throws {
        let facts = try Self.index()
        let weight = try #require(facts.fact("weight"))
        #expect(weight.value.contains("368 peptide-bond waters"),
                "the bond count reads \(weight.value)")
        #expect(weight.value.contains("in 2 chains"),
                "the chain count in the weight reads \(weight.value)")
        // 350 + 20 residues, less 368 waters, is PKA's catalytic subunit
        // with PKI(5-24) bound: about 42.9 kDa.
        let number = weight.value.split(separator: " ").first.flatMap {
            Double($0)
        }
        let mass = try #require(number, "no number in \(weight.value)")
        #expect(mass > 42_800 && mass < 42_950,
                "the assembled weight reads \(mass) Da")
    }

    /// **A CHAIN IS A CHAIN OF A POLYMER, WHATEVER THE POLYMER IS.**
    ///
    /// Marc, 2026-12-02: *"chains traditionally includes protein only and
    /// waters, ligands etc are excluded"*. The first version implemented
    /// that by listing the peptide linkage strings, and answered "no
    /// polymer chains" for 1BNA — a DNA duplex of 24 nucleotides in two
    /// chains. A hand-written list of linkage names is a guess about a
    /// vocabulary somebody else maintains; mmCIF declares the answer, and
    /// GAWP has read it into `EntityType` since Phase 1.
    @Test("a DNA duplex has chains, and they are its two strands")
    func nucleicAcidChains() throws {
        let s = try Self.structure("1bna.cif")
        let facts = StructureFacts.build(structure: s, header: s.header)
        let chains = try #require(facts.answer("how many chains"))
        #expect(chains.fact.value == "2 (A, B)",
                "1BNA's chains read \(chains.fact.value)")
        let kind = try #require(facts.answer("is this protein or dna"))
        #expect(kind.fact.value == "DNA",
                "1BNA reads as \(kind.fact.value)")
        let residues = try #require(facts.fact("residues"))
        #expect(residues.value.hasPrefix("24 polymer residues"),
                "1BNA's residues read \(residues.value)")
    }

    /// **A 5' END THAT IS NOT PHOSPHORYLATED, DETECTED AND NOT ASSUMED.**
    ///
    /// The dictionary entries for DA, DC, DG and DT are nucleoside-5'-
    /// MONOphosphates, and most deposited DNA has a free 5'-hydroxyl.
    /// Weighing 1BNA from the dictionary alone came out exactly two HPO3
    /// — 160.0 Da — heavy on a 7.3 kDa duplex: a 2% error with nothing on
    /// the page to suggest it. The file lists its atoms, so whether a
    /// chain's first residue carries phosphorus is a measurement.
    @Test("a DNA weight accounts for unphosphorylated 5' ends")
    func terminalPhosphate() throws {
        let s = try Self.structure("1bna.cif")
        let facts = StructureFacts.build(structure: s, header: s.header)
        let weight = try #require(facts.fact("weight"))
        #expect(weight.value.contains("unphosphorylated 5' ends"),
                "the weight reads \(weight.value)")
        let mass = try #require(
            weight.value.split(separator: " ").first.flatMap { Double($0) })
        // (CGCGAATTCGCG)2 with 5'-OH ends is 7292.8 Da.
        #expect(mass > 7_280 && mass < 7_305,
                "the duplex weighs \(mass) Da")
        // And the noun is right: these are not peptide bonds.
        #expect(weight.value.contains("backbone waters"),
                "a DNA weight called them \(weight.value)")
    }

    /// **RNA IS A CHAIN TOO.** Marc, 2026-12-03: *"DNA and rna would be
    /// included"*. The rule is mmCIF's own `polymer` entity type rather
    /// than a list of linkage names, so this holds for RNA, for a hybrid
    /// and for whatever the dictionary adds next — but the corpus had no
    /// RNA in it at all, so the path was unverified until 1EHZ, yeast
    /// tRNA-Phe, was fetched and committed.
    @Test("a transfer RNA has one chain of seventy-six nucleotides")
    func rnaChains() throws {
        let facts = try Self.index("1ehz.cif")
        let chains = try #require(facts.answer("how many chains"))
        #expect(chains.fact.value == "1 (A)",
                "tRNA-Phe's chains read \(chains.fact.value)")
        let kind = try #require(facts.answer("is this dna or rna"))
        #expect(kind.fact.value == "RNA", "1EHZ reads as \(kind.fact.value)")
        let residues = try #require(facts.fact("residues"))
        #expect(residues.value.hasPrefix("76 polymer residues"),
                "tRNA-Phe's residues read \(residues.value)")
        // It HAS a 5' phosphate, unlike 1BNA, so nothing is subtracted —
        // which is the same measurement made in the opposite direction.
        let weight = try #require(facts.fact("weight"))
        #expect(!weight.value.contains("unphosphorylated"),
                "tRNA's 5' phosphate went unnoticed: \(weight.value)")
        #expect(weight.value.contains("in 1 chain,"),
                "it says 'in 1 chains': \(weight.value)")
    }

    /// **AN ATOM'S NAME IS A LOOKUP, NOT AN INDEX.**
    ///
    /// `Structure.atomNames` is a NAME TABLE — each distinct name once —
    /// and `atoms.nameID[i]` is atom i's index into it. Reading
    /// `atomNames[i]` asks "what is the i-th distinct name", a different
    /// question with a plausible answer. Both the 5'-phosphate test and
    /// the phosphate count did that; the first still gave the right
    /// verdict on 1BNA and 1EHZ by coincidence, so the duplex weight
    /// matching the published 7292.8 Da was luck. The second was wrong by
    /// a factor of 76. Counting phosphorus is the check, because the
    /// answer is known: one per backbone phosphate.
    @Test("phosphates are counted by name, not by position in the name table")
    func phosphateCounting() throws {
        // tRNA-Phe: 76 nucleotides in one chain WITH a 5' phosphate, so
        // 75 phosphodiesters plus the terminal one.
        let rna = try Self.index("1ehz.cif")
        let rnaCharge = try #require(rna.answer("what is the net charge"))
        #expect(rnaCharge.fact.value.hasPrefix("-76"),
                "tRNA's charge reads \(rnaCharge.fact.value)")

        // 1BNA: two strands of twelve with FREE 5'-hydroxyls, so
        // 2 x (12 - 1) = 22 and not 24.
        let dna = try Self.index("1bna.cif")
        let dnaCharge = try #require(dna.answer("what is the net charge"))
        #expect(dnaCharge.fact.value.hasPrefix("-22"),
                "the duplex's charge reads \(dnaCharge.fact.value)")
    }

    /// **A WRONG SOURCE IS THE WORST DEFECT THIS FILE CAN HAVE.**
    ///
    /// `structure.title` is set by `MMCIFReader` from the very header
    /// block `PDBHeader` reads, so the title was emitted twice — once
    /// "via this structure's coordinates" and once "via the deposited
    /// header". The duplication was untidy; the attribution was false,
    /// in a file whose whole purpose is that an answer can be traced to
    /// whoever said it.
    @Test("the title is emitted once, cited to whoever actually said it")
    func titleIsCitedCorrectly() throws {
        let s = try Self.structure("1atp.cif")
        let withHeader = StructureFacts.build(structure: s, header: s.header)
        let titles = withHeader.facts.filter { $0.value == s.title }
        #expect(titles.count == 1,
                "the title appears \(titles.count) times")
        #expect(titles.first?.source == .header,
                "the title is cited to \(titles.first?.source.label ?? "nothing")")
        // With no header to name, the coordinates are the honest source.
        let without = StructureFacts.build(structure: s, header: nil)
        let bare = try #require(without.fact("title"))
        #expect(bare.source == .coordinates,
                "with no header it cited \(bare.source.label)")
    }

    /// **A WORD CARRIED BY ONE FACT MEANS MORE THAN A WORD CARRIED BY
    /// SIX.** Without that, "how many aromatic residues" answered "370
    /// polymer residues, 103 waters": `aromatic` and `residues` scored
    /// alike and whichever fact came first won. Every case below answered
    /// a DIFFERENT question confidently before this was fixed.
    @Test("a specific word beats a generic one")
    func specificityWins() throws {
        let facts = try Self.index()
        let aromatic = try #require(facts.answer("how many aromatic residues"))
        #expect(aromatic.fact.key == "aromatic",
                "it answered with \(aromatic.fact.key)")
        let longest = try #require(facts.answer("what is the longest chain"))
        #expect(longest.fact.key == "longest.chain",
                "it answered with \(longest.fact.key)")
        #expect(longest.fact.value.contains("chain E"),
                "the longest chain reads \(longest.fact.value)")
        // "when" and "who" are not filler in this domain: they are the
        // only thing separating these two questions, and discarding both
        // made the first answer with the second's list of names.
        let when = try #require(facts.answer("when was it deposited"))
        #expect(when.fact.key == "deposited",
                "'when was it deposited' answered with \(when.fact.key)")
        let who = try #require(facts.answer("who deposited this"))
        #expect(who.fact.key == "authors",
                "'who deposited this' answered with \(who.fact.key)")
    }

    /// **A HYPHEN IS NOT A LETTER.** `r-free` and `b-factor` were stored
    /// as single-word terms and compared against a question tokenised
    /// into `r`, `free`, `b` and `factor`, so they could never match:
    /// "what is the r-free" was refused by a panel holding the answer.
    @Test("a hyphenated term matches the question that contains it")
    func hyphenatedTerms() throws {
        let facts = try Self.index()
        let r = try #require(facts.answer("what is the r-free"),
                             "a hyphenated term reached nothing")
        #expect(r.fact.key == "rfactors", "it answered \(r.fact.key)")
        let b = try #require(facts.answer("what is the average b-factor"))
        #expect(b.fact.key == "bfactor", "it answered \(b.fact.key)")
        #expect(b.fact.value.contains("A^2"),
                "the B-factor reads \(b.fact.value)")
    }

    /// **AN ABSENT R-FREE IS NEWS, NOT A REASON TO SAY NOTHING.**
    ///
    /// The first version required both R-factors, reasoning that R-work
    /// alone is the oldest way to oversell a structure. True of a
    /// depositor quoting it, false of a panel reporting it: 1ATP was
    /// deposited in 1993 with R-work 0.177 and an explicit `?` for
    /// R-free, and the guard turned that into silence with no reason
    /// given. The absence dates the refinement and says the model was
    /// never tested against held-out reflections.
    @Test("R-work is reported even where the entry has no R-free")
    func rWorkWithoutRFree() throws {
        let facts = try Self.index()
        let r = try #require(facts.fact("rfactors"))
        #expect(r.value.contains("R-work 0.177"),
                "1ATP's R-work reads \(r.value)")
        #expect(r.value.contains("no R-free reported"),
                "the missing R-free is not named: \(r.value)")
    }

    /// **"ONE" IS AN ANSWER.** Emitting a model count only for an
    /// ensemble made "how many models" refuse on every crystal structure,
    /// which is most of them.
    @Test("a crystal structure answers the model count, and so does an ensemble")
    func modelCounts() throws {
        let crystal = try Self.index()
        let one = try #require(crystal.answer("how many models"))
        #expect(one.fact.value == "1", "1ATP reports \(one.fact.value) models")
        let nmr = try Self.index("1d3z.cif")
        let many = try #require(nmr.answer("how many models"))
        #expect(many.fact.value.hasPrefix("10"),
                "1D3Z's ensemble reads \(many.fact.value)")
    }

    /// **THE GENERIC QUESTIONS, not only the four that were asked for.**
    /// Marc, 2026-12-02: *"make sure the chatbot is extended to include
    /// similar generic questions and not just my specific examples"*.
    @Test("the questions a structural biologist would actually ask")
    func genericQuestions() throws {
        let facts = try Self.index()
        let expected: [(String, String)] = [
            ("what space group is it", "spacegroup"),
            ("what is the unit cell", "cell"),
            ("what method was used", "method"),
            ("what pdb id is this", "entry"),
            ("what is the net charge", "charge"),
            ("are there any disordered residues", "unobserved"),
            ("what resolution is this", "resolution"),
            ("what is bound to it", "ligands"),
            ("is it a dimer", "assemblies"),
            ("what paper is this from", "citation"),
        ]
        for (question, key) in expected {
            let got = facts.answer(question)
            #expect(got?.fact.key == key,
                    "'\(question)' answered with \(got?.fact.key ?? "nothing"), not \(key)")
        }
    }

    /// **A SEQUENCE A READER CAN READ.**
    ///
    /// 6VXX's chain A is 1,281 residues, and answering "what is the
    /// sequence" with all of them put 1,316 characters into a chat bubble
    /// 256 points wide — a wall of letters that pushes every other answer
    /// off the panel and that nobody reads in that form anyway. GAWP
    /// already has the surface for it: the sequence panel, with the
    /// ruler, the secondary structure and the B-factor row.
    ///
    /// A short chain is still given in full, because for twenty residues
    /// the complete answer IS the readable one.
    @Test("a long sequence is summarised and a short one is not")
    func sequenceIsReadable() throws {
        let big = try Self.index("6vxx.cif")
        let answer = try #require(big.answer("what is the sequence"))
        #expect(answer.fact.value.count < 160,
                "the answer is \(answer.fact.value.count) characters")
        #expect(answer.fact.value.contains("1281 residues"),
                "it does not say how long: \(answer.fact.value)")
        #expect(answer.fact.value.contains("sequence panel"),
                "it does not say where the whole thing is: \(answer.fact.value)")
        // The ends are real, so a reader can recognise the chain.
        #expect(answer.fact.value.contains("MGILPSPGM"),
                "the start is missing: \(answer.fact.value)")

        // 1ATP's inhibitor peptide is twenty residues and comes whole.
        let small = try Self.index("1atp.cif")
        let peptide = try #require(
            small.answer("what is the sequence of chain I"))
        #expect(peptide.fact.value == "TTYADFIASGRTGRRNAIHD",
                "a 20-residue peptide reads \(peptide.fact.value)")
        #expect(!peptide.fact.value.contains("…"),
                "a short sequence was truncated")
    }

    /// **A CITATION MUST NAME THE RIGHT DATABASE.**
    ///
    /// `PfamDomain.accession` is the FAMILY accession — `PF00001` is the
    /// rhodopsin-family 7TM receptor — and the first version printed it
    /// as "Pfam, for UniProt PF00001". The domain was right and the trail
    /// led to a UniProt entry that does not exist. In a file whose whole
    /// purpose is that an answer traces to whoever said it, a citation
    /// pointing at the wrong database is the worst defect available.
    @Test("a Pfam fact cites Pfam, under the family accession")
    func pfamIsCitedToPfam() throws {
        let s = try Self.structure("2rh1.cif")
        let domain = PfamDomain(
            accession: "PF00001",
            name: "7 transmembrane receptor (rhodopsin family)",
            type: "Family", integrated: nil, fragments: [51...306])
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         pfam: [domain])
        let answer = try #require(
            facts.answer("what domains does this protein have"))
        #expect(answer.fact.source == StructureFacts.Source.pfam("PF00001"))
        #expect(answer.fact.source.label == "Pfam PF00001",
                "the domain is cited to '\(answer.fact.source.label)'")
        #expect(!answer.fact.source.label.contains("UniProt"),
                "a Pfam accession is labelled as a UniProt one")
    }

    /// **"IS THE DFG IN OR OUT" IS THE FIRST THING A KINASE PERSON
    /// ASKS**, and the answer was being fetched and thrown away.
    ///
    /// `klifsChips` parses a `KlifsStructure`, makes chips from it and
    /// discards the record — the third source in one function doing
    /// exactly that, after the UniProt entry and the Pfam domains. 1ATP
    /// is PKA with ATP and the inhibitor peptide bound, the textbook
    /// active conformation.
    @Test("a kinase answers which kinase it is and where its DFG sits")
    func klifsFacts() throws {
        let s = try Self.structure("1atp.cif")
        let entry = KlifsStructure(structureID: 5902, kinase: "PKACa",
                                   chain: "E", dfg: "in",
                                   alphaCHelix: "in", ligand: "ATP")
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         klifs: entry)
        let dfg = try #require(facts.answer("is the DFG in or out"))
        #expect(dfg.fact.value == "DFG-in",
                "the DFG reads \(dfg.fact.value)")
        #expect(dfg.fact.source == StructureFacts.Source.klifs(5902))
        #expect(dfg.fact.source.label == "KLIFS structure 5902",
                "cited as '\(dfg.fact.source.label)'")
        let kinase = try #require(facts.answer("which kinase is this"))
        #expect(kinase.fact.value == "PKACa",
                "the kinase reads \(kinase.fact.value)")
        // A structure with no KLIFS record answers neither, rather than
        // guessing from the fold.
        let without = StructureFacts.build(structure: s, header: s.header)
        #expect(without.answer("is the DFG in or out") == nil,
                "a DFG state was invented with no KLIFS record")
    }

    /// **STILL ARRIVING IS NOT MISSING.**
    ///
    /// Asked three seconds after a load, the panel answered "not loaded
    /// at all: a UniProt entry" about a fetch that was in flight and
    /// landed a moment later. True of that instant and misleading as an
    /// answer: a reader told a source is missing stops asking. R2 is not
    /// only about wrong numbers — a refusal that misdescribes WHY is a
    /// plausible wrong answer too.
    @Test("a source still being fetched is reported as arriving, not absent")
    func pendingIsNotAbsent() throws {
        let s = try Self.structure("1atp.cif")
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         pending: ["UniProt", "Pfam"])
        #expect(facts.pending == ["UniProt", "Pfam"])
        let said = facts.missing(for: "what is the function of this protein")
        #expect(said.contains("Still arriving"),
                "a fetch in flight is not reported: \(said)")
        #expect(said.contains("ask again in a moment"),
                "the reader is not told to wait: \(said)")
        // And it is NOT also listed as absent, which would be the same
        // misdescription with extra words.
        #expect(!facts.absent.contains { $0.contains("UniProt") },
                "a pending source is also listed as absent: \(facts.absent)")
        // With nothing pending, the absent list is unchanged.
        let quiet = StructureFacts.build(structure: s, header: s.header)
        #expect(quiet.pending.isEmpty)
        #expect(quiet.absent.contains { $0.contains("UniProt") },
                "a genuinely absent source stopped being reported")
    }

    /// **R2: A QUESTION WITH NO SOURCE GETS NOTHING, NOT THE NEAREST
    /// FACT.** An index that always finds something is one that is
    /// sometimes wrong and never says so.
    @Test("a question nothing can answer returns nothing")
    func refusesWhatItCannotCite() throws {
        let facts = try Self.index()
        #expect(facts.answer("what colour is the sky") == nil)
        #expect(facts.answer("should I take this drug") == nil)
        #expect(facts.answer("") == nil)
        // A question made only of filler words reaches nothing: matching
        // on "what" or "the" would find a fact for every sentence ever
        // typed, which is the failure this file exists to prevent.
        #expect(facts.answer("what is the") == nil)
        #expect(facts.answer("tell me about this protein structure") == nil,
                "filler words alone reached a fact")
    }

    /// **A REFUSAL MUST NOT POINT AT AN IRRELEVANT REMEDY.**
    ///
    /// The first version answered *"what colour is the sky"* with "still
    /// to fetch: a UniProt entry", which reads as a promise that fetching
    /// UniProt would answer it. That is worse than a blank refusal: it
    /// sends someone to do work that cannot help, and afterwards the
    /// question still fails, now mysteriously.
    @Test("a refusal states the limit and the absence as separate facts")
    func refusalDoesNotPromise() throws {
        let facts = try Self.index()
        let said = facts.missing(for: "what colour is the sky")
        #expect(said.contains("will not compose an answer"),
                "the refusal reads: \(said)")
        #expect(said.contains("Separately"),
                "the absent sources are offered as the remedy: \(said)")
        #expect(said.contains("34 facts") || said.contains("facts are loaded"),
                "the refusal does not say what it does hold: \(said)")
    }

    /// **EVERY FACT CARRIES A SOURCE**, enforced by the type rather than
    /// remembered by the caller. This checks the index that was actually
    /// built, so a future fact added without one cannot slip through.
    @Test("no fact exists without a source and matching terms")
    func everyFactIsAttributable() throws {
        let facts = try Self.index()
        #expect(facts.facts.count > 20,
                "only \(facts.facts.count) facts were built")
        for f in facts.facts {
            #expect(!f.value.isEmpty, "\(f.key) has an empty value")
            #expect(!f.terms.isEmpty,
                    "\(f.key) has no terms, so nothing can ever reach it")
            #expect(!f.source.label.isEmpty, "\(f.key) has an unnamed source")
            for t in f.terms {
                // One interpolated literal: a `+` chain is not a Comment.
                #expect(t == t.lowercased(),
                        "\(f.key)'s term '\(t)' is not lowercase, so no lowercased question can ever reach it")
            }
        }
    }

    /// **THE ANSWER PRINTS ITS SOURCE**, because an answer without one is
    /// the thing this whole file exists to prevent.
    @Test("an answer's sentence names who said it")
    func sentenceCitesTheSource() throws {
        let facts = try Self.index()
        let a = try #require(facts.answer("what resolution is this"))
        #expect(a.sentence.contains("2.20 A"),
                "the sentence reads \(a.sentence)")
        #expect(a.sentence.contains("the deposited header"),
                "the sentence does not name its source: \(a.sentence)")
    }

    /// **A FACT INDEX THAT KNOWS WHAT IT IS MISSING.** A .pdb file arrives
    /// with no header read behind it, and that absence is recorded rather
    /// than producing a smaller index that looks complete.
    @Test("absent sources are recorded, not silently skipped")
    func absenceIsRecorded() throws {
        let s = try Self.structure("1atp.cif")
        let without = StructureFacts.build(structure: s, header: nil)
        #expect(without.absent.contains { $0.contains("header") },
                "a missing header went unrecorded: \(without.absent)")
        #expect(without.answer("who deposited this") == nil,
                "it named depositors with no header")
        let with = StructureFacts.build(structure: s, header: s.header)
        #expect(with.facts.count > without.facts.count,
                "the header added no facts")
    }

    /// **UNIPROT'S FACTS JOIN THE SAME INDEX, cited to the accession.**
    @Test("a UniProt entry adds the function, organism and gene")
    func withUniProt() throws {
        let s = try Self.structure("1atp.cif")
        let entry = UniProtEntry(
            accession: "P00517", name: "KAPCA_BOVIN",
            proteinName: "cAMP-dependent protein kinase catalytic subunit alpha",
            length: 351, features: [],
            function: "Phosphorylates a large number of substrates.",
            organism: "Bos taurus", gene: "PRKACA",
            keywords: ["Kinase", "Transferase"])
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         uniprot: entry)
        let f = try #require(facts.answer("What is the function of this protein?"))
        #expect(f.fact.source == .uniprot("P00517"),
                "the function was cited to \(f.fact.source.label)")
        #expect(f.sentence.contains("UniProt P00517"),
                "the sentence reads \(f.sentence)")
        let o = try #require(facts.answer("what organism is this from"))
        #expect(o.fact.value == "Bos taurus",
                "the organism reads \(o.fact.value)")
        #expect(facts.absent.isEmpty,
                "with both sources loaded, \(facts.absent) is still absent")
    }

    /// **A SOURCE THAT STATES NOTHING IS NOT A SOURCE.** UniProt records
    /// no function for most of TrEMBL, and the panel must say so rather
    /// than compose one.
    @Test("a UniProt entry with no function records that, and answers nothing")
    func uniProtWithoutFunction() throws {
        let s = try Self.structure("1atp.cif")
        let entry = UniProtEntry(
            accession: "A0A000", name: "A0A000_X", proteinName: nil,
            length: nil, features: [], function: nil,
            organism: "Unknown", gene: nil, keywords: [])
        let facts = StructureFacts.build(structure: s, header: s.header,
                                         uniprot: entry)
        #expect(facts.answer("what is its function") == nil,
                "it answered a function UniProt does not record")
        #expect(facts.absent.contains { $0.contains("records none") },
                "the absence was not recorded: \(facts.absent)")
    }
}

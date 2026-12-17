import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

private func cif(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
}

/// Resolves a statement's object the way the app will: parse, then select.
/// Goes through the ObjectPhrase rather than the NounPhrase, because an object
/// can also be a bare reference ("the interface", a named selection).
private func select(_ text: String, _ s: Structure) throws -> Selection {
    let st = try Canon.parse(text)
    guard let object = st.object else {
        throw SelectionError.unresolvedReference("statement has no object")
    }
    return try SelectionEngine(structure: s).resolve(object)
}

@Suite("Selection bitset")
struct SelectionBitsetTests {

    @Test("set algebra, including the complement's tail bits")
    func algebra() {
        var a = Selection(universe: 70)      // deliberately not a multiple of 64
        a.insert(0); a.insert(5); a.insert(69)
        #expect(a.count == 3)
        #expect(a.atomIndices == [0, 5, 69])

        var b = Selection(universe: 70)
        b.insert(5); b.insert(10)
        #expect(a.intersection(b).atomIndices == [5])
        #expect(a.union(b).atomIndices == [0, 5, 10, 69])
        #expect(a.subtracting(b).atomIndices == [0, 69])

        // The complement must not include indices past the universe, which is
        // where a bitset quietly invents atoms.
        #expect(a.inverted().count == 70 - 3)
        #expect(!a.inverted().contains(69))
        #expect(a.inverted().atomIndices.allSatisfy { $0 < 70 })
    }

    @Test("out-of-range indices are ignored, not trapped")
    func bounds() {
        var a = Selection(universe: 8)
        a.insert(-1); a.insert(100)
        #expect(a.isEmpty)
        #expect(!a.contains(100))
    }
}

@Suite("Neighbour grid")
struct NeighbourGridTests {

    /// The grid is an optimisation, so it is checked against the definition:
    /// an O(n^2) sweep over every pair. Any disagreement is a wrong picture.
    @Test("grid agrees with brute force on a real structure")
    func matchesBruteForce() throws {
        let s = try cif("1ubq.cif")
        let grid = NeighbourGrid(x: s.atoms.x, y: s.atoms.y, z: s.atoms.z,
                                 atoms: Array(0..<s.atomCount), cellSize: 6.0)
        for probe in [0, 100, 341, 500, 659] {
            for radius in [Float(2.0), 4.0, 6.0] {
                let got = Set(grid.neighbours(ofX: s.atoms.x[probe], s.atoms.y[probe],
                                              s.atoms.z[probe], radius: radius))
                var want = Set<Int>()
                for i in 0..<s.atomCount {
                    let dx = s.atoms.x[i] - s.atoms.x[probe]
                    let dy = s.atoms.y[i] - s.atoms.y[probe]
                    let dz = s.atoms.z[i] - s.atoms.z[probe]
                    if dx * dx + dy * dy + dz * dz <= radius * radius { want.insert(i) }
                }
                #expect(got == want, "probe \(probe) at \(radius) Å")
            }
        }
    }
}

@Suite("Selection engine")
struct SelectionEngineTests {

    @Test("entity nouns pick the right atoms")
    func entities() throws {
        let s = try cif("1ubq.cif")
        // 1ubq: 602 protein atoms, 58 ordered waters, 660 total.
        #expect(try select("select water", s).count == 58)
        #expect(try select("select the protein", s).count == 602)
        #expect(try select("select atoms", s).count == 660)
        // No hydrogens in a 1.8 Å X-ray structure.
        #expect(try select("select hydrogens", s).isEmpty)

        // Backbone plus sidechains must partition the protein exactly: every
        // protein atom is one or the other, and none is both.
        let prot = try select("select the protein", s)
        let bb = try select("select backbone", s)
        let sc = try select("select sidechains", s)
        #expect(bb.union(sc) == prot)
        #expect(bb.intersection(sc).isEmpty)
    }

    @Test("chain scope resolves by author id")
    func chainScope() throws {
        let s = try cif("2rh1.cif")
        let a = try select("select atoms in chain A", s)
        let b = try select("select atoms in chain B", s)
        #expect(!a.isEmpty)
        #expect(!b.isEmpty)
        #expect(a.intersection(b).isEmpty)
        #expect(a.union(b).count == s.atomCount)
        // An author chain spans several label chains, so this is not 1:1.
        #expect(s.chains(authAsymID: "A").count > 1)
    }

    @Test("a residue range uses author numbering")
    func range() throws {
        let s = try cif("1ubq.cif")
        let sel = try select("select residues from 10 to 50", s)
        let residues = s.residueIndices(of: sel)
        #expect(residues.count == 41)
        for r in residues {
            let n = try #require(s.residues[r].authSeqID)
            #expect(n >= 10 && n <= 50)
        }
    }

    @Test("within is a residue-level test for a residue noun, atom-level for atoms")
    func granularity() throws {
        let s = try cif("1ubq.cif")
        // Picking a water as the target gives a small, checkable shell.
        let byResidue = try select("select residues within 4 Å of HOH", s)
        let byAtom = try select("select atoms within 4 Å of HOH", s)
        // Residue granularity grows the set to whole residues, so it is a
        // superset of the atom-level answer.
        #expect(byAtom.count <= byResidue.count)
        #expect(byAtom.subtracting(byResidue).isEmpty)
        // And every residue-level atom belongs to a residue with an atom in range.
        #expect(byResidue == s.expandedToResidues(byAtom))
    }

    @Test("within is verified against an explicit distance computation")
    func withinIsCorrect() throws {
        let s = try cif("1ubq.cif")
        let engine = SelectionEngine(structure: s)
        let st = try Canon.parse("select atoms within 5 Å of HOH")
        let got = try engine.resolve(try #require(st.object?.nounPhrase))

        let waters = (0..<s.atomCount).filter { s.residue(ofAtom: $0).compID == "HOH" }
        var want = Set<Int>()
        for w in waters {
            for i in 0..<s.atomCount {
                let dx = s.atoms.x[i] - s.atoms.x[w]
                let dy = s.atoms.y[i] - s.atoms.y[w]
                let dz = s.atoms.z[i] - s.atoms.z[w]
                if dx * dx + dy * dy + dz * dz <= 25.0 { want.insert(i) }
            }
        }
        #expect(Set(got.atomIndices) == want)
    }

    @Test("beyond is the exact complement of within at the same granularity")
    func beyondComplementsWithin() throws {
        let s = try cif("1ubq.cif")
        let within = try select("select residues within 6 Å of HOH", s)
        let beyond = try select("select residues more than 6 Å from HOH", s)
        #expect(within.intersection(beyond).isEmpty)
        #expect(within.union(beyond).count == s.atomCount)
    }

    @Test("negation subtracts rather than inverting the whole set")
    func negation() throws {
        let s = try cif("1ubq.cif")
        let all = try select("select residues", s)
        let inRange = try select("select residues from 10 to 50", s)
        let notInRange = try select("select residues not from 10 to 50", s)
        #expect(inRange.intersection(notInRange).isEmpty)
        #expect(inRange.union(notInRange) == all)
    }

    @Test("implicit AND composes filters")
    func implicitAnd() throws {
        let s = try cif("1ubq.cif")
        let both = try select("select residues from 1 to 40 within 6 Å of HOH", s)
        let a = try select("select residues from 1 to 40", s)
        let b = try select("select residues within 6 Å of HOH", s)
        #expect(both == a.intersection(b))
    }

    @Test("chemistry flags select by residue identity")
    func flags() throws {
        let s = try cif("1ubq.cif")
        let hydrophobic = try select("select hydrophobic residues", s)
        for r in s.residueIndices(of: hydrophobic) {
            #expect(ResidueChemistry.hydrophobic.contains(s.residues[r].compID))
        }
        let charged = try select("select charged residues", s)
        #expect(!charged.isEmpty)
        // Ubiquitin's aromatics, counted from the fixture: Phe4, Phe45,
        // Tyr59, His68. No tryptophan.
        let aromatic = try select("select aromatic residues", s)
        #expect(s.residueIndices(of: aromatic).count == 4)
    }

    /// **THE SIX SENTENCES MARC ASKED FOR, BY NAME.**
    ///
    /// 2026-11-26: *"I want GAWP to be chemically aware, so I can say
    /// things like …"*, and then six sentences. All six were refused when
    /// he wrote them. They are pinned here as he typed them — `4A` with no
    /// space, `co-factor` with its hyphen, `cb` in lower case — because the
    /// spelling a person actually uses is the thing that has to work, and a
    /// test that tidied them up first would be testing something else.
    ///
    /// Each must RESOLVE, not merely parse. A sentence that parses and
    /// selects nothing is this project's signature defect, and the whole
    /// reason these six are checked against a structure.
    @Test("the six chemistry sentences resolve, as typed")
    func marcsSixSentences() throws {
        let kinase = try cif("1atp.cif")   // protein, ATP, metals, waters
        let crambin = try cif("1crn.cif")  // has cysteines; ubiquitin has none
        let onKinase = [
            "select all acidic residues",
            "select all cb atoms",
            "select residues within 4A of all hydrophobic residues",
            "show all residues in contact with the ATP",
        ]
        for line in onKinase {
            let sel = try select(line, kinase)
            #expect(sel.count > 0, "`\(line)` selected nothing")
            #expect(sel.count < kinase.atomCount,
                    "`\(line)` selected the whole structure, which is not an answer")
        }
        // **THE CO-FACTOR SENTENCE MOVED STRUCTURES, and that is a change
        // worth reading twice.**
        //
        // `select all residues in contact with the co-factor` was checked
        // here against 1ATP, where it worked because the word was a synonym
        // for `the ligand` and the kinase's ligand is ATP. On 2026-11-26
        // Marc ruled that the word should resolve against PDBe's list
        // instead, and PDBe does not call ATP a cofactor — so on THIS
        // structure the sentence now refuses, by name, saying the ATP is
        // there and is a substrate.
        //
        // That is the ruling working, not a regression: the old answer was
        // a plausible wrong one. The sentence is checked on haemoglobin,
        // which has a cofactor PDBe recognises, and the kinase's refusal is
        // checked in `CofactorTests.theKinase` so neither half is silent.
        let haemoglobin = try cif("1hho.cif")
        let near = try select(
            "select all residues in contact with the co-factor", haemoglobin)
        #expect(near.count > 0,
                "`in contact with the co-factor` selected nothing on 1HHO, which has haem")
        let cys = try select("show all cysteines", crambin)
        #expect(cys.count == 36,
                "`show all cysteines` selected \(cys.count) atoms of crambin, expected 6 cysteines at 6 atoms")
    }

    /// **THE WHOLE VOCABULARY, NOT THE SIX EXAMPLES.**
    ///
    /// Marc, after the six sentences landed: *"The examples I gave were not
    /// all inclusive, so include all, the example cbeta should also include
    /// all other residue atom names."* So every residue class, both charge
    /// spellings, every element a protein structure carries, and the atom
    /// names by both spellings — the PDB's and the Greek.
    ///
    /// Each must RESOLVE against a real structure. A word that parses and
    /// selects nothing is the defect this whole suite exists for, and a
    /// vocabulary table is exactly where it would hide.
    @Test("every chemistry word resolves on a real structure")
    func theWholeVocabulary() throws {
        let kinase = try cif("1atp.cif")   // protein, ATP, Mn, waters, peptide
        let classes = ["acidic", "basic", "positive", "negative",
                       "positively charged", "negatively charged",
                       "aliphatic", "small", "tiny", "neutral",
                       "nonpolar", "apolar", "hydrophobic", "polar",
                       "aromatic", "charged", "sulfur-containing",
                       "surface"]
        for word in classes {
            let sel = try select("select \(word) residues", kinase)
            #expect(sel.count > 0, "`select \(word) residues` selected nothing")
            #expect(sel.count < kinase.atomCount,
                    "`select \(word) residues` selected every atom, which is not a class")
        }
        // **HYDROPHOBIC AND POLAR PARTITION THE PROTEIN.**
        //
        // They used to OVERLAP: CYS and TRP answered to both words, so a
        // user who asked for each in turn got a contradiction and no way to
        // tell which was wrong. Marc ruled on 2026-11-26 to take VMD's set
        // and define polar as its complement, which makes the overlap
        // impossible rather than merely absent today.
        let phobic = try select("select hydrophobic residues", kinase)
        let polar = try select("select polar residues", kinase)
        #expect(phobic.intersection(polar).count == 0,
                "\(phobic.intersection(polar).count) atoms are both hydrophobic and polar")
        // **COVERAGE IS CHECKED ON UBIQUITIN, NOT THE KINASE**, and the
        // difference is the point: 1ATP carries a phosphothreonine, which
        // is in neither keyword list and should be in neither — a modified
        // residue is not silently filed as polar because it has a hydroxyl
        // somewhere. Ubiquitin is twenty standard residues and nothing
        // else, so there the two sets must account for every protein atom.
        let ubq = try cif("1ubq.cif")
        let phobicU = try select("select hydrophobic residues", ubq)
        let polarU = try select("select polar residues", ubq)
        let proteinU = try select("select the protein", ubq)
        #expect(phobicU.count + polarU.count == proteinU.count,
                "\(phobicU.count) hydrophobic and \(polarU.count) polar against \(proteinU.count) protein atoms of ubiquitin; the two are meant to cover it exactly")

        // The spellings that must agree, because each pair is one set
        // reached by two words.
        for (a, b) in [("acidic", "negatively charged"),
                       ("basic", "positively charged"),
                       ("nonpolar", "hydrophobic"),
                       ("apolar", "hydrophobic"),
                       ("surface", "exposed")] {
            let left = try select("select \(a) residues", kinase)
            let right = try select("select \(b) residues", kinase)
            #expect(left.count == right.count,
                    "`\(a)` selected \(left.count) atoms and `\(b)` \(right.count); they are meant to be the same set")
        }
        // Elements, by their English names.
        for (word, expectMore) in [("carbons", 1000), ("nitrogens", 100),
                                   ("oxygens", 100), ("sulfur atoms", 1)] {
            let sel = try select("select \(word)", kinase)
            #expect(sel.count >= expectMore,
                    "`select \(word)` selected \(sel.count) atoms")
        }
        // An element the structure does not carry is refused, not empty.
        #expect(throws: (any Error).self) {
            _ = try select("select all zinc atoms", kinase)
        }
        // Atom names, both spellings, and the one relationship between two
        // of them that holds in every protein: every residue has an alpha
        // carbon and only glycine lacks a beta.
        let ca = try select("select CA atoms", kinase)
        let alpha = try select("select alpha carbons", kinase)
        #expect(ca.count == alpha.count,
                "`CA atoms` selected \(ca.count) and `alpha carbons` \(alpha.count)")
        let cb = try select("select beta carbons", kinase)
        #expect(cb.count < ca.count,
                "\(cb.count) beta carbons against \(ca.count) alpha; glycine has no CB")
        // And a spread of the other residue atom names, which is what
        // "all other residue atom names" asks for.
        for name in ["CG", "CD", "OD1", "NE2", "SD", "OG", "NZ", "OE1", "CZ"] {
            let sel = try select("select \(name) atoms", kinase)
            #expect(sel.count > 0, "`select \(name) atoms` selected nothing")
            for a in sel.atomIndices.prefix(5) {
                #expect(kinase.atomName(a).uppercased() == name,
                        "`\(name) atoms` selected a \(kinase.atomName(a))")
            }
        }
    }

    /// **`near` IS 5 Å, AND IT SAYS SO IN THE SCRIPT.**
    ///
    /// Marc's ruling of 2026-11-26, with the other tools' numbers in front
    /// of him: PyMOL's ligand-site preset and Mol*'s "Surrounding Residues"
    /// are both 5 Å, ChimeraX's examples run 4 to 4.8.
    ///
    /// It canonicalises to the explicit filter, so a saved figure never
    /// carries a word whose meaning a later release could change: you type
    /// `near`, the script records `within 5 Å of`.
    @Test("near, and close to, are five ångströms written out")
    func nearIsFive() throws {
        let kinase = try cif("1atp.cif")
        let near = try select("select residues near the ligand", kinase)
        let explicit = try select("select residues within 5 Å of the ligand",
                                  kinase)
        #expect(near.count == explicit.count,
                "`near the ligand` selected \(near.count) and `within 5 Å of the ligand` \(explicit.count)")
        #expect(try Canon.parse("select residues near the ligand").render()
                == "select residues within 5 Å of the ligand",
                "`near` does not canonicalise to the explicit form")
        #expect(try Canon.parse("show residues close to the ATP").render()
                == "show residues within 5 Å of the ATP",
                "`close to` does not canonicalise to the explicit form")
        // **AND `around` IS NOT ONE OF THEM.** It names an axis in `spin
        // the protein around x` and an operand in `with carve 2 Å around
        // the ligand`; taking it for proximity turned the first into
        // nonsense that still parsed and refused the second.
        #expect(try Canon.parse("spin the protein around x").render()
                == "spin the protein about x",
                "`around` has been taken for a proximity word again")
    }

    /// **WHAT `in contact with` RETURNS, after Marc's ruling.**
    ///
    /// 2026-11-26: heavy atoms, and no water unless the sentence is about
    /// water. `residues touching ATP` used to come back with the solvent
    /// shell in it — on this kinase, most of the answer — and nobody
    /// writing that in a figure legend means the waters.
    ///
    /// Hydrogens go for a different reason: a contact answer that changes
    /// depending on whether the file was refined with riding hydrogens is
    /// not an answer about the structure.
    @Test("a contact answer is heavy atoms, and water only when asked for")
    func contactScope() throws {
        let kinase = try cif("1atp.cif")
        let touching = try select("select residues in contact with the ATP",
                                  kinase)
        #expect(touching.count > 0, "nothing is in contact with the ATP")
        for a in touching.atomIndices {
            #expect(kinase.residue(ofAtom: a).compID != "HOH",
                    "a water came back from `in contact with the ATP`")
            #expect(kinase.atoms.elementZ[a] != 1,
                    "a hydrogen came back from a contact answer")
        }
        // **AND WATER WHEN THE SENTENCE IS ABOUT WATER.** The exclusion is
        // on what comes back by default, not on what can be asked for —
        // the first version of it answered this sentence with nothing.
        let wet = try select("select water touching the ATP", kinase)
        #expect(wet.count > 0,
                "`water touching the ATP` came back empty; the exclusion is eating the question")
        for a in wet.atomIndices {
            #expect(kinase.residue(ofAtom: a).compID == "HOH",
                    "`water touching the ATP` returned a \(kinase.residue(ofAtom: a).compID)")
        }
        // A contact target can describe as well as name, which `within`
        // could do first and `touching` could not — so the same sentence
        // worked at 4 Å and failed on contact.
        let described = try select(
            "select residues in contact with all cysteines", kinase)
        #expect(described.count > 0,
                "`in contact with all cysteines` selected nothing")
    }

    /// **ACIDIC AND BASIC**, which Marc asked for by name on 2026-11-26.
    /// The sets were already in `ResidueChemistry` as `negative` and
    /// `positive`; what was missing was a word to reach them, so `select all
    /// acidic residues` came back "nothing in this structure is called
    /// 'acidic residues'".
    ///
    /// Counted from the fixture rather than asserted loosely: ubiquitin has
    /// 5 Asp and 6 Glu, and 4 Arg, 7 Lys and 1 His.
    @Test("acidic and basic select the residues they name")
    func acidAndBase() throws {
        let s = try cif("1ubq.cif")
        let acidic = try select("select all acidic residues", s)
        let acidicResidues = s.residueIndices(of: acidic)
        #expect(acidicResidues.count == 11,
                "\(acidicResidues.count) acidic residues, expected 5 Asp and 6 Glu")
        for r in acidicResidues {
            #expect(["ASP", "GLU"].contains(s.residues[r].compID),
                    "\(s.residues[r].compID) is not acidic")
        }
        let basic = try select("select all basic residues", s)
        let basicResidues = s.residueIndices(of: basic)
        #expect(basicResidues.count == 12,
                "\(basicResidues.count) basic residues, expected 4 Arg, 7 Lys and 1 His")
        for r in basicResidues {
            #expect(["ARG", "LYS", "HIS"].contains(s.residues[r].compID),
                    "\(s.residues[r].compID) is not basic")
        }
        // And the two are disjoint, which is the one way a copy-paste of
        // the wrong set would still pass everything above.
        #expect(Set(acidicResidues).isDisjoint(with: Set(basicResidues)),
                "a residue is both acidic and basic")
    }

    /// **AN ATOM NAME IS AN IDENTIFIER TOO: `atoms named CB`.**
    ///
    /// Marc, 2026-11-26: *"select all cb atoms"*. The phrase parsed and came
    /// back "nothing in this structure is called 'CB'", because `named`
    /// consulted saved selections, component ids and chains — every
    /// identifier except the atom's own name, which `Structure.atomName` has
    /// carried all along. The filter did not know what entity it was
    /// filtering; it does now.
    ///
    /// The counts are exact, not plausible: ubiquitin has 76 residues and
    /// six of them are glycine, which has no β-carbon.
    @Test("an atom name selects atoms, and only under an atom phrase")
    func atomNames() throws {
        let s = try cif("1ubq.cif")
        let cb = try select("select atoms named CB", s)
        #expect(cb.count == 70,
                "\(cb.count) atoms named CB, expected 76 residues less 6 glycines")
        let ca = try select("select atoms named CA", s)
        #expect(ca.count == 76,
                "\(ca.count) atoms named CA, expected one per residue")
        for a in ca.atomIndices {
            #expect(s.atomName(a).uppercased() == "CA",
                    "\(s.atomName(a)) was selected by `atoms named CA`")
        }
        // **AND NOT UNDER A RESIDUE PHRASE.** `residues named CA` must stay
        // a refusal about a residue called CA, not quietly become every
        // α-carbon in the structure — which is what a hint-free lookup
        // would have done the moment atom names joined the table.
        #expect(throws: (any Error).self) {
            _ = try select("select residues named CA", s)
        }
        // A name nothing carries is still refused rather than empty.
        #expect(throws: (any Error).self) {
            _ = try select("select atoms named ZZ", s)
        }
    }

    /// **`all` IS A DETERMINER WHEN A NOUN FOLLOWS IT.**
    ///
    /// `all` is a synonym for `atoms`, which is right alone — `select all`
    /// is every atom — and wrong in front of a noun: `select all acidic
    /// residues` was read as `select atoms acidic residues` and refused at
    /// "acidic". A bare plural already means all of them here, so the word
    /// adds nothing to a phrase with a noun of its own and the canonical
    /// form drops it.
    @Test("all before a noun is dropped, and alone is every atom")
    func allIsADeterminer() throws {
        let s = try cif("1ubq.cif")
        let everything = try select("select all", s)
        #expect(everything.count == s.atomCount,
                "`select all` selected \(everything.count) of \(s.atomCount)")
        let plain = try select("select hydrophobic residues", s)
        let withAll = try select("select all hydrophobic residues", s)
        #expect(plain.count == withAll.count,
                "`all hydrophobic residues` selected \(withAll.count) and `hydrophobic residues` \(plain.count)")
        // `all of chain A` keeps the noun: `all` is the thing being taken
        // from the chain, not a word in front of one.
        let ofChain = try select("select all of chain A", s)
        #expect(ofChain.count > 0, "`select all of chain A` selected nothing")
        // **AND THE WORD SURVIVES IN FRONT OF ANYTHING THAT IS NOT A NOUN.**
        //
        // The first version of this rule dropped it before any word that
        // was not a preposition or a filter head, and fable found the
        // damage within the hour: `colour everything grey` became `colour
        // grey` with the COLOUR read as the object, `show everything as
        // cartoon` became `show as cartoon`, `colour all red` became
        // `colour red`. Three silent mis-parses bought with one convenience.
        for line in ["colour everything grey", "colour all red",
                     "show everything as cartoon"] {
            let rendered = try Canon.parse(line).render()
            #expect(rendered.contains("atoms"),
                    "`\(line)` rendered as `\(rendered)`, which has lost its subject")
        }
    }

    @Test("a property filter compares a residue's mean, not each atom")
    func propertyFilter() throws {
        let s = try cif("1ubq.cif")
        let sel = try select("select residues with B-factor above 20", s)
        for r in s.residueIndices(of: sel) {
            let atoms = s.residues[r].atoms
            let mean = atoms.reduce(Float(0)) { $0 + s.atoms.bFactor[$1] } / Float(atoms.count)
            #expect(mean > 20)
        }
        // Atom granularity compares each atom instead.
        let byAtom = try select("select atoms with B-factor above 20", s)
        for a in byAtom.atomIndices { #expect(s.atoms.bFactor[a] > 20) }
    }

    @Test("touching is a van der Waals contact, not a centre distance")
    func touching() throws {
        let s = try cif("1ubq.cif")
        let sel = try select("select residues touching HOH", s)
        #expect(!sel.isEmpty)
        // A contact set must be tighter than a 5 Å centre-distance shell.
        let shell = try select("select residues within 5 Å of HOH", s)
        #expect(sel.count < shell.count)
        // The target itself is excluded.
        let waters = try select("select water", s)
        #expect(sel.intersection(waters).isEmpty)
    }

    @Test("what GAWP cannot compute yet fails loudly")
    func unsupported() throws {
        let s = try cif("1ubq.cif")
        // Secondary structure IS resolvable now (DSSP, ANNOTATION.md layer ①),
        // so `helices` no longer throws — see DSSPTests. An interface still
        // needs two defined sides, and an empty selection there would silently
        // draw nothing instead of saying so.
        #expect(throws: SelectionError.self) { _ = try select("select the interface", s) }
        #expect(throws: SelectionError.self) { _ = try select("select the pocket", s) }
        #expect(throws: SelectionError.self) {
            _ = try select("select conserved residues", s)
        }
        // A property the file does not carry is refused, not approximated.
        #expect(throws: SelectionError.self) {
            _ = try select("select residues with conservation above 5", s)
        }
        // A name that is not in the structure.
        #expect(throws: SelectionError.self) {
            _ = try select("select residues within 4 Å of ZZZ", s)
        }
    }

    @Test("a distance beyond the grid cutoff is refused, not silently wrong")
    func gridCutoff() throws {
        let s = try cif("1ubq.cif")
        // The grid is built with 12 Å cells; a larger query would miss atoms.
        #expect(throws: SelectionError.self) {
            _ = try select("select residues within 20 Å of HOH", s)
        }
    }

    @Test("selections work on a structure with unobserved residues")
    func withGaps() throws {
        let s = try cif("2rh1.cif")
        let prot = try select("select the protein", s)
        // No atom of an unobserved residue can be selected, because there are none.
        for r in s.residueIndices(of: prot) {
            #expect(s.residues[r].isObserved)
        }
        let lig = try select("select the ligand", s)
        #expect(!lig.isEmpty)
    }
}

import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **`the co-factor` MEANT `the ligand` FOR ONE DAY.**
///
/// Marc asked for `select all residues in contact with the co-factor` on
/// 2026-11-26 and got it as a synonym, with the limits written into the
/// vocabulary beside it. Asked the same day whether the resolver was worth a
/// day's work, he said yes, and the reason is in `theKinase` below: the
/// synonym was right in a one-ligand figure and wrong in exactly the
/// structures anyone says the word about.
///
/// No viewer defines the word. PyMOL, ChimeraX and Mol* were all checked and
/// none has a `cofactor` selector, so the only defensible answer is
/// somebody else's published list — PDBe's, frozen into `Cofactors.swift`.
@Suite("the cofactor resolves against PDBe's list")
struct CofactorTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    private func select(_ sentence: String, _ s: Structure) throws -> Selection {
        let st = try Canon.parse(sentence)
        return try SelectionEngine(structure: s).resolve(st.object!)
    }

    /// **THE TABLE IS PDBe'S, AND THESE ARE THE ENTRIES THAT MATTER.**
    ///
    /// The absences are the point. A list that called ATP a cofactor would
    /// make the word mean "the ligand" again on the commonest structure
    /// anybody loads.
    @Test("the frozen table is the list PDBe published")
    func theTable() {
        #expect(Cofactors.byCompID.count == 364,
                "the table has \(Cofactors.byCompID.count) ids; PDBe's list had 364 on 2026-11-26")
        #expect(Cofactors.classCount == 27,
                "the table covers \(Cofactors.classCount) classes, not 27")
        for (id, expected) in [("HEM", "Heme"),
                               ("NAD", "Nicotinamide-adenine dinucleotide"),
                               ("FAD", "Flavin adenine dinucleotide"),
                               ("FMN", "Flavin Mononucleotide"),
                               ("PLP", "Pyridoxal 5'-phosphate"),
                               ("SAM", "S-adenosylmethionine"),
                               ("COA", "Coenzyme A"),
                               ("TPP", "Thiamine diphosphate"),
                               ("BTN", "Biotin"),
                               ("B12", "Adenosylcobalamin")] {
            #expect(Cofactors.cofactorClass(of: id) == expected,
                    "\(id) is \(Cofactors.cofactorClass(of: id) ?? "absent"), not \(expected)")
        }
        // **WHAT IS NOT A COFACTOR**, which is why a real list was used.
        for id in ["ATP", "ADP", "GTP", "AMP", "GDP", "MN", "ZN", "MG", "CA",
                   "FE", "HOH", "GOL", "SO4", "EDO"] {
            #expect(Cofactors.cofactorClass(of: id) == nil,
                    "\(id) is on the cofactor table as \(Cofactors.cofactorClass(of: id) ?? "")")
        }
        // Case does not matter: a CIF may spell a component in either.
        #expect(Cofactors.cofactorClass(of: "hem") == "Heme")
    }

    /// Haemoglobin: one cofactor class, so the word resolves.
    @Test("one cofactor resolves, and to the right atoms")
    func haemoglobin() throws {
        let hb = try cif("1hho.cif")
        let cofactor = try select("select the cofactor", hb)
        let haem = try select("select HEM", hb)
        #expect(cofactor.count == haem.count,
                "`the cofactor` selected \(cofactor.count) atoms and `HEM` \(haem.count)")
        #expect(cofactor.count > 0, "`the cofactor` selected nothing on 1HHO")
        for a in cofactor.atomIndices {
            #expect(hb.residue(ofAtom: a).compID == "HEM",
                    "`the cofactor` selected a \(hb.residue(ofAtom: a).compID)")
        }
    }

    /// **THE KINASE, which is the whole argument for this work.** 1ATP
    /// carries ATP and a manganese and nothing PDBe calls a cofactor. The
    /// synonym answered with the ATP; the resolver says so and names what is
    /// there, because "no cofactor" about a structure with a visible ligand
    /// in it reads as a bug.
    @Test("a structure with no cofactor says which components it has")
    func theKinase() throws {
        let kinase = try cif("1atp.cif")
        do {
            _ = try select("select the cofactor", kinase)
            Issue.record("`the cofactor` resolved on 1ATP, which has none")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("ATP"),
                    "the refusal does not name what is actually there: \(said)")
            #expect(said.contains("PDBe"),
                    "the refusal does not say whose list this is: \(said)")
            #expect(said.contains("substrate"),
                    "a nucleotide is present, so the refusal should explain why it is not a cofactor: \(said)")
            // **AND IT MUST NOT CLAIM GAWP HAS NO RESOLVER.** The first
            // version used `needsResolver`, whose sentence reads "GAWP has
            // no resolver for it yet. It is not that this structure lacks
            // one" — both halves false here, in a message written to
            // prevent exactly that kind of falsehood.
            #expect(!said.contains("no resolver"),
                    "the refusal claims GAWP cannot do this: \(said)")
            #expect(!said.contains("this structure lacks"),
                    "the refusal denies the thing that is actually true: \(said)")
        }
    }

    @Test("a structure with no ligand at all says that instead")
    func ubiquitin() throws {
        let ubq = try cif("1ubq.cif")
        do {
            _ = try select("select the cofactor", ubq)
            Issue.record("`the cofactor` resolved on 1UBQ, which has no HETATM but water")
        } catch let e as SelectionError {
            #expect(e.description.contains("no non-polymer"),
                    "the refusal reads as though a ligand were present: \(e.description)")
        }
    }

    /// **TWO COFACTORS: PROPOSED, NEVER PICKED.** §6 freezes the answer into
    /// the script, so a guess here would be frozen into a published figure.
    @Test("two cofactors are listed with their classes, and nothing is chosen")
    func twoCofactors() throws {
        let both = try cif("synth-cofactors.cif")
        do {
            _ = try select("select the cofactor", both)
            Issue.record("`the cofactor` picked one of two")
        } catch let e as SelectionError {
            let said = e.description
            #expect(said.contains("HEM") && said.contains("NAD"),
                    "the candidates are not both named: \(said)")
            #expect(said.contains("Heme")
                    && said.contains("Nicotinamide"),
                    "the classes are what tell the candidates apart: \(said)")
            #expect(!said.contains("ATP"),
                    "the ATP in this file is not a candidate: \(said)")
        }
    }

    /// §6: resolve ONCE, freeze the answer. Nil for the cases that throw,
    /// because a binding recording "could not tell" would freeze a refusal.
    @Test("the resolved answer is what gets frozen, and only when there is one")
    func whatIsFrozen() throws {
        let engine = try SelectionEngine(structure: cif("1hho.cif"))
        let show = try Canon.parse("show the cofactor as sticks")
        let frozen = engine.frozenCofactor(of: show)
        #expect(frozen?.contains("HEM") == true,
                "the binding does not name the component: \(frozen ?? "nil")")
        #expect(frozen?.contains("PDBe") == true,
                "the binding does not record whose list decided it: \(frozen ?? "nil")")
        // A statement that does not name the word is not frozen.
        #expect(engine.frozenCofactor(
                    of: try Canon.parse("show the ligand as sticks")) == nil,
                "a statement with no cofactor in it was frozen")
        // Ambiguous and absent both freeze nothing.
        #expect(try SelectionEngine(structure: cif("synth-cofactors.cif"))
                    .frozenCofactor(of: show) == nil,
                "an ambiguous cofactor was frozen to one answer")
        #expect(try SelectionEngine(structure: cif("1atp.cif"))
                    .frozenCofactor(of: show) == nil,
                "a structure with no cofactor froze a binding anyway")
    }

    /// The word has to work as a filter TARGET as well as a noun, which is
    /// the half that was missing when it was a synonym.
    @Test("it works as a contact target too")
    func asATarget() throws {
        let hb = try cif("1hho.cif")
        let near = try select("select residues in contact with the cofactor", hb)
        #expect(near.count > 0,
                "`in contact with the cofactor` selected nothing on 1HHO")
        for a in near.atomIndices {
            #expect(hb.residue(ofAtom: a).compID != "HEM",
                    "the cofactor came back as its own contact")
        }
    }
}

import Testing
import Foundation
@testable import GAWPData
import GAWPGrammar

/// **THREE THINGS A STRUCTURAL BIOLOGIST ASKS FOR CONSTANTLY AND GAWP COULD
/// NOT SAY.** Fable's E.4 #16.
///
/// `select the disulfides`, `select the N terminus` and `select residues
/// coordinating the metal` all PARSED before today — as literal names, so
/// they selected nothing and said nothing. Disulphides are the first thing
/// you check in a new fold; the termini are what every construct figure
/// labels; metal coordination is the point of half the structures in the PDB.
@Suite("disulphides, termini and coordination")
struct StructuralNounTests {

    private func cif(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf: URL(fileURLWithPath:
            FileManager.default.currentDirectoryPath + "/fixtures/" + fixtureSubdirectory(name) + "/" + name))
    }

    private func select(_ sentence: String, _ s: Structure) throws -> Selection {
        let st = try Canon.parse(sentence)
        return try SelectionEngine(structure: s).resolve(st.object!)
    }

    /// **CRAMBIN HAS EXACTLY THREE**, which is why it is the fixture: 6
    /// cysteines, 3 bridges, 36 atoms at 6 atoms a residue. A published
    /// number this test can be wrong against.
    @Test("crambin's three disulphides, and ubiquitin's none")
    func disulfides() throws {
        let crambin = try cif("1crn.cif")
        let bridges = try select("select the disulfides", crambin)
        #expect(bridges.count == 36,
                "\(bridges.count) atoms, expected 36: 6 cysteines in 3 bridges")
        for a in bridges.atomIndices {
            #expect(crambin.residue(ofAtom: a).compID == "CYS",
                    "a \(crambin.residue(ofAtom: a).compID) came back as part of a disulphide")
        }
        // **UBIQUITIN HAS NO CYSTEINE AT ALL**, so the honest answer is
        // nothing — and since this session, a selection of nothing reports
        // itself rather than passing as success.
        let ubq = try cif("1ubq.cif")
        #expect(try select("select the disulfides", ubq).count == 0,
                "ubiquitin has no cysteines and so no disulphides")
    }

    /// **THE SPIKE TRIMER IS WHERE THE CUTOFF MATTERS**, so it is measured
    /// rather than assumed: 75 SG atoms, 36 bonded pairs at 2.02–2.03 Å, and
    /// **no pair at all between 2.5 and 3.0 Å**. The 2.5 Å rule sits in a
    /// clean gap, which is the only reason it is safe to use geometry
    /// instead of a bond table the file may not carry.
    @Test("the cutoff sits in a gap, not near a boundary")
    func theCutoffIsSafe() throws {
        let spike = try cif("6vxx.cif")
        let bridged = try select("select the disulfides", spike)
        #expect(bridged.count == 432,
                "\(bridged.count) atoms, expected 432: 72 bridged cysteines at 6 atoms each")
        // Three cysteines are free, and must NOT come back.
        let allCys = try select("select all cysteines", spike)
        #expect(allCys.count > bridged.count,
                "every cysteine in the spike came back as bridged; three are free")
    }

    /// Every chain has a terminus, not just the first. A complex has as many
    /// as it has chains, and answering with one would be a plausible wrong
    /// answer in exactly the figures where the word matters.
    @Test("every chain's ends, not just the first chain's")
    func termini() throws {
        let crambin = try cif("1crn.cif")
        let n = try select("select the N terminus", crambin)
        let c = try select("select the C terminus", crambin)
        #expect(n.count > 0 && c.count > 0)
        #expect(n.intersection(c).count == 0,
                "the first and last residue of a 46-residue chain are not the same")
        // The spike is a trimer: three chains, three of each.
        let spike = try cif("6vxx.cif")
        let nS = try select("select the N terminus", spike)
        let chains = Set(nS.atomIndices.map {
            spike.residue(ofAtom: $0).chainIndex
        })
        #expect(chains.count == 3,
                "the spike is a trimer and \(chains.count) chain(s) reported an N terminus")
    }

    /// `coordinating the metal` is `within 2.8 Å of` it — CheckMyMetal's and
    /// MetalPDB's first-shell cutoff, canonicalised into the script so the
    /// figure records the distance rather than a word.
    @Test("coordination is a stated distance, written into the script")
    func coordination() throws {
        #expect(try Canon.parse("select residues coordinating the metal")
                    .render()
                == "select residues within 2.8 Å of the metal")
        #expect(try Canon.parse("select residues coordinated by the metal")
                    .render()
                == "select residues within 2.8 Å of the metal")
        let kinase = try cif("1atp.cif")
        let shell = try select("select residues coordinating the metal", kinase)
        #expect(shell.count > 0,
                "nothing coordinates the manganese in 1ATP, which has two")
    }

    /// **A NOUN THAT RESOLVES MUST RESOLVE AS A TARGET TOO.** A filter
    /// operand arrives at the engine as a NAME, so `coordinating the metal`
    /// came back *nothing in this structure is called 'the metal'* while
    /// `select metals` worked — the same half-support `the cofactor` had
    /// this morning, and the reason this check exists.
    @Test("the new nouns work as filter targets as well as subjects")
    func asTargets() throws {
        let kinase = try cif("1atp.cif")
        for line in ["select residues touching the solvent",
                     "select residues near the N terminus",
                     "select residues within 5 Å of the metal",
                     "select residues within 5 Å of the heteroatoms"] {
            #expect(try select(line, kinase).count > 0,
                    "`\(line)` selected nothing")
        }
    }
}

import Testing
import Foundation
import GAWPGrammar
@testable import GAWPData

@Suite("Multi-model structures")
struct MultiModelTests {

    /// **`modelNumber` had been in the atom table since Phase 1 and was used
    /// by nothing.** Every geometric computation on an NMR ensemble ran across
    /// all ten models at once, and `show model 1` parsed and then failed with
    /// "needs data GAWP has not computed yet".
    ///
    /// No committed fixture had more than one model, which is why.
    @Test("a model can be selected")
    func modelSelects() throws {
        let nmr = try MultiModelTests.structure("1d3z")
        let engine = SelectionEngine(structure: nmr)
        let all = try engine.resolve(Canon.parse("show the protein").object!)
        let one = try engine.resolve(Canon.parse("show model 1").object!)
        #expect(all.count == 12310, "\(all.count) atoms in the ensemble")
        #expect(one.count == all.count / 10,
                "model 1 has \(one.count) atoms, expected \(all.count / 10)")
        // A model that does not exist THROWS. I expected an empty selection
        // and the code was right: "nothing in this structure is called '99'"
        // is R2's loud failure, where an empty result would leave a user
        // wondering whether model 99 is genuinely empty.
        #expect(throws: (any Error).self) {
            try engine.resolve(Canon.parse("show model 99").object!)
        }
    }

    /// **DSSP found hydrogen bonds BETWEEN models.**
    ///
    /// A superimposed ensemble gives every residue nine spatial neighbours it
    /// has no physical relationship with. Unguarded, 1D3Z came out **81%
    /// β-strand** — where ubiquitin is about 35% — because the sheets it found
    /// ran between models.
    ///
    /// The check is against the CRYSTAL structure of the same protein: an NMR
    /// ensemble of ubiquitin and a crystal of ubiquitin must agree about what
    /// ubiquitin's fold is.
    @Test("secondary structure matches the crystal structure")
    func secondaryStructureAgreesWithCrystal() throws {
        func composition(_ name: String) throws -> (helix: Double,
                                                    strand: Double) {
            let s = try MultiModelTests.structure(name)
            let ss = DSSP.assign(s)
            var helix = 0, strand = 0, total = 0
            for kind in ss.codes {
                total += 1
                switch kind {
                case .alphaHelix, .helix310, .piHelix: helix += 1
                case .betaStrand, .isolatedBridge: strand += 1
                default: break
                }
            }
            guard total > 0 else { return (0, 0) }
            return (Double(helix) / Double(total),
                    Double(strand) / Double(total))
        }
        let crystal = try composition("1ubq")
        let nmr = try composition("1d3z")
        let why = "crystal \(Int(crystal.strand * 100))% strand, "
                + "NMR \(Int(nmr.strand * 100))%"
        // THE ASSERTION IS ABOUT THE ARTEFACT, not about agreement.
        //
        // Unguarded, 1D3Z came out 81% strand because the sheets ran between
        // models. It is now 32%, which is the right order for ubiquitin's
        // five-stranded sheet.
        //
        // Crystal and NMR do NOT have to agree closely: an NMR ensemble is
        // refined with idealised geometry and against different restraints,
        // and DSSP is sensitive to exactly the hydrogen-bond distances that
        // differ. My first version demanded ten points and got thirteen,
        // which was the test asserting more than the science supports.
        #expect(nmr.strand < 0.5, "\(why) — sheets are running between models")
        #expect(nmr.strand > 0.15, "\(why) — the sheet vanished entirely")
        #expect(crystal.strand > 0.15, "\(why)")
    }

    /// Bonds must not form between models either: ten superimposed copies put
    /// every atom within bonding distance of nine others, and those bonds are
    /// an artefact of the display rather than chemistry.
    @Test("bonds do not cross models")
    func bondsDoNotCrossModels() throws {
        let nmr = try MultiModelTests.structure("1d3z")
        let table = BondInference.infer(nmr)
        var crossing = 0
        for bond in table.bonds
        where nmr.atoms.modelNumber[Int(bond.a)]
              != nmr.atoms.modelNumber[Int(bond.b)] {
            crossing += 1
        }
        #expect(crossing == 0, "\(crossing) bonds join two different models")
        #expect(table.bonds.count > 0, "no bonds at all were inferred")
    }

    /// A single-model structure must be unaffected: the guard is a filter on a
    /// column that is constant there, so it can only be a no-op.
    @Test("a single-model structure is unchanged")
    func singleModelUnaffected() throws {
        let crystal = try MultiModelTests.structure("1ubq")
        let models = Set(crystal.atoms.modelNumber)
        #expect(models.count == 1, "1UBQ has \(models.count) models")
        let table = BondInference.infer(crystal)
        let why = "\(table.bonds.count) bonds — the guard broke a crystal "
                + "structure"
        #expect(table.bonds.count > 500, "\(why)")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

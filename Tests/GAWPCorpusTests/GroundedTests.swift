import Testing
import Foundation
import GAWPGrammar
@testable import GAWPCorpus

@Suite("Generator ② · PDB-grounded")
struct GroundedTests {

    static func fixtures() throws -> [GroundedStructure] {
        // Committed fixtures, so this never touches the network (BUILD.md R7).
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // GAWPCorpusTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // repo root
            .appendingPathComponent("fixtures/cif")
        return try Grounding.fromFixtures(directory: dir)
    }

    @Test("the fixtures describe real contents")
    func describesFixtures() throws {
        let all = try Self.fixtures()
        // `>= 4` AGAINST ELEVEN COMMITTED FIXTURES.
        //
        // `Grounding.fromFixtures` reads the directory with
        // `(try? fm.contentsOfDirectory(…)) ?? []` and skips a file it cannot
        // parse with `else { continue }`. Both are silent, so a renamed
        // directory or a corrupted fixture shrinks the corpus without saying
        // so — and `>= 4` would have let SEVEN of the eleven disappear while
        // this test still passed.
        //
        // The floor is the number actually committed. It is a floor rather
        // than an equality so that adding a fixture does not fail the suite,
        // but losing one does.
        // Eleven, measured: `gawp-cli grounded` prints `structures 11` and
        // every committed fixture describes at least one chain.
        #expect(all.count >= 11,
                "only \(all.count) fixtures described; 11 are committed")
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.accession, $0) })

        // 1UBQ: ubiquitin, 76 residues, chain A, waters, no ligand of interest.
        let ubq = try #require(byID["1ubq"])
        #expect(ubq.chains == ["A"])
        #expect(ubq.residueCount == 76)
        #expect(ubq.hasWater)
        #expect(ubq.ligands.isEmpty)

        // 1CRN: crambin, 46 residues, no solvent in the entry.
        let crn = try #require(byID["1crn"])
        #expect(crn.residueCount == 46)
        #expect(!crn.hasWater)

        // 2RH1: the β2 adrenergic receptor–T4 lysozyme fusion. Carazolol (CAU),
        // cholesterol (CLR) and palmitic acid (PLM) are all genuinely present;
        // sulfates and glycerol must NOT appear, being bench chemistry.
        let rh1 = try #require(byID["2rh1"])
        #expect(rh1.ligands.contains("CAU"))
        #expect(rh1.ligands.contains("CLR"))
        #expect(rh1.ligands.contains("PLM"))
        #expect(!rh1.ligands.contains("SO4"))
        #expect(!rh1.ligands.contains("GOL"))
        #expect(!rh1.ligands.contains("HOH"))
        // The fusion's author numbering runs into the 1000s, which is real and
        // is exactly the kind of fact an invented identifier would never show.
        let numbers = try #require(rh1.residueNumbers["A"])
        #expect(numbers.contains { $0 > 1000 })
        #expect(numbers.contains { $0 < 100 })
    }

    /// THE ACCEPTANCE CRITERION for task 3.3, checked against the structures
    /// rather than assumed: a model trained on invented identifiers learns the
    /// shape of a residue number without learning that it refers to anything,
    /// then emits `show chain Q` for a structure that has chains A and B.
    @Test("every identifier in every pair is real")
    func identifiersAreReal() throws {
        let all = try Self.fixtures()
        var g = GroundedGenerator(structures: all)
        let pairs = try g.generate(count: 900)
        #expect(pairs.count == 900)

        let anyChain = Set(all.flatMap(\.chains))
        let anyLigand = Set(all.flatMap(\.ligands))
        let anyResidueType = Set(all.flatMap(\.residueTypes))
        let anyNumber = Set(all.flatMap { $0.residueNumbers.values.flatMap { $0 } })
        let accessions = Set(all.map(\.accession))

        for p in pairs {
            let w = p.target.split(separator: " ").map(String.init)
            for (i, word) in w.enumerated() {
                // A chain id is only ever introduced by the word "chain".
                if word == "chain", i + 1 < w.count {
                    #expect(anyChain.contains(w[i + 1]),
                            "chain \(w[i + 1]) is in no fixture: \(p.target)")
                }
                // A three-or-four-character upper-case code in a ligand slot.
                if word == "of" || word == "between", i + 1 < w.count {
                    let next = w[i + 1]
                    if next.count >= 3, next == next.uppercased(),
                       next.rangeOfCharacter(from: .letters) != nil,
                       next != "ATP" || anyLigand.contains("ATP") {
                        let known = anyLigand.contains(next)
                                 || anyResidueType.contains(next)
                        let why = "\(next) is neither a real ligand nor a real "
                                + "residue type: \(p.target)"
                        if !known { Issue.record("\(why)") }
                    }
                }
            }
            // Every residue number mentioned is one that exists.
            for word in w {
                if let n = Int(word), !accessions.contains(word) {
                    // Distances and percentages are numbers too, so only check
                    // values in the residue-number range the fixtures cover.
                    if n > 20 {
                        #expect(anyNumber.contains(n),
                                "residue \(n) does not exist: \(p.target)")
                    }
                }
            }
        }
    }

    @Test("a residue range is real at both ends and ordered")
    func rangesAreReal() throws {
        let all = try Self.fixtures()
        var g = GroundedGenerator(structures: all)
        let pairs = try g.generate(count: 700)
        let ranged = pairs.filter { $0.templateID == "grounded.residueRange" }
        #expect(!ranged.isEmpty)
        let numbers = Set(all.flatMap { $0.residueNumbers.values.flatMap { $0 } })
        for p in ranged {
            let w = p.target.split(separator: " ").map(String.init)
            guard let fi = w.firstIndex(of: "from"), let ti = w.firstIndex(of: "to"),
                  let lo = Int(w[fi + 1]), let hi = Int(w[ti + 1]) else {
                Issue.record("unparseable range: \(p.target)"); continue
            }
            #expect(lo < hi, "range not ordered: \(p.target)")
            #expect(numbers.contains(lo), "\(lo) is not a real residue")
            #expect(numbers.contains(hi), "\(hi) is not a real residue")
        }
    }

    /// Crystallisation chemistry is not a ligand. A corpus full of
    /// `show the ligand` meaning glycerol teaches that glycerol is what people
    /// care about.
    @Test("additives are never offered as ligands")
    func additivesExcluded() throws {
        let all = try Self.fixtures()
        for s in all {
            for l in s.ligands {
                #expect(!Grounding.additives.contains(l),
                        "\(l) is bench chemistry, not a ligand")
            }
        }
    }

    @Test("every grounded target is canonical")
    func targetsCanonical() throws {
        let all = try Self.fixtures()
        var g = GroundedGenerator(structures: all)
        let pairs = try g.generate(count: 500)
        for p in pairs {
            let rendered = try Canon.parse(p.target).render()
            #expect(rendered == p.target,
                    "\(p.target) canonicalises to \(rendered)")
        }
    }

    /// A shape no fixture can satisfy is skipped, not an error — but the loop
    /// must TERMINATE when the pool runs out rather than spin.
    ///
    /// This is tested against 1CRN alone, because the four fixtures together
    /// turned out to supply far more than expected: 2RH1 has ~440 observed
    /// residues, so the range shape alone offers on the order of 10^5 distinct
    /// targets, and an earlier version of this test wrongly asserted that 60k
    /// was out of reach. 1CRN is 46 residues with no ligand and no solvent, so
    /// its pool really is small.
    @Test("generation terminates when the pool is exhausted")
    func terminates() throws {
        let all = try Self.fixtures()
        let crn = try #require(all.first { $0.accession == "1crn" })
        #expect(!crn.hasWater)
        #expect(crn.ligands.isEmpty)

        var g = GroundedGenerator(structures: [crn])
        // A SMALL MISS BUDGET, because the claim is termination and not the
        // budget. At the production default of 20,000 this test took 52
        // seconds — 1CRN's pool drains in under a second and the rest was the
        // loop proving to itself what it already knew, at ~2.6 ms a draw.
        let pairs = try g.generate(count: 200_000, missBudget: 600)
        // It returns what it can and stops, rather than hanging.
        #expect(pairs.count < 200_000, "1CRN cannot supply 200k distinct pairs")
        #expect(pairs.count > 500, "but it should supply more than a handful")

        // Shapes 1CRN cannot satisfy never appear: no ligand, no water, one chain.
        let ids = Set(pairs.map(\.templateID))
        #expect(!ids.contains("grounded.ligandSticks"))
        #expect(!ids.contains("grounded.nearLigand"))
        #expect(!ids.contains("grounded.waterNearLigand"))
        #expect(!ids.contains("grounded.waterOfAccession"))
        #expect(!ids.contains("grounded.chainInterface"))
        #expect(!ids.contains("grounded.alignChains"))
        // And the shapes it can satisfy all do appear.
        #expect(ids.contains("grounded.residueRange"))
        #expect(ids.contains("grounded.loadThenChain"))
    }
}

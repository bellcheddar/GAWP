import Testing
import Foundation
import GAWPGrammar
@testable import GAWPCorpus

@Suite("Grounded ranges over the whole fixture set · task 3.3")
struct GroundedRangeTests {

    static func fixtureDirectories() -> [URL] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return [root.appendingPathComponent("fixtures/cif"),
                root.appendingPathComponent("fixtures/pdb")]
    }

    /// THE BUG THIS SUITE EXISTS FOR.
    ///
    /// Author numbering is NOT unique: an insertion code gives two observed
    /// residues the same `authSeqID` (14 and 14A both read as 14). Appending
    /// without dedup let `range` draw equal values at two different indices and
    /// emit `select residues from 14 to 14 in chain L` — which is not
    /// canonical, because the parser normalises a one-residue range to
    /// `residues 14`.
    ///
    /// The four original fixtures never showed it: long contiguous chains, no
    /// insertion codes. It appeared on the first corpus build over the 106 new
    /// entries, in an antibody chain, where immunoglobulin numbering uses
    /// insertion codes most heavily. A test over four structures could not have
    /// caught it, which is the argument for grounding the corpus in many real
    /// entries rather than a few convenient ones.
    @Test("no fixture yields a degenerate residue range")
    func noDegenerateRanges() throws {
        let structures = try Grounding.fromFixtures(
            directories: Self.fixtureDirectories())
        #expect(structures.count > 50,
                "only \(structures.count) structures loaded")

        var rng = SeededRNG(seed: 20_261_118)
        var checked = 0
        for s in structures {
            for chain in s.chains {
                // Many draws per chain: the degenerate case is a collision
                // between two indices, so one draw would usually miss it.
                for _ in 0..<40 {
                    guard let (lo, hi) = s.range(in: chain, using: &rng)
                    else { continue }
                    checked += 1
                    let why = "\(s.accession) chain \(chain) gave "
                            + "from \(lo) to \(hi)"
                    #expect(lo < hi, "\(why)")
                    // Both ends must be real, which is task 3.3's own
                    // criterion: "all chain/residue/ligand identifiers real".
                    #expect(s.contains(residue: lo, inChain: chain), "\(why)")
                    #expect(s.contains(residue: hi, inChain: chain), "\(why)")
                }
            }
        }
        #expect(checked > 500, "only \(checked) ranges drawn")
    }

    /// Every residue number must be distinct per chain, since that is what
    /// `range` relies on. Checked as a property of the loaded data rather than
    /// trusting the loader.
    @Test("author residue numbers are distinct within a chain")
    func numbersAreDistinct() throws {
        let structures = try Grounding.fromFixtures(
            directories: Self.fixtureDirectories())
        for s in structures {
            for (chain, numbers) in s.residueNumbers {
                let unique = Set(numbers)
                let dupWhy = "\(s.accession) chain \(chain) has "
                           + "\(numbers.count - unique.count) duplicates"
                #expect(unique.count == numbers.count, "\(dupWhy)")
                // And sorted, so a range's ends are ordered.
                #expect(numbers == numbers.sorted(),
                        "\(s.accession) chain \(chain) is unsorted")
            }
        }
    }

    /// `range` is called directly by the test suite, so its guarantee must not
    /// depend on the caller having built the input correctly. A structure made
    /// by hand with duplicate numbers must still never yield a degenerate
    /// range.
    @Test("range is safe even when handed duplicates directly")
    func rangeDefendsItself() {
        let s = GroundedStructure(
            accession: "test", chains: ["L"], ligands: [],
            residueNumbers: ["L": [14, 14, 14, 15, 15, 20, 20]],
            residueTypes: ["ALA"], hasWater: false, residueCount: 7)
        var rng = SeededRNG(seed: 1)
        for _ in 0..<200 {
            guard let (lo, hi) = s.range(in: "L", using: &rng) else { continue }
            #expect(lo < hi, "degenerate range from \(lo) to \(hi)")
        }
    }

    /// The generated label must be canonical, which is the property the corpus
    /// build actually checks and the one that failed.
    @Test("a grounded range renders as a canonical statement")
    func rangeRendersCanonically() throws {
        let structures = try Grounding.fromFixtures(
            directories: Self.fixtureDirectories())
        var rng = SeededRNG(seed: 7)
        var rendered = 0
        for s in structures.prefix(40) {
            for chain in s.chains.prefix(2) {
                guard let (lo, hi) = s.range(in: chain, using: &rng)
                else { continue }
                let line = "select residues from \(lo) to \(hi) in chain \(chain)"
                let parsed = try Canon.parse(line)
                #expect(parsed.render() == line,
                        "\(line) round-tripped to \(parsed.render())")
                rendered += 1
            }
        }
        #expect(rendered > 20, "only \(rendered) statements rendered")
    }
}

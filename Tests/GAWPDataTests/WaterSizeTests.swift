// WaterSizeTests.swift — waters are drawn at PyMOL's size, not van der Waals.
import Testing
import Foundation
@testable import GAWPData

@Suite("waters are sized like PyMOL's")
struct WaterSizeTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func isWater(_ s: Structure, atom i: Int) -> Bool {
        let r = Int(s.atoms.residueIndex[i])
        guard r >= 0, r < s.residues.count else { return false }
        return ["HOH", "DOD", "WAT"].contains(s.residues[r].compID)
    }

    /// **MARC: "the waters are far too large, they should be inline with
    /// pymol sizing."**
    ///
    /// They were drawn at full van der Waals — 1.52 Å for oxygen — because
    /// `radiusScale` is ONE number for the whole structure, so an ordered
    /// water took whatever the protein's style asked for. PyMOL's
    /// `nb_spheres_size` is 0.25 Å, which is what a structural biologist's
    /// eye is calibrated to.
    @Test("a water is drawn at PyMOL's nonbonded radius, not van der Waals")
    func watersAreSmall() throws {
        let s = try Self.ubiquitin()
        let attrs = s.renderAttributes(
            radiusScale: 1.0, waterRadius: Structure.pymolNonbondedRadius)
        let waters = (0..<s.atomCount).filter { Self.isWater(s, atom: $0) }
        #expect(!waters.isEmpty, "1UBQ has no waters, so this proves nothing")
        for i in waters {
            #expect(attrs.positionRadius[i].radius
                    == Structure.pymolNonbondedRadius,
                    "a water is \(attrs.positionRadius[i].radius) Å, not PyMOL's 0.25")
        }
        // **AND THE PROTEIN IS UNTOUCHED.** A fix that shrank everything
        // would pass the check above and ruin every figure.
        let protein = (0..<s.atomCount).filter { !Self.isWater(s, atom: $0) }
        let big = protein.filter {
            attrs.positionRadius[$0].radius > Structure.pymolNonbondedRadius
        }
        #expect(big.count == protein.count,
                "\(protein.count - big.count) non-water atoms were shrunk too")
    }

    /// Asking for them explicitly must still give van der Waals: `show water
    /// as spheres` is a thing people mean, and a tool that refused it would
    /// be substituting its taste for the user's.
    @Test("passing nil restores van der Waals, for an explicit request")
    func explicitRequestKeepsVanDerWaals() throws {
        let s = try Self.ubiquitin()
        let attrs = s.renderAttributes(radiusScale: 1.0, waterRadius: nil)
        let waters = (0..<s.atomCount).filter { Self.isWater(s, atom: $0) }
        for i in waters {
            #expect(attrs.positionRadius[i].radius > 1.0,
                    "an explicitly requested water sphere is still tiny")
        }
    }

    /// The renderer must make that choice by resolving the style's own
    /// SELECTION, not by looking for the word "water" in it — `show the
    /// solvent as spheres` means the same thing and a structure named
    /// "water-1" means something else entirely.
    @Test("the renderer decides by selection, not by the word")
    func decidesBySelection() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/GAWPRender/SceneRenderer.swift")
        let src = try String(contentsOf: url, encoding: .utf8)
        guard let r = src.range(of: "var styledWater = Selection") else {
            Issue.record("the renderer no longer collects the styled waters")
            return
        }
        let block = String(src[r.lowerBound...].prefix(900))
        #expect(block.contains("atoms(of: key)"),
                "the renderer stopped resolving the selection and is matching text")
    }

    /// **AND IT IS WHICH WATERS, NOT WHETHER ANY.**
    ///
    /// The exemption used to be one `Float?` for the whole structure, cleared
    /// as soon as one style's selection touched one water. Clicking a water
    /// in the viewport writes `show residue 305 of chain A as sticks`, which
    /// IS a style, so a single click on a single water put every water in the
    /// structure back to van der Waals — six times the size, all at once,
    /// from a click asking about one molecule. Marc reported it twice.
    @Test("one styled water does not resize the rest")
    func oneStyledWaterDoesNotResizeTheRest() throws {
        let s = try Self.ubiquitin()
        let waters = (0..<s.atomCount).filter { Self.isWater(s, atom: $0) }
        guard let first = waters.first, waters.count > 1 else {
            Issue.record("the fixture has fewer than two waters")
            return
        }
        var exempt = Selection(universe: s.atomCount)
        exempt.insert(first)
        let attrs = s.renderAttributes(
            radiusScale: 1.0,
            waterRadius: Structure.pymolNonbondedRadius,
            fullSizeWater: exempt)
        #expect(attrs.positionRadius[first].radius > 1.0,
                "the water a style named is still drawn at PyMOL's size")
        for i in waters.dropFirst() {
            #expect(attrs.positionRadius[i].radius
                    == Structure.pymolNonbondedRadius,
                    "a water nobody styled was resized by another water's style")
        }
    }
}

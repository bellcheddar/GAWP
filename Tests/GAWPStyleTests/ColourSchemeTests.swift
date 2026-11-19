import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

@Suite("colour NOUN by PROPERTY")
struct ColourSchemeTests {

    /// **Eighteen properties parsed, applied, and rendered a uniform grey.**
    ///
    /// `SceneState` tracked only `in COLOUR`, so `colour the protein by chain`
    /// wrote its line, reported an effect, and left nothing for a renderer to
    /// read. The figure came out flat while the script said otherwise — and
    /// the script is the thing anyone checks.
    @Test("the scene records a colour scheme")
    func sceneRecordsScheme() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("colour the protein by chain"))
        #expect(scene.colourSchemes["the protein"] == "chain",
                "\(scene.colourSchemes)")
        // And the line is still written, as always.
        #expect(scene.script.count == 1)
    }

    /// The two forms are MUTUALLY EXCLUSIVE. Colouring a selection flat must
    /// clear any scheme on it and vice versa, or the renderer has to choose
    /// between two live claims and the script does not say which wins.
    @Test("a flat colour and a scheme replace one another")
    func formsAreExclusive() throws {
        var scene = SceneState()
        _ = scene.apply(try Canon.parse("colour the protein by chain"))
        _ = scene.apply(try Canon.parse("colour the protein in red"))
        #expect(scene.colours["the protein"] == "red")
        #expect(scene.colourSchemes["the protein"] == nil,
                "the scheme survived a flat colour")

        _ = scene.apply(try Canon.parse("colour the protein by element"))
        #expect(scene.colourSchemes["the protein"] == "element")
        #expect(scene.colours["the protein"] == nil,
                "the flat colour survived a scheme")
    }

    /// Chains get distinct colours, in order of appearance rather than
    /// alphabetically: a two-chain complex should get the same two colours
    /// whether its chains are A/B or H/L, because a reader comparing panels
    /// cares that chain 1 is chain 1.
    @Test("by chain gives one colour per chain")
    func byChainIsDistinct() throws {
        let s = try ColourSchemeTests.structure("2rh1")
        let idx = try #require(ColourScheme.indices(for: "chain", in: s))
        #expect(idx.count == s.atomCount)
        let distinct = Set(idx)
        #expect(distinct.count > 1, "every atom got the same colour")
        // Atoms in the same residue must share a colour; a chain boundary
        // never falls inside a residue.
        for i in 1..<min(s.atomCount, 4000)
        where s.atoms.residueIndex[i] == s.atoms.residueIndex[i - 1] {
            #expect(idx[i] == idx[i - 1],
                    "one residue spans two chain colours at atom \(i)")
        }
    }

    /// CPK, which every reader already knows: carbon grey, nitrogen blue,
    /// oxygen red, sulfur yellow.
    ///
    /// **The first version wrote oxygen as `1 + 0`, which is 1 — carbon's
    /// index.** Oxygen and carbon rendered identically and the protein came
    /// out red. The distinct-colour count was in the output all along; looking
    /// at the figure is what caught it, which is why this test counts.
    @Test("by element follows CPK and keeps the elements apart")
    func byElementIsCPK() throws {
        let s = try ColourSchemeTests.structure("2rh1")
        let idx = try #require(ColourScheme.indices(for: "element", in: s))
        var seen: [UInt8: Set<UInt8>] = [:]
        for i in 0..<s.atomCount {
            seen[s.atoms.elementZ[i], default: []].insert(idx[i])
        }
        // Each element maps to exactly one colour...
        for (z, colours) in seen {
            #expect(colours.count == 1, "element \(z) has \(colours.count) colours")
        }
        // ...and carbon, nitrogen, oxygen and sulfur are four different ones.
        let key = [6, 7, 8, 16].compactMap { seen[UInt8($0)]?.first }
        #expect(Set(key).count == key.count,
                "two of C/N/O/S share a colour: \(key)")
        #expect(seen[6]?.first == 0, "carbon is not the default grey")
    }

    /// A ramp over a constant or absent column returns nil rather than
    /// painting everything one colour — which is indistinguishable from the
    /// bug this whole file exists to fix.
    @Test("a flat property is refused, not flattened")
    func constantRampIsRefused() {
        #expect(ColourScheme.ramp([Float](repeating: 30, count: 50),
                                  count: 50) == nil,
                "a constant column produced a ramp")
        #expect(ColourScheme.ramp([1, 2, 3], count: 50) == nil,
                "a short column produced a ramp")
    }

    /// Properties needing data a coordinate file does not carry must report
    /// nil so the front ends can be loud, per R2.
    @Test("unsupported properties are refused")
    func unsupportedAreRefused() throws {
        let s = try ColourSchemeTests.structure("1ubq")
        for p in ["conservation", "pae", "electrostatics", "rmsf"] {
            #expect(ColourScheme.indices(for: p, in: s) == nil,
                    "\(p) claimed to be drawable")
            #expect(!ColourScheme.canDraw(p))
        }
        for p in ["chain", "element", "b-factor", "bfactor"] {
            #expect(ColourScheme.canDraw(p), "\(p) should be drawable")
        }
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }
}

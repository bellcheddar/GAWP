import Testing
import Foundation
import GAWPData
import GAWPStyle
import Metal
import simd
@testable import GAWPRender

@Suite("The cartoon takes the colour of its residue")
struct RibbonColourTests {

    /// **A RESIDUE INDEX IS NOT AN ATOM INDEX.**
    ///
    /// `RibbonMesh.build` documents its closure as "maps a residue index to a
    /// palette index", and `SceneRenderer` read `colours[atom]` — an
    /// atom-indexed array. Residue 0…n therefore took the colour of ATOMS
    /// 0…n, which for any structure is the first few hundred atoms, all in
    /// the first chain.
    ///
    /// It looked right on every fixture until one needed more than one
    /// colour. The SARS-CoV-2 spike trimer came out **monochrome** under
    /// `colour by chain` — three protomers, one colour — because every
    /// residue index landed inside chain A.
    @Test("the colour lookup is indexed by residue")
    func colourIsByResidue() throws {
        let src = try RibbonColourTests.code(
            "Sources/GAWPRender/SceneRenderer.swift")
        #expect(src.contains("var residueColour"),
                "the ribbon still colours from an atom-indexed array")
        #expect(src.contains("colourFor: { residue in"),
                "the closure parameter is still named for an atom")
        #expect(!src.contains("colourFor: { atom in"),
                "an atom-indexed lookup remains")
    }

    /// The trimer, end to end: three author chains must receive three
    /// different palette indices, and every residue of one chain the same.
    @Test("a trimer gets three colours")
    func trimerIsThreeColours() throws {
        let s = try RibbonColourTests.structure("6vxx")
        let indices = try #require(ColourScheme.indices(for: "chain", in: s))

        // Collect the colour used by each AUTHOR chain of the protein.
        var byChain: [String: Set<UInt8>] = [:]
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let c = s.residues[r].chainIndex
            guard c >= 0, c < s.chains.count else { continue }
            byChain[s.chains[c].authAsymID, default: []].insert(indices[i])
        }
        // Each chain is one colour.
        for (id, colours) in byChain {
            #expect(colours.count == 1,
                    "chain \(id) has \(colours.count) colours")
        }
        // And the three protomers differ from one another.
        let protomers = ["A", "B", "C"].compactMap { byChain[$0]?.first }
        #expect(protomers.count == 3, "\(protomers.count) protomer chains")
        #expect(Set(protomers).count == 3,
                "the three protomers share a colour: \(protomers)")
    }

    /// **Successive chains must get hues that are far apart.** Walking 1, 2, 3
    /// gave red, orange and yellow — adjacent on the wheel and one colour on a
    /// cartoon, which is the single thing `colour by chain` exists to prevent.
    /// CHAIN COLOURS ARE THE `base` STEP, NOT THE PALEST.
    ///
    /// `chainHue` returned `(n * 5) % 12 + 1`, and slots 1…12 are the PALE
    /// step — `Palette.all` walks steps on the outside and hues on the
    /// inside, with `.pale` first. So every `colour by chain` figure GAWP
    /// produced used L 0.93, C 0.045. Against the white export ground, 1HHO's
    /// two chains came out pale pink and pale mint, barely distinguishable
    /// from the page.
    ///
    /// **The test below could never have caught it.** It asserts the hues are
    /// twelve, distinct, and spread around the wheel — every property that
    /// survives a constant offset, which is exactly what choosing the wrong
    /// step is. The defect was in WHICH twelve, and nothing looked.
    ///
    /// So this asserts the step itself, by colour rather than by index: an
    /// index is a number that can be right for the wrong reason, while
    /// chroma is the thing that was actually wrong.
    @Test("chain colours carry the base step's chroma, not the pale step's")
    func chainColoursAreSaturated() {
        for n in 0..<12 {
            let slot = Int(ColourScheme.chainHue(UInt8(n)))
            let entry = Palette.all[slot - 1]      // slot 0 is the default
            // `base` has no word in its label; `pale blue` and `light blue`
            // do. A bare hue name is the base step.
            #expect(!entry.name.contains("pale"),
                    "chain \(n) is \(entry.name) — the palest step")
            #expect(!entry.name.contains("light"),
                    "chain \(n) is \(entry.name), lighter than base")
            // AND MEASURABLY MORE CHROMA THAN THE PALE STEP OF THE SAME
            // HUE, which is the comparison the bug was actually about.
            //
            // Not "chroma >= Step.base.chroma": `OKLab.resolve` clamps to the
            // sRGB gamut, so several hues cannot reach 0.170 at L 0.68 and
            // come back at 0.125. That clamp is correct behaviour, and an
            // assertion that forbids it would be testing the gamut rather
            // than the choice of step. Measured when this test first failed
            // on two of the twelve.
            let hueName = entry.name
                .replacingOccurrences(of: "deep ", with: "")
                .replacingOccurrences(of: "dark ", with: "")
            let pale = Palette.colour(hue: hueName, step: .pale)
            #expect(pale != nil, "no pale step for \(hueName)")
            if let pale {
                let why = "chain \(n) \(entry.name) at chroma "
                    + "\(entry.colour.C) is near the pale step's \(pale.C)"
                #expect(entry.colour.C > pale.C * 2, "\(why)")
            }
        }
    }

    @Test("consecutive chains are not neighbouring hues")
    func chainHuesAreSpread() {
        let first = (0..<12).map { ColourScheme.chainHue(UInt8($0)) }
        // Every hue exactly once before repeating: a stride coprime with 12.
        #expect(Set(first).count == 12, "\(first)")
        // No two consecutive chains are adjacent on the wheel.
        for i in 1..<first.count {
            let gap = abs(Int(first[i]) - Int(first[i - 1]))
            let wheel = min(gap, 12 - gap)
            #expect(wheel >= 3,
                    "chains \(i-1) and \(i) are \(wheel) apart: \(first)")
        }
    }

    /// `auth_asym_id`, not `label_asym_id`. The latter gives every entity its
    /// own chain, so a glycoprotein has one per sugar — 51 for the spike's
    /// three protomers — and the twelve-colour wheel wrapped before it reached
    /// the chains a reader can actually see.
    @Test("chains are the author's chains")
    func authorChainsAreUsed() throws {
        let src = try RibbonColourTests.code(
            "Sources/GAWPStyle/ColourScheme.swift")
        #expect(src.contains("authAsymID"),
                "colour by chain uses the asym unit, not the author chain")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path),
                          encoding: .utf8)
    }
}

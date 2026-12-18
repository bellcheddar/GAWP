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
    /// **THIS TEST USED TO READ THE SOURCE, AND BROKE ON A RENAME.**
    ///
    /// It asserted `src.contains("var residueColour")`. Moving the lookup
    /// into `RibbonResidueColour` changed `var` to a `let` binding and the
    /// test failed, with the behaviour it names working perfectly. It was
    /// measuring a spelling. What follows measures the defect instead, on
    /// the structure the defect was found on.
    @Test("a residue takes its own chain's colour, not an atom's")
    func colourIsByResidue() throws {
        let s = try RibbonColourTests.structure("6vxx")
        let perAtom = try #require(ColourScheme.indices(for: "chain", in: s))
        let table = RibbonResidueColour.table(
            residueCount: s.residues.count,
            residueIndex: s.atoms.residueIndex,
            nameID: s.atoms.nameID,
            atomNames: s.atomNames,
            colours: perAtom)

        // What colour each author chain should have, from the per-ATOM
        // scheme, and which residues belong to it.
        var wanted: [String: UInt8] = [:]
        var residuesOf: [String: [Int]] = [:]
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            let c = s.residues[r].chainIndex
            guard c >= 0, c < s.chains.count else { continue }
            let id = s.chains[c].authAsymID
            wanted[id] = perAtom[i]
            if residuesOf[id]?.last != r {
                residuesOf[id, default: []].append(r)
            }
        }

        // **THE ASSERTION THE OLD ONE COULD NOT MAKE.** Indexing an
        // atom-array by a residue index puts every residue inside the first
        // chain, so B and C would come back carrying A's colour. Checking a
        // LATE residue of each protomer is what makes that visible: residue
        // 0 of chain A is right under either rule.
        for id in ["A", "B", "C"] {
            let rs = try #require(residuesOf[id], "no residues for chain \(id)")
            let want = try #require(wanted[id])
            let late = try #require(rs.last)
            #expect(table[late] == want,
                    "chain \(id) residue \(late) carries slot \(table[late]), not its chain's \(want) — an atom-indexed lookup puts it in chain A")
        }

        // And the three protomers still differ from one another.
        let got = ["A", "B", "C"].compactMap { residuesOf[$0]?.last }
            .map { table[$0] }
        #expect(Set(got).count == 3,
                "the three protomers share a colour: \(got)")
    }

    /// **BOTH PATHS THAT DRAW A CARTOON, not just the one that was fixed.**
    ///
    /// `SceneRenderer` is the script path and `gawp-cli`'s one-shot `render`
    /// is the other. The residue/atom fix went into the first and sat there;
    /// the second still passed `colours[atom]` months later. A negative match
    /// on the atom-named closure is cheap and catches a reintroduction in
    /// either file.
    @Test("neither cartoon path colours from an atom-indexed array")
    func bothPathsColourByResidue() throws {
        for path in ["Sources/GAWPRender/SceneRenderer.swift",
                     "Sources/gawp-cli/main.swift"] {
            let src = try RibbonColourTests.code(path)
            #expect(!src.contains("colourFor: { atom in"),
                    "\(path) colours a ribbon by atom index")
            #expect(src.contains("RibbonResidueColour.table"),
                    "\(path) does not use the shared residue-colour table")
        }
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

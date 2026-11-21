import Testing
import Foundation
@testable import GAWPData

@Suite("Model-honesty flags · ANNOTATION.md §7")
struct ModelHonestyTests {

    static func fixtureURL(_ rel: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif").appendingPathComponent(rel)
    }

    /// §7's visual rule: "Encode trust as **texture, not colour** — ghosted or
    /// hatched for unobserved, outlined for engineered — so it never fights
    /// colour-by-property."
    ///
    /// This is the constraint that makes the layer usable at all. If honesty
    /// flags used colour they would compete with every colour-by-property the
    /// user actually asked for, and one of the two would have to lose.
    @Test("every flag is a texture and none is a colour")
    func texturesNotColours() {
        #expect(HonestyTexture.neverUsesColour)
        for flag in HonestyFlag.allCases {
            let t = ModelHonesty.texture(for: flag)
            #expect(t != .none, "\(flag.rawValue) has no texture")
            // No texture name is a colour name.
            #expect(!GAWPDataTestColours.contains(t.rawValue),
                    "\(t.rawValue) is a colour, not a texture")
        }
        // The textures §7 names by example are the ones used.
        #expect(ModelHonesty.texture(for: .unobserved) == .ghosted)
        #expect(ModelHonesty.texture(for: .alternateConformation) == .hatched)
        #expect(ModelHonesty.texture(for: .engineeredMutation) == .outlined)
    }

    /// Real structures, with the numbers checked against the files.
    @Test("flags are derived from real deposited files")
    func realStructures() throws {
        let rh1 = try MMCIFReader().read(contentsOf: Self.fixtureURL("2rh1.cif"))
        let flags = ModelHonesty.analyse(rh1)
        let summary = ModelHonesty.summarise(flags)
        // 2RH1 has unobserved stretches and a great deal of bench chemistry.
        #expect((summary.counts[.unobserved] ?? 0) > 40,
                "\(summary.counts[.unobserved] ?? 0) unobserved")
        // NINE, not forty-plus. This was `> 40` and most of those were
        // WATERS: `HOH` was on the additive list until 2026-11-20, so every
        // ordered water in every structure carried the `dotted` texture that
        // means "crystallisation chemistry, not a ligand of interest". Marc:
        // *"the waters are not crystallization additives, they are
        // structural, so should not be stippled."* What is left is 2RH1's
        // actual bench chemistry.
        let additives = summary.counts[.crystallisationAdditive] ?? 0
        #expect(additives == 9, "\(additives) additives in 2RH1")

        // AND NOT ONE OF THEM IS A WATER, which is the property the count
        // above only implies. A list that drifted back would restore the
        // forty and this is what would say why.
        for flagged in flags where flags.contains(where: {
            $0.flags.contains(.crystallisationAdditive)
        }) {
            let comp = rh1.residues[flagged.residueIndex].compID
            guard flagged.flags.contains(.crystallisationAdditive) else {
                continue
            }
            #expect(!["HOH", "DOD", "WAT"].contains(comp),
                    "\(comp) is flagged as crystallisation chemistry")
        }

        // 1CRN carries no solvent at all, so it raises no additive flag — the
        // same fact the grounded corpus generator found independently.
        let crn = try MMCIFReader().read(contentsOf: Self.fixtureURL("1crn.cif"))
        let crnSummary = ModelHonesty.summarise(ModelHonesty.analyse(crn))
        #expect((crnSummary.counts[.crystallisationAdditive] ?? 0) == 0)
    }

    /// 2RH1's fixture has no altlocs (every `label_alt_id` is `.`) and no
    /// backbone-only residues, so zero is the CORRECT answer there rather than
    /// a missing feature. Those paths therefore need their own coverage, or
    /// they would be untested while appearing exercised.
    @Test("zero occupancy, altlocs and missing sidechains are detected")
    func syntheticFlagPaths() {
        var b = StructureBuilder()
        // A lysine whose side chain was never modelled.
        b.addResidue(compID: "LYS", chain: "A", seq: 1,
                     atomNames: ["N", "CA", "C", "O"],
                     occupancies: [1, 1, 1, 1], altLocs: [0, 0, 0, 0])
        // A serine modelled at zero occupancy.
        b.addResidue(compID: "SER", chain: "A", seq: 2,
                     atomNames: ["N", "CA", "C", "O", "CB", "OG"],
                     occupancies: [0, 0, 0, 0, 0, 0],
                     altLocs: [0, 0, 0, 0, 0, 0])
        // A valine in two conformations.
        b.addResidue(compID: "VAL", chain: "A", seq: 3,
                     atomNames: ["N", "CA", "C", "O", "CB", "CG1"],
                     occupancies: [1, 1, 1, 1, 0.5, 0.5],
                     altLocs: [0, 0, 0, 0, 65, 66])
        // Glycine has no side chain to miss and must NOT be flagged.
        b.addResidue(compID: "GLY", chain: "A", seq: 4,
                     atomNames: ["N", "CA", "C", "O"],
                     occupancies: [1, 1, 1, 1], altLocs: [0, 0, 0, 0])

        let flagged = ModelHonesty.analyse(b.build())
        func flags(at i: Int) -> Set<HonestyFlag> {
            flagged.first { $0.residueIndex == i }?.flags ?? []
        }
        #expect(flags(at: 0).contains(.sidechainNotModelled))
        #expect(flags(at: 1).contains(.zeroOccupancy))
        #expect(flags(at: 2).contains(.alternateConformation))
        // THE FALSE POSITIVE THAT WOULD RUIN THE LAYER: glycine and alanine
        // have no side chain to miss, so flagging them would raise a permanent
        // false positive and train people to ignore the whole annotation.
        #expect(!flags(at: 3).contains(.sidechainNotModelled),
                "glycine was flagged for a side chain it does not have")
    }

    /// Deliberately conservative. A run of histidines WITHIN a domain is a real
    /// feature of some proteins, so only runs reaching a terminus count —
    /// flagging an internal cluster as a cloning artifact would be the honesty
    /// layer itself misleading, which is the one thing §7 cannot afford.
    @Test("a His-tag is flagged at a terminus and not in the middle")
    func hisTagIsConservative() {
        var terminal = StructureBuilder()
        for i in 1...6 {
            terminal.addResidue(
                compID: "HIS", chain: "A", seq: i,
                atomNames: ["N", "CA", "C", "O", "CB"],
                occupancies: [1, 1, 1, 1, 1], altLocs: [0, 0, 0, 0, 0])
        }
        for i in 7...12 {
            terminal.addResidue(
                compID: "ALA", chain: "A", seq: i,
                atomNames: ["N", "CA", "C", "O", "CB"],
                occupancies: [1, 1, 1, 1, 1], altLocs: [0, 0, 0, 0, 0])
        }
        let tagged = ModelHonesty.analyse(terminal.build())
        #expect(tagged.contains { $0.flags.contains(.expressionTag) },
                "a terminal His-run was not flagged")

        // The same run buried in the middle is NOT a tag.
        var internalRun = StructureBuilder()
        for i in 1...5 {
            internalRun.addResidue(
                compID: "ALA", chain: "A", seq: i,
                atomNames: ["N", "CA", "C", "O", "CB"],
                occupancies: [1, 1, 1, 1, 1], altLocs: [0, 0, 0, 0, 0])
        }
        for i in 6...10 {
            internalRun.addResidue(
                compID: "HIS", chain: "A", seq: i,
                atomNames: ["N", "CA", "C", "O", "CB"],
                occupancies: [1, 1, 1, 1, 1], altLocs: [0, 0, 0, 0, 0])
        }
        for i in 11...15 {
            internalRun.addResidue(
                compID: "ALA", chain: "A", seq: i,
                atomNames: ["N", "CA", "C", "O", "CB"],
                occupancies: [1, 1, 1, 1, 1], altLocs: [0, 0, 0, 0, 0])
        }
        let mid = ModelHonesty.analyse(internalRun.build())
        #expect(!mid.contains { $0.flags.contains(.expressionTag) },
                "an internal histidine cluster was called a cloning artifact")
    }

    /// THE HONESTY OF THE HONESTY LAYER. §7 lists engineered mutations and
    /// fusion partners, and neither is derivable from mmCIF alone — they need a
    /// reference sequence the file does not carry.
    ///
    /// Reporting "none found" would be lying by omission: a GPCR structure with
    /// ten thermostabilising mutations would come back clean, which is the exact
    /// failure §7 exists to prevent. "Not determinable from this file" is the
    /// honest answer, and it tells the caller what to go and get.
    @Test("undeterminable flags are declared, not reported as absent")
    func undeterminableIsDeclared() throws {
        #expect(!ModelHonesty.isDeterminableFromFile(.engineeredMutation))
        #expect(!ModelHonesty.isDeterminableFromFile(.fusionPartner))
        #expect(ModelHonesty.isDeterminableFromFile(.unobserved))

        // 2RH1 is the textbook case: a GPCR with thermostabilising mutations
        // AND a T4 lysozyme fusion. Both must be declared undetermined rather
        // than silently absent.
        let rh1 = try MMCIFReader().read(contentsOf: Self.fixtureURL("2rh1.cif"))
        let summary = ModelHonesty.summarise(ModelHonesty.analyse(rh1))
        #expect(summary.undetermined.contains(.engineeredMutation))
        #expect(summary.undetermined.contains(.fusionPartner))
        #expect(summary.text.contains("not determinable from this file"),
                "\(summary.text)")
    }

    /// §7's point is that the reader does not know to ask, so each flag has to
    /// explain itself in the words a figure legend needs.
    @Test("every flag explains why it matters")
    func flagsExplainThemselves() {
        for flag in HonestyFlag.allCases {
            let e = ModelHonesty.explain(flag)
            #expect(e.count > 20, "\(flag.rawValue): \(e)")
            #expect(!e.contains(flag.rawValue),
                    "\(flag.rawValue) restates its own name")
        }
        #expect(ModelHonesty.explain(.engineeredMutation)
            .contains("not wild type"))
        #expect(ModelHonesty.explain(.unobserved).contains("never observed"))
    }

    @Test("an empty structure raises no flags and says so")
    func emptyStructure() {
        let summary = ModelHonesty.summarise([])
        #expect(summary.text.contains("no honesty flags raised")
                || summary.text.contains("not determinable"))
    }
}

/// Colour names, to assert that no texture is one.
let GAWPDataTestColours: Set<String> = [
    "red", "orange", "yellow", "lime", "green", "teal", "cyan", "blue",
    "indigo", "violet", "magenta", "pink", "grey", "gray", "white", "black",
]

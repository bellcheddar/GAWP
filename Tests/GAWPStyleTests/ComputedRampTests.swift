import Testing
import Foundation
import GAWPData
@testable import GAWPStyle

@Suite("Ramps a coordinate file can actually support")
struct ComputedRampTests {

    /// **`colour by hydrophobicity` and `by secondary structure` refused with
    /// *"needs data a coordinate file does not carry"*.**
    ///
    /// True of PAE. **False of these two.** Hydrophobicity is a property of
    /// the residue TYPE, which every coordinate file carries. Secondary
    /// structure is computed by DSSP from coordinates alone — which GAWP
    /// does, and which `gawp-cli dssp` had been reporting correctly all
    /// along: haemoglobin all-α with zero strand.
    ///
    /// A refusal that misstates what the data contains is worse than a
    /// missing feature: it tells a user their file lacks something it has.
    @Test("both are supported now")
    func bothSupported() {
        #expect(ColourScheme.supported.contains("hydrophobicity"))
        #expect(ColourScheme.supported.contains("secondary structure"))
        // And PAE is still not, correctly.
        #expect(!ColourScheme.supported.contains("pae"))
    }

    /// Secondary structure gives three classes, and they match DSSP.
    @Test("secondary structure follows DSSP")
    func secondaryFollowsDSSP() throws {
        let s = try ComputedRampTests.structure("1ubq")
        let idx = try #require(
            ColourScheme.indices(for: "secondary structure", in: s))
        let ss = DSSP.assign(s)
        // Ubiquitin's β-grasp: both helix and strand are present, so a
        // correct colouring uses at least three distinct values.
        #expect(Set(idx).count >= 3, "\(Set(idx).count) distinct")
        // An atom in a helix and one in a strand must differ.
        var helixAtom: Int?, strandAtom: Int?
        for i in 0..<s.atomCount {
            let r = Int(s.atoms.residueIndex[i])
            guard r >= 0, r < s.residues.count else { continue }
            if ss.kind(r) == .alphaHelix, helixAtom == nil { helixAtom = i }
            if ss.kind(r) == .betaStrand, strandAtom == nil { strandAtom = i }
        }
        let h = try #require(helixAtom), e = try #require(strandAtom)
        #expect(idx[h] != idx[e], "helix and strand share a colour")
    }

    /// **Kyte–Doolittle**, the scale every reader of a hydrophobicity figure
    /// already knows. Banded, not continuous: the eye cannot rank twenty
    /// hues, and the question such a figure answers is "which face is
    /// greasy", not "is this −3.2 or −3.5".
    @Test("hydrophobicity uses Kyte-Doolittle")
    func hydrophobicityIsKyteDoolittle() throws {
        // The anchors of the scale, which anyone checking the figure knows.
        #expect(ColourScheme.kyteDoolittle["ILE"] == 4.5)
        #expect(ColourScheme.kyteDoolittle["ARG"] == -4.5)
        #expect(ColourScheme.kyteDoolittle.count == 20,
                "\(ColourScheme.kyteDoolittle.count) residues")

        let s = try ComputedRampTests.structure("1ubq")
        let idx = try #require(
            ColourScheme.indices(for: "hydrophobicity", in: s))
        #expect(Set(idx).count >= 3, "\(Set(idx).count) distinct")
    }

    /// **Each categorical scheme describes its OWN categories.**
    ///
    /// `Ramps.categorical` is shared by chain and secondary structure, so
    /// anything falling through to it got twelve numbered entries — which is
    /// how a two-chain figure came to claim twelve chains. The fix for `by
    /// chain` keyed on the property name and did not cover its sibling.
    @Test("each scheme's legend names its own classes")
    func legendsAreSpecific() {
        let ss = ColourScheme.secondaryStructureLegend()
        #expect(ss.entries.map(\.label) == ["helix", "strand", "loop"],
                "\(ss.entries.map(\.label))")

        let hp = ColourScheme.hydrophobicityLegend()
        #expect(hp.title.contains("Kyte"), "\(hp.title)")
        // The labels name the CUT-OFFS, because a reader comparing two
        // figures needs to know where the line was drawn.
        #expect(hp.entries.contains { $0.label.contains("+1.5") },
                "\(hp.entries.map(\.label))")
    }

    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
    }
}

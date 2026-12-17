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
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }
}

@Suite("colour by rainbow")
struct RainbowTests {

    /// **`by rainbow` refused with "needs data a coordinate file does not
    /// carry"**, alongside conservation (which needs an MSA) and RMSF (which
    /// needs a trajectory). But a spectrum from N-terminus to C-terminus is a
    /// POSITION ALONG THE CHAIN, and every coordinate file has that.
    ///
    /// §4 rule ① is why it is offered only by name: never the default for a
    /// sequential quantity, *"but reviewers sometimes want it"*.
    @Test("rainbow runs end to end")
    func rainbowRuns() throws {
        let s = try ComputedRampTests.structure("1ubq")
        let idx = try #require(ColourScheme.indices(for: "rainbow", in: s))
        #expect(Set(idx).count >= 4, "\(Set(idx).count) distinct")

        // The first residue and the last must differ: that is the whole
        // claim a spectrum makes.
        let firstAtom = s.residues.first(where: { !$0.atoms.isEmpty })?
            .atoms.lowerBound
        let lastAtom = s.residues.last(where: { !$0.atoms.isEmpty })?
            .atoms.lowerBound
        let a = try #require(firstAtom), b = try #require(lastAtom)
        #expect(idx[a] != idx[b], "the ends share a colour")
    }

    /// **It restarts at each chain**, and that is the point: a spectrum run
    /// across a whole multimer makes chain B start where chain A left off, so
    /// two identical protomers come out different colours and the figure
    /// implies a difference that is not there.
    @Test("the spectrum restarts per chain")
    func restartsPerChain() throws {
        let s = try ComputedRampTests.structure("1hho")
        let idx = try #require(ColourScheme.indices(for: "rainbow", in: s))
        // The first residue of each chain takes the SAME colour.
        // `Residue.atoms` is a `Range<Int>`, NOT an array — so `atoms[0]`
        // indexes the range by position and is out of bounds for any residue
        // that does not start at atom 0. It crashed on haemoglobin's second
        // chain. `lowerBound` is the first atom.
        // CHAINS WITH MORE THAN ONE RESIDUE. 1HHO has nine LABEL chains —
        // the two globins plus single-residue heme and ion chains — and a
        // one-residue chain has no spectrum to run, so it keeps the default
        // colour. That is correct, and an earlier version of this test
        // treated it as a failure.
        var firstOfChain: [Int: Int] = [:]
        var lengthOf: [Int: Int] = [:]
        for r in s.residues where !r.atoms.isEmpty {
            let c = Int(r.chainIndex)
            lengthOf[c, default: 0] += 1
            if firstOfChain[c] == nil { firstOfChain[c] = r.atoms.lowerBound }
        }
        let polymers = firstOfChain.filter { (lengthOf[$0.key] ?? 0) > 1 }
        #expect(polymers.count >= 2, "1HHO should have two polymer chains")
        let colours = Set(polymers.values.map { idx[$0] })
        #expect(colours.count == 1,
                "two chains start on different colours: \(colours)")
    }

    /// The legend names the ENDS. It fell through to the sequential-ramp
    /// legend and came out as two entries of an auto-scaled numeric range —
    /// meaningless for a spectrum, whose axis has no units.
    @Test("the legend names the termini")
    func legendNamesTermini() {
        let l = ColourScheme.rainbowLegend()
        #expect(l.entries.map(\.label) == ["N-terminus", "C-terminus"],
                "\(l.entries.map(\.label))")
        #expect(l.note == "restarts at each chain", "\(l.note ?? "nil")")
    }

    /// Conservation and RMSF still refuse, correctly: one needs an alignment,
    /// the other a trajectory, and neither is in a coordinate file.
    @Test("conservation and RMSF still refuse")
    func othersStillRefuse() throws {
        let s = try ComputedRampTests.structure("1ubq")
        #expect(ColourScheme.indices(for: "conservation", in: s) == nil)
        #expect(ColourScheme.indices(for: "rmsf", in: s) == nil)
    }
}

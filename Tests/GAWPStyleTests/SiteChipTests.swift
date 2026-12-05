import Testing
import Foundation
@testable import GAWPStyle
import GAWPData

/// **THE RESIDUES THAT MOVED FROM A STRIPE TO A MARKER MUST STILL BE
/// NAMEABLE.**
///
/// Marc, 2026-12-05, `what-gets-a-colour = regions-only`: scattered sites
/// *"get a marker on those residues and a chip, so they are findable
/// without pretending to be a segment."*
///
/// Without the chip half of that sentence the rule is a loss: six residues
/// of the 1ATP pocket stop being coloured and nothing in the window says
/// where they went. This suite is the guard on the second half.
@Suite("the chips for sites that are marked rather than coloured")
struct SiteChipTests {

    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func kinase() throws -> Structure {
        try StructureFile.read(contentsOf:
            root().appendingPathComponent("fixtures/cif/1atp.cif"))
    }

    /// Nothing to say, nothing said. GPCRdb answers in segments only, so
    /// every GPCR produces an empty split and must produce no chips —
    /// not a chip reading "0 sites", which is a row that means nothing.
    @Test("no strays, no chips")
    func emptyIsSilent() throws {
        let s = try Self.kinase()
        #expect(MarginPanels.siteChips([:], source: "GPCRdb", in: s).isEmpty)
    }

    /// **THE REAL SIX.** Split from the recorded KLIFS pocket for 1ATP:
    /// two activation-loop residues, the one-residue gatekeeper, two
    /// β-sheet-linker strays and one β8. Each gets a chip carrying its
    /// residue phrases, and the header counts all six.
    @Test("the 1ATP strays each get a named chip")
    func shippedKinase() throws {
        let s = try Self.kinase()
        let pocket = try Klifs.parsePocket(try Data(contentsOf:
            Self.root().appendingPathComponent(
                "fixtures/recorded/klifs.residues.5902.json")))
        let grouped = MotifGrouping.map(klifs: pocket, in: s, chain: "E")
        let split = MotifRegions.split(grouped, in: s)
        let chips = MarginPanels.siteChips(split.sites, source: "KLIFS", in: s)

        // One header plus one per distinct name.
        let names = Set(split.sites.values)
        #expect(chips.count == names.count + 1)
        #expect(chips.first?.count == 6, "the header miscounts the strays")
        #expect(chips.first?.label.contains("marked, not coloured") == true)
        #expect(chips.first?.source == "KLIFS")

        // The gatekeeper is here, by name, with a residue to click.
        let gatekeeper = try #require(
            chips.first { $0.label == "gatekeeper" },
            "the gatekeeper lost its stripe and got no chip")
        #expect(gatekeeper.count == 1)
        #expect(gatekeeper.residues.count == 1,
                "the chip names no residue to open")

        // Every chip below the header carries its residues: a chip that
        // cannot be opened is a row that only says a number.
        for chip in chips.dropFirst() {
            #expect(!chip.residues.isEmpty,
                    "\(chip.label) has a count and nothing to click")
            #expect(chip.count == chip.residues.count,
                    "\(chip.label) counts \(chip.count ?? -1) and lists \(chip.residues.count)")
        }
    }

    /// Commonest first, then by name, so two loads of one entry produce
    /// the same panel. Built from a dictionary, whose order is not stable
    /// between runs, which is exactly why this is asserted.
    @Test("chips are ordered commonest first, deterministically")
    func ordering() throws {
        let s = try Self.kinase()
        var sites: [Int: String] = [:]
        for i in 10...12 { sites[i] = "three of these" }
        for i in 20...21 { sites[i] = "two of these" }
        sites[30] = "one of these"
        sites[31] = "and one of these"
        let labels = MarginPanels.siteChips(sites, source: "InterPro", in: s)
            .dropFirst().map(\.label)
        #expect(labels == ["three of these", "two of these",
                           "and one of these", "one of these"])
    }
}

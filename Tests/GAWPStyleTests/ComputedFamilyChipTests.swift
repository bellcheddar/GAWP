import Testing
import Foundation
@testable import GAWPStyle
import GAWPData

/// **A SOURCE THAT COLOURS THE FIGURE MUST APPEAR IN THE PANEL.**
///
/// `FamilyMotifs` assigns the IMGT CDRs and the G boxes at load, and on
/// 1N8Z that coloured four stretches and titled the legend `Fv (IMGT)`
/// while the annotations panel showed four pending database headers and no
/// row for the source that had answered. Built, and wired on one path only
/// — the defect the annotations task was opened to fix, one surface along.
///
/// These tests assert the chips' NAMES AND RESIDUES, never their number: a
/// count is satisfied by the right number of wrong rows, and this project
/// has had four tests that measured the source rather than the answer.
@Suite("the panel row for a family computed from the sequence")
struct ComputedFamilyChipTests {

    static func root() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func fixture(_ name: String) throws -> Structure {
        try StructureFile.read(contentsOf:
            root().appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)"))
    }

    /// The trastuzumab Fab. Four CDR chips, each carrying the phrases that
    /// open it, under one header that says where the answer came from.
    ///
    /// **THE LIGHT CHAIN FIRST, because that is the order 1N8Z holds them
    /// in.** The chips are ordered by first residue rather than by name, so
    /// the row reads down the sequence ruler beside it. A panel sorted by
    /// name would put CDR-H1 above CDR-L1 on this entry and below it on an
    /// entry deposited the other way round, which is a row that tells the
    /// reader nothing about either structure.
    /// **SIX NOW, NOT FOUR.** CDR2 was refused by name until 2026-12-23;
    /// see `FamilyMotifs.fvDomains`. Marc: *"let's make sure the CDRs are
    /// annotated"*.
    @Test("the Fab's six CDRs each get a chip that can be clicked")
    func fabCDRs() throws {
        let s = try Self.fixture("1n8z.cif")
        let chips = MarginPanels.computedFamilyChips(in: s)
        let named = chips.filter { $0.id.contains(".") }
        #expect(named.map(\.label) == ["CDR-L1", "CDR-L2", "CDR-L3",
                                       "CDR-H1", "CDR-H2", "CDR-H3"],
                """
                the Fab's CDR chips should be the six CDRs in \
                sequence order and were \(named.map(\.label))
                """)
        for chip in named {
            #expect(!chip.residues.isEmpty,
                    """
                    \(chip.label) must carry the phrases that open it, or \
                    it is a chip that looks live and does nothing
                    """)
            #expect(chip.state.isActionable,
                    """
                    \(chip.label) names residues in this structure, so it \
                    must not be drawn pending or absent
                    """)
        }
    }

    /// **THE HEADER SAYS WHAT WAS ASKED, WHICH IS NOTHING.** A reader who
    /// sees `Fv (IMGT)` in a column with `Pfam` and `UniProt` will assume
    /// IMGT was asked; it was not, and no database GAWP can reach names a
    /// CDR.
    @Test("the header says the answer came from the sequence")
    func headerNamesItsProvenance() throws {
        let s = try Self.fixture("1n8z.cif")
        let header = try #require(
            MarginPanels.computedFamilyChips(in: s).first)
        #expect(header.source == ComputedFamilies.fv,
                """
                the row must group under the family that won and grouped \
                under \(header.source)
                """)
        #expect(header.label.contains("from the sequence"),
                """
                the header must say where the answer came from and read \
                \(header.label)
                """)
    }

    /// KRAS, the other computed family: the same row, different names.
    @Test("the G domain gets the same row under its own name")
    func gDomainRow() throws {
        let s = try Self.fixture("6oim.cif")
        let chips = MarginPanels.computedFamilyChips(in: s)
        let names = chips.filter { $0.id.contains(".") }.map(\.label)
        // **SWITCH I IS IN THE ROW NOW**, between G1 and switch II where
        // Ras numbering puts it: ANNOTATION.md §2 named it from the start
        // and nothing computed it until 2026-12-23.
        #expect(names == ["G1 box", "switch I", "switch II",
                          "G4 box", "G5 box"],
                """
                the G boxes should be chipped in sequence order and were \
                \(names)
                """)
        #expect(chips.first?.source == ComputedFamilies.gDomain,
                "the row must group under the G domain")
    }

    /// **NO SECOND HEADER FOR ONE ASSIGNMENT.** When a database wins, that
    /// database's own chip builder draws the row; this one must fall
    /// silent, or a kinase would carry a `KLIFS` header and a computed one
    /// for the same residues.
    @Test("a database's assignment gets no computed row")
    func databaseWinsSilently() throws {
        var s = try Self.fixture("1atp.cif")
        s.motifs = [10: "DFG motif", 11: "DFG motif", 12: "DFG motif"]
        s.motifSource = "KLIFS"
        #expect(MarginPanels.computedFamilyChips(in: s).isEmpty,
                "a KLIFS assignment must not also produce a computed row")
    }

    /// A structure with no assignment at all says nothing, rather than
    /// drawing a header with no rows under it.
    @Test("no assignment, no row")
    func nothingIsSilent() throws {
        let s = try Self.fixture("1ubq.cif")
        #expect(s.motifSource == nil,
                """
                ubiquitin is neither a G domain nor an Fv, so nothing \
                should have claimed it and \(s.motifSource ?? "nil") did
                """)
        #expect(MarginPanels.computedFamilyChips(in: s).isEmpty)
    }
    @Test("a family whose whole answer is sites still gets its row")
    func siteOnlyFamilyAppears() throws {
        // **THE TEST THAT FOUND TWO DEFECTS, ONE BEHIND THE OTHER.**
        //
        // A charge-relay triad is three residues that are not adjacent, so
        // `MotifRegions.split` sends all three to `sites` and leaves
        // `regions` empty — correctly: a triad is a site.
        //
        // `computedFamilyChips` read `s.motifs` alone, so it returned
        // nothing. That was fixed to read motifs merged with sites, the
        // way `SelectionEngine` has since the §2 work. **And it still
        // returned nothing**, because both readers set `motifSource` only
        // when `split.regions` was non-empty — so a site-only family was
        // selectable and nameless, and the chip's first guard failed on
        // `motifSource == nil`.
        //
        // One assumption, that a family answers in runs, in three places.
        // The engine had it right; the panel and the reader did not.
        let s = try Self.fixture("1sup.cif")
        #expect(s.motifs == nil, """
            subtilisin's triad should produce no region at all; \
            got \(s.motifs ?? [:])
            """)
        #expect(s.motifSource == ComputedFamilies.chargeRelay)

        let chips = MarginPanels.computedFamilyChips(in: s)
        let labels = chips.map(\.label)
        #expect(labels.first?.hasPrefix(ComputedFamilies.chargeRelay) == true,
                "the header row should name the source; got \(labels)")
        #expect(labels.contains(ComputedFamilies.chargeRelay), """
            no row for the triad itself; got \(labels)
            """)
        let row = chips.last { $0.label == ComputedFamilies.chargeRelay }
        let residues = row?.residues ?? []
        #expect(residues.contains { $0.contains("32") }, """
            the row should carry the residues it covers, Asp32 among them; \
            got \(residues)
            """)
    }


    /// **THE TWO FAMILIES THAT ARE SITES, NOT REGIONS.**
    ///
    /// Every family tested above answers in a run of three or more
    /// residues, so it lands in `structure.motifs` and a panel reading
    /// that alone looked complete. The charge-relay triad is three
    /// residues that are NOT adjacent and the cross-brace zinc module is
    /// eight; `MotifRegions.split` files both under `sites`. The chips
    /// read the merge — but nothing asserted it, so the coverage stopped
    /// growing exactly where the assumption starts being wrong.
    @Test("a family that lives in sites still gets its rows",
          arguments: [("6vxx.cif", "charge-relay triad", 1),
                      ("1fbv.cif", "cross-brace zinc module", 1),
                      ("1chc.cif", "cross-brace zinc module", 1)])
    func siteFamiliesGetChips(
        _ file: String, _ family: String, _ names: Int) throws {
        let s = try Self.fixture(file)
        let chips = MarginPanels.computedFamilyChips(in: s)
        #expect(!chips.isEmpty, """
            \(file) computes \(family) and the panel offered no row at \
            all, so the figure names something the margin does not
            """)
        let header = try #require(chips.first)
        #expect(header.label.hasPrefix(family), """
            the header row reads `\(header.label)` and should name \
            \(family)
            """)
        #expect(header.count == names)
        // A row per name, under the header, each selecting real residues.
        let rows = chips.dropFirst()
        #expect(rows.count == names)
        for row in rows {
            #expect(row.label == family)
            #expect((row.count ?? 0) > 0, """
                the row for \(row.label) selects no residues, so clicking \
                it does nothing
                """)
        }
    }
}

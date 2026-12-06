import Testing
import Foundation
@testable import GAWPData

/// **WHAT GETS A COLOUR, AND WHO DECIDES.**
///
/// Marc, 2026-12-05, recorded in the annotation-coverage wizard as
/// `what-gets-a-colour = regions-only` and `who-wins = specialist-wins`.
///
/// Both rules exist because of the same measurement: of the five CDD sites
/// InterPro returns for EGFR, exactly one is a contiguous stretch of chain.
/// Colour them all alike and the figure grows four stripes the fold does
/// not have; let the generic source outrank KLIFS and every kinase loses
/// its DFG motif to a label that covers it.
@Suite("regions, sites and which source wins")
struct MotifRegionsTests {

    static func kinase() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        return try StructureFile.read(contentsOf: url)
    }

    // MARK: - the split

    /// **THE A-LOOP CASE.** A run of consecutive residues keeps its colour
    /// and appears as one run, not twenty-six.
    @Test("a contiguous stretch becomes one coloured run")
    func contiguousRun() throws {
        let s = try Self.kinase()
        var assignment: [Int: String] = [:]
        for i in 40...52 { assignment[i] = "activation loop" }
        let split = MotifRegions.split(assignment, in: s)

        #expect(split.sites.isEmpty, "a 13-residue run was scattered")
        #expect(split.regions.count == 13)
        #expect(split.runs.count == 1)
        #expect(split.runs.first?.residues == 40...52)
        #expect(split.runs.first?.length == 13)
    }

    /// **THE ATP-CONTACTS CASE.** Separated residues are sites. Each one
    /// keeps the name the database gave it, so the chip can still say
    /// "ATP binding site" — it simply does not draw as a segment.
    @Test("separated residues become sites, never a stripe")
    func scatteredSites() throws {
        let s = try Self.kinase()
        // The shape InterPro actually returns: thirteen residues spread
        // across 140 positions of chain.
        let spread = [10, 11, 18, 35, 37, 58, 82, 83, 85, 133, 134, 136, 147]
        var assignment: [Int: String] = [:]
        for i in spread { assignment[i] = "ATP binding site" }
        let split = MotifRegions.split(assignment, in: s)

        #expect(split.regions.isEmpty,
                "\(split.regions.count) scattered residues were coloured")
        #expect(split.runs.isEmpty)
        #expect(split.sites.count == 13)
        #expect(split.sites[10] == "ATP binding site")
        #expect(split.sites[147] == "ATP binding site")
    }

    /// **A PAIR IS NOT A MOTIF.** Two consecutive residues are as likely to
    /// be two contacts as a segment, and `shortestRun` is 3 for that
    /// reason. The boundary is tested on both sides so a later change to
    /// the constant cannot pass silently.
    @Test("two in a row are sites and three in a row are a region")
    func theBoundary() throws {
        let s = try Self.kinase()
        #expect(MotifRegions.shortestRun == 3)

        let pair = MotifRegions.split([60: "pair", 61: "pair"], in: s)
        #expect(pair.regions.isEmpty)
        #expect(pair.sites.count == 2)

        let trio = MotifRegions.split(
            [60: "trio", 61: "trio", 62: "trio"], in: s)
        #expect(trio.sites.isEmpty)
        #expect(trio.regions.count == 3)
        #expect(trio.runs.first?.length == 3)
    }

    /// **ONE NAME CAN BE BOTH.** CDD's "active site" is a long stretch in
    /// one place and single contacts elsewhere. The long part colours and
    /// the strays become sites, under the same name, rather than the whole
    /// label being promoted or demoted together.
    @Test("one name splits into a region and its strays")
    func mixedName() throws {
        let s = try Self.kinase()
        var assignment: [Int: String] = [:]
        for i in 70...74 { assignment[i] = "active site" }
        assignment[120] = "active site"
        assignment[200] = "active site"
        let split = MotifRegions.split(assignment, in: s)

        #expect(split.regions.count == 5)
        #expect(split.sites.count == 2)
        #expect(split.sites[120] == "active site")
        #expect(split.runs.count == 1)
        #expect(split.runs.first?.residues == 70...74)
    }

    /// **A RUN NEVER CROSSES A CHAIN.** Two residues with adjacent indices
    /// can be the last of one chain and the first of the next, and a run
    /// drawn across that boundary is a stripe through empty space.
    ///
    /// Measured against the fixture's own chain boundaries rather than a
    /// hand-made structure, so the test fails if the boundary rule is
    /// dropped from the real walk.
    @Test("a run stops at the chain boundary")
    func chainBoundary() throws {
        let s = try Self.kinase()
        // Find a real boundary: the first index whose chain differs from
        // its predecessor's.
        var boundary: Int?
        for i in 1..<s.residues.count
        where s.residues[i].chainIndex != s.residues[i - 1].chainIndex {
            boundary = i
            break
        }
        let cut = try #require(boundary, "the fixture has one chain only")
        #expect(cut >= 2, "the boundary is too early to straddle")

        // Three residues in a row, straddling the boundary: two in the
        // first chain, one in the next.
        let assignment = [cut - 2: "straddle", cut - 1: "straddle",
                          cut: "straddle"]
        let split = MotifRegions.split(assignment, in: s)
        #expect(split.regions.isEmpty,
                "a run was drawn across a chain boundary")
        #expect(split.sites.count == 3)
    }

    /// An index that is not a residue of this structure is dropped. It
    /// means the caller's mapping is wrong, and carrying it would hide
    /// that behind a plausible figure.
    @Test("indices outside the structure are dropped")
    func outOfRange() throws {
        let s = try Self.kinase()
        let split = MotifRegions.split(
            [-1: "nowhere", s.residues.count: "nowhere",
             20_000: "nowhere"], in: s)
        #expect(split.isEmpty)
    }

    /// Longest first, so a legend reads from the motif covering most of
    /// the chain. Ties resolve by position then name: two loads of the
    /// same structure must produce the same legend.
    @Test("runs are ordered longest first, deterministically")
    func runOrder() throws {
        let s = try Self.kinase()
        var assignment: [Int: String] = [:]
        for i in 10...12 { assignment[i] = "short" }
        for i in 30...39 { assignment[i] = "long" }
        for i in 50...52 { assignment[i] = "also short" }
        let split = MotifRegions.split(assignment, in: s)
        #expect(split.runs.map(\.name) == ["long", "short", "also short"])

        // Same input, built in a different order: the same answer.
        var shuffled: [Int: String] = [:]
        for i in (50...52).reversed() { shuffled[i] = "also short" }
        for i in (10...12).reversed() { shuffled[i] = "short" }
        for i in (30...39).reversed() { shuffled[i] = "long" }
        #expect(MotifRegions.split(shuffled, in: s).runs == split.runs)
    }

    // MARK: - precedence

    /// **THE SPECIALIST WINS, AND THE RULE IS WRITTEN DOWN.** Before this
    /// existed the winner was whichever chip builder ran last, which is
    /// not a rule and could not be tested.
    @Test("KLIFS outranks the generic source")
    func specialistWins() {
        let klifs = MotifPrecedence.Answer(
            source: "KLIFS", assignment: [1: "DFG motif", 2: "αC helix"])
        let interpro = MotifPrecedence.Answer(
            source: "InterPro",
            assignment: Dictionary(uniqueKeysWithValues:
                (1...50).map { ($0, "activation loop (A-loop)") }))
        // The generic source covers twenty-five times as many residues and
        // still does not win.
        #expect(MotifPrecedence.best([klifs, interpro])?.source == "KLIFS")
        #expect(MotifPrecedence.best([interpro, klifs])?.source == "KLIFS")
    }

    /// An empty answer is not an answer. KLIFS returns an empty list for
    /// every structure that is not a kinase, and a win there would give
    /// the figure a legend with no rows.
    @Test("an empty assignment never wins")
    func emptyLoses() {
        let klifs = MotifPrecedence.Answer(source: "KLIFS", assignment: [:])
        let interpro = MotifPrecedence.Answer(
            source: "InterPro", assignment: [7: "G1 box"])
        #expect(MotifPrecedence.best([klifs, interpro])?.source == "InterPro")
        #expect(MotifPrecedence.best([klifs]) == nil)
        #expect(MotifPrecedence.best([]) == nil)
    }

    /// A source nobody has ranked yet still contributes rather than being
    /// dropped, and still loses to every source that is ranked.
    @Test("an unranked source ranks last but not nowhere")
    func unranked() {
        let mystery = MotifPrecedence.Answer(
            source: "SomeNewDB", assignment: [1: "a", 2: "b"])
        #expect(MotifPrecedence.best([mystery])?.source == "SomeNewDB")
        let gpcrdb = MotifPrecedence.Answer(
            source: "GPCRdb", assignment: [3: "TM3"])
        #expect(MotifPrecedence.best([mystery, gpcrdb])?.source == "GPCRdb")
        #expect(MotifPrecedence.rank("SomeNewDB")
                > MotifPrecedence.rank("InterPro"))
    }

    /// The order is a published list, not an accident of the call site.
    /// Both families that work today must outrank the generic source, or
    /// the kinase and GPCR figures change the moment it is wired in.
    @Test("the order puts both shipped specialists ahead of InterPro")
    func publishedOrder() {
        #expect(MotifPrecedence.rank("KLIFS")
                < MotifPrecedence.rank("InterPro"))
        #expect(MotifPrecedence.rank("GPCRdb")
                < MotifPrecedence.rank("InterPro"))
        #expect(MotifPrecedence.order.last == "InterPro",
                "the generic source must rank last")
    }

    // MARK: - the shipped figure

    /// **WHAT THE RULE DOES TO THE KINASE THAT ALREADY WORKS.**
    ///
    /// Measured 2026-12-05 against the recorded KLIFS pocket for 1ATP, all
    /// 85 positions: 79 residues fall in 16 runs and keep their colour, and
    /// six do not —
    ///
    ///     activation loop   2   only two of its residues are in the pocket
    ///     gatekeeper        1   it IS one residue
    ///     beta-sheet linker 2   strays beside a run of five
    ///     beta-8            1
    ///
    /// Those six become markers instead of stripes, which is the point: the
    /// gatekeeper was previously drawn as a one-residue segment holding a
    /// palette slot and a legend row of its own.
    ///
    /// This is the regression guard for the figure Marc has already
    /// approved. If a later change to `shortestRun` or to the run walk
    /// breaks the kinase up, it fails here rather than on his screen.
    /// **A SEQUENCE-COMPUTED FAMILY IS AN ANSWER, NOT A DEFAULT.**
    ///
    /// `FamilyMotifs` assigns the G boxes and the IMGT CDRs in the reader,
    /// so the structure already carries an assignment when the fetches
    /// land. Until the app put it in this set, the first database to answer
    /// overwrote it without the rule being consulted — the last writer
    /// winning, which is the thing this type exists to end. Named nowhere
    /// in `order`, it ranks after every database and ahead of nothing at
    /// all: it colours the figure when nobody else answers, and yields the
    /// moment a specialist does.
    @Test("a computed family loses to a database and wins alone")
    func computedFamilyRanksLast() {
        let computed = MotifPrecedence.Answer(
            source: ComputedFamilies.fv,
            assignment: [1: "CDR-H1", 2: "CDR-H1", 3: "CDR-H1"])
        #expect(MotifPrecedence.best([computed])?.source
                == ComputedFamilies.fv)
        let klifs = MotifPrecedence.Answer(
            source: "KLIFS", assignment: [9: "DFG motif"])
        #expect(MotifPrecedence.best([computed, klifs])?.source == "KLIFS")
        #expect(MotifPrecedence.rank(ComputedFamilies.gDomain)
                > MotifPrecedence.rank("InterPro"))
    }

    @Test("the real 1ATP pocket keeps 16 motif runs and 6 markers")
    func shippedKinaseFigure() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let s = try StructureFile.read(contentsOf:
            root.appendingPathComponent("fixtures/cif/1atp.cif"))
        let pocket = try Klifs.parsePocket(try Data(contentsOf:
            root.appendingPathComponent(
                "fixtures/recorded/klifs.residues.5902.json")))
        #expect(pocket.count == 85)
        let grouped = MotifGrouping.map(klifs: pocket, in: s, chain: "E")
        #expect(grouped.count == 85, "the pocket did not map residue for residue")

        let split = MotifRegions.split(grouped, in: s)
        #expect(split.regions.count == 79)
        #expect(split.sites.count == 6)
        #expect(split.runs.count == 16)
        // The motifs a kinase figure is read by are all still runs.
        let runNames = Set(split.runs.map(\.name))
        for expected in ["glycine-rich loop", "\u{3b1}C helix", "hinge",
                         "xDFG", "\u{3b2}3"] {
            #expect(runNames.contains(expected),
                    "\(expected) stopped being a coloured run")
        }
        // And the one-residue gatekeeper is a marker, not a stripe.
        #expect(split.sites.values.contains("gatekeeper"))
        #expect(!runNames.contains("gatekeeper"))
        // The longest run is the alpha-C helix at eleven residues.
        #expect(split.runs.first?.name == "\u{3b1}C helix")
        #expect(split.runs.first?.length == 11)
    }
}

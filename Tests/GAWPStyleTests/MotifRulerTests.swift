import Testing
import Foundation
@testable import GAWPStyle
import GAWPData
import GAWPGrammar

/// **THE MOTIFS BUTTON, AND THE KEY THAT LISTS EVERY MOTIF.**
///
/// Marc, 2026-12-04: *"add a 'Motifs' button to the left of the
/// 'Chemistry' button which loads this view and color"*, and *"all eleven
/// should be visible at all times"*.
@Suite("the ruler's Motifs button and the complete key")
struct MotifRulerTests {

    /// **TO THE LEFT OF CHEMISTRY**, which is `allCases` order, because
    /// that is what draws the row.
    ///
    /// **THE RELATIONSHIP, NOT THE POSITION.** This asserted
    /// `order.first == .motif` as well, which is a fact about the enum's
    /// front rather than about what Marc asked for — and on 2026-12-11 he
    /// asked for two more buttons *"to the left of the 'Motifs' button"*,
    /// so the position assertion failed on exactly the change it should
    /// have been indifferent to. What he asked for on 2026-12-04 was
    /// Motifs to the LEFT OF CHEMISTRY, and that is what is checked. The
    /// row's own left edge is asserted in `theLeftmostButtonIsBFactor`,
    /// where it belongs, because that is a separate instruction.
    @Test("Motifs is to the left of Chemistry")
    func motifIsFirst() {
        let order = SequenceColouring.allCases
        guard let m = order.firstIndex(of: .motif),
              let c = order.firstIndex(of: .chemistry) else {
            Issue.record("a mode is missing from the row")
            return
        }
        #expect(m < c, """
            Motifs is not to the left of Chemistry: the row reads \
            \(order.map(\.label).joined(separator: " | "))
            """)
    }

    /// **B-FACTOR IS THE ROW'S LEFT EDGE**, Marc 2026-12-11: *"Add a
    /// 'B-factor' button to the left of the new button"*, the new button
    /// being Domains, which is to the left of Motifs. Until Domains
    /// exists, B-factor is leftmost; once it does, B-factor is still
    /// leftmost and Domains sits between it and Motifs.
    @Test("B-factor is the leftmost button, and it colours the figure")
    func theLeftmostButtonIsBFactor() {
        let order = SequenceColouring.allCases
        #expect(order.first == .bfactor, """
            the row reads \(order.map(\.label).joined(separator: " | "))
            """)
        #expect(SequenceColouring.bfactor.label == "B-factor")
        // The sentence is the feature: `ColourScheme` has supported
        // `b-factor` since Phase 2, so the button is the panel catching
        // up with the command box rather than new colour maths.
        #expect(SequenceColouring.bfactor.structureStatement
                == "colour the protein by B-factor",
                "the button does not colour the figure")
        #expect(ColourScheme.supported.contains("b-factor"), """
            the row offers a B-factor button and the figure cannot be \
            coloured by B-factor, so clicking it would write a sentence \
            the renderer refuses
            """)
    }

    /// **DOMAINS BETWEEN B-FACTOR AND MOTIFS**, which is both of Marc's
    /// 2026-12-11 instructions at once: Domains *"to the left of the
    /// 'Motifs' button"* and B-factor *"to the left of the new button"*.
    @Test("Domains sits between B-factor and Motifs, and colours the figure")
    func domainsSitBetween() {
        let order = SequenceColouring.allCases
        guard let b = order.firstIndex(of: .bfactor),
              let d = order.firstIndex(of: .domain),
              let m = order.firstIndex(of: .motif) else {
            Issue.record("a mode is missing from the row")
            return
        }
        #expect(b < d && d < m, """
            the row reads \(order.map(\.label).joined(separator: " | "))
            """)
        #expect(SequenceColouring.domain.label == "Domains")
        #expect(SequenceColouring.domain.structureStatement
                == "colour the protein by domain",
                "the button does not colour the figure")
        #expect(ColourScheme.supported.contains("domain"), """
            the row offers a Domains button and the figure cannot be \
            coloured by domain, so clicking it would write a sentence the \
            renderer refuses
            """)
    }

    /// **A FAILED PFAM LOOKUP IS NOT A MISSING FEATURE.** The same claim
    /// `explanations` makes about motifs, which was found by asking for
    /// the Motifs button's own colouring on a structure KLIFS had never
    /// heard of and being told the feature did not exist.
    @Test("the domain refusal names Pfam rather than denying the feature")
    func domainExplainsItself() {
        let why = MissingInput.reason(for: "domain")
        #expect(why.contains("Pfam"), "the domain refusal: \(why)")
        #expect(why.contains("InterPro"), "the domain refusal: \(why)")
        #expect(!why.contains("not a colouring GAWP knows"),
                "the domain refusal denies the feature: \(why)")
        // And the word itself is in the list a refusal prints, which is
        // what `listsAgree` checks for every supported property.
        #expect(MissingInput.known.map { $0.lowercased() }.contains("domain"))
    }

    /// It says what it is, and it puts the FIGURE in the same scheme —
    /// which is what "loads this view and color" asks for.
    @Test("Motifs colours the structure, not only the row")
    func motifColoursTheStructure() {
        #expect(SequenceColouring.motif.label == "Motifs")
        #expect(SequenceColouring.motif.structureStatement
                == "colour the protein by motif",
                "the button does not colour the figure")
    }

    /// **ONE TABLE.** The ruler, the legend and the figure must agree
    /// about what colour a motif is. They each used to work it out, and
    /// a rule written three times is a rule that gets repaired once —
    /// the secondary-structure palettes drifted exactly this way the day
    /// before.
    @Test("the ruler's colours are the figure's colours")
    func oneTable() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1atp.cif")
        var s = try StructureFile.read(contentsOf: url)
        // A handful of real KLIFS positions, through the same mapping the
        // app uses.
        s.motifs = MotifGrouping.map(
            klifs: [KlifsPosition(label: "I.1", residue: 47),
                    KlifsPosition(label: "g.l.4", residue: 50),
                    KlifsPosition(label: "αC.28", residue: 84),
                    KlifsPosition(label: "DFG.81", residue: 184)],
            in: s, chain: "E")
        s.motifSource = "KLIFS"

        let order = ColourScheme.motifOrder(s)
        let colours = ColourScheme.motifColours(s)
        #expect(!order.isEmpty, "no motifs were ordered")
        #expect(colours.count == order.count,
                "\(colours.count) colours for \(order.count) motifs")

        let legend = try #require(ColourScheme.motifLegend(s))
        #expect(legend.entries.count == order.count,
                "the key lists \(legend.entries.count) of \(order.count)")
        for entry in legend.entries {
            let fromTable = try #require(colours[entry.label],
                                         "\(entry.label) has no colour")
            #expect(entry.colour == fromTable,
                    "the key and the table disagree about \(entry.label)")
        }
    }

    /// **EVERY ENTRY, ALWAYS.** The viewport key showed eight and wrote
    /// "+11 more — export to see them all", which is eleven colours on
    /// the figure that nothing on screen could name.
    @Test("the viewport key does not truncate")
    func keyIsComplete() throws {
        let src = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/GAWPApp/GAWPApp.swift"),
            encoding: .utf8)
        // **THE CODE, NOT THE PROSE.** The first version of this looked
        // for the sentence "more — export to see them all" and failed on
        // the comment that explains why it is gone. A source check that
        // cannot tell a comment from a statement will be satisfied by
        // deleting the explanation, which is the wrong incentive.
        #expect(!src.contains("let hidden = legend.entries.count"),
                "the viewport key still counts entries it will not draw")
        #expect(!src.contains("maximumEntries"),
                "the viewport key still caps how many entries it lists")
        #expect(src.contains("rowsPerColumn"),
                "the key is not flowed into columns, so a long one will run off the viewport")
    }
}

/// **"NO DATA FOR THIS STRUCTURE" IS NOT "NO SUCH FEATURE".**
///
/// Found on 2026-12-04 by asking for the Motifs button's own colouring on
/// a structure KLIFS has never heard of. The answer was *"is not a
/// colouring GAWP knows"*, followed by a list of fourteen properties that
/// did not include `motif` or `chemistry` — both of which work. A reader
/// whose kinase lookup had merely failed would have been told the feature
/// does not exist.
@Suite("a colouring that has no data says which data")
struct MissingColourInputTests {

    /// The grammar's own list is what the refusal prints, and both of the
    /// late arrivals were missing from it.
    @Test("every supported colouring is a name the grammar knows")
    func listsAgree() {
        for property in ColourScheme.supported {
            // `b-factor` is spelled `B-factor` in the grammar's list; the
            // comparison is on the word, not its capitals.
            let known = MissingInput.known.map { $0.lowercased() }
            #expect(known.contains(property.lowercased()),
                    "`\(property)` is supported and the refusal's list does not mention it")
        }
    }

    /// Each names what is missing rather than denying the feature.
    @Test("motif and chemistry explain themselves")
    func explanations() {
        let motif = MissingInput.reason(for: "motif")
        #expect(motif.contains("KLIFS"), "the motif refusal: \(motif)")
        #expect(motif.contains("GPCRdb"), "the motif refusal: \(motif)")
        #expect(!motif.contains("not a colouring GAWP knows"),
                "motif is still reported as an unknown property")
        let chemistry = MissingInput.reason(for: "chemistry")
        #expect(chemistry.contains("amino acids"),
                "the chemistry refusal: \(chemistry)")
        #expect(!chemistry.contains("not a colouring GAWP knows"),
                "chemistry is still reported as an unknown property")
    }

    /// And a genuine typo still gets the list, which is the whole point
    /// of keeping that branch.
    @Test("a word GAWP has never heard of still gets the list")
    func typosStillListed() {
        let unicorn = MissingInput.reason(for: "unicorn")
        #expect(unicorn.contains("not a colouring GAWP knows"))
        #expect(unicorn.contains("motif"),
                "the list offered to a typo omits a real colouring")
        #expect(unicorn.contains("chemistry"),
                "the list offered to a typo omits a real colouring")
    }
}

/// **THE HEADER MUST NOT CLAIM A COLOURING THE FIGURE DOES NOT HAVE.**
///
/// Pressing Motifs on a ubiquitin wrote `colour the protein by motif`
/// into the script — correctly, because §1 keeps the ask and the figure
/// follows if the lookup answers later — and the `in force` box then
/// stated it flatly beside a figure in one colour.
@Suite("in force says only what was drawn")
struct InForceHonestyTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try StructureFile.read(contentsOf: url)
    }

    @Test("a scheme with no data is marked, not asserted")
    func undrawableIsMarked() throws {
        let s = try Self.ubiquitin()
        var scene = SceneState()
        scene.apply(try Canon.parse("colour the protein by motif"))
        let rows = MarginState.rows(of: scene, in: s)
        let colour = try #require(rows.first { $0.label == "colour" },
                                  "no colour row at all")
        #expect(colour.detail.contains("not drawn"),
                "the header asserts a colouring the figure has not got: \(colour.detail)")
    }

    /// And one that DID draw is stated plainly — the mark must not become
    /// decoration on every row.
    @Test("a scheme with data is stated plainly")
    func drawableIsPlain() throws {
        let s = try Self.ubiquitin()
        var scene = SceneState()
        scene.apply(try Canon.parse("colour the protein by B-factor"))
        let rows = MarginState.rows(of: scene, in: s)
        let colour = try #require(rows.first { $0.label == "colour" })
        #expect(!colour.detail.contains("not drawn"),
                "B-factor is drawable and was marked anyway: \(colour.detail)")
    }

    /// With no structure open there is nothing to check against, and a
    /// header that guessed would be worse than one that does not.
    @Test("with no structure the header makes no claim either way")
    func noStructure() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("colour the protein by motif"))
        let rows = MarginState.rows(of: scene)
        let colour = rows.first { $0.label == "colour" }
        #expect(colour?.detail.contains("not drawn") == false,
                "the header guessed with nothing to check against")
    }
}

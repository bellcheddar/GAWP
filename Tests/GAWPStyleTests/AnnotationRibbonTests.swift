import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Annotation ribbon · ANNOTATION.md §9")
struct AnnotationRibbonTests {

    /// A chain with a gap in the middle, because the gap is where every
    /// interesting property lives: unobserved residues occupy a ribbon COLUMN
    /// and have no coordinates, which is the whole reason the `observed` track
    /// exists.
    static func chainWithGap() -> ChainSequence {
        var entries: [ChainSequence.Entry] = []
        // Residues 1–5, observed.
        for i in 1...5 {
            entries.append(.init(residueIndex: i - 1, oneLetter: "A",
                                 secondary: "H", isObserved: true,
                                 authorNumber: i))
        }
        // Residues 6–8, in the sequence but never observed.
        for i in 6...8 {
            entries.append(.init(residueIndex: nil, oneLetter: "G",
                                 secondary: nil, isObserved: false,
                                 authorNumber: i))
        }
        // Residues 9–12, observed again.
        for i in 9...12 {
            entries.append(.init(residueIndex: i - 4, oneLetter: "V",
                                 secondary: "E", isObserved: true,
                                 authorNumber: i))
        }
        return ChainSequence(chain: "A", residues: entries)
    }

    @Test("the ribbon is indexed by sequence position, gaps included")
    func gapsOccupyColumns() {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        #expect(r.columnCount == 12, "\(r.columnCount) columns")
        // The gap is present as columns, not skipped — otherwise the sequence
        // track and the structure would drift out of register.
        #expect(r.columns[5].isObserved == false)
        #expect(r.columns[5].residueIndex == nil)
        #expect(r.columns[5].authorNumber == 6)
        #expect(r.columns[0].secondary == "H")
        #expect(r.columns[11].secondary == "E")
    }

    /// Unobserved columns contribute NOTHING to a selection, because they have
    /// no atoms — and the count is reported separately so the interface can say
    /// "12 residues, 3 unobserved" rather than quietly losing three.
    @Test("a span across a gap selects only what exists, and says how much did not")
    func gapsAreReportedNotSwallowed() {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        let (indices, unobserved) = r.residues(in: RibbonSpan(from: 0, to: 11))
        #expect(indices.count == 9, "\(indices.count) selectable residues")
        #expect(unobserved == 3, "\(unobserved) unobserved reported")
        // A span entirely inside the gap selects nothing and says so.
        let (none, allGap) = r.residues(in: RibbonSpan(from: 5, to: 7))
        #expect(none.isEmpty)
        #expect(allGap == 3)
    }

    /// §9: "linked **bidirectionally**". A ribbon that highlights 3D on hover
    /// but does not light up when the 3D selection changes is a one-way
    /// control whose asymmetry the user finds by accident.
    @Test("the mapping works in both directions")
    func bidirectional() {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        // Ribbon → residues.
        let (forward, _) = r.residues(in: RibbonSpan(from: 0, to: 2))
        #expect(forward == [0, 1, 2])
        // Residues → ribbon.
        let back = r.columns(forResidues: Set(forward))
        #expect(back == [0, 1, 2])
        // And a round trip is stable.
        let (again, _) = r.residues(in: RibbonSpan(from: back.first!,
                                                   to: back.last!))
        #expect(again == forward)
    }

    /// A 3D selection is frequently DISCONTIGUOUS — an active site is not a
    /// range — so collapsing it to a bounding span would highlight residues
    /// that are not selected.
    @Test("a discontiguous 3D selection highlights only its own columns")
    func discontiguousSelection() {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        // Residues 0 and 8: the two ends, nothing between.
        let cols = r.columns(forResidues: [0, 8])
        #expect(cols == [0, 11], "\(cols)")
        #expect(cols.count == 2,
                "a bounding span would have highlighted 12 columns")
    }

    /// A drag runs in either direction, and a span that can be backwards means
    /// every consumer has to remember to sort it.
    @Test("a span normalises whichever way it was dragged")
    func spansNormalise() {
        #expect(RibbonSpan(from: 9, to: 2) == RibbonSpan(from: 2, to: 9))
        #expect(RibbonSpan(from: 9, to: 2).from == 2)
        #expect(RibbonSpan(from: 9, to: 2).count == 8)
        #expect(RibbonSpan(from: 4, to: 4).count == 1)
    }

    /// §9's acceptance criterion is three gestures, and they differ only in
    /// what they do with the span — which is why they are one type.
    @Test("hover changes nothing; click and drag select")
    func gestures() {
        #expect(RibbonGesture.hover(RibbonSpan(from: 0, to: 3)).mutatesState
                == false)
        #expect(RibbonGesture.click(5, .sequence).mutatesState)
        #expect(RibbonGesture.drag(RibbonSpan(from: 0, to: 3)).mutatesState)
        // A click is a one-column span, so the three share one mapping.
        #expect(RibbonGesture.click(5, .sequence).span == RibbonSpan(from: 5, to: 5))
        // A hover that wrote a script line would fill the script with noise as
        // the pointer moved.
        #expect(!RibbonGesture.hover(RibbonSpan(from: 1, to: 2)).mutatesState)
    }

    /// `INTERFACE.md` §1's invariant: a gesture that changed the scene without
    /// writing a script line would be invisible state. A drag across the ribbon
    /// must be exactly as auditable as typing the range.
    @Test("a selecting gesture compiles to a real canonical statement")
    func gestureWritesScript() throws {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        let line = try #require(
            r.statement(for: RibbonSpan(from: 0, to: 4), chain: "A"))
        #expect(line == "select residues from 1 to 5 in chain A", "\(line)")
        // And it really parses — the invariant is worthless if the line does
        // not run.
        #expect(try Canon.parse(line).render() == line)

        // A single column is a single residue.
        let one = try #require(r.statement(for: RibbonSpan(from: 0, to: 0),
                                           chain: "A"))
        #expect(one == "select residue 1 in chain A", "\(one)")
        #expect(try Canon.parse(one).render() == one)

        // A span with nothing selectable produces NO statement, rather than
        // one that would select nothing.
        #expect(r.statement(for: RibbonSpan(from: 5, to: 7), chain: "A") == nil)
    }

    /// A track that renders empty is indistinguishable from a track with
    /// nothing to show, so what a non-intrinsic track NEEDS is declared —
    /// §10's "never silently pick" applied to absence.
    @Test("tracks declare whether they are intrinsic and what they need")
    func tracksDeclareTheirSource() {
        #expect(RibbonTrack.sequence.isIntrinsic)
        #expect(RibbonTrack.secondary.isIntrinsic)
        // `observed` became `confidence` on 2026-11-24. The old track said
        // only "these residues have coordinates", which the sequence row
        // already says by dimming the letter of one that does not; the new
        // one carries the residue's mean B-factor, or its pLDDT in a
        // predicted model. Marc: "Give the coverage band some useful
        // information using text or colors, if nothing available, remove it."
        #expect(RibbonTrack.confidence.isIntrinsic)
        #expect(!RibbonTrack.conservation.isIntrinsic)
        #expect(!RibbonTrack.domains.isIntrinsic)
        for t in RibbonTrack.allCases {
            if t.isIntrinsic {
                #expect(t.requires == nil)
            } else {
                let r = try! #require(t.requires)
                #expect(r.count > 5, "\(t.rawValue): \(r)")
            }
        }
        // The ribbon reports which tracks it actually has.
        let r = AnnotationRibbon.build(Self.chainWithGap())
        // `.ruler` joined them on 2026-11-24: the author numbering is its
        // own row, because at 14 pt a row holds a letter OR a number and
        // drawing both put "40" across the top of a tyrosine.
        // `.sites` joined them when the structure began annotating itself on
        // load: disulphides, metal sites, ligand contacts, motifs, modified
        // residues and gaps, shape-coded so a colour-blind reader loses
        // nothing.
        #expect(r.availableTracks
                == [.ruler, .sequence, .secondary, .sites, .confidence])
    }

    @Test("an out-of-range span is clamped rather than crashing")
    func outOfRangeSpan() {
        let r = AnnotationRibbon.build(Self.chainWithGap())
        let (indices, _) = r.residues(in: RibbonSpan(from: -5, to: 500))
        #expect(indices.count == 9)
        let empty = AnnotationRibbon(columns: [])
        #expect(empty.residues(in: RibbonSpan(from: 0, to: 10)).indices.isEmpty)
    }
}

@Suite("the confidence row names its quantity")
struct ConfidenceLabelTests {

    /// **B-FACTOR AND pLDDT RUN OPPOSITE WAYS.**
    ///
    /// A low B-factor is a well-ordered atom; a high pLDDT is a confident
    /// prediction. Marc: "give the coverage band some useful information
    /// using text or colors, if nothing available, remove it." The row was
    /// labelled `confidence` over a band of colour, which said neither what
    /// the quantity was nor which end was good — and one label for both
    /// quantities inverts one of them.
    @Test("each quantity says which end is the good end, and they differ")
    func goodEndsDiffer() {
        let b = ConfidenceKind.bFactor
        let p = ConfidenceKind.pLDDT
        #expect(b.label == "B-factor")
        #expect(p.label == "pLDDT")
        #expect(b.goodEnd != p.goodEnd,
                "both quantities claim the same good end, so one is inverted")
        #expect(b.goodEnd.contains("low"), "a low B-factor is the ordered one")
        #expect(p.goodEnd.contains("high"),
                "a high pLDDT is the confident one")
    }

    /// The kind comes from the FILE's own claim — the reader sets
    /// `.predicted` on the ModelArchive quality categories — not from
    /// guessing at a value range, which would call a low-B crystal
    /// structure a bad prediction.
    @Test("the app reads the kind from the structure, not from the values")
    func kindComesFromTheFile() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        #expect(app.contains("s.method == .predicted ? .pLDDT : .bFactor"),
                "the confidence kind is no longer read from the file")
        #expect(app.contains("ribbon.confidenceKind.label"),
                "the row no longer names its quantity")
        // **`goodEnd` IS IN THE TOOLTIP NOW, NOT UNDER THE ROW.** Marc,
        // 2026-11-25: *"remove 'low = ordered'"*. The claim this test makes
        // is unchanged — the row must say which end is good, because
        // B-factor and pLDDT run opposite ways and a reader who has them
        // the wrong way round reads the figure backwards. What changed is
        // where it says it, and the sentence is now in `RibbonTrack.tooltip`
        // where it can be longer and say why.
        let ribbon = try AppSurfaceTests.code(
            at: "Sources/GAWPStyle/AnnotationRibbon.swift")
        #expect(ribbon.contains("LOW IS ORDERED"),
                "the B-factor row no longer says which end is good")
        #expect(ribbon.contains("HIGH IS "),
                "the pLDDT row no longer says which end is good")
        #expect(app.contains(".help(Self.tooltip(for: track, ribbon: ribbon))"),
                "the rows carry no tooltip, so nothing says what they hold")
    }
}

@Suite("the margin's annotation list is wired to the grammar")
struct MarginAnnotationTests {

    /// **A LIST YOU CANNOT CLICK IS A PICTURE OF A LIST.**
    ///
    /// `MarginView.onStatement` defaults to a closure that does nothing, so
    /// a call site that forgets it compiles, renders and silently does
    /// nothing — the shape of defect this project finds more often than any
    /// other. The app must pass the real submit.
    /// **THE ROWS MOVED TO THE LINE, AND THIS TEST FOLLOWED THEM.**
    ///
    /// It read the margin's call site for `annotations:` and
    /// `onStatement:`. The margin's sites list was deleted on 2026-11-25 and
    /// both parameters stayed, accepted by a view that read neither — so
    /// this went on passing against a wire with nothing at the far end,
    /// which is exactly the defect its own comment above describes. Found on
    /// 2026-11-26 by widening `WiringTests` to the whole app target.
    ///
    /// `Sites ▾` on the one line carries the rows now, writing the same
    /// `select …` statements through the same `submit`.
    @Test("the app hands the site rows a real statement channel")
    func sitesSubmit() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: "OverlayLineView(") else {
            Issue.record("the one line is no longer constructed here")
            return
        }
        let after = app[r.upperBound...]
        let end = after.range(of: "sites: marginAnnotations")?.upperBound
            ?? after.endIndex
        let call = String(after[..<end])
        #expect(call.contains("sites: marginAnnotations"),
                "the line is given no sites to offer")
        #expect(call.contains("onStatement: submit"),
                "the site rows are not wired to anything")
    }

    /// And only annotations that can say themselves are listed: a row the
    /// grammar would refuse is one the user can read and cannot click.
    @Test("only annotations with a parseable phrase reach the list")
    func onlyClickableRows() throws {
        let app = try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
        guard let r = app.range(of: "private var marginAnnotations:") else {
            Issue.record("the margin's annotation list is gone")
            return
        }
        let body = String(app[r.lowerBound...].prefix(700))
        #expect(body.contains("guard let phrase = a.phrase(in: s) else"),
                "a row with no phrase would render as a dead control")
    }
}

/// **THE WHOLE-CHAIN ROW**, which was removed and put back the same day.
///
/// It went out on 2026-11-25 as *"colored border above the ruler panel"* —
/// an unlabelled coloured strip above the ruler, present on a long chain and
/// absent on a short one, with nothing saying what it was. Marc had it back
/// within the hour, *"thicker, labelled and more annotated … underneath all
/// the other ruler items"*.
///
/// The tests are about the SECOND half of that instruction. A row that is
/// back but draws only what the old strip drew would satisfy nobody and
/// would look identical to a reader of the source, so each annotation he
/// asked for is asserted to be drawn rather than merely described in a
/// comment above the function. This project's commonest defect is a feature
/// that exists in prose.
@Suite("the whole-chain row is drawn, labelled and annotated")
struct ChainOverviewTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("it is a row under the tracks, not a strip above them")
    func underneath() throws {
        let src = try Self.app()
        guard let tracks = src.range(of: "ForEach(tracks, id: \\.self) { track in"),
              let overview = src.range(of: "chainOverview\n") else {
            Issue.record("the whole-chain row is gone")
            return
        }
        #expect(tracks.lowerBound < overview.lowerBound,
                "the whole-chain row is drawn before the tracks again; Marc asked for it underneath them")
    }

    @Test("it is labelled, counted and explained")
    func labelled() throws {
        let src = try Self.app()
        #expect(src.contains("Text(\"whole chain\")"),
                "the row has no label, which is what made it read as a border")
        #expect(src.contains("\\(ribbon.columns.count) residues"),
                "the row does not say how long the chain is")
        guard let r = src.range(of: "Text(\"whole chain\")") else { return }
        let block = String(src[r.lowerBound...].prefix(1400))
        #expect(block.contains(".help("),
                "the row has no tooltip")
    }

    /// Each of the five things it draws, by the call that draws it. A
    /// comment claiming a site tick is not a site tick.
    @Test("it draws the chain, the sites, the selection, the numbers and the window")
    func drawsEverything() throws {
        let src = try Self.app()
        guard let r = src.range(of: "static func drawChainOverview") else {
            Issue.record("the drawing is gone")
            return
        }
        let body = String(src[r.lowerBound...].prefix(4500))
        for (needle, what) in [
            ("c.secondary", "secondary structure as the band"),
            ("!c.isObserved", "gaps where the file places no coordinates"),
            ("c.site != nil", "a tick for every site in the chain"),
            ("for i in selected", "a mark for the selection"),
            ("c.authorNumber", "author numbers along the bottom"),
            ("window.mapFraction", "the window outlined on it"),
        ] {
            #expect(body.contains(needle), "the row no longer draws \(what)")
        }
    }

    /// **AND THE PANEL GIVES IT ROOM.** The row's own `frame(height:)` was
    /// honoured in the layout and squeezed in the draw, because the panel
    /// was pinned at ten grid units and six rows already filled it — so the
    /// residue numbers were clipped off the bottom of a band 14 pt tall
    /// instead of 32. Found by rendering it and looking at it, which is the
    /// only thing that shows a row being compressed rather than absent.
    @Test("the panel is taller when there is a whole-chain row, and only then")
    func panelHasRoom() throws {
        let src = try Self.app()
        // Whitespace collapsed: a needle carrying the indentation measures
        // the formatting, which this suite has been caught doing before.
        let flat = src.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        #expect(flat.contains("!$0.isWholeChain } == true ? 14 : 10"),
                "the panel's height no longer depends on whether a whole-chain row is drawn; either the row is squeezed or a chain that fits is paying 32 pt of viewport for a row that is not there")
    }

    /// It appears only on a chain the panel has to window. A map of the
    /// whole chain under a panel already showing the whole chain says
    /// nothing the rows above do not.
    @Test("it appears only when the panel is windowed")
    func onlyWhenWindowed() throws {
        let src = try Self.app()
        guard let r = src.range(of: "private var chainOverview: some View {") else {
            Issue.record("the whole-chain row is gone")
            return
        }
        let head = String(src[r.upperBound...].prefix(120))
        #expect(head.contains("!win.isWholeChain"),
                "the row is drawn for a chain that fits, where it repeats the rows above it")
    }
}

/// **THE WIRING MARC HAD TO REPORT TWICE.**
///
/// `DerivedAnnotations.all` ran on every load and its result reached the
/// margin's "what is here" list and the sequence panel's sites row. Both are
/// BESIDE the figure. Nothing put them ON it, and the overlay that looks
/// like it should have — `ViewportAnnotationOverlay` — draws
/// `AssertedAnnotation`, a different type carrying layer ④, the user's own
/// claims.
///
/// Every individual piece worked and was tested. What nothing asserted was
/// that the figure is one of the surfaces that shows them, which is the
/// shape of every "built but not wired" defect in this project: a feature
/// reachable from two places out of three, where the third is the one the
/// reader is looking at.
@Suite("what the file says about itself reaches the figure")
struct SiteMarkerWiringTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("the derived sites are computed once and passed to the canvas")
    func passedDown() throws {
        let src = try Self.app()
        #expect(src.contains("derivedSites = DerivedAnnotations.all(in: structure)"),
                "the derived sites are no longer computed on load")
        #expect(src.contains("sites: derivedSites"),
                "the canvas is not given the derived sites, so the figure cannot draw them — which is the gap Marc reported twice")
        // The margin reads the same list rather than deriving its own. Two
        // computations of one fact is how the margin and the figure come to
        // disagree about what is in a structure.
        #expect(!src.contains("return DerivedAnnotations.all(in: s).compactMap"),
                "the margin derives its own copy again")
    }

    @Test("the canvas draws them, and only when there are some")
    func drawn() throws {
        let src = try Self.app()
        #expect(src.contains("ViewportSiteOverlay("),
                "nothing draws the derived sites on the figure")
        guard let r = src.range(of: "ViewportSiteOverlay(") else { return }
        let before = String(src[src.index(r.lowerBound, offsetBy: -220)
                                ..< r.lowerBound])
        #expect(before.contains("!sites.isEmpty"),
                "the overlay is built for a structure with no sites, which costs a projection a frame for nothing")
        #expect(before.contains("siteMarkersVisible"),
                "the markers cannot be turned off; ANNOTATION.md §9 opens by warning about the Christmas tree")
    }

    /// **AND A CLICK GOES THROUGH THE SCRIPT.** Marc asked for the
    /// annotations to be "interactive with the structure", and §1 allows
    /// exactly one route: a click writes the sentence a user could have
    /// typed. A marker that reached into the scene would be the second
    /// route this project keeps finding.
    @Test("clicking a marker writes a select statement")
    func interactive() throws {
        let src = try Self.app()
        guard let r = src.range(of: "struct ViewportSiteOverlay") else {
            Issue.record("the overlay is gone")
            return
        }
        // **THE TYPE'S OWN EXTENT, NOT A CHARACTER WINDOW.** This was
        // `.prefix(4800)`, which is a guess about how long the overlay is:
        // the Canvas rewrite in build 71 put a longer comment at the top
        // and pushed `site.kind.glyph` past the 4,800th character, so a
        // test about what a click DOES failed on where a line sits. The
        // next type declaration is where this one ends.
        let after = src[r.upperBound...]
        let end = after.range(of: "\nstruct ")?.lowerBound ?? after.endIndex
        let body = String(src[r.lowerBound..<end])
        #expect(body.contains("onStatement(\"select \\(phrase)\")"),
                "a click on a site marker does not write a statement, so it is decoration")
        #expect(body.contains("site.phrase(in: structure)"),
                "the marker invents its own phrase instead of asking the annotation for one that can be written honestly")
        #expect(body.contains("site.kind.glyph"),
                "the marker no longer uses the sites row's own alphabet, so the two surfaces name a site differently")
    }
}

/// **THE BAND UNDER THE FIGURE AND THE FIGURE ITSELF.**
///
/// Both draw the same per-residue number. For a predicted model that number
/// is pLDDT, where 95 is as confident as a model gets; for a crystal
/// structure it is a B-factor, where 95 Å² is as mobile as an atom gets.
/// `ConfidenceKind` has carried that warning in its documentation since it
/// was written — and the row went on naming `Ramps.bFactor` outright, so the
/// App Store capture `06-predicted` shipped a deep-blue figure above a yellow
/// band, both of them drawn from pLDDT ≈ 95.
///
/// These are about the mapping, not about the view: the view now asks
/// `confidenceKind.ramp` and has no ramp of its own to get wrong.
@Suite("the confidence band is the figure's scale, not always the B-factor one")
struct ConfidenceRampTests {

    @Test("each quantity asks for the ramp the figure draws it with")
    func rampMatchesTheFigure() {
        #expect(ConfidenceKind.pLDDT.ramp == Ramps.pLDDT,
                "the row would draw pLDDT on some other scale than `colour the protein by pLDDT`, so the band and the molecule would disagree about the same residue")
        #expect(ConfidenceKind.bFactor.ramp == Ramps.bFactor,
                "the row would draw B-factor on some other scale than `colour the protein by B-factor`")
    }

    /// The defect as a number rather than as a name, so it stays caught even
    /// if the ramps are renamed or re-stopped: a confident prediction must
    /// not land on the colour a mobile atom lands on.
    @Test("a confident residue and a mobile one are not painted alike")
    func ninetyFiveReadsBothWays() {
        let predicted = ConfidenceKind.pLDDT.ramp.colour(for: 95)
        let mobile = ConfidenceKind.bFactor.ramp.colour(for: 95)
        let distance = abs(predicted.r - mobile.r) + abs(predicted.g - mobile.g)
            + abs(predicted.b - mobile.b)
        #expect(distance > 0.5,
                "pLDDT 95 draws \(predicted) and B-factor 95 draws \(mobile), which are within \(distance) of each other in sRGB — the band is reading a confident prediction as a disordered atom, which is the inversion ConfidenceKind's own documentation warns about")
    }

    /// AlphaFold's bands are the point of using them: the row has to look
    /// like every other pLDDT figure the reader has seen, which means the
    /// confident end is BLUE and the unconfident end is ORANGE.
    @Test("the confident end of pLDDT is the blue end")
    func confidentIsBlue() {
        let high = ConfidenceKind.pLDDT.ramp.colour(for: 95)
        let low = ConfidenceKind.pLDDT.ramp.colour(for: 30)
        #expect(high.b > high.r,
                "pLDDT 95 came back with more red than blue (\(high)); AlphaFold's own band for >90 is #0053D6")
        #expect(low.r > low.b,
                "pLDDT 30 came back with more blue than red (\(low)); AlphaFold's own band for <50 is #FF7D45")
    }
}

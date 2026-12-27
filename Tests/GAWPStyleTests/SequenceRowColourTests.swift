import Testing
@testable import GAWPStyle

/// **THE SEQUENCE ROW'S FIGURE COLOURS ARE PUSHED, NOT PULLED.**
///
/// Marc, 2026-11-27: *"Figure colors is not toggling the sequence ruler
/// colors"*. The mechanism was all there — a `.figure` colouring mode, a
/// per-residue palette table from the renderer, a segmented toggle — and the
/// row read the table off `CanvasWorkspace.Engine.current`, a static weak
/// var. **SwiftUI does not observe a static**, so the row re-read it only
/// when some OTHER piece of observed state happened to change, and
/// recolouring the figure left the row showing the colours of the figure
/// before it.
///
/// Measured with `GAWP_ARGV_DEBUG=1 … --run "colour the protein in red"`:
/// the canvas now pushes `25,25,25,25,25,25,25,25` (red) where it had been
/// pushing `68,69,71,72,…` (the rainbow default), and the row is driven by
/// that push.
@Suite("the sequence row follows the figure's colours")
struct SequenceRowColourTests {

    static func app() throws -> String {
        try AppSurfaceTests.code(at: "Sources/GAWPApp/GAWPApp.swift")
    }

    @Test("the row's colours arrive through observed state")
    func pushedNotPulled() throws {
        let src = try Self.app()
        // The canvas pushes on every apply, beside the renderer notices so
        // the two cannot drift apart.
        #expect(src.contains("var onRibbonColours: ([UInt8]) -> Void"),
                "the canvas has no channel for the figure's colours")
        // **ANY PUSH COUNTS, not only the one spelling.**
        //
        // This matched `onRibbonColours(engine.scene?.ribbonResidueColours`
        // alone. On 2026-12-08 the branch that runs when the structure goes
        // away — the reset link's path — pushes `onRibbonColours([])`,
        // which is the correct thing to push when there is no figure, and
        // the narrower pattern could not see it. An apply that pushes empty
        // colours is still an apply that pushed.
        let pushes = src.components(separatedBy: "onRibbonColours(").count - 1
        let applies = src.components(
            separatedBy: "onRendererNotice(engine.drainNotices())").count - 1
        #expect(pushes == applies,
                "\(applies) applies and \(pushes) pushes: an apply that does not push leaves the row stale")
        #expect(applies >= 3, "only \(applies) apply sites found")
    }

    /// **AND THE SHELL NO LONGER READS THE STATIC.** This is the assertion
    /// that would have caught the defect: the row's colours came from a
    /// place the view cannot observe.
    @Test("nothing reads the figure's colours off the engine singleton")
    func noStaticRead() throws {
        let src = try Self.app()
        #expect(!src.contains("Engine.current?.scene?.ribbonResidueColours\n"),
                "the row still pulls its colours from Engine.current")
        guard let r = src.range(of: "private var figureResidueColours") else {
            Issue.record("there is no figureResidueColours")
            return
        }
        let body = String(src[r.upperBound...].prefix(900))
        #expect(body.contains("ribbonColours"),
                "figureResidueColours does not read the pushed state")
        #expect(!body.contains("Engine.current"),
                "figureResidueColours still reads the engine singleton")
    }

    /// The two modes are two questions, not on and off, and the row must be
    /// able to answer either. A missing mode would make the toggle a switch
    /// with one position.
    @Test("both colouring modes exist and are reachable")
    func bothModes() throws {
        // Named, not counted: a `count == 2` here broke when Marc asked
        // for a third button, which is a test fighting an addition
        // rather than protecting anything.
        #expect(SequenceColouring.allCases.contains(.chemistry),
                "got \(SequenceColouring.allCases.map(\.rawValue))")
        #expect(SequenceColouring.allCases.contains(.secondary),
                "the secondary-structure mode is not offered")
        #expect(SequenceColouring.allCases.contains(.figure))
        // **AND EACH ONE SAYS WHAT IT DOES TO THE FIGURE.** The buttons
        // changed the ruler alone until 2026-12-03; `figure` is the one
        // that writes nothing, because it mirrors what the script says.
        #expect(SequenceColouring.chemistry.structureStatement
                == "colour the protein by chemistry")
        #expect(SequenceColouring.secondary.structureStatement
                == "colour the protein by secondary structure")
        #expect(SequenceColouring.figure.structureStatement == nil,
                "mirroring the figure imposed a colour on it")
        let src = try Self.app()
        // A control, not only a command-line flag: `--seqcolour` is how the
        // instrument drives it and is no use to somebody using the app.
        #expect(src.contains("sequenceColouringToggle"),
                "there is no control for the colouring mode")
        #expect(src.contains("requests.sequenceColouring"),
                "the toggle does not reach the row")
    }

    /// **THE CHIPS ARE A PULL-DOWN NOW, AND THEY ARE DELETED, NOT
    /// HIDDEN.**
    ///
    /// Marc, 2026-12-27: *"The ten chips come back after clicking the
    /// label next to the sequence ruler, let[']s remove them and make the
    /// label a pull down that exposes all ten chip functions."* They came
    /// back because the label opened a strip of the same ten chips, which
    /// is the header row he had just asked to lose, one click away.
    ///
    /// **WHAT THE PULL-DOWN OFFERS IS CHECKED BY PRESSING IT**, in
    /// `InteractionTest.theSchemeMenuCarriesEveryChip` and
    /// `theSurfaceChipShowsAndHides` — an `NSMenuItem` has no frame to
    /// click, so the items are published with the closures they run and
    /// the gate runs them. This holds the one thing a running app cannot
    /// show: that the views the chips were are GONE from the source, not
    /// merely unreferenced somewhere a later edit could draw again.
    @Test("the chip views are gone and the menu is built from the enum")
    func chipsAreAPullDown() throws {
        let src = try Self.app()
        for dead in ["var schemeStrip", "func sequenceColourChip",
                     "var surfaceChip", "var pocketChip",
                     "var densityChip", "schemesOpen"] {
            #expect(!src.contains(dead),
                    "`\(dead)` is still in GAWPApp.swift: the strip was hidden rather than removed")
        }
        // **AN ELEVENTH SCHEME MUST NOT NEED A MENU EDIT.** The seven
        // colourings are mapped from the enum, so the day a case is added
        // it is in the pull-down. A hand-written list of seven items is
        // the shape that leaves a scheme reachable from a row label and
        // from nowhere else.
        guard let r = src.range(of: "private var schemeItems") else {
            Issue.record("there is no schemeItems: nothing builds the menu")
            return
        }
        let body = String(src[r.upperBound...].prefix(6000))
        #expect(body.contains("SequenceColouring.allCases.map"),
                "the menu lists its colourings by hand, so a new case would not appear in it")
        // The three that are verbs rather than colourings, named: they
        // have no enum to come from and are the ones a hand-written list
        // loses.
        for verb in ["\"Surface\"", "\"Pocket\"", "\"Density\""] {
            #expect(body.contains(verb),
                    "the pull-down has no \(verb) item")
        }
    }
}

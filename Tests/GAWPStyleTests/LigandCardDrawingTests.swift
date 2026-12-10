import Testing
import Foundation

/// **THE LIGAND CARD'S DRAWING, ASSERTED THE ONLY WAY A VIEW CAN BE.**
///
/// `LigandCard` is one of five files in the app target that no assertion
/// named, which `SourceAssertionReachTests` reports by name on every run
/// rather than listing as an exception. Adding the contact halos to it put
/// the target's covered share under that suite's threshold, and the honest
/// way out of that is the one taken here: name the file and pin what would
/// really break, not raise the number.
///
/// Every check below is about WIRING — whether the card still asks for the
/// thing it was given — because the halo arithmetic itself is in
/// `LigandContacts`, where `LigandContactsTests` reads it against a real
/// structure without a window.
@Suite("the ligand card's drawing")
struct LigandCardDrawingTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    /// The path is spelled out rather than interpolated, because
    /// `SourceAssertionReachTests` counts a file as named when its path
    /// appears literally in a test source. An interpolated `\(name)`
    /// reads the file perfectly well and leaves the file still unnamed —
    /// which is how `LigandCard` came to be read by nothing.
    static func card() throws -> String {
        try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/LigandCard.swift"), encoding: .utf8)
    }

    /// **THE HALOS HAVE TO COME FROM OUTSIDE THE VIEW.** A card that
    /// worked out its own contacts would be a second answer to a question
    /// `Interactions` has already answered, and the two would drift.
    @Test("the card is given its halos and does not compute them")
    func halosArriveFromOutside() throws {
        let text = try Self.card()
        #expect(text.contains("var halos: [LigandContacts.Halo]"),
                "the card takes no halos, so nothing can be highlighted")
        #expect(!text.contains("Interactions.profile"),
                "the card measures geometry of its own instead of being told")
    }

    /// **ONE PLACEMENT, OR THE DRAWING AND THE CLICK DISAGREE.**
    ///
    /// The canvas, the click, the harness's published points and the hover
    /// overlay all map the layout's coordinates into the view, and a halo
    /// positioned through a different inset from the one the molecule was
    /// drawn with sits beside its atom rather than on it. The inset widens
    /// when labels are shown, so this is no longer a constant and all four
    /// must read the same property.
    @Test("every mapping into the view uses the one inset")
    func oneInset() throws {
        let text = try Self.card()
        #expect(text.contains("private var drawInset"),
                "the label room is not a single value")
        let uses = text.components(separatedBy: "inset: drawInset").count - 1
        #expect(uses == 4, """
            \(uses) of the four mappings use the shared inset; the drawing, \
            the click, the published points and the hover overlay must all \
            agree or a halo lands beside its atom
            """)
        #expect(!text.contains("inset: Self.inset)"),
                "a mapping still uses the fixed inset and will disagree")
    }

    /// **THE TOOLTIP IS THE ONLY PLACE THE DETAIL APPEARS.** Marc asked
    /// for a hover giving the interaction type and distance; a `Canvas`
    /// has no subviews to hang `.help` on, so the overlay is what makes
    /// the feature exist at all. Without it the halos are decoration.
    @Test("a hover target carries the tooltip")
    func hoverExists() throws {
        let text = try Self.card()
        #expect(text.contains("hoverTargets"),
                "there is no hover layer, so no tooltip can be shown")
        #expect(text.contains(".help(halo.tooltip)"),
                "the hover shows something other than the contact detail")
    }

    /// **THE OVERLAY MUST NOT EAT THE CLICK.** It sits above the canvas
    /// and takes the press the gesture underneath would have had, so the
    /// atom must still be selected from up there — and through the same
    /// counter, or `--ligandtest` measures a path nobody uses.
    @Test("a click on a haloed atom still selects it, and still counts")
    func overlayStillPicks() throws {
        let text = try Self.card()
        #expect(text.contains("pick(atomNamed: halo.atomName)"),
                "a click on a halo is swallowed by the overlay")
        let counted = text.components(separatedBy: "InteractionTest.ligandHits")
            .count - 1
        #expect(counted == 1, """
            the hit counter is incremented in \(counted) places; one path \
            means the harness cannot measure a route that does not count
            """)
    }

    /// **NOTHING IS DRAWN OUTSIDE THE CARD.** Nine of eighteen labels ran
    /// off the edge before this guard, and a caption sliced in half reads
    /// as a rendering fault rather than as a missing label.
    @Test("a label that will not fit is dropped, not clipped")
    func labelsStayInside() throws {
        let text = try Self.card()
        #expect(text.contains("CGRect(origin: .zero, size: size).contains(rect)"),
                "labels are not bounded by the card and can be drawn clipped")
        #expect(text.contains("labelsFit"),
                "the closed card has no way to suppress labels it has no room for")
    }
}

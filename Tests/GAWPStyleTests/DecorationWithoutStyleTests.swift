import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// **"STRAND ARROWHEADS OFF", ON A FIGURE THAT STILL HAD THEM — 2026-12-20.**
///
/// A decoration travels on the STYLE statement: `SceneRenderer` takes its
/// cartoon options from the last `show … as <polymer style>` that resolves,
/// so a decoration-only sentence carries no style, is skipped by that loop,
/// and never reaches the ribbon.
///
/// `CartoonOptionMenuTests` — "A cartoon option travels on the cartoon" —
/// has asserted that rule for every MENU sentence since the menu existed.
/// Nothing asserted it for a sentence somebody TYPES, and the CLI's
/// decoration note claimed the arrowheads were off either way. Measured:
/// `show the protein as cartoon` then `show the protein without arrows` is
/// 0 px against the figure with arrows, where the inline spelling moves
/// 46,990 px (4.26%).
@Suite("A decoration without a style reaches no ribbon")
struct DecorationWithoutStyleTests {

    /// The structural fact the note now reads: the standalone sentence has
    /// no style for the decoration to travel on.
    @Test("a decoration-only sentence names no style")
    func noStyleToTravelOn() throws {
        let alone = try Canon.parse("show the protein without arrows")
        #expect(alone.modifiers.contains { $0.kind == .withDecoration },
                "the decoration did not survive parsing")
        #expect(!alone.modifiers.contains { $0.kind == .asStyle },
                "a decoration-only sentence should name no style")

        let inline = try Canon.parse(
            "show the protein as cartoon without arrows")
        #expect(inline.modifiers.contains { $0.kind == .asStyle },
                "the inline spelling must name its style")
        #expect(inline.modifiers.contains { $0.kind == .withDecoration },
                "the inline spelling must keep its decoration")
    }

    /// **AND THE OPTIONS REALLY DIFFER.** The inline spelling turns the
    /// arrowheads off; a `RibbonOptions` built from no decorations at all —
    /// which is what the ribbon gets when the style statement carries none —
    /// keeps them on. A note that said "off" for both was describing the
    /// sentence rather than the figure.
    @Test("the inline spelling is the one that turns them off")
    func inlineTurnsThemOff() throws {
        let inline = try Canon.parse(
            "show the protein as cartoon without arrows")
        let withDecoration = RibbonOptions(decorations: inline.modifiers
            .filter { $0.kind == .withDecoration }
            .compactMap { Decoration(decorationWord: $0.canonical) })
        #expect(withDecoration.arrows == false,
                "the inline spelling did not turn the arrowheads off")

        let plain = try Canon.parse("show the protein as cartoon")
        let plainOptions = RibbonOptions(decorations: plain.modifiers
            .filter { $0.kind == .withDecoration }
            .compactMap { Decoration(decorationWord: $0.canonical) })
        #expect(plainOptions.arrows,
                "a cartoon with no decorations should keep its arrowheads")
    }

    /// The decoration word survives with its `without`, which is what the
    /// report keys on. `CommandLayer` strips `"with "` and that prefix is
    /// deliberately not a prefix of `"without "`.
    @Test("without survives the with-stripping")
    func withoutSurvives() throws {
        let st = try Canon.parse("show the protein without arrows")
        let words = st.modifiers
            .filter { $0.kind == .withDecoration }
            .map { $0.canonical.replacingOccurrences(of: "with ", with: "") }
        #expect(words.contains("without arrows"),
                "the decoration word became \(words)")
    }

    /// `Decoration` reads it as the arrowhead switch and not as a base
    /// option — a distinction this note got wrong once before, answering
    /// `without arrows` with a sentence about nucleic acid bases.
    @Test("without arrows is the arrowhead switch")
    func notABaseOption() {
        #expect(Decoration(decorationWord: "without arrows")
                == .withoutArrows,
                "without arrows is not reading as the arrowhead switch")
    }
}

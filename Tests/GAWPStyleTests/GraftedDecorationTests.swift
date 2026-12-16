// The decoration the opening default was carrying when the author's own
// line replaced it.
//
// Marc, 2026-11-29: *"all structures should be raytraced as default on
// load"*, and the sentence that asks for it is `with shadows` on the
// opening `show` line. Suppression is by verb and object, so `show the
// protein as surface` replaced that whole line and the tracing went with
// it — the figure came out flat and untraced, which is the opposite of
// the rule and is why a surface looked nothing like ChimeraX.

import Testing
import GAWPGrammar
@testable import GAWPStyle

@Suite("a default's decoration survives the line that replaced it")
struct GraftedDecorationTests {

    private func look(_ said: [String], chains: Int = 1) throws
        -> Defaults.OpeningLook {
        Defaults.scriptLines(
            chainCount: chains, isPredicted: false,
            notOverwriting: try said.map { try Canon.parse($0) })
    }

    @Test("a surface the author asked for still traces")
    func surfaceKeepsShadows() throws {
        let l = try look(["show the protein as surface"])
        #expect(l.graft["show the protein"] == ["with shadows"],
                "got \(l.graft)")
        // And the style itself is NOT grafted: the author said surface.
        #expect(!(l.graft["show the protein"] ?? []).contains {
                    $0.contains("cartoon") },
                "the author's style was overridden: \(l.graft)")
    }

    @Test("so does a cartoon the author asked for")
    func cartoonKeepsShadows() throws {
        let l = try look(["show the protein as cartoon"])
        #expect(l.graft["show the protein"] == ["with shadows"])
    }

    /// **THE CONTROL THAT MATTERS: unless instructed otherwise.**
    @Test("saying it yourself takes it back", arguments: [
        "show the protein as surface with shadows",
        "show the protein as surface without shadows",
    ])
    func authorWins(_ said: String) throws {
        let l = try look([said])
        #expect((l.graft["show the protein"] ?? []).isEmpty,
                "`\(said)` was argued with: \(l.graft)")
    }

    /// **AND NOTHING IS GRAFTED WHERE NOTHING WAS SUPPRESSED.** A script
    /// that writes no `show` for the subject gets the whole default line,
    /// decoration and all, through `emit` — grafting it as well would
    /// apply it twice.
    @Test("an unsuppressed default grafts nothing")
    func nothingSuppressed() throws {
        let l = try look(["colour the protein by chain"])
        #expect(l.graft.isEmpty, "got \(l.graft)")
        #expect(l.emit.contains { $0.contains("with shadows") },
                "the opening line should have been emitted whole: \(l.emit)")
    }

    /// A different subject is a different key and keeps its own default.
    @Test("another subject's line is not the protein's")
    func otherSubject() throws {
        let l = try look(["show the ligand as spheres"])
        #expect(l.graft["show the ligand"] == nil, "got \(l.graft)")
        #expect(l.emit.contains { $0.contains("with shadows") })
    }

    /// **A COLOUR WRITTEN AS A MODIFIER IS STILL A COLOUR WRITTEN.**
    ///
    /// Found 2026-12-16 by reading a figure's provenance back out of the
    /// PNG and comparing it with the script on disk. Written:
    ///
    ///     load 1ubq
    ///     hide water
    ///     show the protein as cartoon in deep blue
    ///     export at 1200x900 as png
    ///
    /// Embedded: the same, plus `colour the protein by rainbow` after the
    /// load. The suppression key is `verb + object`, so the author's
    /// `show … in deep blue` did not match the `colour` default, which was
    /// emitted in front of their line and immediately overridden by it. A
    /// reviewer reading that provenance is told the author asked for a
    /// rainbow, and they asked for the opposite.
    ///
    /// Measured before it was changed: the same script exported at
    /// `nature-double` before and after differs by 11 bytes of 14,004,900,
    /// each by 1 — inside the measured run-to-run wobble. The line did
    /// nothing, which is what made it noise rather than a figure.
    @Test("an author's colour modifier suppresses the colour default",
          arguments: ["show the protein as cartoon in deep blue",
                      "show the protein as surface in firebrick",
                      "show the protein as cartoon by B-factor"])
    func colourModifierSuppresses(_ said: String) throws {
        let l = try look([said])
        let why = "\(said) states a colour and the default was emitted "
            + "anyway: \(l.emit) — it lands in front of the author's line "
            + "and is overridden by it"
        #expect(!l.emit.contains { $0.hasPrefix("colour the protein") },
                "\(why)")
    }

    /// **THE CONTROL.** An author who states no colour must still get one,
    /// or this suppression has quietly removed the default that Marc's
    /// ruling of 2026-11-20 put there — a single chain gets a
    /// position-in-chain ramp like every other viewer gives you.
    @Test("an author who states no colour still gets the ramp")
    func noColourKeepsTheDefault() throws {
        let l = try look(["show the protein as cartoon"])
        let gone = "the ramp was suppressed with nothing to replace it: "
            + "\(l.emit)"
        #expect(l.emit.contains("colour the protein by rainbow"), "\(gone)")
    }

    /// And a colour on ANOTHER subject is not this subject's colour.
    @Test("colouring the ligand does not colour the protein")
    func otherSubjectsColour() throws {
        let l = try look(["show the ligand as sticks in firebrick"])
        let why = "a colour on the ligand suppressed the protein's ramp: "
            + "\(l.emit)"
        #expect(l.emit.contains("colour the protein by rainbow"), "\(why)")
    }
}

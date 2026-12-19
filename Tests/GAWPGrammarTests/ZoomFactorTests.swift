// ZoomFactorTests.swift — the spellings of a relative zoom, and what stays refused.
import Testing
@testable import GAWPGrammar

/// **THE ONE RELATIVE CAMERA STATEMENT GAWP CAN SAY.**
///
/// `Errors.relativeCameraMove` states the principle this relaxes: camera
/// statements are absolute "because a figure's script has to reproduce the
/// figure, and a relative step only means something if you know where the
/// camera already was". In a script you do know — everything above the line
/// runs first — so a factor reproduces exactly. Marc ruled on 2026-12-19
/// that `zoom in` resolves rather than refuses.
@Suite("a relative zoom is a factor")
struct ZoomFactorTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("every spelling of closer is the same factor", arguments: [
        "zoom in", "zoom closer", "zoom nearer", "move closer", "get closer",
    ])
    func closer(_ said: String) throws {
        let got = try render(said)
        #expect(got == "zoom the view by 0.8", "\(said) → \(got)")
    }

    /// **OUT IS ×1.25, THE EXACT INVERSE.** `Vocab.zoomStep` records why:
    /// ×1.2 would leave in-then-out at 0.96 of where it started. The number
    /// is asserted here as well as measured on a camera in
    /// `RelativeZoomExecutionTests`, because this is the one a reader of the
    /// script sees.
    @Test("every spelling of further is the inverse factor", arguments: [
        "zoom out", "zoom further", "zoom farther", "zoom back", "zoom away",
        "move further", "get further",
    ])
    func further(_ said: String) throws {
        let got = try render(said)
        #expect(got == "zoom the view by 1.25", "\(said) → \(got)")
    }

    /// **`a bit` IS A SMALLER DEFINITE FACTOR — A TENTH, NOT A FIFTH.**
    ///
    /// Marc's ruling of 2026-12-18 says exactly that: *"`a bit` is a smaller
    /// definite factor, not a vague one"*. **I built it as the same factor
    /// first**, with a comment arguing that a second step size was a
    /// decision nobody had made — while the row recording his answer was
    /// already in `GRAMMAR.md`. Reading the row is what caught it, and this
    /// is the assertion that keeps the two steps apart.
    @Test("a softener is a smaller step, not the same one", arguments: [
        ("zoom in a bit", "zoom the view by 0.9"),
        ("zoom in a little", "zoom the view by 0.9"),
        ("zoom in slightly", "zoom the view by 0.9"),
        ("zoom out a bit", "zoom the view by 1.1111"),
    ])
    func softenerIsASmallerStep(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
        let plain = try render(String(said.split(separator: " ")[0...1]
                                        .joined(separator: " ")))
        #expect(got != plain,
                "`\(said)` took the same step as its plain form: \(got)")
    }

    /// **AND THE SMALL STEP'S INVERSE IS EXACT TOO**, which is why factors
    /// render to four decimals rather than two. 1/0.9 is 1.1111…, and at two
    /// decimals `zoom in a bit` then `zoom out a bit` would drift by the
    /// same mechanism that choosing 1.25 over 1.2 was about.
    @Test("the small step cancels as exactly as the big one")
    func smallStepCancels() throws {
        let inward = try render("zoom in a bit")
        let outward = try render("zoom out a bit")
        let f = Double(inward.split(separator: " ").last!)!
        let g = Double(outward.split(separator: " ").last!)!
        #expect(abs(f * g - 1) < 0.0001,
                "a bit in and a bit out must cancel: \(f) × \(g) = \(f * g)")
    }

    @Test("the supplied factor is reported to the user")
    func theNote() throws {
        let inward = try Canon.parse("zoom in")
        #expect(inward.supplied.contains { $0.contains("a fifth closer") },
                "no note on `zoom in`: \(inward.supplied)")
        let outward = try Canon.parse("zoom out")
        #expect(outward.supplied.contains { $0.contains("a fifth further") },
                "no note on `zoom out`: \(outward.supplied)")
        // Said outright, nothing was supplied, so there is nothing to report.
        let explicit = try Canon.parse("zoom the view by 0.8")
        #expect(explicit.supplied.isEmpty,
                "an explicit factor needs no note: \(explicit.supplied)")
    }

    /// **`zoom in on X` NAMES WHAT TO FRAME.** It is not a step at all, and
    /// before the rule read it the sentence rendered `look at in on the
    /// ligand` — a thing called "in on the ligand", which is the exact
    /// failure `relativeCameraMove`'s comment calls worse than a refusal.
    @Test("framing survives, and is not a step", arguments: [
        ("zoom in on the ligand", "look at the ligand"),
        ("zoom ATP", "look at ATP"),
        ("zoom the ligand", "look at the ligand"),
    ])
    func framingIsNotAStep(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// A unit is REFUSED rather than ignored: `zoom the view by 5 angstroms`
    /// is a sentence somebody will type meaning five closer, and reading it
    /// as five TIMES closer would be a wrong figure rather than an error.
    @Test("a factor with a unit is refused", arguments: [
        "zoom the view by 5 angstroms", "zoom the view by 5 Å",
    ])
    func unitIsRefused(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    @Test("a factor outside the range is refused", arguments: [
        "zoom the view by 0", "zoom the view by 2000",
    ])
    func rangeIsChecked(_ said: String) {
        #expect(throws: GrammarError.self) { try Canon.parse(said) }
    }

    /// The absolute form, and the camera sentences that share this clause,
    /// must read back exactly as before — the `by` branch sits in front of
    /// them and a new branch at the top of a switch is the classic way to
    /// shadow the ones below.
    @Test("the other camera sentences are untouched", arguments: [
        "zoom the view to 32 angstroms", "clip the view to 12 angstroms",
        "pan the view to 1 2 3", "spin the view about y",
        "look along the y axis",
    ])
    func controls(_ said: String) throws {
        let got = try render(said)
        #expect(got == said, "\(said) → \(got)")
    }
}

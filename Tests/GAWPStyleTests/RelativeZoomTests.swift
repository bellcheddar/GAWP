import Testing
@testable import GAWPGrammar
@testable import GAWPStyle

/// **`zoom in` MEANS A FIFTH CLOSER — Marc's ruling of 2026-11-27.**
///
/// The words were refused by name until today, and the refusal was honest:
/// GAWP's camera sentences are absolute so that a script reproduces its
/// figure, and `zoom in` has no size until somebody chooses one. Marc chose
/// 20%, the step a trackpad pinch feels like.
///
/// The resolution happens in `CommandLayer`, against the camera as it is
/// now, and what goes into the script is the ABSOLUTE sentence. So the
/// language gained a relative word without the file format gaining one,
/// which is the whole reason the question had to be asked rather than
/// guessed.
@Suite("zoom in and zoom out")
struct RelativeZoomTests {

    @Test("`zoom in` is a fifth closer, written absolutely")
    func inIsAFifthCloser() {
        let echo = CommandLayer.compile("zoom in", cameraDistance: 40)
        #expect(echo.problem == nil)
        #expect(echo.lines == ["zoom the view to 32 angstroms"],
                "got \(echo.lines)")
    }

    @Test("`zoom out` is the exact inverse, so in and out cancel")
    func outInvertsIn() {
        // **NOT 1.2.** "A fifth further" taken literally is ×1.2, and
        // ×0.8 then ×1.2 leaves the camera at 0.96 of where it started: a
        // figure that drifts every time somebody changes their mind. ×1.25
        // is the inverse of ×0.8 and the difference is invisible.
        let out = CommandLayer.compile("zoom out", cameraDistance: 32)
        #expect(out.lines == ["zoom the view to 40 angstroms"],
                "got \(out.lines)")
        // In, then out, from a distance that is not a round number.
        let start = 37.5
        let a = CommandLayer.relativeZoom("zoom in", from: start)
        let back = CommandLayer.relativeZoom("zoom out", from: start * 0.8)
        #expect(a == "zoom the view to 30 angstroms", "got \(a ?? "nil")")
        #expect(back == "zoom the view to 37.5 angstroms",
                "got \(back ?? "nil")")
    }

    @Test("every spelling of closer and further resolves")
    func theSpellings() {
        for word in ["in", "closer", "nearer"] {
            #expect(CommandLayer.relativeZoom("zoom \(word)", from: 10)
                        == "zoom the view to 8 angstroms",
                    "`zoom \(word)` did not mean closer")
        }
        for word in ["out", "further", "farther", "back", "away"] {
            #expect(CommandLayer.relativeZoom("zoom \(word)", from: 8)
                        == "zoom the view to 10 angstroms",
                    "`zoom \(word)` did not mean further")
        }
        // `move closer` is English for a zoom; `move in` is not — `move` is
        // a pan verb, and `pan left` has no agreed step size yet.
        #expect(CommandLayer.relativeZoom("move closer", from: 10)
                    == "zoom the view to 8 angstroms")
        #expect(CommandLayer.relativeZoom("move in", from: 10) == nil)
    }

    /// **WITH NO CAMERA THE WORDS STAY REFUSED**, which is what keeps a
    /// `.gawp` FILE absolute. A file has no "where the camera was", so a
    /// relative line in one cannot be reproduced — and the parser, which is
    /// what reads a file, never learned the words at all.
    @Test("no camera, no meaning — and a script file is still refused")
    func noCameraNoMeaning() {
        #expect(CommandLayer.relativeZoom("zoom in", from: nil) == nil)
        #expect(CommandLayer.relativeZoom("zoom in", from: 0) == nil)
        let echo = CommandLayer.compile("zoom in")
        #expect(echo.lines.isEmpty,
                "with no camera `zoom in` produced \(echo.lines)")
        #expect(echo.problem != nil)
        // The parser's own refusal is untouched: this is the one that a
        // script file hits.
        #expect(throws: GrammarError.self) { try Canon.parse("zoom in") }
    }

    @Test("the absolute form and the other zoom still mean what they did")
    func nothingElseMoved() {
        // `zoom <object>` is `look at <object>` — every other viewer's
        // meaning of the word, and not a relative move.
        #expect(CommandLayer.relativeZoom("zoom ATP", from: 40) == nil)
        #expect(CommandLayer.relativeZoom(
            "zoom the view to 19.8 angstroms", from: 40) == nil)
        let framed = CommandLayer.compile("zoom the ligand",
                                          known: ["the ligand"],
                                          cameraDistance: 40)
        #expect(framed.lines == ["look at the ligand"], "got \(framed.lines)")
    }

    @Test("a resolved zoom is a canonical statement that round-trips")
    func itRoundTrips() {
        // The point of resolving here rather than inventing a statement
        // kind: what reaches the script is ordinary GAWP, so it reloads.
        for d in [12.0, 19.84, 100.0, 7.3] {
            for word in ["zoom in", "zoom out"] {
                guard let line = CommandLayer.relativeZoom(word, from: d)
                else {
                    Issue.record("`\(word)` at \(d) resolved to nothing")
                    continue
                }
                guard let st = try? Canon.parse(line) else {
                    Issue.record("`\(line)` does not parse")
                    continue
                }
                #expect(st.render() == line,
                        "`\(line)` rendered back as \(st.render())")
            }
        }
    }
}

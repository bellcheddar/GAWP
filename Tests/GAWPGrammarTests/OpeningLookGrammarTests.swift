import Testing
@testable import GAWPGrammar

/// The spellings of `use the opening look`, 2027-01-01.
///
/// Until then nothing went back. ChimeraX's “preset original” and PyMOL's
/// `preset.default` were refused with a message that said so, and “restore
/// the original look” was read as `use the original look` — a style sheet
/// nobody has, which the CLI answered NOT FOUND.
@Suite("the opening look, as three programs and a person say it")
struct OpeningLookGrammarTests {

    @Test("going back", arguments: [
        "use the opening look", "restore the original look",
        "reset the look", "reset the display",
        "go back to the default look", "apply the original look",
        "revert to the initial appearance", "bring back the original look",
        "reset the representation", "return to the default style",
        "preset original", "preset.default",
    ])
    func goesBack(_ said: String) throws {
        #expect(try Canon.parse(said).render() == "use the opening look")
    }

    /// A camera is not a look, a sheet somebody named is still a sheet,
    /// and a selection is neither.
    @Test("and what is not the opening look is not made it", arguments: [
        ("reset the view", "look at atoms"),
        ("reset", "look at atoms"),
        ("use the default style", "use the default style"),
        ("restore the default style", "use the default style"),
        ("use the press style", "use the press style"),
        ("restore the front view", "use the front view"),
        ("reset the selection", "select nothing"),
        ("look at the ligand", "look at the ligand"),
    ])
    func leftAlone(_ pair: (String, String)) throws {
        #expect(try Canon.parse(pair.0).render() == pair.1)
    }

    /// The other presets are the other program's own looks, and the
    /// refusal now names the sentence that does go back.
    @Test("another program's other presets are still declined", arguments: [
        "preset sticks", "preset.simple",
    ])
    func stillDeclined(_ said: String) {
        do {
            let st = try Canon.parse(said)
            Issue.record("\(said) was read as \(st.render())")
        } catch {
            #expect("\(error)".contains("use the opening look"),
                    "the refusal does not name the sentence: \(error)")
        }
    }
}

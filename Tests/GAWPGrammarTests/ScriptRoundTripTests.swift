import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Task 1.8 — byte-identical save/load/save")
struct ScriptRoundTripTests {

    /// **Every save/load/save added one newline.**
    ///
    /// `"a\nb\n".components(separatedBy: "\n")` is `["a", "b", ""]`, and that
    /// final empty string became a `.blank` line — which `text` then
    /// re-emitted with a terminator of its own. Ten saves, ten blank lines.
    ///
    /// Task 1.8's acceptance is exactly "byte-identical save/load/save", and
    /// it had been quietly false for any file ending in a newline, which is
    /// every file.
    @Test("a script survives three round trips unchanged")
    func threeRoundTrips() throws {
        let source = """
            # gawp 0.1 · locale en-GB
            load 1ubq
            show the protein as cartoon

            colour the protein in deep blue
            """
        let once = try Script.parse(source).text
        let twice = try Script.parse(once).text
        let thrice = try Script.parse(twice).text
        #expect(once == twice, "first and second differ")
        #expect(twice == thrice, "second and third differ")
    }

    /// **Trailing blank lines are normalised away, and that is the stable
    /// choice.**
    ///
    /// `text` joins its lines without a terminator, so a trailing blank line
    /// has no representation it can survive: written out, the next parse
    /// cannot tell it from the file's own newline. Dropping exactly one made
    /// the first round trip right and the second wrong.
    ///
    /// §1 makes the SCRIPT the state, and trailing whitespace is not state.
    @Test("trailing blanks normalise, and stay normalised")
    func trailingBlanksNormalise() throws {
        for suffix in ["", "\n", "\n\n", "\n\n\n"] {
            let source = "load 1ubq\nshow the protein as cartoon" + suffix
            let once = try Script.parse(source).text
            #expect(once.hasSuffix("cartoon"),
                    "\(suffix.debugDescription): \(once.debugDescription)")
            #expect(try Script.parse(once).text == once,
                    "not stable for \(suffix.debugDescription)")
        }
    }

    /// A file with no terminating newline at all round-trips too — some
    /// editors write them that way.
    @Test("a file with no final newline is stable")
    func noFinalNewline() throws {
        let source = "load 1ubq\nshow the protein as cartoon"
        let once = try Script.parse(source).text
        #expect(try Script.parse(once).text == once, "\(once.debugDescription)")
    }

    /// Blank lines in the MIDDLE are structure, not noise: they separate a
    /// script into stanzas and must not be collapsed.
    @Test("interior blank lines are preserved")
    func interiorBlanksPreserved() throws {
        let source = "load 1ubq\n\n\nshow the protein as cartoon\n"
        let text = try Script.parse(source).text
        #expect(text.contains("\n\n\n"),
                "two blank lines were collapsed: \(text.debugDescription)")
    }
}

import Testing
import Foundation
@testable import GAWPGrammar

@Suite("Version stamping · LLM.md §7")
struct StampTests {

    @Test("the rendered stamp is §7's format exactly")
    func format() {
        let s = ScriptStamp(version: "0.1", locale: .enGB,
                            authoredWith: "gawp_qwen3-1.7b_250k_r1")
        #expect(s.render()
                == "# gawp 0.1 · locale en-GB · authored with gawp_qwen3-1.7b_250k_r1")
    }

    /// THE POINT OF THE STAMP, from §7: "Tier 1 replay is deterministic
    /// forever; Tier 2 authoring is not. The stamp makes that distinction
    /// auditable." So the ABSENCE of a model is a positive claim — this script
    /// can be replayed byte-identically for ever — and not a missing field.
    @Test("no model named is a claim of determinism, not an omission")
    func absenceIsAClaim() {
        let hand = ScriptStamp(locale: .enGB)
        #expect(hand.render() == "# gawp 0.1 · locale en-GB")
        #expect(hand.isDeterministicReplay)

        let authored = ScriptStamp(locale: .enGB, authoredWith: "gawp_x_y_r1")
        #expect(!authored.isDeterministicReplay)
    }

    @Test("a stamp round-trips through parse and render")
    func roundTrip() {
        for model in [nil, "gawp_qwen3-1.7b_250k_r2"] as [String?] {
            for locale in ScriptLocale.allCases {
                let s = ScriptStamp(locale: locale, authoredWith: model)
                let back = try! #require(ScriptStamp.parse(s.render()))
                #expect(back == s, "\(s.render()) did not round-trip")
            }
        }
    }

    /// Tolerant on input, exact on output: a header somebody hand-edited is
    /// still a header, but `render()` always emits §7's form.
    @Test("a hand-edited header still parses")
    func tolerantParsing() {
        let variants = [
            "#gawp 0.1 · locale en-US · authored with m_1",
            "#   gawp 0.1   ·   locale en-US   ·   authored with m_1",
            "# GAWP 0.1 · locale en-US · authored with m_1",
        ]
        for v in variants {
            let s = try! #require(ScriptStamp.parse(v), "\(v) did not parse")
            #expect(s.locale == .enUS)
            #expect(s.authoredWith == "m_1")
            // Output is normalised regardless of how it came in.
            #expect(s.render()
                    == "# gawp 0.1 · locale en-US · authored with m_1")
        }
    }

    @Test("an ordinary comment is not mistaken for a stamp")
    func notAStamp() {
        #expect(ScriptStamp.parse("# the ligand pocket figure") == nil)
        #expect(ScriptStamp.parse("show the protein as cartoon") == nil)
        #expect(ScriptStamp.parse("# locale en-GB") == nil)
        // "gawpish" is not "gawp <version>".
        #expect(ScriptStamp.parse("# gawpish notes") == nil)
    }

    @Test("a script reads its own stamp")
    func scriptStamp() throws {
        let text = """
            # gawp 0.1 · locale en-GB · authored with gawp_qwen3-1.7b_250k_r2
            # the ATP pocket
            show the protein as cartoon
            show ATP as sticks with yellow carbons
            """
        let script = try Script.parse(text)
        let s = try #require(script.stamp)
        #expect(s.authoredWith == "gawp_qwen3-1.7b_250k_r2")
        #expect(!s.isDeterministicReplay)
        #expect(script.statements.count == 2)
    }

    /// A `# gawp ...` line written AFTER the first statement is a comment, not
    /// a header. Otherwise a stray line in the middle of a file could silently
    /// re-describe the provenance of everything above it.
    @Test("only a leading comment can be the stamp")
    func stampMustLead() throws {
        let text = """
            show the protein as cartoon
            # gawp 0.1 · locale en-GB · authored with sneaky_model
            show ATP as sticks
            """
        let script = try Script.parse(text)
        #expect(script.stamp == nil)
    }

    /// Task 3.12's acceptance criterion: the §7 format present in EVERY
    /// authored file. Stamping cannot be something a caller remembers to do,
    /// so it is applied on write and replaces whatever was there.
    @Test("stamping is idempotent and replaces an existing stamp")
    func stampingIsIdempotent() throws {
        let text = """
            # gawp 0.1 · locale en-GB
            show the protein as cartoon
            """
        let script = try Script.parse(text)
        let once = script.stamped(
            ScriptStamp(locale: .enGB, authoredWith: "model_a"))
        let twice = once.stamped(
            ScriptStamp(locale: .enGB, authoredWith: "model_a"))
        #expect(once.text == twice.text, "stamping twice changed the file")
        // Exactly one stamp line, not two.
        let stampLines = once.text.components(separatedBy: "\n")
            .filter { ScriptStamp.parse($0) != nil }
        #expect(stampLines.count == 1, "\(stampLines.count) stamp lines")
        #expect(once.stamp?.authoredWith == "model_a")

        // Re-stamping with a different model replaces, never appends.
        let reStamped = once.stamped(
            ScriptStamp(locale: .enGB, authoredWith: "model_b"))
        #expect(reStamped.stamp?.authoredWith == "model_b")
        #expect(reStamped.text.components(separatedBy: "\n")
            .filter { ScriptStamp.parse($0) != nil }.count == 1)
    }

    @Test("a stamped script still round-trips its statements")
    func stampedScriptStillParses() throws {
        let text = """
            show the protein as cartoon in light grey, 60% transparent
            show ATP as sticks with yellow carbons
            """
        let script = try Script.parse(text)
        let out = script.stampedText(authoredWith: "gawp_qwen3-1.7b_250k_r2")
        #expect(out.hasPrefix("# gawp 0.1 · locale en-GB · authored with "))
        // Re-parsing the stamped text gives back the same statements.
        let again = try Script.parse(out)
        #expect(again.statements.map { $0.render() }
                == script.statements.map { $0.render() })
        #expect(again.stamp?.authoredWith == "gawp_qwen3-1.7b_250k_r2")
    }

    /// The stamp's locale is what a reader sees, so it governs the script.
    @Test("the stamp's locale governs rendering")
    func localeFollowsStamp() throws {
        let script = try Script.parse("colour the protein in light grey")
        let us = script.stampedText(locale: .enUS)
        #expect(us.contains("locale en-US"))
        #expect(us.contains("color"), "\(us)")
        #expect(us.contains("gray"), "\(us)")
    }
}

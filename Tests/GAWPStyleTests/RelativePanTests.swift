import Testing
import simd
@testable import GAWPGrammar
@testable import GAWPStyle

/// **`pan left` — THE STEP THAT HAD NO RULING.**
///
/// `relativeZoom`'s own comment recorded the gap: *"`move in` is not here:
/// `move` is a pan verb, and `pan left` has no agreed step — that question
/// is still open."* `V1_3.md` §3 says the same. Closed on 2026-11-28 on
/// Marc's *"complete the list"*, following his ruling for `zoom in`: a
/// fifth.
///
/// A fifth of the VISIBLE HEIGHT, so a left pan and an up pan move the
/// figure the same number of ångströms. Using the width for the horizontal
/// pair would make them differ by the aspect ratio of whatever window
/// happened to be open, which is not a property a keyboard step should have.
@Suite("a relative pan is a fifth of the view")
struct RelativePanTests {

    private let target = SIMD3<Float>(10, 20, 30)
    private let right = SIMD3<Float>(1, 0, 0)
    private let up = SIMD3<Float>(0, 1, 0)
    /// A camera 50 Å away at GAWP's default field of view gives roughly
    /// this; the exact number does not matter, only that the step scales
    /// with it.
    private let halfHeight: Float = 25

    private func pan(_ text: String) -> String? {
        CommandLayer.relativePan(text, target: target, right: right,
                                 up: up, halfHeight: halfHeight)
    }

    /// **A FIFTH OF THE HEIGHT, MEASURED.** 2 · 25 · 0.2 = 10 Å.
    @Test("the step is a fifth of the visible height")
    func theStep() throws {
        let said = try #require(pan("pan left"))
        #expect(said == "pan the view to 0 20 30", "\(said)")
        let right = try #require(pan("pan right"))
        #expect(right == "pan the view to 20 20 30", "\(right)")
    }

    /// **LEFT AND UP MOVE BY THE SAME AMOUNT**, which is the whole reason
    /// the height was chosen over the width.
    @Test("a vertical pan moves as far as a horizontal one")
    func verticalMatchesHorizontal() throws {
        let l = try #require(pan("pan left"))
        let u = try #require(pan("pan up"))
        // Left moved x by 10; up must move y by 10.
        #expect(l.contains("to 0 20 30"), "\(l)")
        #expect(u.contains("to 10 30 30"), "\(u)")
    }

    /// Every spelling a person uses for it.
    @Test("move, shift and scroll mean pan")
    func theSpellings() throws {
        for verb in ["pan", "move", "shift", "scroll"] {
            let said = try #require(pan("\(verb) left"),
                                    "`\(verb) left` was not read as a pan")
            #expect(said == "pan the view to 0 20 30", "\(said)")
        }
    }

    /// **AND THE SENTENCE IT PRODUCES IS CANONICAL GAWP.** A relative step
    /// that resolved into something the parser refuses would be worse than
    /// refusing the step.
    @Test("what it writes parses and renders as itself")
    func theResultIsCanonical() throws {
        for text in ["pan left", "pan right", "pan up", "pan down"] {
            let said = try #require(pan(text))
            let st = try Canon.parse(said)
            #expect(st.render() == said,
                    "`\(text)` wrote `\(said)`, which GAWP writes \(st.render())")
        }
    }

    /// **A STATEMENT IS NOT A STEP.** `pan the view to 1 2 3` is already a
    /// sentence and must pass through untouched, or a script's own camera
    /// line would be rewritten every time it was read.
    @Test("an absolute pan statement is left alone")
    func absoluteStatementsAreUntouched() {
        #expect(pan("pan the view to 1 2 3") == nil)
        #expect(pan("pan") == nil)
        #expect(pan("pan sideways") == nil)
        #expect(pan("zoom in") == nil)
    }

    /// **NO CAMERA, NO STEP.** The same rule `zoom in` follows: a relative
    /// step has nothing to be relative to in a file, so it stays refused
    /// and reaches the model.
    @Test("without a camera there is no step")
    func noCameraNoStep() {
        #expect(CommandLayer.relativePan("pan left", target: target,
                                         right: right, up: up,
                                         halfHeight: 0) == nil)
    }
}

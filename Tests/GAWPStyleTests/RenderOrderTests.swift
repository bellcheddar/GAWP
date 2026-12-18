import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("The same script must give the same figure")
struct RenderOrderTests {

    /// **IDENTICAL SCRIPT, DIFFERENT PIXELS, THREE RUNS TO THREE.**
    ///
    /// The render loops iterated `colourSchemes` in DICTIONARY order and a
    /// later entry overwrites an earlier one. Swift seeds its hasher per
    /// process, so with two overlapping subjects — the `by chain` default on
    /// `the protein`, and the script's own `colour everything by charge` —
    /// the winner changed between runs.
    ///
    /// §1 makes the script the state and §6 promises replay gives an
    /// identical figure. A coin flip between two colourings voids both, and
    /// it is the worst class of defect this project can carry: every other
    /// bug is at least the same every time.
    @Test("two overlapping colour schemes resolve the same way every time")
    func overlappingSchemesAreStable() throws {
        var seen: Set<String> = []
        for _ in 0..<40 {
            var scene = SceneState()
            scene.apply(try Canon.parse("colour the protein by chain"))
            scene.apply(try Canon.parse("colour everything by charge"))
            let order = scene.inOrder(scene.colourSchemes, .colourSchemes)
                .map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            seen.insert(order)
        }
        #expect(seen.count == 1, "order varied across runs: \(seen)")
        // And the LAST statement wins, which alphabetical order would not
        // give: "atoms" sorts before "the protein".
        //
        // `everything` canonicalises to `atoms`, which is the point of
        // making it a SYNONYM: in the phrase table it came back as the
        // singular `colour atom by charge`, ungrammatical and not §5's
        // spelling.
        var scene = SceneState()
        scene.apply(try Canon.parse("colour the protein by chain"))
        scene.apply(try Canon.parse("colour everything by charge"))
        let last = scene.inOrder(scene.colourSchemes, .colourSchemes).last
        #expect(last?.key == "atoms",
                "the script's last statement did not win: \(last?.key ?? "nil")")
    }

    /// The order is the order the user WROTE, so reversing the script
    /// reverses the winner. Alphabetical order cannot do this, which is why
    /// sorting by key was not enough even though it was deterministic.
    @Test("reversing the script reverses which colour wins")
    func scriptOrderDecides() throws {
        var a = SceneState()
        a.apply(try Canon.parse("colour everything by charge"))
        a.apply(try Canon.parse("colour the protein by chain"))
        #expect(a.inOrder(a.colourSchemes, .colourSchemes).last?.key == "the protein")

        var b = SceneState()
        b.apply(try Canon.parse("colour the protein by chain"))
        b.apply(try Canon.parse("colour everything by charge"))
        #expect(b.inOrder(b.colourSchemes, .colourSchemes).last?.key == "atoms")
    }

    /// **A `show` BEFORE A `colour` DECIDED WHICH COLOUR WON.**
    ///
    /// Every script the two tests above use is colour statements and
    /// nothing else, so a subject's first mention and its last colouring
    /// are the same statement and `assertionOrder` cannot be caught out.
    /// Real scripts say `show the protein as cartoon` first, and that
    /// claims `the protein`'s number for the whole session: a later
    /// `colour the protein in blue` then paints BEFORE an earlier
    /// `colour atoms in red`, and the figure comes out red.
    ///
    /// Measured in the app, not argued: `gawp-cli run` on this very script
    /// drew a red cartoon, and the same script with `hide atoms` in front
    /// drew a blue one — because the hide gave `atoms` the lower number and
    /// the accident fell the other way.
    ///
    /// SceneRenderer already learned this for visibility and says so in a
    /// comment: "My first two attempts used `assertionOrder`, which records
    /// a subject's FIRST mention". The visibility loop was changed to walk
    /// the script; the colour loops were left on `assertionOrder`.
    @Test("a show before a colour does not decide which colour wins")
    func aShowDoesNotClaimTheColourOrder() throws {
        var s = SceneState()
        s.apply(try Canon.parse("show the protein as cartoon"))
        s.apply(try Canon.parse("colour atoms in red"))
        s.apply(try Canon.parse("colour the protein in blue"))
        let last = s.inOrder(s.colours, .colours).last
        #expect(last?.key == "the protein",
                "the last colour statement did not win: \(last?.key ?? "nil")")

        // The reverse, so this fails for its own reason rather than for a
        // fixed answer: red is written last and red must win.
        var t = SceneState()
        t.apply(try Canon.parse("show the protein as cartoon"))
        t.apply(try Canon.parse("colour the protein in blue"))
        t.apply(try Canon.parse("colour atoms in red"))
        #expect(t.inOrder(t.colours, .colours).last?.key == "atoms",
                "reversed, the last colour statement did not win")
    }

    /// A LATER MENTION BY ANOTHER VERB MUST NOT MOVE A COLOUR EITHER.
    ///
    /// Ordering by a subject's LAST mention instead of its first is the
    /// obvious repair and is also wrong: `show atoms as spheres` after both
    /// colours would push `atoms` past `the protein` and bring the red back.
    /// What decides a colour's position is the last statement that SET THAT
    /// COLOUR, which is why the fix stamps each dictionary on write.
    @Test("a show after a colour does not move it either")
    func aLaterShowDoesNotMoveAColour() throws {
        var s = SceneState()
        s.apply(try Canon.parse("colour atoms in red"))
        s.apply(try Canon.parse("colour the protein in blue"))
        s.apply(try Canon.parse("show atoms as spheres"))
        let last = s.inOrder(s.colours, .colours).last
        #expect(last?.key == "the protein",
                "a later show moved the colour order: \(last?.key ?? "nil")")
    }

    /// Every dictionary the renderer walks has to go through `inOrder`, or
    /// the same non-determinism comes back on a different field. Two of them
    /// had already been patched with an ALPHABETICAL sort, which hid the
    /// problem on those fields while leaving it wrong.
    @Test("no render loop iterates a scene dictionary unordered")
    func everyRenderLoopIsOrdered() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        for file in ["Sources/GAWPRender/SceneRenderer.swift",
                     "Sources/gawp-cli/ExecuteScript.swift"] {
            let src = try String(
                contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            // Strip comments so the explanations above do not match.
            let code = src.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces)
                              .hasPrefix("//") }
                .joined(separator: "\n")
            for field in ["colourSchemes", "colours", "carbonColour",
                          "transparency", "carve"] {
                let bad = "in scene.\(field) {"
                #expect(!code.contains(bad),
                        "\(file) iterates \(field) unordered")
                let alpha = "scene.\(field).sorted(by: { $0.key < $1.key })"
                #expect(!code.contains(alpha),
                        "\(file) sorts \(field) alphabetically, not by script order")
            }
        }
    }
}

@Suite("A hide that failed is the worst one to drop")
struct HideHonestyTests {

    /// **`hide the catalytic triad` said nothing and hid nothing.**
    ///
    /// A failed `colour` is at least visible — the thing is the wrong colour.
    /// A failed `hide` leaves the figure showing exactly what the user asked
    /// to remove, and there is nothing in the image to notice. A reviewer
    /// sees waters in a binding-site figure the author believed were gone.
    ///
    /// INTERFACE.md §0 lists that silence as PyMOL tell 7, and `hide` is
    /// where it costs most.
    @Test("the render path reports a hide that resolved nothing")
    func failedHideIsLoud() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPRender/SceneRenderer.swift"), encoding: .utf8)
        #expect(src.contains("HID NOTHING"),
                "a hide that resolves nothing is silent again")
        // And the count travels with the success case, so a resolvable
        // selection matching nothing is reported as a number rather than as
        // an error — `hide water` belongs in a script run over many
        // structures and some have no waters.
        #expect(src.contains("hide      \\(key) → \\(n) atoms"),
                "the hide report lost its count")
    }

    /// My first version printed "matched 0 atoms" on its own line, which then
    /// sat beside the existing bare `hide water` — two lines half
    /// contradicting each other about one statement.
    @Test("one line per hide, not two")
    func oneLinePerHide() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPRender/SceneRenderer.swift"), encoding: .utf8)
        let code = src.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(!code.contains("matched 0 atoms"),
                "the duplicate zero-match line is back")
    }
}

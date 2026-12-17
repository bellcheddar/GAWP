import Testing
import Foundation
@testable import GAWPStyle
@testable import GAWPGrammar

/// **CONCEPT D's CENTRE-OF-ROTATION ROW, as the sentence it writes.**
///
/// Marc chose concept D on 2026-12-17; the decision sheet's answer to his
/// ⌃-drag example put the re-centre on the double-tap and left the drag as
/// free XY, because snapping the pivot at drag start *"is a jump at exactly
/// the moment the hand expects continuity"*.
@Suite("what a double-tap on an atom writes")
struct PivotRecentreTests {

    @Test("the sentence parses and canonicalises to itself")
    func itParses() throws {
        let line = PivotRecentre.sentence(x: 12.5, y: 3, z: -4.25)
        #expect(line == "pan the view to 12.5 3 -4.3")
        let st = try Canon.parse(line)
        #expect(st.verb == .pan)
        // **THE WHOLE REASON THE FORMATTER IS ONE DECIMAL.** §1 makes the
        // script the state, so a line the app writes must say what the
        // camera did. This is the assertion that found the drag's mismatch.
        #expect(st.render() == line, "it does not canonicalise to itself")
    }

    /// **EVERY VALUE, not one.** A formatter that round-tripped the one
    /// coordinate in the test above and rounded the next one differently
    /// would be the threshold defect this repository keeps finding.
    @Test("it canonicalises to itself at every coordinate")
    func roundTripsEverywhere() throws {
        let values: [Float] = [0, -0, 0.04, -0.04, 0.05, -0.05, 0.06, -0.06,
                               1, -1, 9.95, -9.95, 12.5, -4.25,
                               150.75, -150.75, 999.94, -999.94]
        for v in values {
            let line = PivotRecentre.sentence(x: v, y: -v, z: v / 3)
            let back = try Canon.parse(line).render()
            let drift = "`\(line)` reads back as `\(back)`, so the script "
                + "card says something the camera did not do"
            #expect(back == line, "\(drift)")
        }
    }

    /// **AND THE DRAG'S OWN FORMATTER DOES NOT, which is older than this
    /// file and is pinned rather than fixed.**
    ///
    /// `CommandLayer.coordinate` emits two decimals and `pan the view to`
    /// parses to one, so every dragged pan GAWP has written says something
    /// up to 0.05 Å away from where the camera went. `coordinate`'s own
    /// comment calls two decimals *"the same two-decimal form the drag's own
    /// sentence uses"*; `CommandLayer.angstroms`, three lines below it, is
    /// one decimal and is documented as *"the same shape the camera's own
    /// sentences use"*. One of the two disagrees with the parser.
    ///
    /// Not fixed here: changing it changes every dragged pan in every
    /// existing script and the frozen records that carry them, which is
    /// Marc's call about existing figures. This test fails the day somebody
    /// changes `coordinate` — which is the right moment to decide — and
    /// fails equally if somebody "fixes" `PivotRecentre` back to two
    /// decimals to match it.
    @Test("the drag's two-decimal pan does not round-trip, and is pinned")
    func theDragsFormatterIsPinned() throws {
        let twoDecimals = "pan the view to \(CommandLayer.coordinate(-4.25)) "
            + "0 0"
        let changed = "`CommandLayer.coordinate` is no longer two decimals "
            + "— decide whether the drag should round-trip now"
        #expect(twoDecimals == "pan the view to -4.25 0 0", "\(changed)")
        let back = try Canon.parse(twoDecimals).render()
        #expect(back == "pan the view to -4.3 0 0",
                "the parser's precision for `pan the view to` changed")
        #expect(back != twoDecimals,
                "the drag round-trips now, so delete this test")
        // And the gesture added today does not share the fault.
        let mine = PivotRecentre.sentence(x: -4.25, y: 0, z: 0)
        #expect(try Canon.parse(mine).render() == mine)
    }

    /// **`pan`, NEVER `look at`.** `look at` re-frames — it moves the target
    /// AND the distance, so the molecule changes size. A centre of rotation
    /// is the target alone. Answering a re-centre by zooming is the kind of
    /// almost-right that is worse than nothing.
    @Test("it re-centres rather than re-framing")
    func notALookAt() throws {
        let line = PivotRecentre.sentence(x: 1, y: 2, z: 3)
        #expect(!line.contains("look at"), "a re-centre became a re-frame")
        #expect(try Canon.parse(line).verb == .pan)
        #expect(try Canon.parse(line).verb != .lookAt)
    }

    /// **NO `-0`, WHICH IS A REAL FLOAT AND READS AS A TYPO.** An atom at
    /// x = −0.01 is at the origin to one decimal, and `pan the view to -0 0
    /// 0` in the margin looks like a bug in GAWP rather than a coordinate.
    @Test("a negative zero is written as zero")
    func noNegativeZero() {
        for v in [Float(-0.0), -0.01, -0.04, -0.001] {
            let line = PivotRecentre.sentence(x: v, y: v, z: v)
            #expect(!line.contains("-0 ") && !line.hasSuffix("-0"),
                    "`\(line)` has a negative zero in it")
        }
    }

    /// Every coordinate a real structure can carry still parses — a format
    /// that produced `1e-05` or `-0.00` would write a line the grammar
    /// refuses, from a gesture, with nothing on screen to say why.
    @Test("every coordinate a structure can carry still parses")
    func everyCoordinateParses() {
        let values: [Float] = [0, -0, 0.001, -0.001, 0.005, -0.005,
                               1, -1, 9.995, -9.995, 150.75, -150.75,
                               999.99, -999.99]
        for x in values {
            let line = PivotRecentre.sentence(x: x, y: -x, z: x / 2)
            let dead = "a double-tap would write `\(line)`, which the "
                + "grammar refuses"
            #expect((try? Canon.parse(line)) != nil, "\(dead)")
        }
    }

    /// **A DOUBLE-TAP ON THE BACKGROUND NAMES NOTHING.** Inventing a target
    /// — the molecule's centre, say — would move the view in answer to a
    /// gesture that picked no atom.
    @Test("a double-tap on nothing writes nothing")
    func backgroundWritesNothing() {
        #expect(PivotRecentre.sentence(atom: nil, x: 1, y: 2, z: 3) == nil)
        #expect(PivotRecentre.sentence(atom: 7, x: 1, y: 2, z: 3)
                == "pan the view to 1 2 3")
    }

}

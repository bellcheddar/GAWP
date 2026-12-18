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

    /// **AND NOW THE DRAG'S OWN FORMATTER DOES TOO.** Marc's ruling of
    /// 2026-12-18, `round-the-drag`.
    ///
    /// `CommandLayer.coordinate` emitted two decimals while `pan the view
    /// to` parses one, so every pan written through it said something up to
    /// 0.05 Å away from where the camera went — §1's "the script is the
    /// state", broken on the gesture people use most.
    ///
    /// The test that stood here pinned the mismatch and was written to fail
    /// in EITHER direction, so the formatter could not be changed quietly;
    /// its own message read *"the drag round-trips now, so delete this
    /// test"*. This is that deletion, replaced by the assertion the old one
    /// was waiting for.
    @Test("the drag's pan round-trips, at every coordinate the old one broke")
    func theDragsFormatterRoundTrips() throws {
        // -4.25 is the value the decision card was written around: two
        // decimals in, `-4.3` back, and the pair that proved the gap.
        for v in [Float(-4.25), 12.5, 0.05, -0.05, 9.95, -9.95,
                  150.75, -150.75, 0.04, -0.04] {
            let line = "pan the view to \(CommandLayer.coordinate(v)) 0 0"
            let back = try Canon.parse(line).render()
            #expect(back == line,
                    "`\(line)` reads back as `\(back)`, so the card says something the camera did not do")
        }
    }

    /// **THE TWO CAMERA FORMATTERS WRITE THE SAME SHAPE — one decimal at
    /// most — which is what their comments always claimed and what only one
    /// of them did.**
    ///
    /// Not the same STRING. `coordinate` takes a `Float` and `angstroms` a
    /// `Double`, and at a tie they part company honestly: `Float(9.95) * 10`
    /// is exactly `99.5` and rounds away from zero to `10`, while the same
    /// value widened to `Double` is `99.4999…` and gives `9.9`. Both are one
    /// decimal and both round-trip; asserting they agree character for
    /// character would be testing binary floating point, not the figure.
    @Test("both camera formatters write at most one decimal")
    func bothFormattersWriteOneDecimal() {
        for v in [Float(-4.25), 12.5, 0.05, 9.95, -150.75, 3, -0.04] {
            for written in [CommandLayer.coordinate(v),
                            CommandLayer.angstroms(Double(v))] {
                let decimals = written.split(separator: ".").count == 2
                    ? written.split(separator: ".")[1].count : 0
                #expect(decimals <= 1,
                        "`\(written)` carries \(decimals) decimals, and the grammar keeps one")
            }
        }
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

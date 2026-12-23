import Testing
import Foundation
import GAWPGrammar
import GAWPStyle

/// The navigation panel's sliders, against the grammar that has to take them.
///
/// **WHY THESE SIT BESIDE THE PANEL'S OWN SUITE.** `GAWPStyleTests` already
/// depends on `GAWPGrammar`, so the panel's table and the parser that has to
/// accept it are checked in one place — and a slider is only as good as the
/// sentence it emits. A control whose template parses at its default
/// and fails at one end of its travel is a defect that appears when someone
/// drags it to the end, which is the first thing anyone does with a slider.
@Suite("The navigation panel's sliders say things GAWP takes")
struct NavigationControlTests {

    /// **EVERY VALUE, NOT A SAMPLE.** The ranges are small enough to walk
    /// whole — 73 steps for a roll, 79 for a zoom — so there is no reason to
    /// spot-check. A negative value is the case that would break first:
    /// `pan the view to -30 0 0` has a minus sign where the grammar expects
    /// a number to start.
    @Test("every value of every slider parses")
    func everyValueParses() throws {
        var checked = 0
        for (action, c) in NavigationPanel.controls {
            for v in c.values {
                let said = c.sentence(at: v)
                #expect(throws: Never.self,
                        "\(action) at \(c.readout(at: v)) says '\(said)', which GAWP refuses") {
                    try Canon.parse(said)
                }
                checked += 1
            }
        }
        #expect(checked > 300,
                "only \(checked) values walked; the six controls carry far more than that")
    }

    /// **AND THE ENDS AND THE DEFAULT, NAMED.** `everyValueParses` would
    /// catch these, but it would report "one of 418 values" and this names
    /// which. The default matters on its own: it is the sentence the panel
    /// writes if someone opens a row and drags nothing.
    @Test("each slider's two ends and its resting value parse")
    func endsParse() throws {
        for (action, c) in NavigationPanel.controls {
            for (what, v) in [("lowest", c.lowest), ("highest", c.highest),
                              ("start", c.start)] {
                let said = c.sentence(at: v)
                #expect(throws: Never.self,
                        "\(action) at its \(what) says '\(said)'") {
                    try Canon.parse(said)
                }
            }
        }
    }

    /// **THE READOUT AND THE SENTENCE AGREE.** Two spellings of one number
    /// is how a panel starts lying: the slider says 45° and the margin
    /// records 44.99999. Both come from `number(_:)`, and this holds that
    /// they do rather than trusting that they do.
    @Test("the readout's number is the sentence's number")
    func readoutMatchesSentence() {
        for (action, c) in NavigationPanel.controls {
            for v in c.values {
                let n = c.number(v)
                #expect(c.readout(at: v) == n + c.unit, "\(action) readout")
                #expect(c.sentence(at: v).contains(n),
                        "\(action): '\(c.sentence(at: v))' does not contain \(n)")
            }
        }
    }

    /// **A SLIDER BELONGS TO A BINDING THAT EXISTS.** The controls are keyed
    /// by action name, and a rename in `NavigationBindings` would silently
    /// orphan one: the row would lose its slider and nothing would say so.
    @Test("every control names a live binding")
    func controlsAreReachable() {
        // The rows the panel actually draws, on either device — which is a
        // stronger claim than "the binding exists": a control on a row no
        // device shows is a control nobody can reach.
        let live = Set(NavigationPanel.viewRows(on: .trackpad).map(\.name))
            .union(NavigationPanel.viewRows(on: .mouse).map(\.name))
        let orphans = NavigationPanel.controls.keys.filter { !live.contains($0) }
        let note = "controls for actions no binding has: \(orphans.sorted()) — renaming a binding orphans its slider silently"
        #expect(orphans.isEmpty, "\(note)")
    }
}

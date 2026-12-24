import Testing
import Foundation
import GAWPGrammar
import GAWPStyle
import simd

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

    /// **A CAMERA FOR THE TESTS, DELIBERATELY ORBITED.**
    ///
    /// Three of the six controls name an axis of the CANVAS now, so their
    /// sentence depends on where the camera is and these tests have to
    /// supply one. It is orbited on purpose: with a basis aligned to the
    /// file's axes, the world-space behaviour this change removed would
    /// pass every test here by coincidence.
    ///
    /// The target is 6XOX's measured centre — 208.9 Å from the world
    /// origin, the structure whose pan slider threw the molecule out of
    /// frame at its RESTING value.
    static let basis = NavigationPanel.ViewBasis(
        target: SIMD3<Float>(113.4, 117.1, 130.6),
        right: SIMD3<Float>(0.6, 0.8, 0),
        up: SIMD3<Float>(-0.48, 0.36, 0.8),
        forward: SIMD3<Float>(0.64, -0.48, 0.6),
        forwardPhrase: "about the axis 0.640 -0.480 0.600")

    /// Every control's sentence, with a camera where one is needed. Fails
    /// rather than skipping if a control returns nothing: a slider that
    /// cannot say anything even with a basis in hand is the defect this
    /// suite exists to catch.
    private func said(_ c: NavigationPanel.Control, at v: Double,
                      _ action: String) throws -> String {
        try #require(c.sentence(at: v, basis: Self.basis),
                     "\(action) wrote no sentence at \(c.readout(at: v))")
    }

    /// **EVERY VALUE, NOT A SAMPLE.** The ranges are small enough to walk
    /// whole — 73 steps for a roll, 79 for a zoom — so there is no reason to
    /// spot-check. A negative value is the case that would break first:
    /// `pan the view to -30 0 0` has a minus sign where the grammar expects
    /// a number to start.
    @Test("every value of every slider parses")
    func everyValueParses() throws {
        var checked = 0
        for (action, cs) in NavigationPanel.controls {
            for c in cs {
                for v in c.values {
                    let line = try said(c, at: v, action)
                    #expect(throws: Never.self,
                            "\(action) at \(c.readout(at: v)) says '\(line)', which GAWP refuses") {
                        try Canon.parse(line)
                    }
                    checked += 1
                }
            }
        }
        // Was 300 for six controls; the translate row carries three now.
        #expect(checked > 400,
                "only \(checked) values walked; the controls carry far more than that")
    }

    /// **AND THE ENDS AND THE DEFAULT, NAMED.** `everyValueParses` would
    /// catch these, but it would report "one of 418 values" and this names
    /// which. The default matters on its own: it is the sentence the panel
    /// writes if someone opens a row and drags nothing.
    @Test("each slider's two ends and its resting value parse")
    func endsParse() throws {
        for (action, cs) in NavigationPanel.controls {
            for c in cs {
                for (what, v) in [("lowest", c.lowest), ("highest", c.highest),
                                  ("start", c.start)] {
                    let line = try said(c, at: v, action)
                    #expect(throws: Never.self,
                            "\(action) at its \(what) says '\(line)'") {
                        try Canon.parse(line)
                    }
                }
            }
        }
    }

    /// **THE READOUT AND THE SENTENCE AGREE.** Two spellings of one number
    /// is how a panel starts lying: the slider says 45° and the margin
    /// records 44.99999. Both come from `number(_:)`, and this holds that
    /// they do rather than trusting that they do.
    @Test("the readout's number is the sentence's number")
    func readoutMatchesSentence() throws {
        for (action, cs) in NavigationPanel.controls {
            for c in cs {
                // **ONLY THE FIXED CONTROLS, and the reason is the point of
                // the change.** A pan slider reading `12 Å` writes
                // `pan the view to 121.6 126.7 130.6`: the readout is an
                // offset along the canvas and the sentence is a position in
                // the file, so the digits CANNOT match and a test that
                // demanded they did would be asserting the old defect. What
                // replaces it for those three is
                // `ViewAxisPanTests.noDiagonal`, which checks the distance
                // moved is the number on the slider.
                guard c.motion == .fixed else { continue }
                for v in c.values {
                    let n = c.number(v)
                    let line = try said(c, at: v, action)
                    #expect(c.readout(at: v) == n + c.unit, "\(action) readout")
                    #expect(line.contains(n),
                            "\(action): '\(line)' does not contain \(n)")
                }
            }
        }
    }

    /// **AND THE OFFSET A PAN SLIDER PROMISES IS THE DISTANCE IT MOVES.**
    ///
    /// The readout test above cannot speak for the three camera-relative
    /// controls, so this is their half of it: the slider says 12 Å, and the
    /// target it writes is 12 Å from the one it started at. Without this,
    /// dropping the number on the floor entirely would pass the suite.
    @Test("a pan slider moves the distance its readout claims")
    func panMovesWhatItSays() throws {
        for (action, cs) in NavigationPanel.controls {
            for c in cs {
                guard case .pan = c.motion else { continue }
                for v in c.values {
                    let line = try said(c, at: v, action)
                    let n = line.split(separator: " ").compactMap { Float($0) }
                    #expect(n.count == 3, "three coordinates in '\(line)'")
                    guard n.count == 3 else { continue }
                    let moved = simd_length(SIMD3(n[0], n[1], n[2])
                                            - Self.basis.target)
                    let want = Float(abs(c.snapped(v)))
                    #expect(abs(moved - want) < 0.2,
                            "\(action) \(c.label) says \(c.readout(at: v)) and moved \(moved) Å")
                }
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

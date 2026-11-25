// ChromePaletteTests.swift — Fable step 6's colour rule.
import Testing
import Foundation
@testable import GAWPStyle

@Suite("chrome is monochrome plus one accent")
struct ChromePaletteTests {

    /// **COLOUR MUST DO ONE JOB.** Fable: "if chrome uses hues that are
    /// also in the data palette, the user cannot tell interface state from
    /// data. Chrome should be monochrome plus one system accent, with the
    /// data palette reserved for the molecule."
    ///
    /// The risk is concrete and it is in the sequence panel: the selection
    /// band is drawn in the accent, directly over a row whose cells carry
    /// the molecule's own colours. A chrome colour that reads as a residue
    /// colour there would make the panel lie about what is selected.
    ///
    /// This was true when it was written and nothing held it that way.
    @Test("every chrome surface is grey, in both themes")
    func chromeIsGrey() {
        for theme in [Theme.dark, Theme.light] {
            for (name, c) in [
                ("viewportGround", theme.viewportGround),
                ("chromeGround", theme.chromeGround),
                ("glass", theme.glass),
                ("chip", theme.chip),
                ("border", theme.border),
                ("text", theme.text),
                ("secondaryText", theme.secondaryText),
            ] {
                // Grey is r == g == b. A tolerance, because these come
                // through OKLab and back and need not land on exact
                // integers.
                let span = max(c.r, c.g, c.b) - min(c.r, c.g, c.b)
                #expect(span < 0.02,
                        "\(name) is not grey: r \(c.r), g \(c.g), b \(c.b)")
            }
        }
    }

    /// And exactly two coloured roles, each meaning something the molecule
    /// never means: `accent` is "this is selected", `warning` is "this is
    /// a claim about the model". A third would be a hue with no job.
    @Test("the accent and the warning are distinguishable from each other")
    func twoRolesTwoHues() {
        for theme in [Theme.dark, Theme.light] {
            let a = theme.accent, w = theme.warning
            let d = abs(a.r - w.r) + abs(a.g - w.g) + abs(a.b - w.b)
            #expect(d > 0.25,
                    "the accent and the warning are nearly the same colour")
        }
    }
}

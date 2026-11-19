import Testing
import Foundation
@testable import GAWPStyle

@Suite("light grey is a colour")
struct GreyColourTests {

    /// **`colour wild type in light grey` did nothing**, and then rendered
    /// GREEN.
    ///
    /// Two faults, one behind the other. `ColourParser` had no case for a
    /// STEP on grey — grey is not a hue, so `light grey` threw — and the
    /// scene's colour loop matched names against `Palette.all`, which holds
    /// the twelve hues × five steps and nothing else, so every grey, `white`,
    /// `black` and hex silently did nothing.
    ///
    /// It was invisible because the fallback colour is already grey: the
    /// figure looked right while the statement did nothing. A `white` figure
    /// would have looked grey too.
    @Test("a step on grey parses")
    func stepGreyParses() throws {
        for (phrase, expected) in [("pale grey", Float(0.90)),
                                   ("light grey", 0.80),
                                   ("deep grey", 0.30),
                                   ("dark grey", 0.20)] {
            let c = try ColourParser.parse(phrase)
            #expect(abs(c.L - expected) < 0.02,
                    "\(phrase): L = \(c.L), expected \(expected)")
            // And it is actually grey, not a desaturated hue.
            #expect(c.C < 0.02, "\(phrase) has chroma \(c.C)")
        }
    }

    /// `gray` spells the same colour. The project writes en-GB, and a user
    /// typing the other spelling should not get a different answer or an
    /// error.
    @Test("the American spelling works")
    func americanSpelling() throws {
        let a = try ColourParser.parse("light grey")
        let b = try ColourParser.parse("light gray")
        #expect(a == b, "\(a.L) vs \(b.L)")
    }

    /// `grey N%` is `STYLE.md` §11's own form and still works — the step
    /// form is an addition, not a replacement.
    @Test("the percentage form is unchanged")
    func percentageFormUnchanged() throws {
        let c = try ColourParser.parse("grey 80%")
        let s = try ColourParser.parse("light grey")
        #expect(abs(c.L - s.L) < 0.001, "\(c.L) vs \(s.L)")
        #expect(try ColourParser.parse("grey").L > 0.4, "bare grey is mid")
    }

    /// An unknown colour still throws rather than resolving to something
    /// plausible — the point of a closed vocabulary.
    @Test("an unknown colour is still refused")
    func unknownStillThrows() {
        #expect(throws: ColourError.self) {
            _ = try ColourParser.parse("burnt sienna")
        }
        #expect(throws: ColourError.self) {
            _ = try ColourParser.parse("light burnt sienna")
        }
    }
}

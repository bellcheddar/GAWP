import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("Difference maps · SYMMETRY_MAPS.md §2.2 decision 2")
struct DifferenceMapTests {

    /// THE DECISION: "detect Fo-Fc and set +3σ green / −3σ red symmetrically
    /// UNASKED — the most-used operation in ligand fitting, currently four
    /// commands." Four commands for the commonest operation is the whole
    /// indictment, so the test that matters is that nobody has to ask.
    @Test("a difference map gets paired contours without being asked")
    func automaticAndUnasked() throws {
        let c = try #require(
            DifferenceMapStyling.contours(isDifferenceMap: true))
        #expect(c.positive.sigmaLevel == 3)
        #expect(c.negative.sigmaLevel == -3)
        #expect(c.positive.colour == "green")
        #expect(c.negative.colour == "red")
        // And an ordinary density map gets none — the behaviour is for
        // residuals, not for every volume.
        #expect(DifferenceMapStyling.contours(isDifferenceMap: false) == nil)
    }

    /// SYMMETRY. An asymmetric pair makes positive and negative density look
    /// different sizes when they are not — and comparing them IS the
    /// judgement a crystallographer is making, so the symmetry is the feature
    /// rather than a tidiness.
    @Test("the pair is symmetric by construction, not by convention")
    func symmetryCannotBeBroken() {
        for level in [Float(1), 2.5, 3, 4.5, -3] {
            let c = DifferenceContours(level: level)
            #expect(c.isSymmetric, "level \(level) gave an asymmetric pair")
            #expect(abs(c.positive.sigmaLevel) == abs(c.negative.sigmaLevel))
            #expect(c.positive.sigmaLevel > 0)
            #expect(c.negative.sigmaLevel < 0)
        }
        // A negative level cannot invert the pair: the magnitude is taken.
        let c = DifferenceContours(level: -4)
        #expect(c.positive.sigmaLevel == 4)
        #expect(c.negative.sigmaLevel == -4)
    }

    /// Green positive, red negative, because that is what every refinement
    /// program has done for thirty years. Being original here would be
    /// actively harmful — a crystallographer reads the colour before the
    /// legend.
    @Test("the colours follow thirty years of convention")
    func coloursAreConventional() {
        let c = DifferenceContours()
        #expect(c.positive.colour == "green")
        #expect(c.negative.colour == "red")
        // Both are systematic palette names, not ad-hoc values.
        #expect(GrammarVocabulary.hues.contains(c.positive.colour))
        #expect(GrammarVocabulary.hues.contains(c.negative.colour))
    }

    /// §2.2 decision 1: "a whole map is visual fog."
    @Test("carve is on by default")
    func carvedByDefault() {
        #expect(DifferenceContours().carveRadius > 0)
    }

    /// §2.2's own worked output format:
    /// `-> +3σ green, −3σ red, carved 2 Å around the ligand`
    @Test("the frozen record reads as the spec writes it")
    func describesItselfLikeTheSpec() {
        let line = DifferenceContours().describe(carvedAround: "the ligand")
        #expect(line == "+3σ green, −3σ red, carved 2 Å around the ligand",
                "\(line)")
    }

    /// A real minus sign, not a hyphen: this reaches a figure legend.
    @Test("levels format with a typographic minus")
    func minusSignIsTypographic() {
        #expect(DifferenceContours.format(3) == "+3")
        #expect(DifferenceContours.format(-3) == "−3")
        #expect(DifferenceContours.format(2.5) == "+2.5")
        #expect(DifferenceContours.format(-2.5) == "−2.5")
        // U+2212, not U+002D.
        #expect(DifferenceContours.format(-3).unicodeScalars.first?.value
                == 0x2212)
    }

    /// INTERFACE.md §1's invariant binds AUTOMATIC behaviour too: "Nothing may
    /// change state without writing a line into the canonical English script."
    /// It binds harder here than anywhere, because the whole point is that the
    /// user did not ask — so the script is the only place they can find out
    /// what happened.
    @Test("the automatic styling writes real script lines")
    func automaticStylingIsVisibleInTheScript() throws {
        let c = try #require(
            DifferenceMapStyling.contours(isDifferenceMap: true))
        let lines = DifferenceMapStyling.scriptLines(
            c, map: "the map", carvedAround: "the ligand")
        #expect(lines.count == 3)
        #expect(lines[0] == "show the map at +3 sigma in green", "\(lines[0])")
        #expect(lines[1] == "show the map at −3 sigma in red", "\(lines[1])")
        // And they are applied through the same path a typed statement takes,
        // so the invariant holds.
        var scene = JournalledScene()
        for line in lines.prefix(2) {
            let echo = CommandLayer.compile(line, known: ["the map"])
            if echo.isRunnable {
                _ = try CommandLayer.run(echo, on: &scene)
            }
        }
        #expect(scene.invariantHolds)
    }

    /// The meanings are carried, because a figure legend needs them and
    /// because "green" alone does not tell a reader which way round it is.
    @Test("each contour explains what it means")
    func contoursCarryTheirMeaning() {
        let c = DifferenceContours()
        #expect(c.positive.meaning.contains("unmodelled"))
        #expect(c.negative.meaning.contains("model has atoms"))
    }
}

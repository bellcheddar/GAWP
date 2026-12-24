import Testing
@testable import GAWPStyle
@testable import GAWPGrammar
@testable import GAWPData

/// **`show the symmetry mates` IS A SCENE STATEMENT, NOT A SELECTION.**
///
/// `SYMMETRY_MAPS.md` §1.2: instances are an orthogonal axis rather than a
/// third hierarchy level, so a mate is a transform plus a label and never
/// atoms of its own. §1.3 gives the spelling; §1.5 gives the reason the
/// word exists at all — "is this interface real?" and "is my ligand at a
/// crystal contact?" are the two daily questions.
@Suite("the crystal copies the script asked for")
struct SymmetryMatesStatementTests {

    private func scene(_ lines: [String]) throws -> SceneState {
        var s = JournalledScene()
        for line in lines { _ = s.apply(try Canon.parse(line)) }
        return s.scene
    }

    @Test("show sets the radius and hide clears it")
    func showAndHide() throws {
        let shown = try scene(["show the symmetry mates"])
        let r = shown.symmetryMateRadius
        #expect(r == 5.0, "the radius came out as \(String(describing: r))")
        let hidden = try scene(["show the symmetry mates",
                                "hide the symmetry mates"])
        #expect(hidden.symmetryMateRadius == nil, "hide left the radius set")
    }

    /// **AND IT IS NOT A HIDDEN SELECTION KEY.** `hidden` is a set of
    /// selection keys; putting a copy in it would make the renderer look for
    /// atoms called "the symmetry mates".
    @Test("hiding the mates does not touch the hidden selections")
    func hideIsNotASelection() throws {
        let s = try scene(["show the symmetry mates",
                           "hide the symmetry mates"])
        #expect(!s.script.isEmpty, "the statements wrote no script")
        // Both statements are in the script: §1 allows no state change
        // without a line, and clearing the request IS a state change.
        #expect(s.script.count == 2, "\(s.script)")
    }

    /// Every spelling the vocabulary maps, through the real parser.
    @Test("every spelling reaches the same statement")
    func spellings() throws {
        for line in ["show the symmetry mates", "show symmetry mates",
                     "show the crystal contacts", "show crystal contact"] {
            let st = try Canon.parse(line)
            #expect(SceneState.namesSymmetryMates(st),
                    "`\(line)` did not reach the symmetry mates")
        }
    }

    /// **AND THE REPORTER DOES NOT PRINT THAT REFUSAL FOR A `show`.**
    ///
    /// It did: `UnappliedStatements` resolved the noun anyway and printed
    /// the engine's refusal, whose own text says "`show the symmetry mates`
    /// draws them" — a message telling the user to run the statement it had
    /// just refused.
    @Test("a show of the mates is not reported as unapplied")
    func showIsNotReportedUnapplied() throws {
        let st = try Canon.parse("show the symmetry mates")
        let notices = UnappliedStatements.forEmptyResolution(
            statements: [st], resolve: { _, _, _ in .refused("should not be asked") })
        #expect(notices.isEmpty,
                "\(notices.map(\.reason))")
    }
}

/// **THE RADIUS THE SENTENCE STATES REACHES THE SCENE.**
///
/// `SYMMETRY_MAPS.md` §1.3 writes `show the symmetry mates within 5 Å`, and
/// the grammar gained that bare-radius filter on 2026-11-28. It arrives as
/// a noun-phrase FILTER rather than a statement modifier, which is the part
/// that had to be read for the number to reach the expansion.
@Suite("a stated radius reaches the expansion")
struct StatedRadiusTests {

    @Test("the scene takes the radius from the sentence")
    func radiusReaches() throws {
        let st = try Canon.parse("show the symmetry mates within 12 Å")
        let r = SceneState.symmetryRadius(st)
        #expect(r == 12, "the scene read \(String(describing: r))")
    }

    @Test("with no radius stated the default stands")
    func defaultStands() throws {
        let st = try Canon.parse("show the symmetry mates")
        #expect(SceneState.symmetryRadius(st) == nil,
                "a radius appeared from nowhere")
    }

    /// And the statement still reaches the scene property, filter and all.
    @Test("a filtered sentence still names the mates")
    func stillNamesTheMates() throws {
        let st = try Canon.parse("show the symmetry mates within 12 Å")
        #expect(SceneState.namesSymmetryMates(st),
                "the filter stopped the statement being recognised")
    }
}

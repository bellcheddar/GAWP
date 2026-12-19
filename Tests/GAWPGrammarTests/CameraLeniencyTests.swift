import Testing
import Foundation
@testable import GAWPGrammar

/// **THE CAMERA, SAID THE WAY PEOPLE SAY IT.** Fable's E.3 #9, fourteen
/// sentences and the largest single package in its plan. Every one of these
/// was refused before today, and two of them parsed into nonsense: `centre
/// on the ligand` and `zoom on the ligand` both came out as `look at on the
/// ligand`, which renders back unchanged and so looked accepted.
///
/// These are safe to supply where `make` was not, and the reason is worth
/// stating: `the view` is the camera's only object. There is nothing else
/// `turn` could be about, so a sentence that leaves it out is unambiguous.
@Suite("camera leniency")
struct CameraLeniencyTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("the camera's object can be left out")
    func theViewIsImplied() throws {
        #expect(try render("turn 90 degrees about y")
                == "turn the view 90 degrees about y")
        #expect(try render("rotate 90 degrees about y")
                == "turn the view 90 degrees about y")
    }

    /// PyMOL's `turn y, 90`: the axis, then the angle.
    ///
    /// The angle carries its unit INSIDE the token — `90 degrees` lexes as
    /// one token with value 90 and unit "degrees" — and splicing a separate
    /// `degrees` word produced a sentence the parser's own lexer would never
    /// have made: *Expected end of statement, found "degrees"*.
    @Test("axis then angle, PyMOL's order")
    func axisThenAngle() throws {
        #expect(try render("turn y 90") == "turn the view 90 degrees about y")
        #expect(try render("turn x 45") == "turn the view 45 degrees about x")
        #expect(try render("rotate z 180")
                == "turn the view 180 degrees about z")
    }

    @Test("a preposition after a framing verb is noise")
    func prepositionsAfterFraming() throws {
        #expect(try render("centre on the ligand") == "look at the ligand")
        #expect(try render("center on the ligand") == "look at the ligand")
        #expect(try render("zoom on the ligand") == "look at the ligand")
        #expect(try render("focus on the ligand") == "look at the ligand")
        // And `look at` keeps its own preposition.
        #expect(try render("look at the ligand") == "look at the ligand")
    }

    /// ChimeraX's named directions. The axis each looks down is stated
    /// rather than guessed: the top looks down y, the front down z, the side
    /// down x — the convention every viewer uses, and one `look along`
    /// already implements.
    @Test("a named direction is an axis to look along")
    func namedDirections() throws {
        #expect(try render("view from the top") == "look along the y axis")
        #expect(try render("view from the bottom") == "look along the y axis")
        #expect(try render("view from the front") == "look along the z axis")
        #expect(try render("view from the side") == "look along the x axis")
        #expect(try render("look down the z axis") == "look along the z axis")
    }

    /// **A PAN WITH NO STEP IS STILL REFUSED. A ZOOM IS NOT, SINCE
    /// 2026-12-19.**
    ///
    /// This list held `zoom in`, `zoom out` and `move closer` until Marc
    /// ruled on them, and the comment it carried was the reason: *"inventing
    /// a step size would freeze a number nobody chose into every script that
    /// used the word, so the question goes to Marc instead"*. He chose one —
    /// a fifth — on 2026-11-27, and on 2026-12-19 ruled that the parser
    /// should apply it rather than refuse. The number is no longer nobody's.
    ///
    /// **`pan left` DID NOT COME WITH IT**, and that is the distinction this
    /// test now draws: a zoom has a defensible default and a direction does
    /// not, because "left" needs a number of ångströms nobody has chosen.
    /// The sentence that would freeze an unchosen number is still refused;
    /// the one whose number Marc chose is not.
    @Test("a relative camera move is refused by name, with the form that works")
    func relativeMovesAreRefused() {
        for line in ["pan left", "pan right", "pan up", "pan down",
                     "move in", "shift up", "translate down"] {
            do {
                let got = try Canon.parse(line).render()
                Issue.record("`\(line)` was given a meaning: \(got)")
            } catch let e as GrammarError {
                guard case .relativeCameraMove = e else {
                    Issue.record("`\(line)` failed for the wrong reason: \(e)")
                    continue
                }
                // **THE MESSAGE NAMES THE FORM THAT WORKS.** Somebody
                // typing `zoom in` can be told what to type instead, and
                // the first version of this refusal was far worse than a
                // refusal: `zoom` is a synonym for `look at`, so `zoom in`
                // parsed as `look at in` — a sentence about a thing called
                // "in", rendering back unchanged so it looked accepted.
                #expect(e.description.contains("the view"),
                        "the refusal does not say what to type: \(e.description)")
            } catch {
                Issue.record("`\(line)` threw something unexpected: \(error)")
            }
        }
    }

    /// And the word still frames an object: `zoom ATP` is what every other
    /// viewer's `zoom` does, and the refusal above must not take it away.
    @Test("zoom with an object still frames it")
    func zoomStillFrames() throws {
        #expect(try render("zoom ATP") == "look at ATP")
        #expect(try render("zoom the ligand") == "look at the ligand")
    }

    /// A relative PAN must be DEAD in the continuation model, not a viable
    /// prefix: no continuation rescues `pan left`, and leaving the token in
    /// the decoder's mask would let the fine-tuned model emit a sentence the
    /// parser then refuses.
    ///
    /// **AND `zoom in` MUST NOT BE DEAD ANY MORE**, which is the other half
    /// and the half that matters more. It is a complete sentence now, and a
    /// `.dead` verdict would keep the token out of the mask — so the model
    /// could not emit a sentence the parser accepts. That is exactly the
    /// defect the eight PLIP measurement kinds had on the same day: the
    /// grammar knew them and the list the decoder reads did not.
    @Test("a relative pan is dead; a relative zoom is a sentence")
    func relativeIsDead() {
        #expect(Continuations.viability(of: ["pan", "left"]) == .dead)
        #expect(Continuations.viability(of: ["move", "in"]) == .dead)
        #expect(Continuations.viability(of: ["zoom", "in"]) == .complete,
                "`zoom in` is a sentence now and the mask must offer it")
        #expect(Continuations.viability(of: ["zoom", "out"]) == .complete)
        #expect(Continuations.viability(of: ["move", "closer"]) == .complete)
    }

    /// The absolute forms are untouched by any of the above.
    @Test("the canonical camera sentences still parse as themselves")
    func canonicalIsUntouched() throws {
        for line in ["turn the view 90 degrees about y",
                     "pan the view to 1 2 3",
                     "zoom the view to 20 angstroms",
                     "look along the z axis",
                     "save the view as front",
                     "spin the protein about y"] {
            #expect(try render(line) == line,
                    "`\(line)` was rewritten")
        }
    }

    // MARK: the pronoun, the half turn, and a view you can get back

    /// **THE PRONOUN NO CAMERA VERB WOULD TAKE.** `turn`, `rotate`, `pan`
    /// and `clip` answered *Expected "the view", found "it"* — and the error
    /// says why the pronoun is unambiguous: the view is the ONLY object
    /// those verbs take, so `it` cannot mean anything else.
    @Test("it is the view, for the verbs whose only object is the view",
          arguments: [
        ("rotate it 180 degrees", "turn the view 180 degrees about y"),
        ("turn it 90 degrees about y", "turn the view 90 degrees about y"),
        ("pan it to 1 2 3", "pan the view to 1 2 3"),
    ])
    func pronounIsTheView(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// **`spin it about y` IS UNTOUCHED, and that is the whole risk.** Spin
    /// DOES take a real object — you can spin the molecule — so there `it`
    /// is a pronoun with a referent to resolve, not a word standing in for
    /// the view.
    @Test("spin keeps its own object")
    func spinKeepsItsObject() throws {
        #expect(try render("spin it about y") == "spin it about y")
    }

    /// **`over` IS A HALF TURN**, and `flip` is a spelling of `turn` that
    /// only ever means the camera. Measured on 1ATP: `flip it over` changes
    /// 198,610 pixels against the unflipped figure and is byte-identical to
    /// `turn the view 180 degrees about y`.
    @Test("flipping is a half turn", arguments: [
        "flip it over", "turn it over", "flip the view over", "flip the view",
    ])
    func flippingIsAHalfTurn(_ said: String) throws {
        let got = try render(said)
        #expect(got == "turn the view 180 degrees about y",
                "\(said) → \(got)")
    }

    /// **AND `turn the view` ALONE STAYS AN UNFINISHED SENTENCE.** A bare
    /// `flip` is a half turn because flipping is inherently one; a bare
    /// `turn` is a person who has not said how far yet, and guessing for
    /// them would be the plausible wrong answer.
    @Test("a bare turn still wants its angle")
    func bareTurnRefused() {
        #expect(throws: GrammarError.self) { try Canon.parse("turn the view") }
    }

    /// **THE AXIS IS LEFT TO `Canon` ON PURPOSE.** It supplies `about y` for
    /// any `turn` without one and writes the note that says so. Emitting the
    /// axis in the rewrite produced the same figure and LOST the note —
    /// `flip it over` reported nothing until that was taken back out, and
    /// the note is the half of Marc's ruling that keeps a default honest.
    @Test("the defaulted axis is still reported")
    func axisNoteSurvives() throws {
        let flipped = try Canon.parse("flip it over")
        #expect(flipped.supplied.contains { $0.contains("no axis was named") },
                "flip it over supplied \(flipped.supplied)")
        let explicit = try Canon.parse("turn the view 180 degrees about y")
        #expect(explicit.supplied.isEmpty,
                "the explicit form supplied \(explicit.supplied)")
    }

    /// **YOU COULD SAVE A VIEW AND NEVER GET IT BACK.** `save the view as
    /// front` has recorded a named camera since `ViewStatements` was
    /// written, and `use the front view` restores it — measured on 1ATP,
    /// turning 90° about y moves 16.92% of the pixels and restoring returns
    /// the figure to 0.33% of the original. But `restore` was not a word
    /// this language knew, and it is the one most people reach for.
    ///
    /// `restore the view front` puts the name on the wrong side; with the
    /// verb mapped it parsed as the ENTITY PHRASE "the view front" and
    /// refused with *no style sheet called 'view front'* — honest, but the
    /// wrong answer when the intent is unambiguous and the capability is
    /// there. The two words are swapped only when a name follows `the view`
    /// at the end of the statement.
    @Test("a saved view can be asked for again", arguments: [
        "restore the front view", "recall the front view",
        "restore the view front", "apply the view front",
        "use the front view",
    ])
    func savedViewComesBack(_ said: String) throws {
        let got = try render(said)
        #expect(got == "use the front view", "\(said) → \(got)")
    }

    /// And what must not be swallowed: a style sheet is also something you
    /// `use`, `save the view as front` names the view on the other side of
    /// the verb, and `use the view` alone names none.
    @Test("use still means its other things", arguments: [
        ("use the ink style sheet", "use the ink style sheet"),
        ("save the view as front", "save the view as front"),
        ("use the view", "use the view"),
    ])
    func useKeepsItsMeanings(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }
}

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

    /// **`zoom in`, `zoom out` AND `pan left` ARE STILL REFUSED**, and this
    /// is the check that keeps them honest. They need a RELATIVE camera move
    /// and GAWP's camera sentences are absolute — `zoom the view to 19.8
    /// angstroms`, `pan the view to 1 2 3`. Inventing a step size would
    /// freeze a number nobody chose into every script that used the word, so
    /// the question goes to Marc instead. Fable flagged the same gap.
    @Test("a relative camera move is refused by name, with the form that works")
    func relativeMovesAreRefused() {
        for line in ["zoom in", "zoom out", "pan left", "pan right",
                     "move closer", "shift up", "translate down"] {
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

    /// A relative move must be DEAD in the continuation model, not a viable
    /// prefix: no continuation rescues `zoom in`, and leaving the token in
    /// the decoder's mask would let the fine-tuned model emit a sentence the
    /// parser then refuses.
    @Test("a relative move is dead, not an unfinished sentence")
    func relativeIsDead() {
        #expect(Continuations.viability(of: ["zoom", "in"]) == .dead)
        #expect(Continuations.viability(of: ["pan", "left"]) == .dead)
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
}

import Testing
import Foundation
@testable import GAWPGrammar

/// **SWITCHES AND SELECTION ALGEBRA.** Fable's E.3 #12 and part of E.4 #17.
///
/// PyMOL and ChimeraX spell showing and hiding as switches — `turn on`,
/// `turn off`, `~show` — and `turn` in GAWP is the camera verb, so `turn off
/// the water` was answered *Expected "the view", found "off"*.
@Suite("switches and selection algebra")
struct SwitchAndAlgebraTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("turn on and off are show and hide")
    func switches() throws {
        #expect(try render("turn off the water") == "hide the water")
        #expect(try render("turn on the ligand") == "show the ligand")
        #expect(try render("turn off the solvent") == "hide the water")
    }

    /// **A DECORATION NEEDS AN OBJECT GAWP CANNOT GUESS.** `turn on shadows`
    /// is `show WHAT with shadows?`, and attaching a decoration to whatever
    /// happened to be loaded is the plausible-wrong-answer failure. Fable
    /// said the same: this one "needs a default object". So it stays refused
    /// and reaches the model, which can ask.
    ///
    /// **THE THREE `turn on` CASES LEFT THIS LIST ON 2026-12-19.** The
    /// rationale above is quoted as it stood, because it was right under the
    /// rule it was written for — and **Marc's ruling of 2026-12-16 answers
    /// the exact question it poses**: unless an object is named, default to
    /// everything and say a specific object was not named. Fable's note that
    /// it "needs a default object" is now satisfied rather than refused;
    /// `Canon` supplies the note, and `AddDecorationTests` asserts both.
    ///
    /// **`turn off` STAYS HERE**, and not by oversight. Switching a
    /// decoration OFF is not `hide atoms with shadows` — that sentence hides
    /// the atoms, which is a different and much larger thing than removing a
    /// pass from them. No ruling covers it and no form expresses it, so it
    /// reaches the model, which can ask.
    ///
    /// **`turn off shadows` AND `turn off outlines` LEFT THIS LIST ON
    /// 2026-12-30**, by the same route the `turn on` cases left it: a
    /// ruling. Marc's — build `without <decoration>` for real. The scene
    /// takes the pass off and `AddDecorationTests` holds the sentences.
    /// What stays is what still has no form: depth cueing is not a pass
    /// GAWP has, and `labels` are not a pass at all.
    @Test("a decoration switch is refused, not guessed")
    func decorationSwitchesAreRefused() {
        for line in ["turn off depth cue", "turn off labels"] {
            #expect((try? Canon.parse(line)) == nil,
                    "`\(line)` was given a meaning rather than refused")
        }
    }

    /// The camera verb is untouched, which is the whole risk of this rule.
    @Test("turn is still the camera verb")
    func theCameraSurvives() throws {
        #expect(try render("turn the view 90 degrees about y")
                == "turn the view 90 degrees about y")
        #expect(try render("turn y 90") == "turn the view 90 degrees about y")
    }

    /// Both are sayable in GAWP's own grammar once the words are mapped,
    /// which is why they are rewrites and `show only X`, which needs two
    /// statements, is handled in the command layer.
    ///
    /// **THE COMMENT THAT USED TO BE HERE WAS THE PREMISE MARC OVERTURNED
    /// ON 2026-12-24.** It read *"`it` is GAWP's pronoun for the current
    /// selection, so neither of these needs a new referent"*, and both
    /// clauses were false: `it` is the pronoun for the last thing
    /// MENTIONED, and these sentences did need a referent of their own.
    /// With nothing selected the old rewrite made `invert the selection`
    /// invert whatever had last been coloured. `selection` is that referent
    /// (`Vocab.selectionNoun`), and `the selection` now travels as itself.
    ///
    /// **AND THE WORD THE PERSON TYPED IS THE WORD THAT TRAVELS** — the
    /// last line is the whole reason this test is four lines and not three.
    /// `expand it by 4 Å` says `it`, so it still expands the antecedent; a
    /// first attempt at the ruling collapsed both spellings to `selection`
    /// and undid the distinction inside the rewrite that was meant to carry
    /// it.
    @Test("invert and expand are sayable in GAWP's own grammar")
    func selectionAlgebra() throws {
        #expect(try render("invert the selection")
                == "select atoms not in selection")
        #expect(try render("expand the selection by 4 Å")
                == "select residues within 4 Å of selection")
        #expect(try render("grow the selection by 5 angstroms")
                == "select residues within 5 Å of selection")
        #expect(try render("expand it by 4 Å")
                == "select residues within 4 Å of it")
        #expect(try render("invert it") == "select atoms not in it")
    }

    /// **THE UNIT MAY BE ITS OWN TOKEN.** `4 Å` arrives either as one token
    /// carrying the unit or as a number followed by `Å`, and requiring the
    /// number to be last made `expand the selection by 4 Å` fail while the
    /// rule looked right.
    @Test("every spelling of the distance")
    func distanceSpellings() throws {
        for line in ["expand the selection by 4 Å",
                     "expand the selection by 4 A",
                     "expand the selection by 4 angstroms",
                     "expand the selection by 4 ang"] {
            #expect(try render(line) == "select residues within 4 Å of selection",
                    "`\(line)` did not expand")
        }
    }

    @Test("an expand with no distance is refused")
    func expandNeedsADistance() {
        #expect((try? Canon.parse("expand the selection")) == nil,
                "`expand the selection` was given a distance nobody named")
    }
}

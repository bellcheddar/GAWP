import Testing
import Foundation
@testable import GAWPGrammar

/// **A DEFAULT WITH A NOTE, NEVER A REFUSAL · Marc's ruling 2026-12-18**
///
/// `rotate 180 degrees` named no axis and `zoom` named no object. Both
/// canonicalised to themselves and then hit a `continue` in
/// `ViewStatements`, so the camera never moved and nothing said so.
///
/// The fix is not leniency: **the canonical form records the default**, so
/// the script a figure carries replays exactly and a reader sees which axis
/// turned. These tests assert the recording, which is the part that makes
/// the default safe, and the note, which is the part that makes it honest.
@Suite("supplied defaults, recorded in the canonical form")
struct SuppliedDefaultsTests {

    @Test("a turn with no axis turns about y and says so")
    func turnDefaultsToY() throws {
        let st = try Canon.parse("rotate 180 degrees")
        #expect(st.render() == "turn the view 180 degrees about y",
                "the canonical form lost the axis: \(st.render())")
        let axis = st.modifiers.first { $0.kind == .aboutAxis }
        #expect(axis?.operands.first == "y",
                "the renderer reads the modifier, not the text")
        #expect(st.supplied.count == 1,
                "the user was not told what was assumed: \(st.supplied)")
    }

    /// **THE CONTROL.** An axis the user named must never be overwritten,
    /// and must not be reported as assumed.
    @Test("an axis the user named is left alone")
    func namedAxisUntouched() throws {
        for said in ["turn y 90", "turn the view 90 degrees about -y",
                     "spin about z"] {
            let st = try Canon.parse(said)
            #expect(st.supplied.isEmpty,
                    "`\(said)` names its own axis, so nothing was supplied")
        }
        let explicit = try Canon.parse("turn the view 180 degrees about x")
        #expect(explicit.render() == "turn the view 180 degrees about x",
                "an explicit axis was replaced: \(explicit.render())")
    }

    @Test("a bare look-at frames the whole structure and says so")
    func bareLookAtFramesEverything() throws {
        for said in ["zoom", "orient"] {
            let st = try Canon.parse(said)
            #expect(st.render() == "look at atoms",
                    "`\(said)` should frame everything: \(st.render())")
            #expect(st.object != nil,
                    "no object means ViewStatements continues past it")
            #expect(st.supplied.count == 1,
                    "the user was not told: \(st.supplied)")
        }
    }

    /// `look along the z axis` is a `lookAt` with NO object by design — it
    /// is an absolute orientation, handled before the framing branch. It
    /// must not collect a default object.
    @Test("look along keeps its empty object")
    func lookAlongIsNotFramed() throws {
        let st = try Canon.parse("look along the z axis")
        #expect(st.object == nil,
                "look along must frame nothing: \(st.render())")
        #expect(st.supplied.isEmpty,
                "nothing was assumed for a sentence that named its axis")
    }

    /// **A NOTE IS NOT PART OF WHAT A STATEMENT MEANS**, so two statements
    /// that mean the same thing compare equal however they were spelled.
    /// GRAMMAR.md §14 records that `CanonicalRoundTripTests` compares ASTs.
    @Test("a supplied default does not change equality")
    func suppliedIsNotMeaning() throws {
        let typed = try Canon.parse("turn the view 180 degrees about y")
        let completed = try Canon.parse("rotate 180 degrees")
        #expect(typed == completed,
                "one instruction spelled two ways compared unequal")
        #expect(typed.supplied != completed.supplied,
                "and the note must still differ, or it records nothing")
    }

    /// The canonical form must survive a round trip, or a figure's script
    /// means something different the second time it is read.
    @Test("the completed form re-parses to itself")
    func completedFormRoundTrips() throws {
        for said in ["rotate 180 degrees", "zoom", "orient"] {
            let once = try Canon.parse(said).render()
            let twice = try Canon.parse(once).render()
            #expect(once == twice,
                    "`\(said)` → `\(once)` → `\(twice)` does not settle")
        }
    }
}

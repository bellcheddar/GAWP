import Testing
import Foundation
@testable import GAWPGrammar

/// **A DEAD CAMERA COMMAND, 2026-12-20.** `view front`, `view top`, `view
/// side` and `orient front` all canonicalised to `look at front` — the
/// direction read as a BOUND NAME. At execution that reported *nothing in
/// this structure is called 'front'* and then *look at front selects
/// nothing*: the camera did not move and the figure was unchanged.
///
/// `view from the front` had worked the whole time, and already knew which
/// axis each direction looks down. Only the short spellings — the ones
/// people actually type — missed it.
@Suite("A named direction moves the camera")
struct NamedDirectionTests {

    /// The convention: the top looks down y, the front down z, the side
    /// down x.
    static let axes: [(String, String)] = [
        ("top", "y"), ("above", "y"), ("bottom", "y"), ("below", "y"),
        ("front", "z"), ("behind", "z"), ("back", "z"), ("rear", "z"),
        ("left", "x"), ("right", "x"), ("side", "x"),
    ]

    @Test("the short spellings reach the axis")
    func shortSpellings() throws {
        for (dir, axis) in Self.axes {
            for verb in ["view", "orient", "look at"] {
                let said = "\(verb) \(dir)"
                let got = try Canon.parse(said).render()
                #expect(got == "look along the \(axis) axis",
                        "`\(said)` became `\(got)`")
            }
        }
    }

    /// **AND BOTH SPELLINGS READ THE SAME TABLE.** Two copies of this
    /// convention is how `view front` and `view from the front` come to
    /// disagree about their axes, with nothing failing — so the agreement
    /// itself is asserted, for every direction, not just the one that was
    /// broken.
    @Test("the long and short spellings agree, for every direction")
    func bothSpellingsAgree() throws {
        for (dir, _) in Self.axes {
            let short = try Canon.parse("view \(dir)").render()
            let long = try Canon.parse("view from the \(dir)").render()
            #expect(short == long,
                    "`view \(dir)` is `\(short)` but long is `\(long)`")
        }
    }

    /// The article is optional.
    @Test("the article is optional")
    func articleOptional() throws {
        #expect(try Canon.parse("view the top").render()
                == "look along the y axis")
    }

    /// **CONTROLS.** A direction is only a direction when it is the whole
    /// of what was said: `view front teeth` names something, and `look at
    /// the ligand` is an ordinary framing command.
    @Test("a longer phrase is not swallowed")
    func longerPhrase() throws {
        let got = try Canon.parse("view front teeth").render()
        #expect(!got.contains("look along"),
                "`view front teeth` became `\(got)`")
        let lig = try Canon.parse("look at the ligand").render()
        #expect(lig == "look at the ligand", "framing broke: `\(lig)`")
    }

    /// The long spelling that always worked, kept under test so the
    /// refactor that gave the two branches one table cannot quietly drop it.
    @Test("the long spelling still works")
    func longSpelling() throws {
        #expect(try Canon.parse("view from the front").render()
                == "look along the z axis")
        #expect(try Canon.parse("view from the side").render()
                == "look along the x axis")
    }

    /// A word that names no direction is left alone, so the rule cannot
    /// turn every one-word `view X` into a camera move.
    @Test("an unknown word is not a direction")
    func unknownWord() throws {
        let got = try Canon.parse("view the ligand").render()
        #expect(!got.contains("look along"), "`view the ligand` → `\(got)`")
    }
}

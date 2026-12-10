import Testing
import Foundation
@testable import GAWPGrammar

/// **THE SPLASH SCREEN TEACHES ONLY SENTENCES THE APP ACCEPTS.**
///
/// The three-door splash (Marc's pick from fable's five, 2026-11-27) is the
/// first screen a new user sees and the only one that offers them words to
/// try. Every string it offers is a statement it will hand to the command
/// layer on a click: four example sentences at the foot, and the lines each
/// door emits when an accession is typed into it.
///
/// A splash that teaches a sentence the parser refuses is worse than one that
/// teaches nothing — it spends the user's first click proving the app does
/// not understand its own suggestion. These are in `GAWPGrammarTests` rather
/// than beside the view because `GAWPApp` is an executable target that no
/// test bundle can import, which is the same reason `Theme.of(preference:)`
/// is a function rather than a computed property on a view.
///
/// **THE STRINGS ARE DUPLICATED HERE ON PURPOSE.** Importing them would make
/// the test agree with the view by construction and prove nothing; this is
/// the one case where a copy is the point. If `SplashDoors` changes a
/// sentence, this fails until someone checks the new one parses.
@Suite("the splash's own sentences")
struct SplashSentenceTests {

    /// The four chips at the foot of the splash, which run on the built-in
    /// 1ATP after loading it.
    static let footerSentences = [
        "show the protein as cartoon",
        "colour the ligand by element",
        "count the water within 5 Å of the ligand",
        "mutate residue 45 of chain E to alanine",
    ]

    /// What each door writes. The accessions are the placeholders the fields
    /// show, so these are the exact lines a user pressing ↵ on an untouched
    /// field would get.
    static let doorStatements = [
        // The PDB bay.
        "load 1atp", "show the protein as cartoon with shadows",
        "colour the protein by rainbow",
        // The AlphaFold bay.
        "load P69905", "show the protein as cartoon with shadows",
        "colour the protein by pLDDT",
    ]

    @Test("every sentence offered at the foot parses")
    func footerParses() throws {
        for sentence in Self.footerSentences {
            // A throw IS the failure here: `Canon.parse` is the app's own
            // front door, and a splash chip that cannot get through it is
            // the defect. No `#expect` adds anything to that.
            _ = try Canon.parse(sentence)
        }
    }

    @Test("every line a door writes parses")
    func doorsParse() throws {
        for line in Self.doorStatements {
            _ = try Canon.parse(line)
        }
    }

    /// **A DOOR MUST ASK FOR SHADOWS, OR THE FIGURE IS NEVER TRACED.**
    ///
    /// Tier C traces a figure whose script asks for shadows. `--open 1evs`
    /// has `show the protein as cartoon with shadows` written for it by the
    /// loader's default and traces every frame; the splash doors replace
    /// that default with three lines of their own — deliberately, so the
    /// next screen can show which line did what — and for as long as those
    /// lines omitted the clause, EVERYTHING opened from the splash was
    /// rastered. Measured on 1EVS: 0 of 60 frames traced without it, 60 of
    /// 60 with. Marc reported it as "rastered only and not ray-traced".
    ///
    /// Parsing was never the problem — `show the protein as cartoon` is a
    /// perfectly good sentence, which is why `doorsParse` passed throughout.
    /// This asks the question that was not being asked: not whether the
    /// line is valid, but whether it says the thing the renderer needs.
    @Test("a door that draws a cartoon asks for shadows")
    func doorsAskForShadows() {
        let shows = Self.doorStatements.filter { $0.hasPrefix("show ") }
        #expect(!shows.isEmpty,
                "no door writes a `show` line any more, so this check is measuring nothing")
        for line in shows {
            #expect(line.contains("with shadows"),
                    "`\(line)` opens a structure without asking for shadows, so tier C will not trace it and everything opened from the splash is rastered")
        }
    }

    /// **AND THEY CANONICALISE TO THEMSELVES.**
    ///
    /// A sentence that parses but canonicalises to something else would put a
    /// different line in the user's script from the one on the chip they
    /// clicked, which is the §1 promise broken on the first click of the
    /// session. `count` and `mutate` are the two newest verbs here and the
    /// two most likely to drift.
    @Test("a clicked chip writes the line it shows")
    func chipsAreCanonical() throws {
        for sentence in Self.footerSentences + Self.doorStatements {
            let back = try Canon.parse(sentence).render()
            #expect(back == sentence,
                    "the splash shows `\(sentence)` and the script records `\(back)`")
        }
    }
}

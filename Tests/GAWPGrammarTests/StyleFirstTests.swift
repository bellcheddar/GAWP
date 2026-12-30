import Testing
import Foundation
@testable import GAWPGrammar

/// **PEOPLE SAY THE STYLE BEFORE THE THING.**
///
/// GAWP's canonical shape is `show NOUN as STYLE`, and fable's corpus is full
/// of the reverse: `show cartoon`, `show sticks for the ligand`, `show the
/// protein surface`, `make a surface`, `give me a surface`. Nine of its 323
/// sentences, and three of these PARSED before the rule existed — as
/// sentences about things called "cartoon" and "the protein surface", which
/// resolve to nothing and said nothing until this session.
///
/// `make` is the harder half. Of the seven `make` sentences fable collected,
/// one means show-as-a-style, two mean colour, one transparency, one "build
/// me a surface" and two are taste. A word that means five things cannot be
/// a synonym for one of them, so it is a rule on the COMPLEMENT: what comes
/// at the end of the sentence decides the verb.
@Suite("style-first and make")
struct StyleFirstTests {

    private func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a style with no noun dresses everything")
    func styleAlone() throws {
        #expect(try render("show cartoon") == "show atoms as cartoon")
        #expect(try render("show spheres") == "show atoms as spheres")
        #expect(try render("show the cartoon") == "show atoms as cartoon")
    }

    @Test("a style before its noun, with for or of")
    func styleThenNoun() throws {
        #expect(try render("show sticks for the ligand")
                == "show the ligand as sticks")
        #expect(try render("show the surface of the protein")
                == "show the protein as surface")
    }

    @Test("a noun with its style tacked on the end")
    func nounThenStyle() throws {
        #expect(try render("show the protein surface")
                == "show the protein as surface")
        #expect(try render("show the ligand sticks")
                == "show the ligand as sticks")
    }

    /// **A SENTENCE ALREADY IN SHAPE IS LEFT ALONE**, and each of these
    /// broke once while the rule was being written. `as` anywhere stops it;
    /// `in` before a style already means `as` and a second introducer gave
    /// `show the protein in as cartoon`; and the multi-word style is the one
    /// that spliced a sentence in half — walking back from the end, `stick`
    /// matches a style on its own, so `show the ligand in ball and stick`
    /// became `show the ligand in ball as stick`.
    @Test("sentences already in GAWP's shape are untouched")
    func alreadyCanonical() throws {
        #expect(try render("show the protein as cartoon")
                == "show the protein as cartoon")
        #expect(try render("show the protein in cartoon")
                == "show the protein as cartoon")
        #expect(try render("show the ligand in ball and stick")
                == "show the ligand as ball and stick")
        #expect(try render("show the protein as ball and stick")
                == "show the protein as ball and stick")
        // And a plain noun is not a style.
        #expect(try render("show the ligand") == "show the ligand")
    }

    /// **`hide the surface` IS NOT REWRITTEN**, and this is the check that
    /// keeps it that way. `hide` was in the rule for one build: `hide the
    /// surface` became `hide atoms as surface`, which GAWP applies as *hide
    /// → 660 atoms* — the style is ignored and the whole figure goes dark.
    /// A per-style hide is a capability GAWP does not have, and a rewrite
    /// that silently means something much larger is the plausible wrong
    /// answer R2 exists to prevent.
    @Test("hide is not style-first, because GAWP cannot hide a style")
    func hideIsLeftAlone() throws {
        #expect(try render("hide the surface") == "hide the surface")
        #expect(try render("hide the cartoon") == "hide the cartoon")
    }

    @Test("make dispatches on what follows it")
    func makeOnTheComplement() throws {
        #expect(try render("make the protein a cartoon")
                == "show the protein as cartoon")
        #expect(try render("make chain E blue") == "colour chain E in blue")
        #expect(try render("make the background white")
                == "colour the background in white")
        #expect(try render("make a surface") == "show atoms as surface")
        #expect(try render("generate a surface") == "show atoms as surface")
        #expect(try render("create the protein as cartoon")
                == "show the protein as cartoon")
        #expect(try render("give me a surface") == "show atoms as surface")
        #expect(try render("give me the ligand as sticks")
                == "show the ligand as sticks")
    }

    /// **WHAT `make` MUST STILL REFUSE.** A refusal reaches the on-device
    /// model, which can ask what was meant; a guess cannot be asked about.
    ///
    /// **`make the protein 50% transparent` LEFT THIS LIST ON 2026-12-19**,
    /// when a transparency became the complement scan's third kind beside a
    /// style and a colour. The title is the reason it could: *refused, not
    /// GUESSED* — and a percentage followed by the word `transparent` is not
    /// a guess, it is the user saying exactly what they want. `show the
    /// protein, 50% transparent` has always been the way to say it; the
    /// sentence needed its verb changed and nothing else.
    ///
    /// What stays here is what is genuinely vague.
    ///
    /// **`make it look nice` AND `make it pretty` LEFT THIS LIST ON
    /// 2026-12-30**, by Marc's ruling `default-with-note`: a request for a
    /// nice look with no look and no object named is given the press
    /// style and TOLD SO, the others named beside it. That is not a guess
    /// about a complement — it is a stated default the reader can change,
    /// which is the difference this test's title turns on. See
    /// `AddDecorationTests.lookNice`. What is left names an object with
    /// no look (`the protein`) or asks for an improvement with no
    /// direction (`better`), and a default for either would be a guess.
    @Test("make with no style and no colour is refused, not guessed")
    func makeRefusesTheRest() {
        for line in ["make the protein nice", "make it better",
                     "make the ligand look nice", "make it more"] {
            #expect((try? Canon.parse(line)) == nil,
                    "`\(line)` was given a meaning rather than refused")
        }
    }

    /// And the complement that was added, asserted beside what it replaced so
    /// the boundary is in one place.
    @Test("make with a transparency is the show that says it", arguments: [
        ("make the protein 50% transparent", "show the protein, 50% transparent"),
        ("make the surface 30% transparent", "show the surface, 30% transparent"),
    ])
    func makeTakesATransparency(_ said: String, _ want: String) throws {
        #expect(try render(said) == want, "\(said)")
    }

    /// `show me X` is `show X`. The indirect object is addressed to the
    /// program, not the structure, and leaving it in made `show me the
    /// ligand` a sentence about a thing called "me the ligand".
    @Test("the indirect object is dropped")
    func showMe() throws {
        #expect(try render("show me the ligand") == "show the ligand")
        #expect(try render("show me all cysteines")
                == "show residues named CYS")
        #expect(try render("build me a surface") == "show atoms as surface")
    }
}

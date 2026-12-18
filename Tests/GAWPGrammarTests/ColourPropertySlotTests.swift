import Testing
import Foundation
@testable import GAWPGrammar

/// **A `by` THAT WILL BE USED AS A COLOURING MUST NAME A COLOURING.**
///
/// `colour the protein by bananas` parsed, canonicalised unchanged, and was
/// written into the script. The figure then came out coloured by whatever
/// the load default had chosen, with nothing said about the line at all —
/// the author asked for a colouring and got identity, which is the silent
/// wrong answer this project treats as its worst class of defect.
///
/// The slot is open on purpose for every other verb: `compare … by RMSD`
/// and `rank … by ipTM` name data `ColourProperty` does not own, and
/// Marc's 2026-12-18 `props: build-four-drop-two` ruling moved ipTM and pTM
/// OUT of the colouring list while leaving them sayable as rankings.
@Suite("A colouring by an unknown property is refused")
struct ColourPropertySlotTests {

    /// THE DISCRIMINATION IS NOT THE VERB, IT IS WHETHER THE MODIFIER WILL
    /// BE USED AS A COLOURING.
    ///
    /// `colour` always colours. `show` colours too — `show the protein by
    /// b-factor as cartoon` is §4's own form — EXCEPT when the object
    /// carries a count, which makes the `by` a ranking: §12.3's `show the
    /// top 5 predictions by ipTM as cartoon`. Closing the slot by verb
    /// alone would refuse that sentence, which is why the rule reads
    /// `NounPhrase.count`.
    @Test("colour by an unknown property is refused on both colouring verbs")
    func unknownColouringIsRefused() throws {
        for s in ["colour the protein by bananas",
                  "colour everything by unicorn",
                  "show the protein by bananas as cartoon"] {
            #expect(throws: (any Error).self, "\(s) was accepted") {
                _ = try Canon.parse(s)
            }
        }
    }

    /// The refusal has to name the answers or the author stops there. This
    /// is the same rule `SceneError.unknownRamp` was fixed to follow on
    /// 2026-12-18 after naming six of thirteen.
    @Test("the refusal names colourings that exist")
    func theRefusalNamesRealColourings() throws {
        do {
            _ = try Canon.parse("colour the protein by bananas")
            Issue.record("the sentence was accepted")
        } catch {
            let m = "\(error)"
            #expect(m.contains("bananas"), "the refusal does not quote what was said: \(m)")
            for p in ["B-factor", "chain", "hydrophobicity"] {
                #expect(m.contains(p), "the refusal does not offer \(p): \(m)")
            }
        }
    }

    /// **THE SENTENCES THAT MUST KEEP PARSING.** Each is in a spec or the
    /// eval corpus, and each was run through `gawp-cli canon` before this
    /// test was written rather than assumed.
    @Test("every by-sentence the specs use still parses")
    func theSpecsStillParse() throws {
        let keep = [
            // Known colourings, both verbs, including a synonym that
            // canonicalises into the list.
            "colour the protein by chain",
            "colour the protein by b-factor",
            "show the protein as cartoon by chain",
            "show the protein coloured by dssp",
            "colour the predictions by PAE from 0 to 30",
            // Today's four, which only started drawing this afternoon.
            "colour the protein by depth",
            "colour the protein by flexibility",
            "colour the residues by RSCC",
            "colour the residues by RMSD",
            // A RANKING, not a colouring: the object carries a count, and
            // ipTM left the colouring list the same afternoon.
            "show the top 5 predictions by ipTM as cartoon",
            // Verbs that are not colouring verbs keep the open slot.
            "compare the models by RMSD",
        ]
        for s in keep {
            #expect(throws: Never.self, "\(s) stopped parsing") {
                _ = try Canon.parse(s)
            }
        }
    }

    /// **A NUMERIC `by` SHARES THE `.byProperty` KIND AND IS NOT A PROPERTY
    /// NAME.** `sharpen the map by -50 Å²` (SYMMETRY_MAPS.md §2.3) carries a
    /// signed quantity in the same modifier a colouring uses, so a rule that
    /// reads `.byProperty` and asks "is this a colouring?" has to let a
    /// number through. `sharpen` is not a colouring verb either, which makes
    /// this guard belt and braces — and it is here because the first version
    /// of this test invented a sentence GAWP does not accept, which proved
    /// nothing about either.
    @Test("a numeric by is not read as a property name")
    func numericByIsNotAProperty() throws {
        for s in ["sharpen the map by -50 Å²", "sharpen the map by 30"] {
            #expect(throws: Never.self, "\(s) stopped parsing") {
                _ = try Canon.parse(s)
            }
        }
    }

    /// **THE GUARD MUST NOT CLOSE THE DOOR ON THE LIST IT PROTECTS.**
    ///
    /// Three colourings are spelled in two words — `local resolution`,
    /// `secondary structure` and `temperature factor`. The parser cannot
    /// match a two-word spelling against one token, so a first word alone
    /// can fall to the open slot and fire the new refusal on a prefix that
    /// is perfectly alive. `Continuations.viability` is what the
    /// constrained decoder masks with: a `.dead` here means the fine-tuned
    /// model can NEVER emit that colouring, and every other test in this
    /// file would still be green while the guard quietly took entries off
    /// the list it was written to protect.
    ///
    /// **THE THREE DO NOT BEHAVE ALIKE, AND THE FIRST VERSION OF THIS TEST
    /// ASSUMED THEY DID.** `secondary` and `temperature` are synonyms in
    /// their own right — they canonicalise to `secondary structure` and
    /// `B-factor` — so they come back `.complete`, a finished sentence.
    /// Only `local` is a true prefix and comes back `.viablePrefix`. The
    /// property that matters to the decoder is the one they share: NOT
    /// DEAD. Asserting the stronger thing failed two cases for being
    /// better than expected, which measures the test and not the guard.
    @Test("a prefix of a two-word colouring stays alive for the decoder")
    func aPrefixOfAColouringIsNotDead() throws {
        for p in ["local", "secondary", "temperature"] {
            let v = Continuations.viability(
                of: ["colour", "the", "protein", "by", p])
            #expect(v != .dead,
                    "`by \(p)` came back dead, so the decoder can never reach the colouring it starts")
        }
        // `local` is the one that actually reaches the new refusal, so name
        // it separately: if it ever becomes `.complete` this test would
        // still pass above while covering nothing.
        #expect(Continuations.viability(
            of: ["colour", "the", "protein", "by", "local"]) == .viablePrefix,
                "`by local` is no longer the prefix this test was written for")

        // And a word no colouring begins with is still dead, or the check
        // would be passing everything.
        let dead = Continuations.viability(
            of: ["colour", "the", "protein", "by", "bananas"])
        #expect(dead == .dead, "`by bananas` came back \(dead)")
    }

    /// Both two-word colourings still parse whole, which is the other half
    /// of the test above: alive as a prefix AND complete when finished.
    @Test("the two-word colourings parse when finished")
    func twoWordColouringsParse() throws {
        for s in ["colour the protein by local resolution",
                  "colour the protein by secondary structure",
                  "colour the protein by temperature factor"] {
            #expect(throws: Never.self, "\(s) stopped parsing") {
                _ = try Canon.parse(s)
            }
        }
    }
}

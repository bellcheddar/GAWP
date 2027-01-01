import Testing
import Foundation
@testable import GAWPGrammar

/// **TWO REQUESTS GAWP DOES NOT TAKE, REFUSED WITH THE REASON AND THE SHAPE
/// THAT WORKS.**
///
/// Both answered *"X" is not one of the 27 verbs (GRAMMAR.md §4)* — true,
/// and teaching nothing. Neither sentence is nonsense: one asks for
/// something GAWP already does by construction, the other for a thing GAWP
/// does not have. Marc's `default-not-refusal` ruling asks for a default
/// where the default is what was asked for; where there is no such default,
/// what is owed is a refusal that says why.
@Suite("refusals that carry their reason")
struct RefusalAdviceTests {

    private func message(_ said: String) -> String {
        do {
            _ = try Canon.parse(said)
            return "(parsed)"
        } catch {
            return "\(error)"
        }
    }

    /// **`extend the selection to whole residues` IS ALREADY DONE.**
    /// `GAWPMigrate/PymolSelection` says so in its own comment — *"byres
    /// ( ... ) — residue expansion; GAWP's residue/sidechain entities imply
    /// it"* — and it is measured rather than taken on trust: on 1ATP,
    /// `residues within 5 Å of the ligand` and `atoms within 5 Å of the
    /// ligand` differ by **6.82% of the pixels**, because the first takes
    /// every touched residue ENTIRE.
    @Test("whole-residue expansion says it already happened", arguments: [
        "extend the helix to whole residues",
        "expand to whole residues",
        "byres the residues near the ligand",
    ])
    func wholeResidueAlreadyDone(_ said: String) {
        let got = message(said)
        #expect(got.contains("already means WHOLE residues"), "\(got)")
        #expect(got.contains("nothing to extend"), "\(got)")
    }

    /// **`split the chains` HAD NO OBJECT TO SPLIT INTO, AND WAS TOLD
    /// SO HERE UNTIL 2027-01-01.** This test asserted the advice: GAWP
    /// draws one structure and selects chains. Marc decided that day to
    /// build separate objects, so the sentence is a statement now.
    @Test("splitting chains is a sentence", arguments: [
        "split the chains", "split the chain", "split chains",
    ])
    func splittingChains(_ said: String) throws {
        #expect(try Canon.parse(said).render() == "split atoms by chain")
    }

    /// **THE ADVICE IS SCOPED TO WHAT IT IS ABOUT.** `extend` with no
    /// residue in the sentence must not be answered with an explanation
    /// of residues. (`split the file` stood beside it until `split`
    /// became a verb; it has its own answer below.)
    @Test("an unrelated request gets the ordinary refusal", arguments: [
        "extend the selection",
    ])
    func unrelatedGetsOrdinaryRefusal(_ said: String) {
        let got = message(said)
        #expect(got.contains("is not one of the"),
                "a sentence got advice meant for another: \(got)")
    }

    /// `split` does one thing, and a sentence asking it for another is
    /// told which.
    @Test("a split that is not by chain names the one that is", arguments: [
        "split the file", "split the ligand in two",
    ])
    func splitSomethingElse(_ said: String) {
        let got = message(said)
        #expect(got.contains("split atoms by chain"), "\(got)")
        #expect(!got.contains("is not one of the"), "\(got)")
    }

    /// **AND THE REFUSAL QUOTES THE AUTHOR, NOT THE MACHINE.** The rewrites
    /// run before the parse, so by the time this error was raised the
    /// tokens read `extend THAT to whole residues` —
    /// `rewriteSelectionWords` having turned "the selection" into "that" —
    /// and the message echoed that back. The parser now keeps the sentence
    /// as it was typed.
    @Test("the author's own words come back")
    func quotesTheAuthor() {
        // Not `… to whole residues`, which is a statement since
        // 2026-12-29; this one names a selection and then says something
        // the rule for that does not take, so it still reaches the refusal
        // with its tokens rewritten.
        let said = "extend the selection to the residues nearby"
        let got = message(said)
        #expect(got.contains("\"\(said)\""),
                "the machine's words were quoted back: \(got)")
        #expect(!got.contains("extend that to"), "\(got)")
    }

    /// **AND IT IS DEAD TO THE DECODER.** Neither sentence is the prefix of
    /// a longer one that works, so `Continuations` must not offer the model
    /// a path it would finish into a refusal.
    @Test("neither is a viable prefix", arguments: [
        "expand to whole residues",
        // `split the chains` stood here until it became a sentence; a
        // split that is not by chain is still one that finishes nowhere.
        "split the file",
    ])
    func deadToTheDecoder(_ said: String) {
        let words = said.split(separator: " ").map(String.init)
        #expect(Continuations.viability(of: words) == .dead, "\(said)")
    }
}

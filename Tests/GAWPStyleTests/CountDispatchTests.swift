import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

/// **`count` ANSWERED ON TWO PATHS OF THREE · 2026-12-18**
///
/// The app answered a `count` on its card and `gawp-cli count` answered one
/// from the shell; a `count` statement inside a SCRIPT printed nothing and
/// reported nothing, because `ExecuteScript`'s switch had no case for it.
/// These hold the shared dispatch to answering, and to answering the same
/// way the two working copies did.
@Suite("count, answered once for every path")
struct CountDispatchTests {

    private func structure() throws -> Structure {
        let url = URL(fileURLWithPath: "fixtures/cif/1atp.cif")
        return try StructureFile.read(contentsOf: url)
    }

    @Test("it answers, in the unit the noun asked about")
    func itAnswers() throws {
        let s = try structure()
        let st = try Canon.parse("count the atoms in chain E")
        let r = try #require(CountDispatch.evaluate(st, in: s))
        #expect(r.sentence.contains("atom"),
                "the noun asked about atoms; answer: \(r.sentence)")
        let n = Int(r.sentence.prefix { $0.isNumber }) ?? 0
        #expect(n > 100,
                "chain E is a protein chain, so \(n) atoms means the selection resolved to something else")
    }

    /// **THE UNIT CHANGES WITH THE NOUN, which is the whole point of
    /// `Tally`.** A count of residues that reports atoms is wrong in a way
    /// that reads as right, so this asserts the two differ rather than
    /// only that each returns something.
    @Test("the noun decides the unit")
    func nounDecidesTheUnit() throws {
        let s = try structure()
        let atoms = try #require(CountDispatch.evaluate(
            Canon.parse("count the atoms in chain E"), in: s))
        let residues = try #require(CountDispatch.evaluate(
            Canon.parse("count the residues in chain E"), in: s))
        #expect(atoms.sentence != residues.sentence,
                "atoms and residues of one chain both said \(atoms.sentence)")
        #expect(residues.sentence.contains("residue"),
                "a residue count reported in another unit: \(residues.sentence)")
    }

    /// **NIL IS NOT ZERO.** Zero is a real answer to "how many waters" and
    /// must not also mean "there is no structure" — the app's card
    /// distinguishes them, so the dispatch has to.
    /// **CHAINS ARE NAMED, BY THE NAME A USER CAN TYPE.** 1ATP has seven
    /// label chains and two author chains, E and I; `chain C` selects
    /// nothing, so a bare *7 chains* sent people looking for five that
    /// are not addressable.
    @Test("counting the chains names them")
    func chainsAreNamed() throws {
        let s = try structure()
        let all = try #require(CountDispatch.evaluate(
            try Canon.parse("count the chains"), in: s))
        #expect(all.sentence.contains("named E, I"),
                "answer: \(all.sentence)")
        #expect(all.criteria.contains("named E, I"),
                "the app lays out value and criteria: \(all.criteria)")
        // And a count of something else is not given names.
        let atoms = try #require(CountDispatch.evaluate(
            try Canon.parse("count the atoms in chain E"), in: s))
        #expect(!atoms.sentence.contains("named"),
                "answer: \(atoms.sentence)")
    }

    @Test("a statement that is not a count gets no answer")
    func onlyCounts() throws {
        let s = try structure()
        let notACount = try Canon.parse("colour the protein blue")
        #expect(CountDispatch.evaluate(notACount, in: s) == nil,
                "a colour statement was answered as a count")
    }

    /// **`rankingProperty` IS WHY THE SUPERLATIVE COUNTS WORK**, and a
    /// reimplementation that forgot it would still pass every test above.
    /// Both working copies set it; this is the control that notices if the
    /// shared one stops.
    @Test("a ranked count is ranked, not the unranked set")
    func rankedCountIsRanked() throws {
        let s = try structure()
        let ranked = CountDispatch.evaluate(
            try Canon.parse("count the top 5 residues by B-factor"), in: s)
        let plain = try #require(CountDispatch.evaluate(
            try Canon.parse("count the residues"), in: s))
        let r = try #require(ranked,
                             "a ranked count should resolve, not return nil")
        #expect(r.sentence != plain.sentence,
                "the top 5 by B-factor counted every residue (\(plain.sentence)), so the ranking was not applied")
    }

    /// The parts travel beside the sentence because the app's card keeps
    /// the two halves rather than splitting them out of the formatted
    /// string.
    @Test("the parts agree with the sentence")
    func partsAgree() throws {
        let s = try structure()
        let r = try #require(CountDispatch.evaluate(
            Canon.parse("count the waters"), in: s))
        #expect(r.sentence.hasPrefix(r.value),
                "card value \(r.value) is not the head of \(r.sentence)")
    }
}

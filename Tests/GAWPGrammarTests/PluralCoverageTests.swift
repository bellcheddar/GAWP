import Testing
import Foundation
@testable import GAWPGrammar

/// **BOTH NUMBERS OF EVERY NOUN** — Marc's ruling of 2026-12-18: *"make
/// sure plurals work for this and all other grammar objects, eg hetatom,
/// carbons, ligands, chains, waters etc"*.
///
/// The noun table was grown a spelling at a time and whoever added one
/// rarely added its other number, so the gap was invisible: each noun
/// worked in the sentence its author tried. Measured before anything was
/// written, 101 of 133 implied counterparts did not resolve — `ligands`
/// among them, while `the ligand` had worked all along.
@Suite("Every noun answers to both its numbers")
struct PluralCoverageTests {

    /// The toggle used to propose a counterpart. Deliberately naive: it is
    /// a PROPOSAL that `pluralExempt` and the table curate, not a rule the
    /// vocabulary follows. Generating spellings from it would have added
    /// `densitys`, `boths`, `helixs` and `c-terminu`.
    static func toggled(_ s: String) -> String {
        var w = s.split(separator: " ").map(String.init)
        guard let last = w.last else { return s }
        w[w.count - 1] = last.hasSuffix("s") ? String(last.dropLast()) : last + "s"
        return w.joined(separator: " ")
    }

    /// **THE GUARD THAT MAKES THE FIX STICK.** Every spelling must either
    /// have a counterpart resolving to the SAME entity, or be named in
    /// `pluralExempt` with a reason. A noun added in one number from now on
    /// fails here rather than joining a backlog nobody was measuring.
    @Test("every noun spelling has its other number, or says why not")
    func everyNounHasBothNumbers() throws {
        var missing: [String] = []
        for (spelling, entity) in Vocab.entityPhrases {
            let bare = spelling.hasPrefix("the ")
                ? String(spelling.dropFirst(4)) : spelling
            if Vocab.pluralExempt.contains(bare) { continue }
            let other = Self.toggled(bare)
            guard other.count > 2 else { continue }
            if GrammarVocabulary.entity(named: other) != entity {
                missing.append("\(bare) → \(other) (.\(entity))")
            }
        }
        #expect(missing.isEmpty,
                "\(missing.count) nouns answer to one number only:\n  \(missing.joined(separator: "\n  "))")
    }

    /// **AND THE EXEMPTIONS MUST STILL BE EXEMPT.** An exemption that has
    /// quietly become sayable is a stale claim, and the list is the only
    /// record of why a noun has one number. If somebody adds `densitys`,
    /// this says so rather than letting the reason rot in place.
    @Test("nothing exempt has quietly gained its other number")
    func exemptionsAreStillNeeded() throws {
        var stale: [String] = []
        for bare in Vocab.pluralExempt {
            guard let e = GrammarVocabulary.entity(named: bare) else { continue }
            let other = Self.toggled(bare)
            if GrammarVocabulary.entity(named: other) == e {
                stale.append("\(bare) → \(other)")
            }
        }
        #expect(stale.isEmpty,
                "exempt but now sayable, so the exemption is stale: \(stale.joined(separator: ", "))")
    }

    /// The words Marc named, asserted by name. The sweep above would catch
    /// these too, but a ruling's own examples belong in a test that says so
    /// — if the sweep is ever loosened these still hold.
    @Test("the spellings the ruling named all resolve")
    func theRulingsOwnExamples() throws {
        let cases: [(String, Entity)] = [
            ("hetatom", .heteroatoms), ("hetatm", .heteroatoms),
            ("heteroatom", .heteroatoms), ("heteroatoms", .heteroatoms),
            ("ligands", .ligand), ("ligand", .ligand),
            ("chains", .chains), ("chain", .chains),
            ("waters", .water), ("water", .water),
        ]
        // **`carbons` IS NOT AN ENTITY, and the first version of this test
        // asserted it was.** It resolves through the ELEMENT path — `count
        // carbons` answers `count atoms of element C` — so asking the noun
        // table about it returns nothing, correctly. Marc named it among
        // the plurals that must work, so it is checked as a SENTENCE below
        // rather than dropped.
        for (word, want) in cases {
            let got = GrammarVocabulary.entity(named: word)
            #expect(got == want,
                    "`\(word)` resolved to \(got.map { "\($0)" } ?? "nothing"), not \(want)")
        }
        // The element path, both numbers, as a whole sentence.
        for word in ["carbons", "carbon", "oxygens", "oxygen"] {
            #expect(throws: Never.self, "`select \(word)` stopped parsing") {
                _ = try Canon.parse("select \(word)")
            }
        }
    }
}

// AlignmentClause.swift — `align … by their ATOMS`, read at last.
//
// **THE CLAUSE THAT CHANGED THE CAPTION AND NOT THE NUMBER.** GRAMMAR.md §9's
// own example is `align the mutant to wild type by their CA atoms`, and
// `gawp-cli grammar` publishes it as the verb's working form. Until
// 2026-12-22 it parsed, canonicalised, rendered into the script — and no
// executor read it. Measured:
//
//     align 1crn to 1ubq                              RMSD 12.58 Å over 46 atoms
//     align 1crn to 1ubq by their CA atoms            RMSD 12.58 Å over 46 atoms
//     align 1crn to 1ubq by their backbone atoms      RMSD 12.58 Å over 46 atoms
//     align 1crn to 1ubq by their side chain atoms    RMSD 12.58 Å over 46 atoms
//
// One number, four sentences, three of which say the superposition was
// computed over a different set of atoms. `Aligner.align(by:)` has honoured
// `AtomSelector` since task 1.11 and `AlignmentTests` exercises
// `.backboneAtoms` directly; `gawp-cli align a b --backbone` honours it too.
// Only the SENTENCE did not — `ExecuteScript`, `GAWPApp` and
// `StructureSet.align` each took the `by selector: AtomSelector = .caAtoms`
// default. Built, tested, documented, and reachable from no sentence: the
// defect `built-but-not-wired` names, in the one place where the echo states
// the thing that is wrong.
//
// It matters more than a silent no-op because §9's echo NAMES the atom count.
// A figure captioned "RMSD 1.2 Å over the backbone" carrying a CA number is
// R2 substitution — the figure is not of what the caption says it is.
//
// The rule lives in GAWPStyle for the reason `UnknownClause` does: GAWPData
// owns `AtomSelector`, GAWPGrammar owns the spellings, and the two binaries
// must not disagree about which words name which subset.
import Foundation
import GAWPData
import GAWPGrammar

extension AtomSelector {

    /// The subset a `by their …` clause names, or nil when its words name
    /// none of the three. Nil is a REFUSAL, never a fallback to CA: falling
    /// back is precisely what produced four identical numbers above.
    public init?(said: String) {
        guard let canonical = GrammarVocabulary.atomSet(said),
              let s = AtomSelector(rawValue: canonical) else { return nil }
        self = s
    }

    /// The subset a statement asks a superposition to be computed over, and
    /// whether the user said so or the default was supplied.
    ///
    /// Returns nil when the statement carries a `by their …` the vocabulary
    /// does not recognise — the caller must refuse rather than align, because
    /// aligning would report a number for atoms nobody asked for.
    public static func forAlignment(_ statement: Statement)
            -> (selector: AtomSelector, wasSaid: Bool)? {
        guard let m = statement.modifiers.first(where: { $0.kind == .byAtoms }),
              let said = m.operands.last else { return (.caAtoms, false) }
        guard let s = AtomSelector(said: said) else { return nil }
        return (s, true)
    }

    /// Why a `by their …` clause on `align` or `compare` must not run.
    ///
    /// Names the three that work, per §6's "errors propose, never guess".
    public static func refusal(for statement: Statement) -> String? {
        guard [Verb.align, .compare].contains(statement.verb),
              let m = statement.modifiers.first(where: { $0.kind == .byAtoms }),
              let said = m.operands.last,
              AtomSelector(said: said) == nil else { return nil }
        return "`\(m.canonical)` does not name atoms a superposition can be "
             + "computed over. Applied as written it would have reported an "
             + "RMSD over the CA atoms while the script said `\(said)` — a "
             + "number for one set of atoms under a caption naming another. "
             + "The three that work: `by their CA atoms`, `by their backbone "
             + "atoms`, `by their all atoms`."
    }
}

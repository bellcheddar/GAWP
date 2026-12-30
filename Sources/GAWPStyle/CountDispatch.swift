import Foundation
import GAWPData
import GAWPGrammar

/// **WHAT A `count` STATEMENT ANSWERS, decided once.**
///
/// The third instance of the shape `ComputeDispatch` and `MeasureDispatch`
/// were each extracted for, and the one that had got furthest: `count` was
/// implemented TWICE and wired to two of its three paths.
///
/// - the app answered it, in `tally(of:)`, and showed the answer on the card
/// - `gawp-cli count <file> <phrase>` answered it, in `main.swift`
/// - **a `count` statement inside a SCRIPT did nothing and said nothing**
///
/// `ExecuteScript`'s switch had no `.count` case at all, so `count the atoms
/// in chain E` parsed, was written into the script, printed no line, and
/// reported no failure. A statement that is silently inert is the band
/// BENCHMARKS.md keeps at zero, and this one was outside the only check
/// that could have found it: the coverage harness asks whether a sentence
/// PARSED for every verb that is not a selection verb.
///
/// The two working copies had not drifted — they were the same seven lines,
/// `rankingProperty` included — which is luck rather than design, and
/// exactly what `LoadDefaults` records about `measure`: two
/// implementations of what a statement means drift as two implementations
/// do, and then the figure and the terminal print different numbers for the
/// same line. So this is the move, not a third copy.
///
/// **`rankingProperty` is why the superlative counts work.** `count the top
/// 5 residues by B-factor` needs the engine to know which property ranks
/// them before it resolves; without it the selection is the unranked set
/// and the number is quietly the wrong one. Both copies set it, and a
/// reimplementation that forgot it would still pass any test that only
/// counted waters.
public enum CountDispatch {

    /// One counted answer, in the unit the noun asked about.
    ///
    /// `parts` travels beside `sentence` because the app's card keeps the
    /// two halves rather than splitting them back out of the formatted
    /// string — see `tally(of:)`, which says the same thing.
    public struct Result: Sendable, Equatable {
        /// The formatted answer, e.g. `2934 atoms`.
        public let sentence: String
        /// The same answer as its two parts, for a surface that lays them
        /// out itself.
        public let value: String
        /// The criteria the count was made under.
        public let criteria: String
    }

    /// The answer, or nil when the statement is not a `count` or the
    /// selection cannot be resolved.
    ///
    /// **Nil is not zero.** Zero is a real answer to "how many waters" and
    /// must not also mean "there is no structure" — the app's card
    /// distinguishes them and so does this.
    /// `after` is the script up to this statement, so `count atoms in
    /// selection`, `count it` and `count the site` mean what they meant
    /// where they were written. See `ScriptContext`: without it all three
    /// answered nothing, on all three paths that count.
    public static func evaluate(_ st: Statement,
                                in structure: Structure,
                                after earlier: [Statement] = []) -> Result? {
        guard st.verb == .count, let object = st.object else { return nil }
        var engine = earlier.isEmpty
            ? SelectionEngine(structure: structure)
            : ScriptContext.engine(after: earlier, in: structure)
        engine.rankingProperty = st.modifiers
            .first { $0.kind == .byProperty }?
            .canonical.replacingOccurrences(of: "by ", with: "")
        guard let sel = try? engine.resolve(object) else { return nil }
        let entity = object.nounPhrase?.entity ?? .atoms
        let t = structure.tally(sel, as: Tally.unit(for: entity))
        let noun = Tally.noun(for: entity)
        let parts = t.parts(noun: noun)
        // **CHAINS ARE NAMED AS WELL AS COUNTED.** `count the chains` said
        // *7 chains* of 1ATP, which is the deposited label chains — the
        // protein, the peptide, and one each for ATP, the metals and the
        // waters — and a user who then typed `chain C` was told there is
        // none. What they can type is the AUTHOR chain, and there are two.
        // `list the chains`, PyMOL's `get_chains` and ChimeraX's `info
        // chains` all ask for the names; this is the answer to all three.
        if entity == .chains {
            var names: [String] = []
            for a in sel.atomIndices {
                let r = Int(structure.atoms.residueIndex[a])
                guard r >= 0 else { continue }
                let c = Int(structure.residues[r].chainIndex)
                guard c >= 0, c < structure.chains.count else { continue }
                let name = structure.chains[c].authAsymID
                if !names.contains(name) { names.append(name) }
            }
            if !names.isEmpty {
                let named = " · named " + names.joined(separator: ", ")
                return Result(sentence: t.sentence(noun: noun) + named,
                              value: parts.value,
                              criteria: parts.criteria + named)
            }
        }
        return Result(sentence: t.sentence(noun: noun),
                      value: parts.value, criteria: parts.criteria)
    }
}

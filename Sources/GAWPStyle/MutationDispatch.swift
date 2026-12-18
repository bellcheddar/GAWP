import Foundation
import GAWPData
import GAWPGrammar

/// **WHAT A `mutate` STATEMENT DOES, decided once.**
///
/// The fourth extraction of this shape, after `ComputeDispatch`,
/// `MeasureDispatch` and `CountDispatch` — and the only one where the
/// unwired path produced a figure that LIED ABOUT ITSELF.
///
/// `.mutate` appeared three times in `GAWPApp.swift`, `runnableVerbs`
/// included, and not once in `ExecuteScript.swift`. A figure records its own
/// script so `gawp-cli regenerate` can rebuild it, so a script carrying
/// `mutate residue 45 to tryptophan` produced a **wild-type figure whose
/// provenance record claims a mutant**. Measured rather than assumed:
/// wild-type rendered twice came to 433,903 bytes both times, differing only
/// in the known two-byte wobble, against 433,932 for the mutant — exactly
/// +29, the length of `mutate residue 45 to alanine\n`. Repeating with
/// `tryptophan` gave +32 for a 32-byte statement, and arginine→tryptophan
/// would add atoms to any figure that applied it.
///
/// Every guard below was learned in the app and is carried over rather than
/// rewritten, because a reimplementation of a guard is a guard that has not
/// been tested:
///
/// - **An empty selection is a refusal, not a mutation of nothing.**
/// - **Ten models of one residue are one residue**, 2026-11-28. An
///   ensemble's residues are one per model, so `residue 45 of chain A`
///   resolves to ten and a count-based guard refused with "names 10
///   residues" — a true sentence about the wrong thing. Grouped by what a
///   reader calls a residue: chain, author number, insertion code.
/// - **Every model is mutated**, Marc's ruling of 2026-11-28, each rebuilt
///   at its own backbone. See `Mutation.mutateEveryModel`.
public enum MutationDispatch {

    /// What applying a script's mutations did.
    ///
    /// The structure comes back whether or not anything changed, so a caller
    /// never has to decide which variable to keep. `applied` is empty and
    /// `structure` is the input when a script names no mutation.
    public struct Outcome: Sendable {
        /// The structure after every mutation the script asked for.
        public let structure: Structure
        /// One summary per mutation that happened.
        public let applied: [String]
        /// One reason per mutation that did not, each naming its statement.
        public let refusals: [String]
        /// The reports behind `applied`, for a surface that shows the last.
        public let reports: [Mutation.Report]
        /// **What was DONE, not inferred from a count.** A substitution of
        /// the same size changes no atom count, so a caller asking "did the
        /// coordinates move" cannot ask arithmetic.
        public var changed: Bool { !applied.isEmpty }
    }

    /// Apply every `mutate` statement in `statements` to `pristine`, in
    /// order, and report what happened.
    ///
    /// Always from the pristine structure, never from an already-mutated
    /// one, so re-running a script is idempotent and undoing a mutation is
    /// dropping its line.
    public static func apply(_ statements: [Statement],
                             to pristine: Structure) -> Outcome {
        var current = pristine
        var applied: [String] = []
        var refusals: [String] = []
        var reports: [Mutation.Report] = []

        for st in statements where st.verb == .mutate {
            guard let object = st.object,
                  let target = st.modifiers
                    .first(where: { $0.kind == .toTarget })?.operands.first
            else { continue }
            guard let sel = try? SelectionEngine(structure: current)
                    .resolve(object), sel.count > 0 else {
                refusals.append("`\(st.render())` NOT APPLIED — "
                                + "`\(object.text)` is not in this structure.")
                continue
            }
            var residues = Set<Int>()
            for a in sel.atomIndices {
                residues.insert(Int(current.atoms.residueIndex[a]))
            }
            // Grouped by what a reader calls a residue, so ten models of
            // residue 45 are one group and residues 45 AND 46 are two.
            let named = Set(residues.map { i -> String in
                let res = current.residues[i]
                let chain = current.chains[res.chainIndex].authAsymID
                return "\(chain)/\(res.authSeqID ?? -1)\(res.insCode ?? "")"
            })
            guard named.count == 1, let r = residues.sorted().first else {
                refusals.append("`\(st.render())` NOT APPLIED — "
                                + "`\(object.text)` names \(named.count) "
                                + "residues, and a mutation is one residue. "
                                + "Write one line each.")
                continue
            }
            do {
                let (out, made) = try Mutation.mutateEveryModel(
                    current, residue: r, to: target)
                current = out
                reports.append(contentsOf: made)
                guard let report = made.first else { continue }
                if made.count > 1 {
                    let rotated = made.filter(\.rotated).count
                    let clashing = made.filter { !$0.clashes.isEmpty }.count
                    var said = "\(report.from)\(report.residue) → "
                        + "\(report.to) in each of \(made.count) models"
                    if rotated > 0 {
                        said += " · \(rotated) rotated off the commonest "
                            + "rotamer to avoid a clash"
                    }
                    said += clashing == 0
                        ? " · no clashes in any model"
                        : " · clashes remain in \(clashing) of \(made.count)"
                    applied.append(said)
                } else {
                    applied.append(report.summary)
                }
            } catch let e as Mutation.Refusal {
                refusals.append("`\(st.render())` NOT APPLIED — \(e.reason)")
            } catch {
                refusals.append("`\(st.render())` NOT APPLIED — \(error)")
            }
        }
        return Outcome(structure: current, applied: applied,
                       refusals: refusals, reports: reports)
    }
}

// Task 4.11 — measurements reach the frozen record. `SYMMETRY_MAPS.md` §3.
//
// §3 decision ① — "Every measurement is a named, frozen result" — and decision
// ② — "H-bond criteria are explicit and frozen" — together mean a measurement
// is not finished when it has a number. It is finished when the number AND the
// criteria that produced it are in the script.
//
// §3's justification is worth keeping in front of the code: "PyMOL, ChimeraX
// and PISA report different H-bond counts for the same structure BECAUSE THEIR
// CUTOFFS DIFFER, and none of them state it. Now two people get the same answer
// and a reviewer can see why."
//
// `MeasureResult` has carried its criteria since Phase 1. What was missing was
// the wiring: nothing turned a result into a `FreezeBinding`, so the criteria
// existed in memory and never reached a file. A criterion that cannot be read
// back is the fourth unattributed opinion §3 objects to.

import Foundation
import GAWPData
import GAWPGrammar

public enum MeasurementFreezing {

    /// The frozen binding a measurement contributes to its own script line.
    ///
    /// Indented under the statement, which is where `INTERFACE.md` §3 puts
    /// frozen bindings — "visible, indented under their own line, in amber,
    /// with version stamps. Provenance is never hidden."
    public static func binding(for result: MeasureResult) -> FreezeBinding {
        FreezeBinding(subject: nil, resolution: result.frozenRecord,
                      stamp: result.frozen)
    }

    /// Attaches the measurement to the statement that produced it.
    ///
    /// Returned rather than mutated in place so a caller cannot accidentally
    /// keep the statement and drop the binding — the two travel together or
    /// not at all, which is what "frozen" has to mean to be worth anything.
    public static func freeze(_ statement: Statement,
                              with result: MeasureResult) -> Statement {
        var out = statement
        out.bindings.append(binding(for: result))
        return out
    }

    /// The full script form: the statement, then its frozen line indented.
    ///
    /// This is §3's worked example rendered exactly:
    ///
    ///     measure hydrogen bonds between ATP and the site
    ///       -> 4 bonds · donor–acceptor ≤ 3.5 Å, D–H···A ≥ 120° [2026-11-18]
    public static func scriptLines(_ statement: Statement,
                                   with result: MeasureResult,
                                   locale: ScriptLocale = .enGB) -> [String] {
        let frozen = freeze(statement, with: result)
        var out = [frozen.render(locale: locale)]
        for b in frozen.bindings { out.append("  " + b.render()) }
        return out
    }

    /// Whether a statement that measured something carries its criteria.
    ///
    /// The acceptance criterion for task 4.11 is "criteria appear in the frozen
    /// record", and this is that check as a function so it can be asserted
    /// rather than inspected. A measurement without its criteria is a number
    /// nobody can reproduce or dispute.
    public static func carriesCriteria(_ statement: Statement) -> Bool {
        guard statement.verb == .measure else { return true }
        return statement.bindings.contains { !$0.render().isEmpty }
    }
}

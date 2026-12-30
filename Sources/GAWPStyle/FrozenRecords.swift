import Foundation
import GAWPGrammar

/// **A FROZEN RECORD IS A DATED CLAIM, not a cached number.**
///
/// `annotate` and `measure` write their resolution into the script with a
/// stamp — `-> 14.61 Å [2026-11-22]` — and §6 gives exactly one way to update
/// one: the `re-resolve` verb. That is the whole point of freezing. A figure
/// whose caption quotes a distance has to be able to say whether the number
/// came from this file today or from the file as it stood when the claim was
/// made.
///
/// `gawp-cli` has honoured this since Phase 3. **The app displayed frozen
/// bindings and never read them**: it recomputed every annotation and every
/// measurement from the current structure, so a script carrying a frozen
/// value showed a different number beside the line that stated it, with
/// nothing saying which was which. That is the most quotable kind of wrong
/// answer this tool can produce, because numbers are what people copy.
///
/// The rule lives here because `GAWPApp` is an executable target no test
/// bundle can import, and because the CLI and the app must agree about what
/// "frozen" means or the two binaries disagree about a published figure.
public enum FrozenRecords {

    /// The key a `re-resolve` statement refers to.
    ///
    /// An annotation is keyed by its NAME, because that is what the user
    /// typed and what `re-resolve the hydrophobic patch` names; everything
    /// else is keyed by its object.
    public static func subject(of s: Statement) -> String {
        if s.verb == .annotate,
           let name = s.modifiers.first(where: { $0.kind == .asName })?
               .operands.first {
            return name.lowercased()
        }
        return (s.object?.text ?? "").lowercased()
    }

    /// Subjects a script asks to recompute.
    ///
    /// COLLECTED IN A PRE-PASS, because a script is read as a whole: the
    /// `re-resolve` line comes AFTER the statement it refers to, and
    /// recomputing only from that point would leave the earlier line's stale
    /// binding in the figure. The app runs statements one at a time, so it
    /// has to gather these before the first one runs.
    public static func reResolved(in statements: [Statement]) -> Set<String> {
        Set(statements.filter { $0.verb == .reResolve }
                      .compactMap { $0.object?.text.lowercased() })
    }

    /// True when this statement's frozen value stands and must not be
    /// recomputed.
    /// The frozen statements a `re-resolve` line answers to.
    ///
    /// Empty is the case that matters: `re-resolve the model`, in a script
    /// where nothing is frozen under that name, ran in the CLI and printed
    /// nothing — the pre-pass read the name and no statement consulted it.
    /// The app has always said so; this is what lets the CLI say the same
    /// thing from the same test.
    public static func held(by reResolve: Statement,
                            in statements: [Statement]) -> [Statement] {
        let key = (reResolve.object?.text ?? "").lowercased()
        guard reResolve.verb == .reResolve, !key.isEmpty else { return [] }
        return statements.filter {
            !$0.bindings.isEmpty && subject(of: $0) == key
        }
    }

    public static func isFrozen(_ s: Statement,
                                reResolved: Set<String>) -> Bool {
        guard !s.bindings.isEmpty,
              s.verb == .annotate || s.verb == .measure else { return false }
        return !reResolved.contains(subject(of: s))
    }

    /// What to say about a frozen line, in the user's terms.
    ///
    /// NAMES THE REMEDY. A reader told only that a number is frozen has been
    /// given a fact they cannot act on; `re-resolve` is the one verb that
    /// updates it, and §6 says so.
    public static func note(for s: Statement) -> String {
        let rendered = s.bindings.map { $0.render() }.joined(separator: "; ")
        return "\(s.render()) — \(rendered) (frozen; `re-resolve` to update)"
    }
}

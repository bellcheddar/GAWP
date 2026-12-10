import Foundation

/// **WHAT TAB WILL FINISH, AS A FUNCTION RATHER THAN A VIEW.**
///
/// Marc, 2026-12-10: *"make the prefilled examples on the splash screen
/// command boxes tab and autocomplete on typing"*. The drawing of the ghost
/// belongs to `AccessionField`; the question of which candidate a prefix
/// picks out does not, and it is the part that can be wrong.
///
/// It is here rather than beside the field because `AccessionField` is a
/// `private struct` in `GAWPApp`, an executable target no test bundle can
/// import — the same reason `Theme.of(preference:)` is a function. Logic
/// that lives only in a view is logic that gets tested by reading the
/// source, and this repository has found four of those already.
public enum Completion {

    /// The whole candidate a prefix is asking for, or nothing.
    ///
    /// **THE EMPTY FIELD ANSWERS WITH THE FIRST CANDIDATE.** That is what
    /// makes Tab useful before anything is typed: the caller puts the
    /// placeholder at the head of the list, so the example already on
    /// screen is the one Tab fills in.
    ///
    /// Matching ignores case and the answer does not: typing `1u` offers
    /// `1ubq` as the list spells it, because that string becomes a `load`
    /// line and the script is the thing anyone reads afterwards.
    ///
    /// A candidate no longer than what was typed is never offered. Without
    /// that, a field holding exactly `1ubq` would keep suggesting `1ubq`,
    /// Tab would appear to do nothing, and focus would never move on.
    public static func suggest(typed: String,
                               among candidates: [String]) -> String? {
        let prefix = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prefix.isEmpty else { return candidates.first }
        let needle = prefix.lowercased()
        return candidates.first {
            $0.count > prefix.count && $0.lowercased().hasPrefix(needle)
        }
    }
}

import Foundation

/// **`model 2` IS THE SECOND STRUCTURE THE SCRIPT LOADED — 2026-12-30.**
///
/// ChimeraX names what it loads by number, and its `matchmaker #2 to #1`
/// is translated to `align model 2 to model 1`. Both binaries then looked
/// for a structure CALLED "model 2" and said it was never loaded, to a
/// script that had loaded two. `align the two structures` had the same
/// end: it parsed, and was told an alignment needs two names.
///
/// This rewrites the statement to the names the structures were loaded
/// under, before either binary's alignment code sees it, so there is one
/// rule and it is read once. Only for the three verbs that take a
/// structure: `select model 2` is the second model of an NMR ensemble and
/// is nobody's business here.
public enum LoadedByNumber {

    static let verbs: Set<Verb> = [.align, .compare, .unalign]

    /// The loaded name a phrase means by number, if it means one.
    public static func name(_ said: String, order: [String]) -> String? {
        var k = said.lowercased().trimmingCharacters(in: .whitespaces)
        if k.hasPrefix("the ") { k = String(k.dropFirst(4)) }
        for lead in ["model ", "structure ", "molecule ", "object ", "#"]
        where k.hasPrefix(lead) {
            guard let n = Int(k.dropFirst(lead.count)), n >= 1,
                  n <= order.count else { return nil }
            return order[n - 1]
        }
        return nil
    }

    static let pairs: Set<String> = [
        "the two structures", "the two models", "the two molecules",
        "both structures", "both models", "the structures", "the models",
        "the two proteins",
    ]

    /// What `resolve` did, in words, for the report; nil when nothing.
    public struct Reading: Sendable, Equatable {
        public let statement: Statement
        public let said: String?
    }

    /// The statement with every numbered structure given its name.
    ///
    /// `the two structures`, with exactly two loaded and no second side
    /// said, is the second onto the first: the one loaded later is the one
    /// being brought to the reference, which is the order `matchmaker`'s
    /// own arguments run in. With one loaded, or three, it is left as it
    /// was — and the binary says what it always said.
    public static func resolve(_ st: Statement, order: [String]) -> Reading {
        guard verbs.contains(st.verb), let object = st.object else {
            return Reading(statement: st, said: nil)
        }
        var out = st
        var notes: [String] = []
        let target = st.modifiers.firstIndex { $0.kind == .toTarget }

        if target == nil, pairs.contains(object.text.lowercased()),
           order.count == 2, st.verb != .unalign {
            out.object = .literal(order[1])
            out.modifiers.insert(
                Modifier(kind: .toTarget, canonical: "to \(order[0])",
                         operands: [order[0]]), at: 0)
            return Reading(statement: out, said:
                "`\(object.text)` are \(order[1]) and \(order[0]): the "
                + (st.verb == .align
                    ? "second loaded is brought to the first"
                    : "second loaded against the first"))
        }
        if let named = name(object.text, order: order) {
            out.object = .literal(named)
            notes.append("`\(object.text)` is \(named)")
        }
        if let target, let said = st.modifiers[target].operands.first,
           let named = name(said, order: order) {
            out.modifiers[target] = Modifier(
                kind: .toTarget, canonical: "to \(named)", operands: [named])
            notes.append("`\(said)` is \(named)")
        }
        return Reading(statement: out, said: notes.isEmpty ? nil
            : notes.joined(separator: ", ")
              + " — by the order the script loaded them")
    }
}

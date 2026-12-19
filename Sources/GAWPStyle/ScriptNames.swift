import Foundation
import GAWPGrammar

/// **WHAT `call that <name>` BOUND, read from a script rather than from a
/// running session.**
///
/// `gawp-cli run` printed two lines about one statement that contradicted
/// each other:
///
///     colour    not applied — `colour the site in red` — nothing in this
///               structure is called 'the site'
///     colour    the site red → palette index 25, 31 atoms
///
/// The colouring is correct; the notice beside it is false. `CommandLayer`
/// binds the name as a script runs, so execution resolves `the site`
/// perfectly — while `UnappliedStatements.forEmptyResolution`, which is a
/// STATIC walk over the same statements, resolved it against the structure
/// alone and found nothing called that.
///
/// **This is the pronoun defect, one name away.** The CLI's resolve closure
/// already carries `it` forward, and its comment records why: *"Without it,
/// `run` answered 'nothing in this structure is called 'it'' for a sentence
/// GAWP had composed."* Named bindings were never added beside it.
///
/// It lives here rather than inside that closure because the rule it
/// encodes — what counts as "the last thing selected" — belongs to
/// `SceneState`, and a second copy written into the CLI is what §14
/// complains about when it says a third copy "drifted the same way as the
/// second". The rule below IS `SceneState`'s, and the two must agree or the
/// report disagrees with the figure again.
///
/// **`Planner` keeps its own walk, and that is not a third copy.** It
/// inserts each name into a `known` set as it validates the steps IN
/// ORDER, because its question is whether a step refers to a name defined
/// BEFORE it — `select the site` on line 2 is an error when `call that the
/// site` is on line 5. A whole-script map cannot answer that, so unifying
/// them would have made the planner accept a forward reference. Different
/// question, different walk, said here so the next reader does not
/// "simplify" it.
public enum ScriptNames {

    /// The verbs that leave something selected, and the reason the list is
    /// not simply "every verb with an object": `measure`, `export` and the
    /// camera's verbs all take objects and none of them changes what `call
    /// that` would name. Taken from `SceneState`'s own `defer`.
    static let selecting: Set<Verb> = [.show, .colour, .hide, .select]

    /// Every name a script binds, mapped to the phrase it stands for.
    ///
    /// `select the ligand` then `call that the site` gives
    /// `["the site": "the ligand"]`. The key is the name AS WRITTEN,
    /// because that is how the scene keys it — `SceneState` says so in
    /// those words, and a lowercased key here would stop `show the site`
    /// finding what `call that the site` bound.
    ///
    /// A `call that` with nothing selected before it binds nothing, which
    /// is what makes "refers to X, which nothing has defined" reachable.
    public static func bound(in statements: [Statement]) -> [String: String] {
        var names: [String: String] = [:]
        var lastSelection: String?
        for s in statements {
            if s.verb == .call, let object = s.object,
               let phrase = lastSelection {
                names[object.text] = phrase
                continue
            }
            if let object = s.object, selecting.contains(s.verb),
               !SceneState.pronouns.contains(object.text.lowercased()) {
                lastSelection = object.text
            }
        }
        return names
    }

    /// The phrase a name stands for, following a chain of them.
    ///
    /// `call that the site` then `select the site` then `call that the
    /// pocket` leaves `the pocket` standing for `the site` standing for
    /// `the ligand`, and only the last of those resolves against a
    /// structure. Bounded, because a script is a file somebody can write
    /// and `call that` naming itself would otherwise spin.
    public static func phrase(for name: String,
                              in names: [String: String]) -> String? {
        var seen = Set<String>()
        var current = name
        while let next = names[current] {
            if seen.contains(next) { return nil }
            seen.insert(current)
            current = next
        }
        return current == name ? nil : current
    }
}

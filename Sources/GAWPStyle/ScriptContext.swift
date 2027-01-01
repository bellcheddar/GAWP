import Foundation
import GAWPData
import GAWPGrammar

/// **WHAT `it`, `the selection` AND A GIVEN NAME MEAN AT ONE POINT IN A
/// SCRIPT** — as atoms, bound into an engine, for a verb that resolves its
/// own object.
///
/// Found on 2026-12-29 by the per-verb coverage check, on its first run.
/// A script could say
///
///     select the ligand
///     call that the site
///     count atoms in selection
///     count the site
///
/// and both counts printed **nothing at all**: no number, no refusal, exit
/// 0. `CountDispatch` built a bare `SelectionEngine`, in which nothing is
/// selected and nothing is called anything, and returned nil; the script
/// path and the app's card both read nil as "no answer to show". The
/// drawing verbs never had this problem because `SceneState` carries the
/// phrases for them. `count` resolves for itself, so it needs the atoms.
///
/// The walk is the one `gawp-cli run`'s notice reporter does incrementally
/// (it cannot afford a full walk per statement of a 1,500-line script; see
/// the comment there), written out whole for one statement's answer: a
/// pronoun is whatever the last selecting statement came to, `the
/// selection` is whatever the last `select` came to, and a name is the
/// pronoun's atoms at the moment `call that …` named them. Atoms rather
/// than phrases, because a chain — `invert the selection`, then `expand the
/// selection by 4 Å` — is defined by what the step before it resolved to,
/// and re-resolving its phrase would need the antecedent before that.
enum ScriptContext {

    static let selecting: Set<Verb> = [.show, .hide, .colour, .select, .label]

    /// The engine a statement placed after `statements` resolves with.
    static func engine(after statements: [Statement],
                              in structure: Structure) -> SelectionEngine {
        let plain = SelectionEngine(structure: structure)
        var pronoun: Selection?
        var selection: Selection?
        var names: [String: Selection] = [:]
        // What the hides so far have left: see `SceneState.onShow`, whose
        // rules these are. Atoms, like everything else in this walk.
        let total = structure.atomCount
        var visible = [Bool](repeating: true, count: total)

        // `asking` is false inside the walk for a phrase that does not
        // mention visibility: the mask is every atom, and this walk is
        // already the expensive one.
        func bound(asking: Bool = true) -> SelectionEngine {
            var e = pronoun.map { plain.binding(pronounsTo: $0) } ?? plain
            if let selection { e = e.binding(selectionTo: selection) }
            for (name, atoms) in names { e.named[name] = atoms }
            if asking {
                e.onShow = Selection(
                    universe: total,
                    atoms: (0..<total).lazy.filter { visible[$0] })
            }
            return e
        }

        for st in statements {
            // Every hide is taken back; the defaults that follow are in
            // the list if the caller applied them.
            if OpeningLookStatement.names(st) {
                visible = [Bool](repeating: true, count: total)
                continue
            }
            guard let object = st.object else { continue }
            if st.verb == .call {
                // `call that the site` names what `that` is NOW.
                if let pronoun { names[object.text.lowercased()] = pronoun }
                continue
            }
            guard selecting.contains(st.verb) else { continue }
            let said = object.text.lowercased()
            if st.verb == .select, said == "nothing" || said == "none" {
                selection = nil
                continue
            }
            guard let sel = try? bound(
                asking: SelectionEngine.mentionsVisibility(said)).resolve(
                object, honouringRecord: st.bindings.first?.resolution)
            else { continue }
            pronoun = sel
            if st.verb == .select { selection = sel }
            if st.verb == .show, !SceneState.isFigureStatement(st) {
                for i in 0..<total where sel.contains(i) { visible[i] = true }
            } else if st.verb == .hide,
                      SceneState.namesAStyle(object.text) == nil,
                      SceneState.styleOfSelection(object.text) == nil,
                      !Furniture.names(object.text) {
                for i in 0..<total where sel.contains(i) { visible[i] = false }
            }
        }
        return bound()
    }
}

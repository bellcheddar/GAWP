import Foundation
import GAWPData
import GAWPGrammar

/// **WHAT A SCRIPT HAS LEFT IN THE FIGURE** — the atoms no `hide` has
/// taken out, or a later `show` has put back. Marc, 2026-12-31: `select
/// the visible atoms`, ChimeraX's `@@display`, PyMOL's `visible`.
///
/// The selection engine reads a structure, and this is a fact about the
/// script, so it is computed here and handed to the engine as
/// `SelectionEngine.onShow`.
///
/// **THE WALK IS THE SCENE BUILDER'S, WRITTEN A SECOND TIME, AND THAT IS
/// THE RISK.** `SceneRenderer.build` decides what is in the figure by
/// walking the script's `hide` and `show` statements with the pronouns
/// carried forward; this does the same so that a statement can be
/// answered when it is APPLIED — a count, a notice, a label — without
/// building a scene. Two copies of one rule drift, so
/// `OnShowAgreesWithTheBuilderTests` builds the scene for a dozen scripts
/// and compares the two masks atom for atom.
extension SceneState {
    /// The atoms on show after everything in this scene's script.
    ///
    /// For a statement being applied now, the script so far IS the script
    /// before it, so this is the positional answer.
    public func onShow(in structure: Structure,
                       engine base: SelectionEngine? = nil) -> Selection {
        var engine = base ?? SelectionEngine(structure: structure)
        let total = structure.atomCount
        var visible = [Bool](repeating: true, count: total)

        func mask() -> Selection {
            Selection(universe: total,
                      atoms: (0..<total).lazy.filter { visible[$0] })
        }
        func atoms(of objectText: String) -> Selection? {
            let text = names[objectText] ?? objectText
            engine.rankingProperty = rankingBy[objectText] ?? rankingBy[text]
            // A hide can itself ask what is on show: `hide the visible
            // atoms` means the ones on show BEFORE it.
            engine.onShow = SelectionEngine.mentionsVisibility(text)
                ? mask() : nil
            guard let st = try? Canon.parse("show \(text)"),
                  let object = st.object else { return nil }
            return try? engine.resolve(
                object, honouringRecord: frozen[text.lowercased()])
        }

        var selectedThen: String?
        var antecedentThen: String?
        for line in script {
            guard !line.hasPrefix(" "),
                  let st = try? Canon.parse(line) else { continue }
            let raw = st.object?.text ?? "the scene"
            let key = SceneState.resolvingReferent(
                raw, selected: selectedThen, antecedent: antecedentThen,
                selecting: st.verb == .select)
            defer {
                SceneState.bindReferents(after: st, key: key,
                                         selected: &selectedThen,
                                         antecedent: &antecedentThen)
            }
            // The opening look takes every hide back; its own `hide the
            // water` is the next line of the script and is read there.
            if OpeningLookStatement.names(st) {
                visible = [Bool](repeating: true, count: total)
                continue
            }
            guard st.verb == .hide || st.verb == .show,
                  st.object != nil else { continue }
            if st.verb == .show {
                if SceneState.isFigureStatement(st) { continue }
                guard let sel = atoms(of: key) else { continue }
                for i in 0..<total where sel.contains(i) { visible[i] = true }
                continue
            }
            if SceneState.namesAStyle(key) != nil { continue }
            if SceneState.styleOfSelection(key) != nil { continue }
            if Furniture.names(key) { continue }
            guard let sel = atoms(of: key) else { continue }
            for i in 0..<total where sel.contains(i) { visible[i] = false }
        }
        return mask()
    }

    /// Runs `body` — a verb that resolves for itself — with what this
    /// scene's script has left on show available to every engine it
    /// makes. Only when the statement, or the selection it may refer to,
    /// asks: the walk is not free.
    public func answering<T>(_ statement: Statement, in structure: Structure,
                             _ body: () throws -> T) rethrows -> T {
        guard SelectionEngine.mentionsVisibility(statement.render())
                || SelectionEngine.mentionsVisibility(selected ?? "")
                || SelectionEngine.mentionsVisibility(lastSelection ?? "")
        else { return try body() }
        return try SelectionEngine.$ambientOnShow.withValue(
            onShow(in: structure)) { try body() }
    }

    /// An engine that can answer a visibility phrase for a statement
    /// applied after this scene's script — `base` with `onShow` set, and
    /// only when `phrase` asks, because the walk is not free.
    public func answeringVisibility(_ base: SelectionEngine,
                                    for phrase: String?) -> SelectionEngine {
        guard let phrase,
              SelectionEngine.mentionsVisibility(names[phrase] ?? phrase)
                || SelectionEngine.mentionsVisibility(selected ?? "")
        else { return base }
        var engine = base
        engine.onShow = onShow(in: base.structure, engine: base)
        return engine
    }
}

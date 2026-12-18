import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("GRAMMAR.md §1.4 — call that X, then use X")
struct ReferenceRegisterTests {

    /// **The name was never recorded, so every later reference did nothing.**
    ///
    /// A script could say
    ///
    ///     select residues within 5 Å of the ligand
    ///     call that the site
    ///     show the site as sticks
    ///     colour the site in deep red
    ///
    /// and all four statements passed in silence. The figure showed none of
    /// it — no sticks, nothing red — and nothing said why.
    ///
    /// Found by writing the script a structural biologist would write for the
    /// commonest figure there is: a binding site picked out of a kinase.
    @Test("call binds the last selection to a name")
    func callBindsTheSelection() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse(
            "select residues within 5 Å of the ligand"))
        scene.apply(try Canon.parse("call that the site"))
        #expect(scene.names["the site"] == "residues within 5 Å of the ligand",
                "\(scene.names)")
    }

    /// `call` with nothing selected binds nothing, rather than binding the
    /// name to whatever was there before — a name quietly pointing at a stale
    /// selection is worse than a name that does not resolve.
    @Test("call with no selection binds nothing")
    func callWithoutSelectionBindsNothing() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("call that the site"))
        #expect(scene.names.isEmpty, "\(scene.names)")
    }

    /// A second `select` moves the target, so two names can be bound in one
    /// script without the first leaking into the second.
    @Test("two names bind to their own selections")
    func twoNames() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("select the ligand"))
        scene.apply(try Canon.parse("call that the drug"))
        scene.apply(try Canon.parse("select residues within 5 Å of the ligand"))
        scene.apply(try Canon.parse("call that the site"))
        #expect(scene.names["the drug"] == "the ligand", "\(scene.names)")
        #expect(scene.names["the site"] == "residues within 5 Å of the ligand",
                "\(scene.names)")
    }

    /// **The phrase is stored, not a resolved atom set.**
    ///
    /// The scene is a description and the engine resolves one. A frozen atom
    /// set here would also be wrong the moment the script is replayed against
    /// a renumbered file — which is the whole reason §6 freezes *vague terms*
    /// explicitly rather than everything implicitly.
    @Test("a name stores a phrase, not atoms")
    func nameStoresAPhrase() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("select the ligand"))
        scene.apply(try Canon.parse("call that the drug"))
        let bound = scene.names["the drug"] ?? ""
        // It must parse back as a selection, which an atom list would not.
        #expect(try Canon.parse("show \(bound)").object != nil, "\(bound)")
    }
}

@Suite("GRAMMAR.md §5.3 — pronouns")
struct PronounTests {

    /// **`label them with their names` failed with "nothing in this structure
    /// is called 'them'"** — which is true of every structure and tells the
    /// user nothing. §12.2 ends with that line.
    ///
    /// §1.4's register covers `it`, `that`, `them`, `those`, `these`. A
    /// pronoun now resolves to the last selection, keyed by what it MEANS
    /// while the script keeps the pronoun — the script is still the state.
    @Test("a pronoun refers to the last selection")
    func pronounRefersBack() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse(
            "show residues within 5 Å of the ligand as sticks"))
        scene.apply(try Canon.parse("colour them in deep red"))
        #expect(scene.colours["residues within 5 Å of the ligand"]
                == "deep red", "\(scene.colours)")
        // And the pronoun is NOT a key of its own.
        #expect(scene.colours["them"] == nil, "\(scene.colours)")
    }

    /// **A styled selection is an antecedent too.** §12.2 says `show residues
    /// … as sticks` and then `label them`, with no `select` between.
    @Test("show sets the antecedent, not only select")
    func showSetsAntecedent() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show the ligand as sticks"))
        scene.apply(try Canon.parse("colour it in deep blue"))
        #expect(scene.colours["the ligand"] == "deep blue",
                "\(scene.colours)")
    }

    /// A pronoun does not become its own antecedent, or `colour it red` then
    /// `show it as sticks` would refer to "it" forever.
    @Test("a pronoun does not overwrite the antecedent")
    func pronounDoesNotSelfReference() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show the ligand as sticks"))
        scene.apply(try Canon.parse("colour it in deep blue"))
        scene.apply(try Canon.parse("hide it"))
        #expect(scene.hidden.contains("the ligand"), "\(scene.hidden)")
    }

    /// **The first attempt added `case .show, .colour, .hide:` with a
    /// `fallthrough`**, and Swift's fallthrough goes to the NEXT case in
    /// source order — which was `.call`. Every show, colour and hide was
    /// treated as a `call`, and the real cases became unreachable. It
    /// compiled, and every style silently stopped working.
    @Test("show still shows, colour still colours")
    func theOrdinaryCasesStillWork() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show the protein as cartoon"))
        scene.apply(try Canon.parse("colour the protein in deep blue"))
        scene.apply(try Canon.parse("hide water"))
        #expect(scene.styles["the protein"] == "cartoon", "\(scene.styles)")
        #expect(scene.colours["the protein"] == "deep blue",
                "\(scene.colours)")
        #expect(scene.hidden.contains("the water"), "\(scene.hidden)")
        // And nothing was bound as a name, which is what the fallthrough did.
        #expect(scene.names.isEmpty, "\(scene.names)")
    }
}

@Suite("The script carries its bindings, and callers must know")
struct ScriptBindingTests {

    /// **The frozen record now travels in `script`**, so it reaches a
    /// figure's embedded provenance — without it, a figure regenerated from
    /// itself RECOMPUTED its measurements, breaking §6's guarantee for the
    /// one case it exists for.
    @Test("a binding appears in the script, indented")
    func bindingIsInTheScript() throws {
        var scene = SceneState()
        var st = try Canon.parse("annotate the ligand as the pocket")
        st.bindings.append(FreezeBinding(
            subject: nil, resolution: "1 residue(s): ATP355/E",
            stamp: "2020-01-01"))
        scene.apply(st)
        #expect(scene.script.count == 2, "\(scene.script)")
        #expect(scene.script[1].hasPrefix("  "),
                "the binding is not indented: \(scene.script[1])")
        #expect(scene.script[1].contains("2020-01-01"))
    }

    /// **And every caller counting `script.count` silently started counting
    /// them.** A script of three statements and two bindings reported five —
    /// which is the app's own status line.
    @Test("statementCount excludes bindings")
    func statementCountExcludesBindings() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("load 1atp"))
        var st = try Canon.parse("annotate the ligand as the pocket")
        st.bindings.append(FreezeBinding(subject: nil, resolution: "x",
                                         stamp: "2020-01-01"))
        scene.apply(st)
        scene.apply(try Canon.parse("show the protein as cartoon"))
        #expect(scene.script.count == 4, "\(scene.script.count)")
        #expect(scene.statementCount == 3, "\(scene.statementCount)")
    }

    /// The script round-trips with its bindings: an indented line has to
    /// survive re-parsing AS A BINDING, not as a comment or a statement.
    @Test("a script with bindings re-parses")
    func scriptWithBindingsReparses() throws {
        var scene = SceneState()
        var st = try Canon.parse("annotate the ligand as the pocket")
        st.bindings.append(FreezeBinding(
            subject: nil, resolution: "1 residue(s): ATP355/E",
            stamp: "2020-01-01"))
        scene.apply(st)
        let text = scene.script.joined(separator: "\n")
        let parsed = try Script.parse(text)
        let frozen = parsed.statements.filter { !$0.bindings.isEmpty }
        #expect(frozen.count == 1, "the binding did not re-parse as one")
        #expect(frozen.first?.bindings.first?.stamp == "2020-01-01")
    }
}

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
        #expect(scene.hidden.contains("water"), "\(scene.hidden)")
        // And nothing was bound as a name, which is what the fallthrough did.
        #expect(scene.names.isEmpty, "\(scene.names)")
    }
}

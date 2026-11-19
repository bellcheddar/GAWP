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

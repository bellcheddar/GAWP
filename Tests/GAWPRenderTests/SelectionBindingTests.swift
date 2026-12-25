import Testing
import Foundation
import simd
import GAWPGrammar
@testable import GAWPData
@testable import GAWPRender

/// **`look at the selection` MOVED NO CAMERA.**
///
/// Found by photographing 1BNA for Marc's item 1, not by a test: a script
/// of `select residue 4 of chain A` then `look at the selection` left the
/// camera exactly where it was, and the walk said why — *"look at the
/// selection selects nothing"*.
struct SelectionBindingTests {

    static func structure() throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/1bna.cif"))
    }

    @Test("a select binds the selection for the camera walk")
    func selectBindsIt() throws {
        let s = try Self.structure()
        let binding = SelectionBinding(s)
        let sel = try #require(try? Canon.parse("select residue 4 of chain A"))
        let look = try #require(try? Canon.parse("look at the selection"))
        let object = try #require(look.object)

        let before = binding.spheres(object)
        let unbound = "`the selection` resolved to "
            + "\(before?.count ?? 0) atom(s) before any select ran"
        #expect(before == nil, "\(unbound)")

        binding.observe(sel)
        let after = binding.spheres(object)
        let bound = "after `select residue 4 of chain A`, `the selection` "
            + "resolved to \(after?.count ?? 0) atom(s)"
        #expect(after != nil, "\(bound)")
        #expect((after?.count ?? 0) > 0, "\(bound)")
    }

    /// **ONLY A `select` MOVES IT.** Marc's ruling of 2026-12-24: binding
    /// this word from the antecedent made `colour the selection in red`
    /// answer with whatever was last coloured.
    @Test("a colour does not bind the selection")
    func colourDoesNotBindIt() throws {
        let s = try Self.structure()
        let binding = SelectionBinding(s)
        let col = try #require(try? Canon.parse("colour the nucleic acid in red"))
        let look = try #require(try? Canon.parse("look at the selection"))
        let object = try #require(look.object)

        binding.observe(col)
        let after = binding.spheres(object)
        let said = "a `colour` bound `the selection` to "
            + "\(after?.count ?? 0) atom(s); only a `select` may"
        #expect(after == nil, "\(said)")
    }

    /// The walk is what the app and the CLI both call, so the binding has
    /// to work THROUGH it and not only when driven by hand.
    @Test("the camera walk frames the selection")
    func walkFramesIt() throws {
        let s = try Self.structure()
        let script = ["load 1bna",
                      "select residue 4 of chain A",
                      "look at the selection"]
        let binding = SelectionBinding(s)
        var camera = Camera()
        let said = ViewStatements.apply(
            script, to: &camera, spheres: { binding.spheres($0) },
            observe: binding.observe)
        let joined = said.joined(separator: " | ")
        let moved = "the walk said: \(joined)"
        #expect(said.contains { $0.contains("look at") }, "\(moved)")
        #expect(!said.contains { $0.contains("selects nothing") }, "\(moved)")
    }
}

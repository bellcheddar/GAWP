import Testing
import Foundation
import simd
import GAWPGrammar
import GAWPStyle
@testable import GAWPData
@testable import GAWPRender

/// **`look at the selection` MOVED NO CAMERA.**
///
/// Found by photographing 1BNA for Marc's item 1, not by a test: a script
/// of `select residue 4 of chain A` then `look at the selection` left the
/// camera exactly where it was, and the walk said why — *"look at the
/// selection selects nothing"*.
struct SelectionBindingTests {

    static func structure(_ name: String = "1bna") throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/cif/\(name).cif"))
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

    /// **EVERY CAMERA SENTENCE A MENU WRITES ACTUALLY MOVES THE CAMERA.**
    ///
    /// The generalisation of the defect above, and the control that was
    /// missing. `ControlGrammarAuditTests` asks whether a control's
    /// sentence RESOLVES, against an engine with the names pre-bound; the
    /// gate's ⌥⌘F check asks whether the sentence was WRITTEN. Neither asks
    /// whether the camera moved, and `look at the selection` passed both
    /// while doing nothing at all.
    ///
    /// This walks each one through `ViewStatements.apply` — the same
    /// function the app and `gawp-cli` call — with a selection bound the
    /// way a user who pressed ⌘J would have had one, and fails on the
    /// walk's own words for a sentence that framed nothing.
    @Test("every camera sentence the menus write frames something")
    func menuCameraSentencesFrame() throws {
        // **1ATP, NOT 1BNA.** The first draft used the duplex and four
        // sentences came back framing nothing — correctly, because a DNA
        // duplex has no ligand. A test that read those as defects would
        // have been measuring the fixture. 1ATP carries ATP, two metals
        // and a peptide, so every noun the view menu names is present.
        let s = try Self.structure("1atp")
        var checked = 0
        var dead: [String] = []
        for sentence in MenuCatalogue.all.map(\.sentence) {
            guard let st = try? Canon.parse(sentence),
                  st.verb == .lookAt, st.object != nil else { continue }
            // `look along the x axis` carries no object to frame.
            if st.modifiers.contains(where: { $0.kind == .alongAxis }) {
                continue
            }
            checked += 1
            let binding = SelectionBinding(s)
            // A selection, as a reader pressing the item would have.
            if let sel = try? Canon.parse("select the ligand") {
                binding.observe(sel)
            }
            var camera = Camera()
            let said = ViewStatements.apply(
                [sentence], to: &camera, spheres: { binding.spheres($0) },
                observe: binding.observe)
            if said.contains(where: { $0.contains("selects nothing") }) {
                dead.append(sentence)
            }
        }
        let ran = "only \(checked) camera sentence(s) were checked, so this"
            + " test would pass on a catalogue with none"
        #expect(checked > 0, "\(ran)")
        let list = dead.joined(separator: ", ")
        let said = "\(dead.count) of \(checked) camera sentence(s) the menus"
            + " write frame nothing: \(list)"
        #expect(dead.isEmpty, "\(said)")
    }
}

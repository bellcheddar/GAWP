import Foundation
import Testing
import GAWPData
@testable import GAWPGrammar
@testable import GAWPStyle

/// `use the opening look`, 2027-01-01: every style, colour, label and hide
/// before the line is taken back, and the caller applies the defaults
/// again after it.
///
/// The first picture of it was right and the second was not: a reset
/// followed by `show the protein as surface` drew the surface over a
/// cartoon, because the renderer does not read the scene's fields for
/// that — it walks the script, and a line above the reset had asked for
/// one. `lookScript` is what those readers walk now, and the last test
/// here is about it.
private func fixture(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

private func scene(_ lines: [String]) throws -> SceneState {
    var s = SceneState()
    for line in lines { _ = s.apply(try Canon.parse(line)) }
    return s
}

@Suite("the opening look")
struct OpeningLookTests {

    static let changed = [
        "show the protein as cartoon",
        "colour the protein in red",
        "hide chain I",
        "show the ligand as spheres",
        "label the ligand",
    ]

    @Test("the look is forgotten and the script is not")
    func forgets() throws {
        let before = try scene(Self.changed)
        #expect(!before.styles.isEmpty, "the setup styled nothing")
        #expect(!before.colours.isEmpty, "the setup coloured nothing")
        #expect(!before.hidden.isEmpty, "the setup hid nothing")
        #expect(!before.labelled.isEmpty, "the setup labelled nothing")

        let after = try scene(Self.changed + ["use the opening look"])
        #expect(after.styles.isEmpty, "styles left: \(after.styles)")
        #expect(after.colours.isEmpty, "colours left: \(after.colours)")
        #expect(after.hidden.isEmpty, "hidden left: \(after.hidden)")
        #expect(after.labelled.isEmpty, "labels left: \(after.labelled)")
        // §1: the script is the record, and the reset is a line of it.
        #expect(after.script.count == Self.changed.count + 1,
                "script lines: \(after.script.count)")
        #expect(after.script.last == OpeningLookStatement.canonical,
                "last line: \(after.script.last ?? "none")")
    }

    @Test("a name given before it is still a name after it")
    func keepsNames() throws {
        let named = try scene(["select the ligand", "call that drug"])
        let key = try #require(named.names.keys.first,
                               "the setup named nothing")
        let s = try scene(["select the ligand", "call that drug",
                           "colour the drug in red",
                           "use the opening look"])
        #expect(s.names[key] != nil, "names: \(s.names.keys.sorted())")
        #expect(s.colours.isEmpty, "colours left: \(s.colours)")
    }

    @Test("what is on show starts again")
    func onShow() throws {
        let st = try fixture("1atp.cif")
        let hid = try scene(["hide chain I"])
        #expect(hid.onShow(in: st).count < st.atomCount,
                "hiding chain I hid nothing")
        let back = try scene(["hide chain I", "use the opening look"])
        #expect(back.onShow(in: st).count == st.atomCount,
                "on show: \(back.onShow(in: st).count) of \(st.atomCount)")
        // And a hide after it counts.
        let again = try scene(["hide chain I", "use the opening look",
                               "hide the water"])
        #expect(again.onShow(in: st).count < st.atomCount,
                "a hide after the reset hid nothing")
        #expect(again.onShow(in: st).count > hid.onShow(in: st).count,
                "chain I (171 atoms) is still hidden after the reset")
    }

    @Test("the look's script begins at the last reset")
    func lookScript() throws {
        let none = try scene(Self.changed)
        #expect(Array(none.lookScript) == none.script,
                "with no reset the look's script is not the script")
        let s = try scene(Self.changed + ["use the opening look",
                                          "show the protein as surface"])
        #expect(Array(s.lookScript) == ["use the opening look",
                                        "show the protein as surface"],
                "look script: \(Array(s.lookScript))")
        let twice = try scene(Self.changed + [
            "use the opening look", "colour the protein in blue",
            "use the opening look"])
        #expect(Array(twice.lookScript) == ["use the opening look"],
                "look script: \(Array(twice.lookScript))")
    }

    @Test("which statements a load's defaults must not overwrite")
    func horizons() throws {
        let sts = try [
            "show the protein as surface",        // 0
            "use the opening look",               // 1
            "colour the protein in red",          // 2
            "hide the water",                     // 3
            "use the opening look",               // 4
            "show the ligand as spheres",         // 5
        ].map { try Canon.parse($0) }
        func said(_ s: [Statement]) -> [String] { s.map { $0.render() } }

        // At load: what is said before the first reset. What follows it
        // belongs to that reset's defaults, not the load's.
        #expect(said(OpeningLookStatement.horizonAtLoad(in: sts))
                    == ["show the protein as surface"],
                "\(said(OpeningLookStatement.horizonAtLoad(in: sts)))")
        #expect(said(OpeningLookStatement.horizon(after: 1, in: sts))
                    == ["colour the protein in red", "hide the water"],
                "\(said(OpeningLookStatement.horizon(after: 1, in: sts)))")
        #expect(said(OpeningLookStatement.horizon(after: 4, in: sts))
                    == ["show the ligand as spheres"],
                "\(said(OpeningLookStatement.horizon(after: 4, in: sts)))")
        // With no reset at all, the whole script — as it always was.
        let plain = Array(sts[2...3])
        #expect(OpeningLookStatement.horizonAtLoad(in: plain).count == 2,
                "\(said(OpeningLookStatement.horizonAtLoad(in: plain)))")
        // And the last statement has nothing after it.
        #expect(OpeningLookStatement.horizon(after: 5, in: sts).isEmpty,
                "\(said(OpeningLookStatement.horizon(after: 5, in: sts)))")
    }

    @Test("only the one sentence is the reset")
    func named() throws {
        #expect(OpeningLookStatement.names(
            try Canon.parse("use the opening look")))
        for other in ["use the press style", "use the front view",
                      "use the orthographic view", "look at atoms"] {
            #expect(!OpeningLookStatement.names(try Canon.parse(other)),
                    "\(other) was taken for the reset")
        }
    }
}

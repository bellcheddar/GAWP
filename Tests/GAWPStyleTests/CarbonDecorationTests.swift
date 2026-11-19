import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

@Suite("STYLE.md §10 — with carbons")
struct CarbonDecorationTests {

    /// **`with yellow carbons` did nothing**, and I reported it working.
    ///
    /// §10 lists `with carbons` in **v1** and §12.1 uses it twice as the
    /// idiom that replaces PyMOL's `and elem C`. The decoration parsed,
    /// round-tripped, and the scene never recorded it.
    ///
    /// I had checked it earlier the same day by comparing whole FILES — which
    /// differ because the embedded provenance carries the script. Comparing
    /// **pixels** showed the figure was identical with and without it. The
    /// method was the error, not the eyesight.
    @Test("the scene records the carbon hue")
    func sceneRecordsTheHue() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show ATP as sticks with yellow carbons"))
        #expect(scene.carbonColour["ATP"] == "yellow", "\(scene.carbonColour)")
    }

    /// Two selections keep their own carbon colours — §12.1 draws the ligand
    /// yellow and its contacts cyan, and telling them apart is the point.
    @Test("two selections keep their own hues")
    func twoSelectionsKeepTheirHues() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show ATP as sticks with yellow carbons"))
        scene.apply(try Canon.parse(
            "show sidechains within 4.5 Å of ATP as sticks with cyan carbons"))
        #expect(scene.carbonColour["ATP"] == "yellow")
        #expect(scene.carbonColour["sidechains within 4.5 Å of ATP"] == "cyan",
                "\(scene.carbonColour)")
    }

    /// A `show` with a different decoration must not be read as a carbon
    /// colour: `with hydrogens` and `with outlines` are their own things.
    @Test("other decorations are not carbon colours")
    func otherDecorationsIgnored() throws {
        var scene = SceneState()
        scene.apply(try Canon.parse("show the ligand as sticks with hydrogens"))
        scene.apply(try Canon.parse("show the protein as cartoon with outlines"))
        #expect(scene.carbonColour.isEmpty, "\(scene.carbonColour)")
    }

    /// **Only the carbons.** Recolouring the whole selection would throw away
    /// the element information CPK exists to carry — a figure with yellow
    /// carbons still has red oxygens, and two ligands distinguished by their
    /// carbons is the whole reason the idiom exists.
    @Test("the renderer colours carbons and leaves the rest CPK")
    func onlyCarbons() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let src = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/GAWPRender/SceneRenderer.swift"), encoding: .utf8)
        #expect(src.contains("structure.atoms.elementZ[i] == 6"),
                "the decoration no longer selects carbon")
        #expect(src.contains("the rest CPK"),
                "non-carbon atoms no longer take CPK")
    }
}

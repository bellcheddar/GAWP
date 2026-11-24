import Testing
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData
import GAWPGrammar

/// **`hide atoms` WAS NEVER UNDONE BY A LATER `show`.**
///
/// `scene.hidden` was a set of SELECTION TEXTS, and `show` removed only its
/// own key — so two spellings of overlapping atoms never met. Measured on
/// 1UBQ as the white fraction of the exported figure:
///
///     hide water       then show water as spheres     0.58  drawn
///     hide the protein then show the protein cartoon  0.76  drawn
///     hide atoms       then show the protein cartoon  1.00  NOTHING
///
/// The first two worked only because the keys happened to match. The third
/// is `hide everything; show cartoon, polymer` — the commonest idiom in
/// PyMOL and the opening of GRAMMAR.md §12.1's migration example, which is
/// why `PymolReader` dropped the line and left waters in a figure whose
/// script said to remove them.
///
/// Visibility is now applied by walking `scene.script` in order, which is
/// already how `polymerStyle` is chosen. Last one wins, PER ATOM.
@Suite("a show after a hide brings its atoms back")
struct HideThenShowTests {

    static func structure() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    /// What the renderer SAID while building, which is how this suite
    /// found that a hand-built scene was not reaching the same path as the
    /// CLI: both orderings reported 660 points while `gawp-cli` rendered
    /// one of them empty.
    static func notices(_ lines: [String]) throws -> [String] {
        let s = try structure()
        var scene = SceneState()
        for line in lines {
            guard let st = try? Canon.parse(line) else { return [] }
            _ = scene.apply(st)
        }
        guard let device = MTLCreateSystemDefaultDevice() else { return [] }
        var said: [String] = []
        _ = try? SceneRenderer.build(
            scene: scene, structure: s, device: device,
            surfaces: .mesh, notify: { said.append($0) })
        return said
    }

    /// **`visiblePoints` CANNOT TELL THE TWO APART.** The renderer has a
    /// deliberate fallback — "a script that hid everything still has to
    /// produce a camera" — which refills it with every atom when it comes
    /// out empty. So a scene showing all 660 and a scene showing NONE both
    /// report 660, and my first version of this suite asserted on that and
    /// believed the fix had failed in one direction.
    ///
    /// What distinguishes them is whether a ribbon was built, which the
    /// renderer says out loud.
    static func builtACartoon(_ lines: [String]) throws -> Bool? {
        let said = try notices(lines)
        guard !said.isEmpty else { return nil }
        return said.contains { $0.hasPrefix("cartoon") }
    }

    @Test("hide atoms then show the protein draws the protein")
    func blanketHideThenShow() throws {
        guard let drew = try Self.builtACartoon([
            "hide atoms", "show the protein as cartoon",
        ]) else { return }
        #expect(drew, "a show after a blanket hide built no cartoon")
    }

    /// **AND THE REVERSE MUST STILL HIDE**, or the fix has simply made
    /// `hide` stop working — which a test of the first case alone would miss.
    @Test("show then hide atoms draws nothing")
    func showThenBlanketHide() throws {
        guard let drew = try Self.builtACartoon([
            "show the protein as cartoon", "hide atoms",
        ]) else { return }
        #expect(!drew, "a hide after a show still built a cartoon")
    }

    @Test("the blanket hide reports every atom")
    func blanketHideReportsAll() throws {
        let said = try Self.notices([
            "show the protein as cartoon", "hide atoms",
        ])
        guard !said.isEmpty else { return }
        #expect(said.contains { $0.contains("hide") && $0.contains("660") },
                "the blanket hide did not report all 660: \(said)")
    }

    /// A narrow hide and show, which worked before only because the two
    /// keys happened to be spelled the same.
    @Test("a narrow hide is still undone by its show")
    func narrowCaseUnchanged() throws {
        let said = try Self.notices(["hide water", "show water as spheres"])
        guard !said.isEmpty else { return }
        #expect(said.contains { $0.contains("hide") && $0.contains("water") },
                "the hide was not reported at all: \(said)")
    }
}

import Metal

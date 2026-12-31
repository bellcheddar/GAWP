import Testing
import Metal
import GAWPGrammar
import Foundation
@testable import GAWPRender
@testable import GAWPStyle
@testable import GAWPData

/// **WHAT A SCRIPT HAS LEFT IN THE FIGURE.** Marc, 2026-12-31: `select the
/// visible atoms`. See `SelectionEngine.onShow` and `SceneState.onShow`.
///
/// Every expected number here is arithmetic on counts the fixture gives
/// without this feature: 1ATP has 3,070 atoms, 103 of them water, 171 in
/// chain I, 2,899 in chain E, and 14 waters in chain I.
enum OnShowFixture {
    static func structure(_ name: String = "1atp.cif") throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(
                "fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func scene(_ script: [String]) throws -> SceneState {
        var scene = SceneState()
        for line in script { _ = scene.apply(try Canon.parse(line)) }
        return scene
    }

    /// How many atoms a phrase selects for a statement applied after
    /// `script`.
    static func count(_ phrase: String, after script: [String]) throws -> Int {
        let s = try structure()
        let scene = try scene(script)
        let engine = scene.answeringVisibility(
            SelectionEngine(structure: s), for: phrase)
        let object = try #require(try Canon.parse("select \(phrase)").object)
        return try engine.resolve(object).count
    }
}

@Suite("what is on show is what the script's hides have left")
struct OnShowTests {
    @Test("the fixture is what these numbers assume")
    func fixture() throws {
        #expect(try OnShowFixture.count("atoms", after: []) == 3070)
        #expect(try OnShowFixture.count("the water", after: []) == 103)
        #expect(try OnShowFixture.count("chain I", after: []) == 171)
        #expect(try OnShowFixture.count("chain E", after: []) == 2899)
    }

    @Test("with nothing hidden, everything is on show")
    func nothingHidden() throws {
        #expect(try OnShowFixture.count("the visible atoms", after: []) == 3070)
        #expect(try OnShowFixture.count("the hidden atoms", after: []) == 0)
    }

    /// 2967 is 3070 less the water; 2899 less chain I; 2810 less both,
    /// 14 waters being in chain I and counted once.
    static let hiding: [([String], Int)] = [
        (["hide the water"], 2967),
        (["hide chain I"], 2899),
        (["hide the water", "hide chain I"], 2810),
        (["hide chain I", "hide chain E"], 0),
    ]

    @Test("a hide takes its atoms off show", arguments: hiding)
    func hides(script: [String], want: Int) throws {
        let got = try OnShowFixture.count("the visible atoms", after: script)
        #expect(got == want, "\(script) leaves \(got) on show")
        let hidden = try OnShowFixture.count("the hidden atoms", after: script)
        #expect(hidden == 3070 - want, "\(script) hides \(hidden)")
    }

    @Test("a show puts them back")
    func shows() throws {
        #expect(try OnShowFixture.count(
            "the visible atoms",
            after: ["hide chain I", "show chain I"]) == 3070)
        #expect(try OnShowFixture.count(
            "the visible atoms",
            after: ["hide chain I", "hide chain E", "show chain I"]) == 171)
    }

    /// The statements that say `hide` and take no atom out of the figure.
    @Test("a style, a label and furniture are not atoms", arguments: [
        "hide the sticks", "hide the labels", "hide the scale bar",
        "hide the legend",
    ])
    func notAtoms(line: String) throws {
        #expect(try OnShowFixture.count(
            "the visible atoms", after: [line]) == 3070, "after \(line)")
    }

    @Test("every spelling of the phrase is the one set", arguments: [
        "the visible atoms", "visible atoms", "visible",
        "the displayed atoms", "the shown atoms",
    ])
    func spellings(phrase: String) throws {
        #expect(try OnShowFixture.count(phrase, after: ["hide chain I"])
                    == 2899, "\(phrase)")
    }

    @Test("a residue is on show if any atom of it is")
    func residues() throws {
        // Hide one atom of every residue: every residue still has atoms
        // displayed, and none is hidden.
        let script = ["hide the alpha carbons"]
        let atoms = try OnShowFixture.count("the visible atoms", after: script)
        let residues = try OnShowFixture.count("the visible residues",
                                               after: script)
        #expect(atoms < 3070, "the hide took nothing: \(atoms)")
        #expect(residues == 3070, "residues on show cover \(residues) atoms")
        #expect(try OnShowFixture.count("the hidden residues",
                                        after: script) == 0)
        #expect(try OnShowFixture.count("the hidden residues",
                                        after: ["hide chain I"]) == 171)
    }

    @Test("it composes with the rest of a phrase")
    func composes() throws {
        #expect(try OnShowFixture.count("atoms not in the visible atoms",
                                        after: ["hide chain I"]) == 171)
    }

    @Test("`hide the visible atoms` means the ones on show before it")
    func selfReference() throws {
        #expect(try OnShowFixture.count(
            "the visible atoms",
            after: ["hide chain I", "hide the visible atoms"]) == 0)
        #expect(try OnShowFixture.count(
            "the hidden atoms",
            after: ["hide chain I", "hide the visible atoms"]) == 3070)
    }

    /// `count` resolves for itself, with the script before it — the
    /// path `gawp-cli run` and the app's card both take.
    @Test("a count is answered from the script before it")
    func counted() throws {
        let s = try OnShowFixture.structure()
        let earlier = try ["hide the water", "hide chain I"]
            .map { try Canon.parse($0) }
        let visible = try #require(CountDispatch.evaluate(
            try Canon.parse("count the visible atoms"), in: s,
            after: earlier))
        #expect(visible.sentence.hasPrefix("2810 atoms"),
                "it says \(visible.sentence)")
        // The selection is what was on show WHEN it was selected: a hide
        // after it does not reach back.
        let later = try ["hide chain I", "select the visible atoms",
                         "hide chain E"].map { try Canon.parse($0) }
        let kept = try #require(CountDispatch.evaluate(
            try Canon.parse("count atoms in selection"), in: s,
            after: later))
        #expect(kept.sentence.hasPrefix("2899 atoms"),
                "it says \(kept.sentence)")
    }

    /// An engine nobody gave the answer to refuses by name. It does not
    /// answer with every atom, and it does not answer with none.
    @Test("without the script, the phrase is refused and says why")
    func refusedWithoutTheScript() throws {
        let s = try OnShowFixture.structure()
        let object = try #require(
            try Canon.parse("select the visible atoms").object)
        do {
            let sel = try SelectionEngine(structure: s).resolve(object)
            Issue.record("it answered with \(sel.count) atoms")
        } catch {
            #expect("\(error)".contains("on show"), "it said: \(error)")
        }
    }

    @Test("a word that is not about visibility is not taken for one",
          arguments: ["the visible light", "visible chain", "shown in red"])
    func notThePhrase(text: String) {
        #expect(SelectionEngine.visibility(text) == nil, "\(text)")
    }
}

/// **TWO COPIES OF ONE RULE.** `SceneState.onShow` walks the script's
/// hides and shows as the scene builder does, so a statement can be
/// answered when it is applied without building a scene. The builder's
/// mask is the figure; this suite holds the copy to it, atom for atom.
@Suite("the on-show walk agrees with the scene builder")
struct OnShowAgreesWithTheBuilderTests {
    static let scripts: [[String]] = [
        [],
        ["hide the water"],
        ["hide chain I"],
        ["hide the water", "hide chain I"],
        ["hide chain I", "show chain I"],
        ["hide everything", "show chain I"],
        ["show the protein as cartoon", "hide the water"],
        ["hide the water", "show chain E as sticks"],
        ["hide the sticks", "hide the labels"],
        ["select chain I", "hide it"],
        ["select chain I", "hide the selection", "show the ligand as sticks"],
        ["hide chain I", "hide the visible atoms"],
        ["hide chain E", "hide the hidden atoms"],
        ["hide the alpha carbons", "show the visible residues as sticks"],
        ["hide residues 1 to 100 in chain E", "colour chain E in red"],
    ]

    @Test("for every script, the same atoms", arguments: scripts.indices)
    func agrees(index: Int) throws {
        let script = Self.scripts[index]
        let s = try OnShowFixture.structure()
        let scene = try OnShowFixture.scene(script)
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let built = try SceneRenderer.build(
            scene: scene, structure: s, device: device,
            surfaces: .mesh, selfName: nil, peers: nil, notify: { _ in })
        let mine = scene.onShow(in: s)
        var differing: [Int] = []
        for i in 0..<s.atomCount
        where mine.contains(i) == built.hiddenAtoms.contains(i) {
            differing.append(i)
        }
        #expect(differing.isEmpty,
                "\(script): \(differing.count) atoms differ, first \(differing.prefix(3)); the builder hides \(built.hiddenAtoms.count) and the walk leaves \(mine.count)")
        // And the numbers are not both trivially everything, in a script
        // that hides something.
        if script.contains(where: { $0.hasPrefix("hide chain") }),
           !script.contains(where: { $0.hasPrefix("show") }) {
            #expect(mine.count < s.atomCount, "\(script) hid nothing")
        }
    }
}

/// The words other people use for it.
@Suite("what is on show, in English, PyMOL and ChimeraX")
struct OnShowSpellingTests {
    static func lines(_ said: String) throws -> [String] {
        if let foreign = try ForeignCommand.read(said) {
            return foreign.sentences.map {
                (try? Canon.parse($0).render()) ?? $0
            }
        }
        return [try Canon.parse(said).render()]
    }

    @Test("each is the engine's phrase", arguments: [
        ("select the atoms that are not displayed", "select the hidden atoms"),
        ("select the atoms that are displayed", "select the visible atoms"),
        ("select the atoms on show", "select the visible atoms"),
        ("label the residues that have atoms displayed",
         "label the visible residues"),
        ("count the atoms that are visible", "count the visible atoms"),
        ("select @@display", "select the visible atoms"),
        ("label @@display", "label the visible atoms"),
        ("select ~@@display", "select atoms not in the visible atoms"),
        ("color red, visible", "colour the visible atoms in red"),
        ("hide everything, not visible",
         "hide atoms not in the visible atoms"),
    ])
    func reads(said: String, want: String) throws {
        let got = try Self.lines(said)
        #expect(got == [want], "\(said) reads as \(got)")
    }

    /// The splice is token for token, so the rest of the sentence keeps
    /// the tokens it was read as — a number stays a number.
    @Test("the rest of the sentence is untouched")
    func splice() throws {
        let got = try Canon.parse(
            "select the residues within 4 Å of the atoms that are displayed")
            .render()
        #expect(got == "select the residues within 4 Å of the visible atoms",
                "it reads as \(got)")
    }
}

import Testing
import GAWPGrammar
@testable import GAWPStyle

/// `hide the sticks of ATP` hid ATP. The report beside it said the
/// statement was not applied, and both lines were printed by one run.
@Suite("a style named with its selection comes off that selection")
struct HideStyleOfSelectionTests {

    func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { _ = s.apply(try Canon.parse(l)) }
        return s
    }

    func notices(_ lines: [String]) throws -> [String] {
        UnappliedStatements.forEmptyResolution(
            statements: try lines.map { try Canon.parse($0) },
            resolve: { _, _, _ in .count(31) }).map(\.reason)
    }

    @Test("the phrase is a style and a selection", arguments: [
        ("the sticks of ATP", "sticks", "ATP"),
        ("the spheres of the ligand", "spheres", "the ligand"),
        ("the surface on chain E", "surface", "chain E"),
    ])
    func read(key: String, style: String, of: String) {
        let part = SceneState.styleOfSelection(key)
        #expect(part?.style == style, "\(key)")
        #expect(part?.of == of, "\(key)")
    }

    @Test("a selection is not a style of anything", arguments: [
        "the ligand", "residues of chain E", "the sticks", "ATP",
        "the sidechains of chain E",
    ])
    func notOne(key: String) {
        #expect(SceneState.styleOfSelection(key) == nil, "\(key)")
    }

    @Test("the style comes off and no atom is hidden")
    func off() throws {
        let lines = ["show ATP as spheres", "hide the spheres of ATP"]
        let s = try scene(lines)
        #expect(s.styles["ATP"] == nil, "\(s.styles)")
        #expect(s.hidden.isEmpty, "\(s.hidden) — the ligand left the figure")
        let said = try notices(lines)
        #expect(said.isEmpty, "\(said)")
    }

    @Test("another selection's style stays, and the report says so")
    func elsewhere() throws {
        let lines = ["show the ligand as spheres", "hide the spheres of ATP"]
        let s = try scene(lines)
        #expect(s.styles["the ligand"] == "spheres", "\(s.styles)")
        #expect(s.hidden.isEmpty, "\(s.hidden)")
        let said = try notices(lines)
        #expect(said.count == 1, "\(said)")
        #expect(said.first?.contains("nothing was hidden") == true,
                "\(said)")
    }

    @Test("the article and the case do not make two selections")
    func article() throws {
        let lines = ["show the ligand as spheres",
                     "hide the spheres of The Ligand"]
        let s = try scene(lines)
        let said = try notices(lines)
        #expect(s.styles.isEmpty, "\(s.styles)")
        #expect(said.isEmpty, "\(said)")
    }
}

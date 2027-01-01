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

    /// **THIS ASSERTED THE OPPOSITE UNTIL 2027-01-01**: “another
    /// selection's style stays, and the report says so”. The rule was
    /// that a style comes off the selection it was put on, and it made
    /// PyMOL's “hide sticks, resn ATP” a no-op on every structure GAWP
    /// opens, because the opening look puts the sticks on the small
    /// molecules and not on ATP. The style now comes off the part named.
    @Test("a style comes off a part of what wears it")
    func part() throws {
        let lines = ["show the ligand as spheres", "hide the spheres of ATP"]
        let s = try scene(lines)
        #expect(s.styles["the ligand"] == nil, "\(s.styles)")
        #expect(s.styles["the ligand not in ATP"] == "spheres",
                "\(s.styles)")
        #expect(s.hidden.isEmpty, "\(s.hidden)")
        // The report can count, when it is given the means.
        let met = UnappliedStatements.forEmptyResolution(
            statements: try lines.map { try Canon.parse($0) },
            overlaps: { _, _ in true },
            resolve: { _, _, _ in .count(31) }).map(\.reason)
        #expect(met.isEmpty, "\(met)")
        let apart = UnappliedStatements.forEmptyResolution(
            statements: try lines.map { try Canon.parse($0) },
            overlaps: { _, _ in false },
            resolve: { _, _, _ in .count(31) }).map(\.reason)
        #expect(apart.count == 1, "\(apart)")
        #expect(apart.first?.contains("nothing was hidden") == true,
                "\(apart)")
    }

    @Test("the remainder is asked about with the two phrases it was made of")
    func asked() throws {
        var pairs: [String] = []
        _ = UnappliedStatements.forEmptyResolution(
            statements: try ["show the ligand as sticks",
                             "show chain I as sticks",
                             "show the metals as spheres",
                             "hide the sticks of ATP"]
                .map { try Canon.parse($0) },
            overlaps: { a, b in pairs.append("\(a) | \(b)"); return true },
            resolve: { _, _, _ in .count(31) })
        // The spheres are not asked about: only what wears sticks.
        #expect(pairs.sorted() == ["chain i | ATP", "ligand | ATP"],
                "\(pairs.sorted())")
    }

    @Test("a second part comes off the remainder")
    func twice() throws {
        let s = try scene(["show the small molecules as sticks",
                           "hide the sticks of ATP",
                           "hide the sticks of residue 351"])
        #expect(s.styles == ["the small molecules not in ATP "
                             + "not in residue 351": "sticks"],
                "\(s.styles)")
    }

    @Test("and it keeps its place among the styles, and its carbons")
    func keeps() throws {
        let s = try scene(["show the ligand as sticks with cyan carbons",
                           "show chain I as spheres",
                           "hide the sticks of residue 355"])
        let order = s.inOrder(s.styles, .styles).map(\.key)
        #expect(order == ["the ligand not in residue 355", "chain I"],
                "\(order)")
        #expect(s.carbonColour["the ligand not in residue 355"] != nil,
                "\(s.carbonColour)")
    }

    @Test("showing it again puts it back")
    func again() throws {
        let s = try scene(["show the small molecules as sticks",
                           "hide the sticks of ATP", "show ATP as sticks"])
        #expect(s.styles["ATP"] == "sticks", "\(s.styles)")
        #expect(s.styles.count == 2, "\(s.styles)")
    }

    /// A ribbon's style is read from the script by the renderer as well
    /// as from the scene, so a re-keyed entry would disagree with it.
    @Test("a ribbon is not taken off a part, and the report says so")
    func ribbon() throws {
        let lines = ["show the protein as cartoon",
                     "hide the cartoon of chain I"]
        let s = try scene(lines)
        #expect(s.styles == ["the protein": "cartoon"], "\(s.styles)")
        let said = try notices(lines)
        #expect(said.count == 1, "\(said)")
    }

    /// The CLI applies the opening look and does not write it into the
    /// file, so the report had never seen it: `hide the sticks of the
    /// small molecules` was called NOT APPLIED beside a figure that had
    /// just lost them.
    @Test("the opening look's styles are styles the report knows")
    func defaults() throws {
        let look = try ["show the small molecules as sticks"]
            .map { try Canon.parse($0) }
        let lines = ["hide the sticks of the small molecules"]
        let blind = try notices(lines)
        #expect(blind.count == 1, "\(blind)")
        let seen = UnappliedStatements.forEmptyResolution(
            statements: try lines.map { try Canon.parse($0) },
            defaults: { _ in look },
            resolve: { _, _, _ in .count(33) }).map(\.reason)
        #expect(seen.isEmpty, "\(seen)")
    }

    @Test("and they are worn again after a reset, not before it")
    func afterReset() throws {
        let look = try ["show the small molecules as sticks"]
            .map { try Canon.parse($0) }
        var horizons: [[String]] = []
        let said = UnappliedStatements.forEmptyResolution(
            statements: try ["hide the sticks of the small molecules",
                             "use the opening look",
                             "hide the sticks of the small molecules",
                             "hide the sticks of the small molecules"]
                .map { try Canon.parse($0) },
            defaults: { h in horizons.append(h.map { $0.render() })
                        return look },
            resolve: { _, _, _ in .count(33) }).map(\.reason)
        // The first takes the load's; the second takes the reset's; the
        // third has nothing left to take.
        #expect(said.count == 1, "\(said)")
        #expect(horizons.count == 2, "\(horizons)")
        #expect(horizons.first == ["hide the sticks of the small molecules"],
                "\(horizons)")
        #expect(horizons.last?.count == 2, "\(horizons)")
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

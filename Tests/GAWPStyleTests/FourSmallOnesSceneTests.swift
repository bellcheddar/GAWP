import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle

/// What the scene makes of the four sentences of 2027-01-02.
@Suite("four small sentences reach the scene")
struct FourSmallOnesSceneTests {

    private func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for l in lines { s.apply(try Canon.parse(l)) }
        return s
    }

    // MARK: a label's height

    @Test("a height and a size are two ways to say one thing: the last wins")
    func lastWins() throws {
        var s = try scene(["show atoms with label size 9",
                           "show atoms with label height 1.5"])
        #expect(s.labelHeight == 1.5 && s.labelSize == nil)
        s.apply(try Canon.parse("show atoms with label size 12"))
        #expect(s.labelHeight == nil && s.labelSize == 12)
    }

    @Test("a height is points once the page says what an ångström is")
    func points() throws {
        let s = try scene(["show atoms with label height 1.5"])
        // 4 pt to the ångström: 6 pt, and it says so.
        let fits = s.labelPoints(perÅngström: 4)
        #expect(fits.points == 6)
        #expect(fits.said?.contains("6.0 pt") == true, "\(fits.said ?? "")")
        // 2 pt to the ångström is 3 pt: under the floor, drawn at it.
        let small = s.labelPoints(perÅngström: 2)
        #expect(small.points == FigureSize.labelSize.least)
        #expect(small.said?.contains("under") == true)
        // Enormous: capped, and said.
        let huge = s.labelPoints(perÅngström: 400)
        #expect(huge.points == SceneState.tallestLabelPoints)
        // No scale: the usual size, and NOT APPLIED said.
        let none = s.labelPoints(perÅngström: 0)
        #expect(none.points == FigureSize.labelSize.usual)
        #expect(none.said?.contains("NOT APPLIED") == true)
    }

    @Test("and no height said is the size in points, with nothing to say")
    func unset() throws {
        let s = try scene(["show atoms with label size 9"])
        let p = s.labelPoints(perÅngström: 4)
        #expect(p.points == 9 && p.said == nil)
        #expect(SceneState().labelPoints(perÅngström: 4).points
                == FigureSize.labelSize.usual)
    }

    // MARK: a marker

    @Test("a marker is label content, at the centre, flagged")
    func marker() throws {
        let st = try Canon.parse("label the ligand with a marker")
        #expect(LabelContent.read(st) == .marker)
        #expect(UnknownClause.refusal(for: st) == nil)
        let s = try scene(["label the ligand with a marker"])
        #expect(s.labelContent["the ligand"] == .marker)
    }

    // MARK: a stated key

    @Test("a key is stated on the legend and nowhere else")
    func keyOnTheLegend() throws {
        let on = try Canon.parse(
            "show the legend with red at -10 and blue at 10")
        #expect(UnknownClause.refusal(for: on) == nil)
        let s = try scene(["show the legend with red at -10 and blue at 10"])
        #expect(s.statedKey?.count == 2)
        #expect(s.legendShown == true)
        // On the protein the clause is known and means nothing: it was
        // showing the protein and saying nothing of the rest.
        let off = try Canon.parse(
            "show the protein with red at 1 and blue at 2")
        let why = try #require(UnknownClause.refusal(for: off))
        #expect(why.contains("show the legend with red at 1 and blue at 2"))
    }

    // MARK: a named colour

    @Test("a named colour is written out where its name stands")
    func resolves() throws {
        let s = try scene(["use #3366CC as sky",
                           "colour the ligand in sky",
                           "show the protein in sky",
                           "show the ligand as sticks with sky carbons"])
        #expect(s.namedColours == ["sky": "#3366CC"])
        #expect(s.script.suffix(3) == [
            "colour the ligand in #3366CC",
            "show the protein in #3366CC",
            "show the ligand as sticks with #3366CC carbons"])
        // And it is the scene a script that said the hex would have made.
        let plain = try scene(["colour the ligand in #3366CC",
                               "show the protein in #3366CC",
                               "show the ligand as sticks with #3366CC carbons"])
        #expect(Array(s.script.dropFirst()) == plain.script)
    }

    /// A statement is parsed with no script around it, so a name can
    /// stand only where `in <word>` already parses: straight after the
    /// thing. After a style it cannot, and the sentence is refused as
    /// it always was rather than read as a colour nobody has heard of.
    @Test("after a style a name cannot stand, and the grammar says so")
    func notAfterAStyle() {
        #expect(throws: (any Error).self) {
            try Canon.parse("show the ligand as sticks in sky")
        }
    }

    @Test("before it is named, a name is not a colour")
    func notYet() throws {
        let s = try scene(["colour the ligand in sky"])
        #expect(s.script == ["colour the ligand in sky"])
        #expect(s.namedColours.isEmpty)
    }

    @Test("a name that is already a colour, or a colour that is not one, is refused")
    func refusals() throws {
        let red = try #require(NamedColour.definition(
            try Canon.parse("use #3366CC as red")))
        #expect(NamedColour.refusal(red)?.contains("already") == true)
        let s = try scene(["use #3366CC as red", "colour the ligand in red"])
        #expect(s.namedColours.isEmpty)
        #expect(s.script.last == "colour the ligand in red")
        // And a word the GRAMMAR reads as a colour, which the palette
        // does not parse by that spelling: the name was never found
        // where it stood, and the figure was painted crimson.
        for taken in ["crimson", "gray", "light grey"] {
            guard let st = try? Canon.parse("use red as \(taken)"),
                  let d = NamedColour.definition(st) else { continue }
            #expect(NamedColour.refusal(d)?.contains("already") == true,
                    "\(taken) was taken as a name")
        }
        let crimson = try #require(NamedColour.definition(
            try Canon.parse("use red as crimson")),
            "`use red as crimson` no longer parses as a definition, so the refusal was not asked")
        #expect(NamedColour.refusal(crimson) != nil)
        // A definition is `use COLOUR as NAME` and nothing else.
        #expect(NamedColour.definition(
            try Canon.parse("use the Press style")) == nil)
        #expect(NamedColour.definition(
            try Canon.parse("load 1atp as the mutant")) == nil)
    }

    @Test("the longer name is read first, and a later line renames")
    func longerFirst() throws {
        let table = ["sky": "#3366CC", "skylight": "#AABBCC"]
        let st = NamedColour.resolve(
            try Canon.parse("colour the ligand in skylight"), with: table)
        #expect(st.render() == "colour the ligand in #AABBCC")
        let s = try scene(["use #3366CC as sky", "use #112233 as sky",
                           "colour the ligand in sky"])
        #expect(s.script.last == "colour the ligand in #112233")
    }

    /// The tool reads a script before it runs it, and one of those
    /// passes resolves every object: it said nothing in the structure
    /// was called `sky` about a line that went on to paint it.
    @Test("a whole script is resolved before anything reads it")
    func wholeScript() throws {
        let script = try Script.parse("""
            colour the ligand in sky
            use #3366CC as sky
            # a comment stays a comment
            colour the ligand in sky
            """)
        let r = NamedColour.resolved(script)
        #expect(r.script.statements.map { $0.render() } == [
            "colour the ligand in sky",      // before the name: untouched
            "use #3366CC as sky",
            "colour the ligand in #3366CC"])
        #expect(r.script.lines.count == script.lines.count)
        #expect(r.said.count == 1)
        #expect(r.said[0].contains("`colour the ligand in sky` is "
                                   + "`colour the ligand in #3366CC`"))
        // A script that names nothing is the script.
        let plain = try Script.parse("colour the ligand in red")
        #expect(NamedColour.resolved(plain).script == plain)
        #expect(NamedColour.resolved(plain).said.isEmpty)
    }

    @Test("the opening look takes back the figure, not the names")
    func namesOutliveTheLook() throws {
        let s = try scene(["use #3366CC as sky", "use the opening look",
                           "colour the ligand in sky"])
        #expect(s.script.last == "colour the ligand in #3366CC")
    }
}

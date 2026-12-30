import Testing
@testable import GAWPStyle
@testable import GAWPGrammar
@testable import GAWPData

/// **THE SCENE HOLDS WHAT THE SCRIPT SAID ABOUT THE FURNITURE, AND THE SAVE
/// PANEL OPENS ON IT.** See `Furniture` and `FurnitureTests`.
@Suite("the scene and the export options read the furniture from the script")
struct FurnitureSceneTests {
    func scene(_ lines: [String]) throws -> SceneState {
        var s = SceneState()
        for line in lines { _ = s.apply(try Canon.parse(line)) }
        return s
    }

    @Test("a script that says nothing leaves every surface its default")
    func nothingSaid() throws {
        let s = try scene(["show the protein as cartoon"])
        #expect(s.scaleBar == nil)
        #expect(s.legendShown == nil)
        #expect(s.title == nil)
        let o = FigureOptions.read(s.script)
        #expect(o.scaleBar == FigureOptions.scaleBarByDefault)
        #expect(o.legend == FigureOptions.legendByDefault)
    }

    /// The statement is a scene statement: it is not given a style, is not
    /// put among the hidden selections, and labels nothing.
    @Test("the furniture is switched, not selected")
    func switched() throws {
        let s = try scene(["show a 10 Å scale bar", "hide the legend",
                           "label the figure as Kinase with ATP"])
        #expect(s.scaleBar == Furniture.ScaleBar(shown: true, ångströms: 10))
        #expect(s.legendShown == false)
        #expect(s.title == .text("Kinase with ATP"))
        #expect(s.styles.isEmpty, "\(s.styles)")
        #expect(s.hidden.isEmpty, "\(s.hidden)")
        #expect(s.labelled.isEmpty, "\(s.labelled)")
        // And the lines are in the script, which is what a figure carries.
        #expect(s.script == ["show a 10 Å scale bar", "hide the legend",
                             "label the figure as Kinase with ATP"])
    }

    @Test("the title's words: the author's, or the structure's name")
    func titleWords() throws {
        var s = try scene(["label the figure as Kinase with ATP"])
        #expect(s.titleWords(structure: "1atp") == "Kinase with ATP")
        s = try scene(["label the figure"])
        #expect(s.titleWords(structure: "1atp") == "1ATP")
        #expect(s.titleWords(structure: nil) == nil,
                "a title with no words and no structure has nothing to say")
        s = try scene(["label the figure", "hide the title"])
        #expect(s.titleWords(structure: "1atp") == nil)
    }

    /// **THE PANEL OPENS ON WHAT THE SCRIPT SAYS.** Before 2026-12-30 it
    /// opened on the defaults whatever the script said, so exporting a
    /// script that asked for a scale bar wrote a figure without one.
    @Test("the export options read the script")
    func optionsReadTheScript() {
        var o = FigureOptions.read(["show the scale bar"])
        #expect(o.scaleBar)
        #expect(o.bar == Furniture.ScaleBar(shown: true))
        o = FigureOptions.read(["show a 10 Å scale bar", "hide the legend"])
        #expect(o.scaleBar)
        #expect(o.scaleBarÅngströms == 10)
        #expect(o.bar == Furniture.ScaleBar(shown: true, ångströms: 10))
        #expect(!o.legend)
        o = FigureOptions.read(["show a 10 Å scale bar", "hide the scale bar"])
        #expect(!o.scaleBar)
        #expect(o.bar == Furniture.ScaleBar(shown: false),
                "a bar that is off carried a length to the writer")
    }

    /// **AND WHAT THE PANEL CHANGES GOES BACK INTO THE SCRIPT**, one line
    /// per thing changed, each of which reads back as the same choice.
    @Test("a changed radio button is a line in the script")
    func optionsWriteTheScript() throws {
        let before = FigureOptions.read([])
        #expect(before.statements(changedFrom: before).isEmpty,
                "exporting at the same settings added a line")

        var ticked = before
        ticked.scaleBar = true
        ticked.legend = false
        let lines = ticked.statements(changedFrom: before)
        #expect(lines == ["show the scale bar", "hide the legend"],
                "\(lines)")
        let back = FigureOptions.read(lines)
        #expect(back.scaleBar == ticked.scaleBar)
        #expect(back.legend == ticked.legend)

        // The layout and resolution are still the one `export` sentence,
        // and only when they changed.
        var resized = before
        resized.dpi = 600
        #expect(resized.statements(changedFrom: before) == [resized.sentence])
        for line in lines + [resized.sentence] { _ = try Canon.parse(line) }
    }

    @Test("an arrow is a label with no words")
    func arrow() throws {
        let st = try Canon.parse("label the ligand with an arrow")
        #expect(LabelContent.read(st) == .arrow)
        #expect(LabelContent.refusal(for: st) == nil)
        let s = try scene(["label the ligand with an arrow"])
        #expect(s.labelled == ["the ligand"])
        #expect(s.labelContent["the ligand"] == .arrow)
        // It is still a label: `hide the labels` takes it off.
        let gone = try scene(["label the ligand with an arrow",
                              "hide the labels"])
        #expect(gone.labelled.isEmpty)
    }

    /// The engine says "that is not atoms" rather than looking a scale bar
    /// up as a residue name, and the report does not call the statement
    /// unapplied.
    @Test("the engine does not go looking for a scale bar among the atoms",
          arguments: ["the scale bar", "a 10 Å scale bar", "the legend",
                      "the figure", "the title"])
    func notAtoms(_ phrase: String) throws {
        // The resolver answers "nothing", which is what the engine would
        // say of a phrase that is not atoms; the report must not turn that
        // into "not applied" for a statement the scene has just honoured.
        for verb in ["show", "hide"] {
            let st = try Canon.parse("\(verb) \(phrase)")
            let notices = UnappliedStatements.forEmptyResolution(
                statements: [st]) { _, _, _ in .count(0) }
            #expect(notices.isEmpty, "\(verb) \(phrase): \(notices)")
        }
        #expect(Furniture.names(phrase))
    }
}

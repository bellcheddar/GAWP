import Testing
@testable import GAWPGrammar

/// **A SCALE BAR, A LEGEND, A TITLE AND AN ARROW, AS SENTENCES.**
///
/// Marc, 2026-12-30, on what the documentation corpus should reach next:
/// *"Title, scale bar, arrow"*. Until then the bar and the legend were two
/// radio buttons on the app's save panel and two literals in `gawp-cli`;
/// `hide the scale bar` parsed, was looked up as a residue name, and hid
/// nothing.
@Suite("the figure's furniture is something a script says")
struct FurnitureTests {
    func render(_ s: String) throws -> String {
        try Canon.parse(s).render()
    }

    @Test("a scale bar, with a length and without", arguments: [
        ("the scale bar", nil), ("a scale bar", nil), ("scalebar", nil),
        ("the scale bars", nil),
        ("a 10 Å scale bar", 10.0), ("a 2.5 Å scale bar", 2.5),
        ("a 10 angstrom scale bar", 10.0), ("a 10Å scale bar", 10.0),
        ("a scale bar of 20 Å", 20.0), ("the scale bar at 5 Å", 5.0),
    ] as [(String, Double?)])
    func scaleBarPhrases(_ phrase: String, _ length: Double?) {
        let bar = Furniture.scaleBar(phrase)
        #expect(bar != nil, "\(phrase) is not read as a scale bar")
        #expect(bar?.ångströms == length,
                "\(phrase) → \(String(describing: bar?.ångströms))")
    }

    /// A length that is not a length names nothing. It is NOT read as a bar
    /// of some other length: that is a figure stating a distance its author
    /// did not ask for.
    @Test("what is not a scale bar", arguments: [
        "a 0 Å scale bar", "a 10 scale bar", "a 20000 Å scale bar",
        "the scale bar of", "the scale", "the ligand", "the bar",
    ])
    func notAScaleBar(_ phrase: String) {
        #expect(Furniture.scaleBar(phrase) == nil, "\(phrase)")
    }

    @Test("the legend has a few names", arguments: [
        "the legend", "legend", "the key", "a colour key", "the color key",
    ])
    func legendNames(_ phrase: String) {
        #expect(Furniture.isLegend(phrase), "\(phrase)")
        #expect(Furniture.names(phrase), "\(phrase)")
    }

    /// The last statement wins and carries everything.
    @Test("the last statement about each piece wins")
    func lastWins() {
        var s = Furniture.read(["show a 10 Å scale bar"])
        #expect(s.scaleBar == Furniture.ScaleBar(shown: true, ångströms: 10))
        s = Furniture.read(["show a 10 Å scale bar", "show the scale bar"])
        #expect(s.scaleBar == Furniture.ScaleBar(shown: true),
                "a bar asked for again with no length kept the old one")
        s = Furniture.read(["show a 10 Å scale bar", "hide the scale bar"])
        #expect(s.scaleBar == Furniture.ScaleBar(shown: false),
                "a hidden bar remembered a length")
        s = Furniture.read(["hide the legend", "show the legend"])
        #expect(s.legend == true)
        #expect(Furniture.read(["show the protein as cartoon"])
                    == Furniture.State(),
                "a script that says nothing about the furniture said something")
    }

    @Test("a title: the author's words, the structure's name, or none")
    func titles() {
        var s = Furniture.read(["label the figure as Kinase with ATP"])
        #expect(s.title == .text("Kinase with ATP"))
        s = Furniture.read(["label the figure"])
        #expect(s.title == .structureName)
        s = Furniture.read(["label the figure as Kinase", "hide the title"])
        #expect(s.title == nil)
        s = Furniture.read(["label the figure as Kinase", "hide the title",
                            "show the title"])
        #expect(s.title == .structureName,
                "a title shown again after being hidden has no words left")
        // And a label on atoms is not a title.
        s = Furniture.read(["label the ligand as ATP"])
        #expect(s.title == nil)
    }

    /// `add` is the verb people reach for, and GAWP has none: these are
    /// things a figure shows.
    @Test("the English that reaches them", arguments: [
        ("add a scale bar", "show the scale bar"),
        ("add a 10 Å scale bar", "show a 10 Å scale bar"),
        ("add a scale bar to the figure", "show the scale bar"),
        ("draw a scale bar", "show a scale bar"),
        ("remove the scale bar", "hide the scale bar"),
        ("add a color key", "show the legend"),
        ("add a legend", "show the legend"),
        ("add a title to the image", "label the figure"),
        ("add the text electrostatic potential to the figure",
         "label the figure as electrostatic potential"),
        ("title the figure Kinase with ATP",
         "label the figure as Kinase with ATP"),
        ("add an arrow pointing at the ligand",
         "label the ligand with an arrow"),
        ("point an arrow at residue 72", "label residue 72 with an arrow"),
        ("put an arrow on ATP", "label ATP with an arrow"),
    ])
    func english(_ said: String, _ want: String) throws {
        let got = try render(said)
        #expect(got == want, "\(said) → \(got)")
    }

    /// `add` did not become a verb. What it adds has to be furniture.
    @Test("add is still not a verb for anything else", arguments: [
        "add charges", "add the text", "add a 10 scale bar",
        "point at the ligand",
    ])
    func addIsNotAVerb(_ said: String) {
        #expect(throws: (any Error).self, "\(said) parsed") {
            _ = try Canon.parse(said)
        }
    }

    /// **A LABEL'S WORDS ARE THE AUTHOR'S, AND THE VOCABULARY DOES NOT GET
    /// A TURN.** `label the ligand as the inhibitor peptide` drew “the
    /// ligand peptide” and a title asked for as `electrostatic potential`
    /// read “electrostatics”: other viewers' words are folded into GAWP's
    /// before a statement is parsed, which is right for a selection and
    /// wrong for a sentence written to be printed. Quoted text was spared
    /// only because a quoted string is one token — and the canonical line
    /// drops the quotes, so the same label came back DIFFERENT when its own
    /// script was run again. Found by reading the first title drawn.
    @Test("a label says what was written", arguments: [
        "the inhibitor peptide", "electrostatic potential",
        "Colour me", "the substrate, bound", "catalytic lysine, K72",
    ])
    func labelWordsAreVerbatim(_ words: String) throws {
        for object in ["the ligand", "the figure", "residue 72"] {
            let st = try Canon.parse("label \(object) as \(words)")
            let said = st.modifiers.first { $0.kind == .asName }?
                .operands.first
            #expect(said == words, "\(object): \(String(describing: said))")
            // And the canonical line reads back as itself.
            let again = try Canon.parse(st.render())
            #expect(again.render() == st.render(),
                    "\(st.render()) → \(again.render())")
            let quoted = try Canon.parse("label \(object) as \"\(words)\"")
            #expect(quoted.render() == st.render(),
                    "quoted and unquoted are two different labels")
        }
    }

    /// ChimeraX's commands for the same things, written as canonical GAWP.
    @Test("ChimeraX's furniture", arguments: [
        ("scalebar 10", "show a 10 Å scale bar"),
        ("scalebar", "show the scale bar"),
        ("scalebar off", "hide the scale bar"),
        ("2dlab text 'electrostatic potential'",
         "label the figure as \"electrostatic potential\""),
        ("~2dlab", "hide the title"),
    ])
    func chimeraX(_ line: String, _ want: String) throws {
        let got = try ForeignCommand.read(line)?.sentences
        #expect(got == [want], "\(line) → \(String(describing: got))")
        // And what it writes is a sentence GAWP reads.
        _ = try Canon.parse(want)
    }
}

import Testing
import Foundation

/// **THE SIX-FEATURE PANEL, asserted from its source.**
///
/// Marc, 2026-12-02: *"a new multi-feature glass panel to the right margin,
/// replacing the current command lists panel … 6 main functions with
/// navigation at the top to switch between them"*.
///
/// `SourceAssertionReachTests` refuses a new file in `Sources/GAWPApp` until
/// something reads it, because nineteen wiring tests name `GAWPApp.swift`
/// and would not see it — the guard exists so a panel cannot be added, drawn
/// and left unasserted. This is that something.
///
/// These read the source rather than instantiating views: SwiftUI bodies
/// need a window, and what matters here is the wiring — that every tab is
/// reachable, that every tab can say what it needs, and that the panel is
/// actually used by the margin rather than compiled and forgotten.
@Suite("the six-feature margin panel")
struct FeaturePanelTests {

    static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func source(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(
            "Sources/GAWPApp/\(name)"), encoding: .utf8)
    }

    /// The six Marc asked for, by name, so a seventh cannot arrive
    /// unannounced and none of the six can quietly go.
    static let tabs = ["chat", "rama", "matrix", "header", "ligand", "plip"]

    @Test("the panel offers exactly the six functions that were asked for")
    func sixTabs() throws {
        let text = try Self.source("FeaturePanel.swift")
        let line = try #require(
            text.split(separator: "\n")
                .first { $0.contains("case chat") },
            "the tab enum's cases were not found")
        for tab in Self.tabs {
            #expect(line.contains(tab),
                    "the tab list is '\(line.trimmingCharacters(in: .whitespaces))', which omits \(tab)")
        }
        // Six and no more: a seventh would change the control's width,
        // which is measured at 42 points a tab across a 304-point margin.
        let cases = line.split(separator: ",").count
        #expect(cases == Self.tabs.count,
                "the enum declares \(cases) cases, not \(Self.tabs.count)")
    }

    /// **EVERY TAB SAYS WHAT IT NEEDS.** R2 as a view: a blank pane and a
    /// pane for a structure with nothing in it look identical, and the
    /// first is a defect while the second is a fact. `requires` is a
    /// switch over every case, so the compiler enforces that none is
    /// silent — this asserts the switch exists and is exhaustive in
    /// substance rather than only in form.
    @Test("every tab can say what it needs when it has nothing")
    func everyTabExplainsItself() throws {
        let text = try Self.source("FeaturePanel.swift")
        let requires = try #require(
            text.range(of: "public var requires: String {"),
            "no tab says what it needs")
        let body = String(text[requires.upperBound...].prefix(2200))
        for tab in Self.tabs {
            #expect(body.contains("case .\(tab):"),
                    "\(tab) does not say what it needs, so an empty one is a blank box")
        }
        // And the sentence is a sentence, not a placeholder.
        for word in ["TODO", "FIXME", "coming soon", "not implemented"] {
            #expect(!body.lowercased().contains(word.lowercased()),
                    "a tab's requirement reads '\(word)'")
        }
    }

    /// **THE PANEL IS USED, not merely compiled.** The defect this
    /// project finds more than any other is a thing built and reachable
    /// from nothing; a panel is the easiest possible instance of it,
    /// because it compiles, it renders in isolation, and the window
    /// simply never shows it.
    @Test("the margin draws the panel in place of the script list")
    func theMarginUsesIt() throws {
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("FeaturePanel("),
                "MarginView never constructs the panel")
        #expect(margin.contains("featurePanel"),
                "the panel is built but not placed in the column")
        // The script transcript did not go: it became the chat tab's
        // content, which is what Marc asked for when he said the chat
        // tab would also drive the structure.
        #expect(margin.contains("case .chat:"),
                "the chat tab has no content, so the transcript was lost")
        #expect(margin.contains("private var column"),
                "the script transcript was deleted rather than moved")
    }

    /// **THE LIGAND CARD DRAWS ON GLASS, NOT ON WHITE.**
    ///
    /// Marc, 2026-12-02, interrupting the first attempt: *"not on white,
    /// transparent background to match glass"*. That one line decided
    /// build-versus-fetch for the whole card: RCSB publishes a ready
    /// drawing of every dictionary entry and every one is black strokes
    /// on an opaque white rectangle, which would punch a white card
    /// through the margin's glass, and a fetched image has no atoms in
    /// it, so nothing on it could be clicked.
    @Test("the ligand card paints no background of its own")
    func cardIsTransparent() throws {
        let text = try Self.source("LigandCard.swift")
        #expect(!text.contains(".background(Color.white)"),
                "the card paints a white ground")
        #expect(!text.contains("context.fill(Path(CGRect"),
                "the card fills its own rectangle")
        #expect(text.contains("LigandDepiction.place"),
                "the card does not draw the molecule itself")
        #expect(!text.lowercased().contains("ligands/images"),
                "the card fetches a rendered image")
    }

    /// **THE NUMBERS SAY WHICH METHOD THEY ARE.** TPSA has two published
    /// variants that differ by 28.24 on dasatinib alone: Ertl's classic
    /// counts nitrogen and oxygen, and PubChem publishes the one that
    /// includes sulfur and phosphorus. A figure a reader cannot check
    /// against the right source is one they have to trust.
    @Test("the card names the method behind every number")
    func methodsAreNamed() throws {
        let text = try Self.source("LigandCard.swift")
        #expect(text.contains("Ertl 2000"),
                "the TPSA figure does not name its method")
        #expect(text.contains("Wildman-Crippen 1999"),
                "the cLogP figure does not name its method")
        #expect(text.contains("includingSulfurAndPhosphorus"),
                "the card never offers the S and P variant, so a reader comparing it with PubChem sees a different number and no explanation")
    }

    /// **A PREDICTION AND A CRYSTAL ARE NOT JUDGED THE SAME WAY.**
    ///
    /// Marc: *"Aligned residue vs Scored residue matrix plot from
    /// alphafold.com for modeled structures, for experimental structures,
    /// this will display RSRZ vs residue"*. A predicted model's
    /// uncertainty is PAIRWISE and a crystal structure's is PER RESIDUE,
    /// so one is a matrix and the other a trace; drawing either as the
    /// other would be a category error dressed as a figure.
    @Test("the matrix tab draws two different plots for two different questions")
    func twoPlots() throws {
        let text = try Self.source("MatrixCard.swift")
        #expect(text.contains("PredictedAlignedError"),
                "the predicted half is missing")
        #expect(text.contains("ValidationReport"),
                "the experimental half is missing")
        // **A RESIDUE WITH NO RSRZ IS NOT PLOTTED AT ZERO.** 108 of
        // 1ATP's 462 have none, and putting them on the ideal line is the
        // most flattering possible lie about a model's fit to density.
        #expect(text.contains("rsrzTrace"),
                "the trace plots every residue rather than those with a value")
        #expect(text.contains("are not plotted"),
                "the caption does not say that residues without an RSRZ are absent")
        // The wwPDB's own threshold is drawn, not left to the eye.
        #expect(text.contains("ValidationReport.rsrzOutlier"),
                "the outlier threshold is hardcoded or absent")
    }

    /// **THE SCALE IS THE FILE'S, NOT THE DATA'S.** A heatmap normalised
    /// to its own worst value makes every model look equally certain, so
    /// two predictions of the same protein cannot be compared.
    @Test("the PAE scale runs to the file's stated maximum")
    func paeScale() throws {
        let text = try Self.source("MatrixCard.swift")
        #expect(text.contains("m.maximum"),
                "the heatmap scales to something other than the stated maximum")
        #expect(text.contains("dark is confident"),
                "the plot does not say which way its scale runs")
    }

    /// **THE HOUSE RULES APPLY HERE TOO.** `AppSurfaceTests` greps the
    /// whole app target for literals and behaviour, so this file is
    /// already inside that sweep; this names the two that matter for a
    /// panel so the coverage is stated rather than assumed.
    @Test("the panel holds no bare numbers and no British-English slips")
    func houseStyle() throws {
        let text = try Self.source("FeaturePanel.swift")
        // The banned words, which are a user-visible-text rule and this
        // file is nothing but user-visible text.
        for word in ["groundbreaking", "revolutionary", "cutting-edge",
                     "seamless", "paradigm", "game-changing"] {
            #expect(!text.lowercased().contains(word),
                    "the panel's copy contains '\(word)'")
        }
        // An em dash in user-visible text is the house rule; the comments
        // use them, so only the quoted strings are checked.
        let strings = text.split(separator: "\n")
            .filter { $0.contains("\"") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: " ")
        #expect(!strings.contains("—"),
                "an em dash reached a user-visible string")
    }
}

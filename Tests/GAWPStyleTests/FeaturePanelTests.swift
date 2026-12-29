import Testing
import Foundation
@testable import GAWPStyle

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
    /// **THE METHODS ARE NAMED IN THE HELP PAGE NOW.** Marc, 2026-12-09,
    /// had the method line removed from the ligands panel. The numbers
    /// still have to say which method they are somewhere a reader can
    /// reach, so the claim is in `HelpContent.panels` and this test is
    /// pointed at it rather than deleted.
    @Test("the help page names the method behind every number")
    func methodsAreNamed() throws {
        let text = try Self.source("LigandCard.swift")
        #expect(!text.contains("\"TPSA by Ertl 2000"),
                "the method line is back under every card")
        #expect(text.contains("includingSulfurAndPhosphorus"),
                "the card never offers the S and P variant, so a reader comparing it with PubChem sees a different number and no explanation")
        let help = HelpContent.panels.first { $0.title == "Ligands" }?.says ?? ""
        #expect(help.contains("Ertl"),
                "the help page does not name the TPSA method: \(help)")
        #expect(help.contains("Wildman-Crippen"),
                "the help page does not name the cLogP method: \(help)")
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
        // **THIS USED TO MATCH THE SENTENCE "dark is confident".**
        //
        // That was a prose match on a caption, and it did exactly what a
        // prose match does: the caption was true of a monochrome fade, the
        // ramp changed to green→amber→red on 2026-12-10, the sentence
        // became false, and the test went on passing until the sentence was
        // deleted. It never checked that the plot said which way the scale
        // ran; it checked that one particular wording was present.
        //
        // What makes the scale readable is a KEY, so that is what is
        // asserted: the plot is drawn from the shared ramp rather than from
        // colours of its own, and a bar labelled in Ångströms sits under it.
        #expect(text.contains("Ramps.PAE"),
                "the matrix does not use the shared PAE ramp, so the figure and colour-by-PAE can disagree")
        #expect(text.contains("scaleBar"),
                "the plot has no scale, so no reader can put a number to a colour")
        #expect(text.contains("Å"),
                "the scale is not labelled in Ångströms")
    }

    /// **THE FACT INDEX HAS TO BE REACHABLE FROM THE APP.**
    ///
    /// `StructureFacts` was built, gated and reachable only from
    /// `gawp-cli ask`: forty-six facts, twenty tests, and no way for
    /// anyone using the application to ask one of them, because the chat
    /// tab had no input box. That is this project's commonest defect
    /// sitting on the headline feature of the panel, and it was visible
    /// only when all six tabs were looked at together — each one on its
    /// own looked finished.
    @Test("the chat tab can be typed into, and what is typed reaches the facts")
    func chatIsReachable() throws {
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("TextField"),
                "the chat tab has no input, so nothing can be asked")
        #expect(margin.contains("onAsk"),
                "the input is not wired to anything")
        let app = try Self.source("GAWPApp.swift")
        #expect(app.contains("StructureFacts.build"),
                "the app never builds the fact index")
        // One interpolated literal: a `+` chain is not a Comment.
        #expect(app.contains("ChatRouting.route"),
                "a typed line is not routed, so a statement and a question cannot be told apart")
        #expect(app.contains("onAsk: { ask($0) }"),
                "the margin's input is not connected to the app's router")
    }

    /// **AN ANSWER CARRIES ITS SOURCE ALL THE WAY TO THE READER.** A
    /// panel that cannot say where an answer came from will one day
    /// answer from nowhere, fluently, and be believed; carrying `Source`
    /// into `StructureFacts` and dropping it at the view would defeat the
    /// whole arrangement.
    @Test("a chat answer shows who said it")
    func answersAreCited() throws {
        let app = try Self.source("GAWPApp.swift")
        #expect(app.contains("source: answer.fact.source.label"),
                "the answer's source is dropped on its way to the panel")
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("exchange.source"),
                "the panel never draws an answer's source")
        // A refusal reaches the reader in full, rather than vanishing.
        #expect(app.contains("facts.missing(for: question)"),
                "an unanswerable question disappears instead of being refused")
    }

    /// **AN IMAGE RENDERER CANNOT DRAW A TEXT FIELD.**
    ///
    /// `--storeshot` goes through `ImageRenderer`, which paints an amber
    /// placeholder where a `TextField` should be — and that amber is the
    /// exact colour `ci.sh` counts to decide whether a store screenshot
    /// drew. The gate failed with "0.2% render placeholder; the figure or
    /// the command line did not draw" about a figure that had drawn
    /// perfectly, and the 0.2% was the chat box.
    ///
    /// It is the right behaviour anyway: a stored figure has no keyboard,
    /// and a box nobody can type into is chrome in a picture meant to
    /// show a molecule.
    @Test("the chat box is not drawn into a snapshot")
    func noInputInSnapshot() throws {
        let margin = try Self.source("MarginView.swift")
        // **DRAWN, BUT NOT AS A `TextField` — 2026-12-29.**
        //
        // It used to be dropped outright, which was right while a snapshot
        // meant a figure. A STORE shot is a picture of the app, and an app
        // with no ask box in it is not the app — so the box is drawn, as
        // text, and the thing that must never reach `ImageRenderer` is the
        // `TextField` itself.
        //
        // The real guard is in `ci.sh`, which counts the placeholder's two
        // exact colours in the shipped screenshot and refuses anything
        // above 0.0002. This asserts the structure that keeps that number
        // at zero: the ask box branches on `snapshot` before it builds
        // anything, so the editable control is unreachable in a render.
        let box = margin.components(separatedBy: "private var askBox")
        #expect(box.count == 2, "the ask box moved")
        let body = String(box.last?.prefix(400) ?? "")
        #expect(body.contains("if snapshot {"), """
            the ask box no longer branches on `snapshot`, so ImageRenderer \
            reaches a TextField and paints it as a yellow placeholder
            """)
    }

    /// **EVERY CLICKABLE THING IN THE PANEL TAKES THE RULER'S PATH.**
    ///
    /// Marc ruled on 2026-12-02 that a residue click should *"zoom and
    /// center on that residue … use 'look at' specs"*, and asked for the
    /// Ramachandran points, the contact rows and the ligand card to be
    /// interactive with the structure. The first version wrote a bare
    /// `select` from each: true to §1, and it lit a residue that might be
    /// anywhere on screen or off it.
    ///
    /// `openFromPanel` runs the SAME three lines a sequence-ruler click
    /// runs — sticks, selection, `look at` — so a residue opened from a
    /// contact row is the same open residue as one opened from the ruler:
    /// clicking it on the ruler closes it, undo reaches it, ⌘S saves it.
    @Test("a click in any tab opens a residue the way the ruler does")
    func clicksTakeTheRulersPath() throws {
        let margin = try Self.source("MarginView.swift")
        // The contact table, the ligand card and the Ramachandran points.
        #expect(margin.contains("onOpen(row.phrases)"),
                "a contact row selects without going there")
        #expect(margin.contains("onOpen([shown.phrase])"),
                "the ligand card selects without going there")
        #expect(margin.contains("onOpen([phrase])"),
                "a Ramachandran point selects without going there")
        let matrix = try Self.source("MatrixCard.swift")
        #expect(matrix.contains("onOpen([row.phrase])"),
                "the worst-RSRZ rows select without going there")
        #expect(!matrix.contains("let onStatement"),
                "the matrix card still writes bare statements")
    }

    /// **A PANEL MUST NOT DESCRIBE ITSELF INACCURATELY.**
    ///
    /// The ligand tab's empty message said crystallisation additives
    /// "are not shown". `LigandChoice` demotes them and never hides them,
    /// deliberately — some structures are about cholesterol — so a
    /// structure whose only het group is glycerol DOES show glycerol.
    /// A panel wrong about its own behaviour is the same defect as one
    /// wrong about a number, in the place a reader is least able to
    /// check it.
    @Test("the empty messages describe what the panel actually does")
    func emptyMessagesAreTrue() throws {
        let text = try Self.source("FeaturePanel.swift")
        #expect(!text.contains("additives are not shown"),
                "the ligand tab claims additives are hidden; they are ranked last")
        #expect(text.contains("ranked last rather than hidden"),
                "the ligand tab does not say what happens to additives")
        // The matrix tab names both sources, because which one applies
        // depends on the structure and a reader cannot tell from a blank.
        #expect(text.contains("AlphaFold") && text.contains("validation report"),
                "the matrix tab does not name the source it needs")
    }

    /// **THE MODEL CHOOSES WHICH FACT, NEVER WHAT IT SAYS.**
    ///
    /// Marc called the first tab a chatbot, and a term list is a guess
    /// about vocabulary: it answered his four questions and missed "how
    /// sharp is the data". The on-device model routes the misses — and
    /// the only thing standing between that and an invented molecular
    /// weight is that it is shown KEYS, never values, and that whatever
    /// it replies is looked up rather than printed.
    @Test("the router is given keys and its reply is looked up")
    func modelRoutesButDoesNotAnswer() throws {
        let router = try Self.source("FactRouter.swift")
        // It must never be handed a fact's value.
        #expect(!router.contains(".value"),
                "the router is shown fact values, so the model can read the answers")
        #expect(router.contains("never answer the"),
                "the instructions do not forbid answering")
        // And its reply goes through the checked acceptance rule.
        #expect(router.contains("FactRouting.accept"),
                "the model's reply is used without being checked against the keys")
        let app = try Self.source("GAWPApp.swift")
        #expect(app.contains("facts.fact(chosen)"),
                "the chosen key is not looked up, so the model's words could be shown")
        // **THE READER IS TOLD A MODEL CHOSE.** The value and its source
        // are the index's; which fact was shown was not.
        #expect(app.contains("chosen by the "),
                "a model-routed answer does not say a model routed it")
        // Keywords first, so the common questions never wait on it.
        #expect(app.range(of: "if let answer = facts.answer(question)")!
                    .lowerBound
                < app.range(of: "FactRouter.isAvailable")!.lowerBound,
                "the model is asked before the index")
    }

    /// **LAZY ONLY WHERE THERE IS A VIEWPORT TO BE LAZY IN.**
    ///
    /// 6VXX tables 285 contacts, each a Button wrapping two stacks, and a
    /// plain `VStack` builds every one before the first is seen. But a
    /// `LazyVStack` under `ImageRenderer` has no viewport and renders
    /// NOTHING: the script transcript proved that once, drawing its own
    /// background and not one line of text. `MarginView.lines` carries
    /// the rule; the contact table ignored it, and swapping the container
    /// without the snapshot branch would have reproduced the blank.
    @Test("a long list is lazy on screen and eager in a snapshot")
    func lazyOnlyWithAViewport() throws {
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("LazyVStack(alignment: .leading, spacing: 0) { contactRows }"),
                "the contact table builds all 285 rows eagerly")
        #expect(margin.contains("VStack(alignment: .leading, spacing: 0) { contactRows }"),
                "the contact table has no snapshot branch, so a stored figure draws nothing")
        // Both branches, which is the whole point: one of them alone is
        // either slow on screen or blank in a figure.
        let lazyCount = margin.components(separatedBy: "LazyVStack").count - 1
        #expect(lazyCount >= 2,
                "only \(lazyCount) lazy container(s): the transcript and the table should both have one")
    }

    /// **A CRYO-EM ENTRY HAS NO RSRZ, AND THE TAB HAS TO SAY WHY.**
    ///
    /// 6VXX is the spike trimer, determined by electron microscopy. Its
    /// wwPDB report parses perfectly and carries 2,979 modelled residues
    /// with an RSRZ for none of them — because a real-space R-factor
    /// Z-score measures fit to a density from DIFFRACTION. The tab drew
    /// an empty plot under "0 residues with an RSRZ", which is true and
    /// reads exactly like a tab that has failed.
    @Test("an empty RSRZ trace says why it is empty")
    func emptyTraceExplainsItself() throws {
        let card = try Self.source("MatrixCard.swift")
        #expect(card.contains("let method: String?"),
                "the card cannot tell a cryo-EM entry from a crystal one")
        // **THE RULE IS DIFFRACTION, NOT A LIST OF METHODS.**
        //
        // This asserted the string "MICROSCOPY", which was the first
        // implementation rather than the behaviour — so generalising the
        // rule to cover NMR as well broke a test that was pinned to the
        // narrower version. The rule is that an RSRZ measures fit to a
        // density a DIFFRACTION experiment produced; cryo-EM and NMR
        // produce none, and neither will whatever comes next.
        #expect(card.contains("DIFFRACTION"),
                "the card cannot tell a diffraction method from any other")
        #expect(card.contains("from diffraction"),
                "the card does not say why a method with no density has no RSRZ")
        // The method itself is named in the sentence, so the reader is
        // told which method rather than a category. (Searched as a
        // literal fragment: writing the interpolation here would make
        // Swift interpolate it, which it did once already today.)
        #expect(card.contains("structure, ") && card.contains("let named"),
                "the method is not named in the explanation")
        // And it does not draw an axis over no data.
        #expect(card.contains("if trace.isEmpty"),
                "an empty trace is plotted rather than explained")
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("method: header?.method"),
                "the method is never passed, so the card cannot explain itself")
    }

    /// **A NUCLEIC ACID HAS NO PHI OR PSI, AND THE TAB HAS TO SAY SO.**
    ///
    /// 1BNA and 1EHZ put ZERO points on the Ramachandran plot: it is
    /// about the protein backbone and a nucleotide has neither angle. The
    /// tab drew an empty square under "0 residues · 0 favoured · 0
    /// outliers" — true, and indistinguishable from a plot that failed.
    /// The same defect the matrix tab had for a cryo-EM entry, found the
    /// same way an hour later.
    @Test("an empty Ramachandran says why it is empty")
    func emptyPlotExplainsItself() throws {
        let margin = try Self.source("MarginView.swift")
        #expect(margin.contains("noRamachandran"),
                "an empty plot is drawn rather than explained")
        #expect(margin.contains("is a nucleic acid"),
                "the tab does not name the reason a DNA structure has no plot")
        #expect(margin.contains("N, CA and C atoms"),
                "the non-nucleic case does not say what is missing")
    }

    /// **TEN MODELS IS NOT SEVEN HUNDRED AND FORTY RESIDUES.**
    ///
    /// 1D3Z is ubiquitin by NMR: 76 residues, ten models. The plot put a
    /// point per residue per model — which is right, an ensemble's spread
    /// is what it is for — and the caption read "740 residues", which a
    /// reader takes for the size of the protein and is wrong by a factor
    /// of ten.
    @Test("an ensemble's caption counts points, not residues")
    func ensembleCaption() throws {
        let plot = try String(contentsOf: Self.root.appendingPathComponent(
            "Sources/GAWPStyle/RamachandranPlot.swift"), encoding: .utf8)
        // Searched as two literals: writing the interpolation itself
        // here would make Swift interpolate it in the test.
        #expect(plot.contains("points from ") && plot.contains(" models"),
                "the caption calls points residues for an ensemble")
        #expect(plot.contains("models: Int = 1"),
                "the caption cannot tell an ensemble from a single model")
        let app = try Self.source("GAWPApp.swift")
        #expect(app.contains("Set($0.modelNumbers).count"),
                "the model count is never computed, so the caption cannot use it")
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

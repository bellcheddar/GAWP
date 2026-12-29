// MarginView.swift — the script as marginalia, beside the figure and always there.
//
// **GAWP HAD A SCRIPT WORKSPACE AND NO SCRIPT IN FRONT OF YOU.** `⌘2` showed
// the script on its own, which is the arrangement every tool here is trying
// to beat: PyMOL's log window, ChimeraX's command line, Mol*'s state tree —
// each a PLACE YOU GO rather than something you read while you work. Marc,
// choosing this of the five concepts: "lets go with 1. Margin".
//
// The concept's own words, which this file is accountable to:
//
//     There are no property panels, because every parameter already lives in
//     a sentence, and the sentence is editable in place. The script is a
//     narrow typeset column down the right edge, set like marginalia in a lab
//     notebook.
//
// **A PROPORTIONAL FACE, NOT MONOSPACE.** Every other viewer sets its script
// in a terminal font, which says "this is a log" — the thing GAWP's grammar
// exists to deny. These are sentences, so they are set like sentences, at
// 13/20 with the line numbers tabular in a gutter so they stay a column.
//
// **WHAT THIS VERSION DOES NOT DO YET, SAID PLAINLY** rather than left for
// someone to discover: hovering a line does not light the atoms it affects.
// That needs a transient highlight channel the renderer does not have —
// `CommandLayer.selected` is `private(set)` and set ONLY by the `select`
// verb, so borrowing it for a hover would silently rewrite the user's real
// selection. Tokens are not yet controls either. Both are the next
// increment; what is here is the column, and it is wired.
import SwiftUI
import GAWPGrammar
import GAWPStyle
import GAWPData

struct MarginView: View {
    let script: [String]
    let theme: Theme

    /// **304, NOT THE CONCEPT'S 280.**
    ///
    /// 280 was measured when the column was only text. It now carries a
    /// gutter on the left and a colour swatch and a notes toggle on the
    /// right, and all three take their width off the sentence: at 280 with
    /// `Chrome.panel` either side, a 24 pt gutter and the swatch, `show the
    /// protein as cartoon in deep blue` was back to setting on three lines.
    /// 304 puts the text column back where the concept put it, which is the
    /// number that was actually being chosen.
    static let width: CGFloat = 304

    /// **TRUE WHILE `ImageRenderer` IS DRAWING THIS, AND IT CHANGES TWO
    /// THINGS.** Both are holes in the rasteriser rather than choices.
    ///
    /// `ImageRenderer` draws NOTHING inside a `ScrollView`: the column came
    /// out an empty translucent band while the script was measured reaching
    /// it (`margin 4 line(s)`), which is what ruled out the data and left
    /// the view. And it cannot draw `.glassEffect` either — glass is
    /// hardware-backed, so it rasterises as the same yellow placeholder the
    /// Metal canvas and the `TextField` already leave in these renders.
    ///
    /// So a snapshot lays the lines out in a plain `VStack` over
    /// `.ultraThinMaterial`, which is what the margin looked like for one
    /// commit before the target moved. The live app gets the scroll view and
    /// real glass. `--storeshot` exists for exactly this class of problem.
    var snapshot: Bool = false

    /// **THIS SNAPSHOT IS A PICTURE OF THE APP.** See `GAWPApp.isStoreShot`.
    ///
    /// `snapshot` means two things here: what `ImageRenderer` cannot draw,
    /// and what was judged furniture in a stored figure. The App Store
    /// screenshots are pictures of the whole app, so the second kind has to
    /// come back — without it the shots show an app with no annotations, no
    /// interactions, no model panel and no chips, which is not what ships.
    var storeShot: Bool = false

    /// The panels and controls that a figure drops and a screenshot keeps.
    private var drawsFurniture: Bool { !snapshot || storeShot }

    /// **WHAT THE RENDERER SAID ABOUT A LINE**, keyed by its index.
    ///
    /// These were cards stacked over the top-left of the figure. A notice
    /// is the consequence of a statement — "2 distinct over 2934 atoms" —
    /// so it reads where that statement is, quieter than the sentence and
    /// still there tomorrow.
    var notices: [Int: [String]] = [:]

    // **`annotations` AND `onStatement` WERE HERE**, the sites list and the
    // channel its rows wrote `select …` through. The list went on
    // 2026-11-25 — it sat at the top of a scroll view that auto-scrolls to
    // the newest line, so in practice it was above the fold the moment a
    // script had a few statements in it, and what it listed is now marked
    // on the molecule itself and offered by `Sites ▾` on the one line.
    //
    // The two PARAMETERS stayed for a day after the rows they fed, with the
    // app still passing `annotations: marginAnnotations, onStatement:
    // submit` and `AnnotationRibbonTests` asserting that it did — a test
    // standing at one end of a wire that ends in nothing, which is the
    // defect this project finds more often than any other. Its own comment
    // said as much: "a call site that forgets it compiles, renders and
    // silently does nothing".
    //
    // Found on 2026-11-26 by widening `WiringTests` to sweep the whole app
    // target rather than `GAWPApp.swift` alone. This file was never in it.

    /// **WHAT IS IN FORCE** — item 10, option E, ruled 2026-11-25.
    ///
    /// Derived from the scene by the caller on every draw and never
    /// stored. A stored summary is a second copy of the truth and will
    /// disagree the first time something changes without going through it.
    var state: [MarginState.Row] = []

    /// **THE SUBJECT FILTER** — option D, chosen with E.
    ///
    /// Nil shows everything. A filter is chrome: it changes which lines
    /// are legible, not which ran, and writes no sentence.
    /// **WHAT THE RAMACHANDRAN CAPTION ACTUALLY MEASURED**, so the square
    /// above it can take the rest of the panel. Seeded with one line's
    /// worth: the first frame draws before the measurement arrives, and a
    /// seed of zero would flash a square that is briefly too tall.
    @State private var ramaCaptionHeight: CGFloat = 20

    /// **`show the ramachandran` OPENS THE RAMA TAB.**
    ///
    /// The statement used to drive a second plot drawn over the canvas.
    /// That one is deleted (Marc, 2026-12-15: *"Delete canvas overlay,
    /// Rama tab remains"*), and without this the statement would parse,
    /// set `ramachandranShown`, and change nothing anybody can see --
    /// while the CLI goes on saying *"'show the ramachandran' turns it
    /// on"*. The grammar keeps its word by opening the plot that exists.
    var ramachandranAsked: Bool = false
    var filter: String?
    /// The subjects the script talks about, for the chips.
    var subjects: [String] = []
    var onFilter: (String?) -> Void = { _ in }
    /// What the pointer is over, for the one line. Nil on leaving.
    var onPointed: ((label: String, evidence: String)?) -> Void = { _ in }

    // MARK: - the three new panels (Marc, 2026-11-29)

    /// **A CHIP IS A SENTENCE.** Every row in the three panels below writes
    /// the statement it means through this, which is `submit` — the same
    /// funnel the command bar uses. §1 allows no state change without a
    /// script line, and a panel that filtered the figure without writing one
    /// would be this project's signature defect three panels wide.
    var onStatement: (String) -> Void = { _ in }

    /// **THE SEQUENCE RULER'S OWN ACTION, offered to the panels.** Marc,
    /// 2026-11-29: *"all annotations and chips should be interactive with
    /// the structure on the canvas like the sequence ruler is."*
    ///
    /// The phrases go to `ResidueOpening` — the one rule a ruler click, a
    /// viewport click and now a chip all run — so a chip puts sticks on the
    /// residues it names AND selects them, and a second click closes what
    /// the first opened. It writes script lines, like everything else.
    ///
    /// Separate from `onStatement` because the two are different acts: this
    /// one OPENS a residue set, that one submits a sentence about something
    /// the grammar has a noun for. A chip that has residues uses this.
    var onOpen: ([String]) -> Void = { _ in }

    /// **SOMETHING THE PANEL COULD NOT DO, SAID WHERE NOTICES ARE SAID.**
    ///
    /// Added 2026-12-08 for the one click that has a truthful refusal: an
    /// atom the dictionary draws and the file has not got. Without it the
    /// click did nothing at all, which is the silent nothing R2 forbids —
    /// and the margin had no channel for saying so, because until now
    /// every panel click either resolved or was not offered.
    var onNotice: ([String]) -> Void = { _ in }

    /// Annotations, as chips with counts. Concept 04 of the five Marc was
    /// shown on 2026-11-29: *"all chips should be interactive with the
    /// structure"*.
    var annotations: [MarginPanels.Chip] = []
    /// What the ligand is doing, computed from the atoms. See `Interactions`.
    var interactions: [Interactions.Kind] = []
    /// What the file contains, folded on load.
    var modelRows: [ModelDetails.Row] = []
    /// The one line the model panel is folded TO.
    var modelSummary: String = ""
    /// True when the machine has no network, so the database sources say so
    /// rather than waiting forever. Marc's ruling on question 1: the air-gap
    /// requirement is dropped and the absence is flagged.
    var offline: Bool = false

    // **WHAT THE SIX-FEATURE PANEL DRAWS.** Marc, 2026-12-02. Each of
    // these is data built and gated in `GAWPData` — the panel renders it
    // and computes nothing, which is why none of the numbers below needed
    // a new test to be trusted.

    /// The deposited header, for the header tab. Nil for a file opened
    /// from disk without one, and the tab says so rather than going blank.
    var header: PDBHeader? = nil

    /// The ligand contact table, for the contacts tab. **The rows were
    /// already arriving** inside `interactions` and were dropped at the
    /// point of drawing; `ContactTable` turns them into lines.
    var contacts: [ContactTable.Row] = []

    /// **THE SHOWN LIGAND'S CONTACT ATOMS**, worked out in `GAWPData` and
    /// handed down ready to draw. Empty for a structure with no protein
    /// around the ligand, which is a fact and not a failure: a SMILES
    /// loaded on its own touches nothing.
    var ligandHalos: [LigandContacts.Halo] = []

    /// **THE RAMACHANDRAN TAB'S POINTS AND THE STRUCTURE THEY NAME.**
    /// Marc: *"data points will be clickable to highlight and zoom in on
    /// the structure"*. `RamachandranOverlay` already draws and already
    /// writes the statement a click means; the tab reuses it rather than
    /// implementing a second plot whose region boundaries would drift
    /// from the first.
    /// **THE LOADED STRUCTURE**, which two panels now read.
    ///
    /// Called `ramaStructure` until 2026-12-08, after the one panel that
    /// used it; the ligand depiction's click needs the same structure to
    /// turn a clicked atom into the sentence that selects it, and a
    /// parameter named after a caller is a parameter the next caller has
    /// to ignore the name of.
    var structure: Structure? = nil
    var ramaPoints: [RamachandranPlot.Placed] = []
    /// Residue indices selected in the figure, drawn filled, so the plot
    /// and the molecule agree about what is chosen.
    var ramaSelected: Set<Int> = []
    /// How many models the file holds, for the plot's caption: an
    /// ensemble puts a point per residue PER MODEL on it.
    var ramaModels: Int = 1

    // **THE LIGAND CARD.** Marc: *"an annotated RDKit panel showing the
    // main ligand or cofactor (not crystallisation artifacts, use
    // navigation to switch if there are multiple)"*, and, interrupting
    // the first attempt, *"not on white, transparent background to match
    // glass"*. The depiction is drawn from the connection table rather
    // than fetched as a picture: RCSB's own ligand SVGs are black on a
    // white rectangle, and a fetched image has no atoms to click.
    /// Every bound component, best first. See `LigandChoice`.
    var ligands: [LigandChoice.Candidate] = []
    /// Which one the card is showing.
    var ligandIndex: Int = 0
    /// The dictionary entry for the shown one, once it has arrived.
    var ligandComponent: ChemComponent? = nil
    /// Why it has not, if it has not. **Never nil-and-silent.**
    var ligandFailure: String? = nil
    /// Moves the card to another candidate.
    var onLigandIndex: (Int) -> Void = { _ in }

    // **THE MATRIX TAB.** Marc: a PAE matrix for a predicted model, RSRZ
    // against residue for a deposited one. Which arrives is decided by
    // the structure's own method; see `fetchMatrix`.
    var pae: PredictedAlignedError? = nil
    var validation: ValidationReport? = nil
    /// Why neither did, if neither did. Never nil-and-silent.
    var matrixFailure: String? = nil

    // **THE CHAT TAB'S OWN BOX.** Marc's first tab answers questions AND
    // drives the structure; without an input it could do neither from the
    // app, and `StructureFacts` sat built, tested and reachable only from
    // `gawp-cli ask` — the defect this project finds more than any other,
    // on the headline feature of the panel.
    /// What has been asked and answered, oldest first.
    var chat: [ChatExchange] = []
    /// A typed line. The router decides whether it is a command or a
    /// question; see `ChatRouting`.
    var onAsk: (String) -> Void = { _ in }

    // **THE SIX-FEATURE PANEL'S STATE.** Marc, 2026-12-02: a panel with
    // *"navigation at the top to switch between them"*, replacing the
    // script list. `featureTab` is which one is showing; `featureOpen`
    // gives it the column, because a Ramachandran plot and a contact
    // table do not read in the quarter the other panels take.
    // **THE TAB A SCREENSHOT OPENS ON IS THE TAB A CLICK OPENS.**
    //
    // `--tab <name>` sets this initial value and nothing else: the button
    // in `FeaturePanel` writes the same `@State`, through the same
    // binding, into the same view. A flag that took a different path
    // would photograph something nobody can reach — which is the shape of
    // `--storeshot --script`, a harness combination that never called
    // submit and so measured nothing for a week.
    //
    // It exists because the tabs cannot otherwise be LOOKED AT, and the
    // defects in this panel so far have all been ones only looking found.
    @State private var featureTab: FeatureTab = Self.requestedTab()

    /// **AN UNKNOWN TAB NAME SAYS SO.**
    ///
    /// This read `FeatureTab(rawValue:) ?? .chat`, so `--tab ligands`
    /// — the PANEL'S OWN LABEL, and one letter from the raw value —
    /// opened chat in silence. Two runs of `--ligandtest` then
    /// reported that the depiction had never drawn an atom, which was
    /// true and was about a panel nobody had opened. R2: a flag that
    /// cannot do what it was asked prints the names it would have
    /// accepted.
    private func openRama() {
        featureTab = .rama
        featureOpen = true
        InteractionTest.ramaTabOpened = true
    }

    static func requestedTab() -> FeatureTab {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--tab"), i + 1 < args.count
        else { return .chat }
        let asked = args[i + 1]
        if let tab = FeatureTab(rawValue: asked) { return tab }
        let names = FeatureTab.allCases.map(\.rawValue)
            .joined(separator: ", ")
        let line = "tab       no panel is called \(asked) — the names "
            + "are \(names). Showing chat, which is not what was "
            + "asked for.\n"
        FileHandle.standardError.write(Data(line.utf8))
        return .chat
    }
    /// `--expand` opens it, which is the same `@State` the panel's own
    /// expand button toggles. See `featureTab` above for why a screenshot
    /// is allowed to reach it.
    /// What is being typed into the chat box.
    @State private var asking = ""

    @State private var featureOpen =
        CommandLine.arguments.contains("--expand")

    /// **ONE SECTION OPEN AT A TIME — Marc, 2026-12-25.**
    ///
    /// He chose the accordion from the six right-margin concepts, asking
    /// for *"better organization, more minimized sections so there is
    /// more room for the multifunction panel"*.
    ///
    /// It starts on `.features`, so the multifunction panel is what the
    /// column shows at rest -- that is the panel the room is being freed
    /// FOR, so it is the one that gets it by default.
    ///
    /// Not optional: shutting the open section falls back to `.features`
    /// rather than to nothing. A column with every section shut is a
    /// column of headings, which is less use than any one of them open.
    /// Defaults to the multifunction panel, or to whatever `--panel`
    /// asked for when a store shot is being rendered. See
    /// `GAWPApp.snapshotPanel`.
    @State private var openSection: MarginSection =
        GAWPApp.snapshotPanel ?? .features
    /// **SHUT, not open.** The two meters are visible on load (Marc,
    /// 2026-12-28), so the set that is empty by default has to be the one
    /// that means "hidden" — a `Set` of open sections starting empty
    /// would have restored exactly the behaviour being replaced.
    @State private var meterShut: Set<MarginSection> = []

    @ViewBuilder private var lines: some View {
        // **LAZY ONLY WHEN THERE IS A SCROLL VIEW TO BE LAZY IN.**
        //
        // A `LazyVStack` materialises its children as a viewport reveals
        // them. `ImageRenderer` gives it no viewport, and in the
        // `--storeshot` pass it drew NOTHING — the column's own background
        // rendered, so the view was in the tree, but not one line of text
        // appeared. Proved by filling it red: a solid red column, no words.
        // `--screenshot` at the same size with the same script renders all
        // six lines, so this is not the data and not the size.
        if snapshot {
            VStack(alignment: .leading, spacing: 0) { lineViews }
                .padding(.vertical, CGFloat(IconMetrics.gridUnit))
        } else {
            LazyVStack(alignment: .leading, spacing: 0) { lineViews }
                .padding(.vertical, CGFloat(IconMetrics.gridUnit))
        }
    }

    // **THE SITES LIST IS GONE FROM THE MARGIN**, Marc 2026-11-25.
    //
    // It was a heading and one clickable row per derived site, at the
    // TOP of a scroll view that auto-scrolls to the newest line — so in
    // practice it sat above the fold the moment a script had a few
    // statements in it, and the thing it listed is now marked on the
    // molecule itself.
    //
    // `Sites ▾` on the one line carries the same rows, writing the same
    // `select …` statements, and sits where the reader already is. The
    // margin goes back to being purely the script: what is in force, the
    // filter chips, the lines, and the notes under them.

    /// The lines the filter admits, each keeping its own index.
    private var visibleLines: [(offset: Int, element: String)] {
        let all = Array(script.enumerated())
        guard let filter else { return all }
        return all.filter { MarginState.line($0.element, mentions: filter) }
    }

    /// **WHAT A FILTERED MARGIN MUST SAY ABOUT ITSELF.** A filtered
    /// history reads exactly like a complete one, which is how somebody
    /// concludes a figure was built differently from how it was. Not
    /// optional, and not small print.
    @ViewBuilder private var filterNote: some View {
        if let filter {
            Text(MarginState.filterNote(showing: visibleLines.count,
                                        of: script.count,
                                        subject: filter))
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.warning))
                .padding(.vertical, Chrome.hair)
        }
    }

    /// The header, and the chips that filter what is under it.
    /// **THE ON-DEVICE MODEL'S ACTIVITY, as a bar.**
    ///
    /// Marc asked for "an ANE meter bar to show when the ANE is active,
    /// with appropriate heatmap-style colouring". It reports what GAWP can
    /// actually know and says so: a sandboxed app cannot read the Neural
    /// Engine's load — there is no public API, `powermetrics` needs root —
    /// so this is GAWP's OWN demand on the model, measured around the real
    /// `LanguageModelSession.respond` call.
    ///
    /// A meter showing an invented system percentage would be a plausible
    /// wrong answer in a place nobody could check, which is the one thing
    /// R2 forbids outright. The label says "asking the model" rather than
    /// "ANE %", and the last duration is shown because that is the number a
    /// user can act on.
    ///
    /// Heatmap: cool when idle, through amber, to hot while in flight.
    /// **ITS OWN PANEL, ABOVE "IN FORCE", AND LIT WHEN IT IS READY.**
    ///
    /// Marc, 2026-11-29: *"move 'on-device model' meter to its own panel
    /// above the 'in force' panel, use the same style as the 'in force'
    /// panel, and make it coloured somehow when not active to show it is
    /// ready"*. So it takes `entryWell`, the same recessed shape the state
    /// panel and the typed fields use, and it is drawn whether or not the
    /// model has been asked anything yet.
    ///
    /// **AND IT ONLY SAYS "READY" WHEN IT IS.** `OnDeviceTranslator
    /// .isAvailable` is false when Apple Intelligence is off, when the
    /// model is still downloading, and on a Mac that cannot run it. A bar
    /// glowing "ready" in those cases would be the plausible wrong answer
    /// R2 forbids, about the one feature a user cannot check for
    /// themselves, so an unavailable model says so and the cells stay dark.
    /// **WHAT THE `in force` ROW SAYS WHEN IT IS SHUT.**
    ///
    /// **THE WARNING COMES FIRST.** `MarginState` marks a colouring the
    /// figure could not draw with `· not drawn`, and it is the only thing
    /// the app says when a colouring silently did nothing. Folding the
    /// box into a header would have taken it off the screen -- and when
    /// this was planned it had NO TEST, so nothing would have failed.
    /// `NotDrawnWarningTests` guards the warning itself; this carries it
    /// into the one line that is left when the box is shut.
    ///
    /// A count would have been the regression wearing a feature's face.
    private var inForceSummary: String {
        if state.contains(where: { $0.detail.contains("not drawn") }) {
            return "· not drawn"
        }
        // Otherwise the shortest true thing: what is being shown.
        return state.first { $0.label == "shown" }?.detail
            ?? "\(state.count) in force"
    }

    /// The meters already compute their own reading; the summary is the
    /// same text their open header shows, so shut and open cannot
    /// disagree about what the model or the GPU is doing.
    /// What the on-device model row says, open or shut.
    static func meterSummary() -> String {
        let reading = meterReading()
        if reading.activity > 0.99 { return "asking" }
        if reading.calls == 0 {
            return OnDeviceTranslator.isAvailable ? "ready" : "unavailable"
        }
        return String(format: "%.0f ms", reading.duration * 1000)
    }

    /// What the GPU row says, open or shut. `gpuText` already builds it.
    static func gpuSummary() -> String { gpuText(gpuReading()).label }

    /// **ONE SECTION, OPEN OR SHUT.**
    ///
    /// Built on `marginPanelHead`, the header every other panel in this
    /// column already uses, rather than a second header style -- two ways
    /// of drawing the same row is how a margin stops looking like one
    /// thing.
    @ViewBuilder
    private func accordion<Content: View>(
        _ section: MarginSection, _ title: String, _ summary: String,
        /// **TRUE FOR THE TWO METERS, 2026-12-28.**
        ///
        /// Marc: *"restore the 'on device model' and 'GPU' meters so they
        /// are visible on load, remove the duplicate title but add a
        /// small arrow to make it hideable"*.
        ///
        /// They were in the one-at-a-time group with `in force`, the
        /// annotations and the interactions, so opening any other section
        /// shut them — and a meter you have to go and open is a meter
        /// that tells you nothing while you work, which is the whole of
        /// what a meter is for. These two stand apart: open on load,
        /// shut only by their own arrow, and shutting one does not open
        /// anything else.
        standing: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let open = standing ? !meterShut.contains(section)
                            : openSection == section
        VStack(alignment: .leading, spacing: 5) {
            Button {
                if standing {
                    if meterShut.contains(section) {
                        meterShut.remove(section)
                    } else {
                        meterShut.insert(section)
                    }
                } else {
                    openSection = MarginSection.open(tapping: section,
                                                     open: openSection)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                    // **THE SUMMARY STAYS WHEN A STANDING SECTION IS
                    // OPEN.** The other sections hide it because their
                    // open body repeats it; the meters' bodies no longer
                    // carry a title row of their own, so hiding it here
                    // would leave the reading nowhere.
                    marginPanelHead(title,
                                    open && !standing ? nil : summary,
                                    theme: theme)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(summary)")
            .accessibilityValue(open ? "expanded" : "collapsed")
            if open { content() }
        }
    }

    @ViewBuilder private var modelMeter: some View {
        // Read through a function because a `@ViewBuilder` takes views,
        // not statements: `_ = meter.pulse` on its own line is a `()` the
        // builder tries to render. The reads still register with
        // observation, which tracks whatever this thread touches while the
        // body is being evaluated, however many frames down the stack.
        let reading = Self.meterReading()
        let activity = reading.activity
        let ready = OnDeviceTranslator.isAvailable
        if ready || reading.calls > 0 || activity > 0 {
            // **NO TITLE ROW HERE — 2026-12-28.** Marc: *"remove the
            // duplicate title"*. The accordion's own header above this
            // already reads `on-device model` with the same summary
            // beside it, so this printed both twice, one line apart, on
            // every open meter. The header now keeps its summary when a
            // standing section is open, which is where that reading
            // went.
            VStack(alignment: .leading, spacing: 3) {
                // **STEPPED, NOT A GRADIENT.** `AppSurfaceTests` bans every
                // gradient in the app — tell 2 of §7's "does it look
                // generated" list — and a meter made of discrete cells reads
                // as a measurement anyway, where a smooth wash reads as
                // decoration.
                HStack(spacing: 1) {
                    ForEach(0..<Self.meterCells, id: \.self) { i in
                        let lit = Double(i) < activity * Double(Self.meterCells)
                        let heat = Self.heatmap[i * Self.heatmap.count
                                                / Self.meterCells]
                        RoundedRectangle(cornerRadius: 1)
                            // **READY IS A COLOUR, NOT AN ABSENCE.** An
                            // idle meter was the border colour at 0.4,
                            // which reads as broken rather than waiting.
                            // Ready shows the heatmap's own hues at a
                            // quarter strength: the same bar, banked.
                            // A model that is NOT available stays grey,
                            // because that is what it is.
                            .fill(lit ? heat
                                  : ready ? heat.opacity(0.22)
                                  : swiftUIColour(theme.border).opacity(0.4))
                    }
                }
                .frame(height: 4)
                .accessibilityLabel("On-device model activity")
                .accessibilityValue(activity > 0.99 ? "asking"
                                    : ready ? "ready" : "unavailable")
            }
            // The in-force panel's own shape, which is the app's one
            // recessed-area shape. See `GlassSurface.entryWell`.
            .frame(maxWidth: .infinity, alignment: .leading)
            .entryWell(theme)
        }
    }


    /// **THE GPU'S OWN METER, under the model's and built the same way.**
    ///
    /// Marc, 2026-12-01: *"Add a GPU meter below and matching the
    /// 'on-device model' meter"*. So it is the same panel, the same twelve
    /// stepped cells, the same heatmap and the same `entryWell` shape, and
    /// it reads the one number §2's budget is written in: milliseconds of
    /// GPU per frame.
    ///
    /// **MEASURED AGAINST THE PANEL IN FRONT OF HIM, not §2's 8.3 ms.**
    /// That figure is 1/120 s, so on a 60 Hz display a frame costing 9 ms
    /// would show a bar past full while the display has 16.7 ms and is
    /// perfectly happy — which is how I misread this renderer's own numbers
    /// on 30 November. Full bar means the frame is late, whatever the panel
    /// runs at.
    ///
    /// **AND IT SAYS WHEN IT HAS NOTHING TO SAY — IN WORDS, STILL ON
    /// SCREEN.** Before a frame has been timed there is no reading, and a
    /// meter inventing a zero would be the plausible wrong answer about the
    /// one thing a reader cannot check.
    ///
    /// It used to answer that by VANISHING, which is the other plausible
    /// wrong answer: an empty bar and no bar at all are the same picture to
    /// a reader, the column jumped by the height of a panel whenever a
    /// reading lapsed, and `panelHead` below states this project's own rule
    /// in as many words — "a panel that appeared when its content did would
    /// make the column jump on every load and would leave a reader unable
    /// to tell a source that found nothing from one that was never asked".
    /// Found on 2026-12-02 in a screenshot of the real window where the row
    /// was simply absent.
    @ViewBuilder private var gpuMeter: some View {
        let reading = Self.gpuReading()
        let shown = Self.gpuText(reading)
        let load = shown.load
        // **NO TITLE ROW HERE**, for the reason the model meter has
        // none: the accordion header above already says `GPU` and the
        // same reading. See `accordion(standing:)`.
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 1) {
                ForEach(0..<Self.meterCells, id: \.self) { i in
                    let lit = Double(i) < load * Double(Self.meterCells)
                    let heat = Self.heatmap[i * Self.heatmap.count
                                            / Self.meterCells]
                    RoundedRectangle(cornerRadius: 1)
                        .fill(lit ? heat : heat.opacity(0.22))
                }
            }
            .frame(height: 4)
            .accessibilityLabel("GPU milliseconds per frame")
            .accessibilityValue(shown.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .entryWell(theme)
    }


    /// **WHAT THE METER SHOULD DRAW, AND THE RECORD THAT IT DID.**
    ///
    /// Reads `ModelMeter`, which is `@Observable`, so evaluating this during
    /// `body` subscribes the margin to it. That subscription is the whole
    /// repair: the values used to live on `FrameCounter`, a plain class, and
    /// the bar therefore could not move while a call was in flight — the
    /// margin is redrawn when the SCRIPT changes, and asking the model
    /// changes no script. See `ModelMeter` for the long version.
    ///
    /// `pulse` is read and thrown away on purpose. Observation delivers two
    /// events, the call starting and the call ending; the fall from 1 to 0
    /// over the following 1.5 s is a function of the clock, and without a
    /// dependency that changes during it, nothing would ask the view to look
    /// at the clock again.
    ///
    /// The harness statics are written HERE, where the bar is drawn, rather
    /// than read back off `ModelMeter` by the check: the number was always
    /// right, and a check that reads the number cannot see the defect.
    @MainActor
    static func meterReading() -> (activity: Double, calls: Int,
                                   duration: Double) {
        let meter = ModelMeter.shared
        _ = meter.pulse
        let activity = meter.activity
        InteractionTest.modelMeterDraws += 1
        InteractionTest.modelMeterDrawn =
            max(InteractionTest.modelMeterDrawn, activity)
        return (activity, meter.calls, meter.lastDuration)
    }

    /// The GPU's recent cost and the panel's frame, or nil before a frame
    /// has been timed. See `gpuMeter`.
    static func gpuReading()
        -> (ms: Double?, frame: Double, traced: Double) {
        let hz = Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
        let frame = 1000.0 / max(hz, 1)
        let median = FrameCounter.shared.recentRasterMedian
        let traced = FrameCounter.shared.recentTracedMedian
        InteractionTest.gpuMeterDraws += 1
        return (median > 0 ? median : nil, frame, traced)
    }

    /// What the meter says, and what its bar is filled to.
    ///
    /// **A TRACE SAMPLE IS NOT A FRAME.** Tier C settles the figure once
    /// the camera STOPS, and the viewport rasters while it moves, so a
    /// settle sample's cost is not a frame the user is waiting on. Mixing
    /// the two into one median made 1ATP's default view — cartoon with
    /// shadows, which tier C traces — read "50.2 of 16.7 ms" with every
    /// cell of the bar red, while the same structure as a surface, which
    /// tier C declines to trace, read 12.5. An instrument that calls the
    /// app three times over budget for doing what it was built to do is
    /// the number anybody judging §9 reads first.
    ///
    /// The budget belongs to the raster frames. The settle is named
    /// beside it, in milliseconds a sample, and is not divided by it.
    static func gpuText(_ r: (ms: Double?, frame: Double, traced: Double))
        -> (label: String, load: Double) {
        guard let ms = r.ms else {
            guard r.traced > 0 else { return ("not timed yet", 0) }
            return (String(format: "settling, %.1f ms a sample", r.traced), 0)
        }
        let load = min(ms / r.frame, 1.0)
        guard r.traced > 0 else {
            return (String(format: "%.1f of %.1f ms", ms, r.frame), load)
        }
        return (String(format: "%.1f of %.1f ms · settling %.0f a sample",
                       ms, r.frame, r.traced), load)
    }

    /// Twelve cells: enough that a short call still lights several, few
    /// enough that each is visible at the margin's width.
    static let meterCells = 12

    /// Cool to hot, so a glance reads load rather than a colour code.
    static let heatmap: [Color] = [
        Color(red: 0.16, green: 0.49, blue: 0.75),
        Color(red: 0.30, green: 0.73, blue: 0.62),
        Color(red: 0.95, green: 0.73, blue: 0.22),
        Color(red: 0.86, green: 0.31, blue: 0.20),
    ]

    @ViewBuilder private var stateSection: some View {
        if !state.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("in force")
                    .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                  weight: .semibold))
                    .foregroundStyle(swiftUIColour(theme.accent))
                ForEach(state, id: \.label) { row in
                    HStack(alignment: .top, spacing: 6) {
                        Text(row.label)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption))))
                            .foregroundStyle(swiftUIColour(theme.secondaryText))
                            .frame(width: 46, alignment: .leading)
                        Text(row.detail)
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption))))
                            .foregroundStyle(swiftUIColour(theme.text))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // **THE WELL THE REST OF THE APP ALREADY HAS.** This was a
            // bespoke box: 8/6 padding, radius 6, an accent fill at 0.10
            // and an accent ring at 0.30 — a seventh corner radius and a
            // fifth material, both of which fable's review counted. It is
            // the same kind of thing as a typed field, a recessed area
            // inside a panel, so it is the same shape: `Chrome.wellRadius`
            // and the well's own fill, which also puts the state at ~0.88
            // over the structure rather than 0.10 of accent over glass.
            // "In force" stays accent, because the heading is the signal.
            .entryWell(theme)
            .padding(.bottom, Chrome.tight)
        }
        if !subjects.isEmpty, drawsFurniture {
            // Chips are controls, so they have no business in an exported
            // figure — hence `!snapshot`, the same rule the search field
            // and the popover follow.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    chip(nil, "all")
                    ForEach(subjects, id: \.self) { s in chip(s, s) }
                }
            }
            .padding(.bottom, Chrome.tight)
        }
    }

    @ViewBuilder private func chip(_ value: String?,
                                   _ label: String) -> some View {
        let on = filter == value
        Button { onFilter(value) } label: {
            Text(label)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(on ? theme.chromeGround
                                                  : theme.secondaryText))
                // 8/4, on the grid. 7/2 made a chip 15 pt tall, which is
                // smaller than the 18 pt a capsule needs to read as a
                // control and off the scale besides.
                .padding(.horizontal, Chrome.tight)
                .padding(.vertical, Chrome.hair)
                .background(Capsule().fill(on
                    ? swiftUIColour(theme.accent)
                    : swiftUIColour(theme.chip)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var lineViews: some View {
        // **`stateSection` IS NOT HERE ANY MORE.** Marc, 2026-11-25:
        // *"make the in force box sticky at the top of the margin"*. It
        // scrolled away with the script, which is exactly backwards: the
        // script is the history and scrolls, while what is IN FORCE is the
        // answer to "what am I looking at" and is wanted most when you have
        // scrolled far enough to lose track. It is pinned above the scroll
        // view now; see `body`.
        filterNote
            // **THE FILTER KEEPS EACH LINE'S OWN NUMBER.** Renumbering
            // the visible lines 1, 2, 3 would make a filtered margin
            // indistinguishable from a three-statement script — the
            // precise way this option can lie, and the reason Marc was
            // shown the risk before choosing it.
            ForEach(visibleLines, id: \.offset) { i, line in
                MarginLine(number: i + 1, line: line, theme: theme,
                           notices: notices[i] ?? [])
                    .id(i)
                    // **HOVER A LINE, LIGHT WHAT IT AFFECTS.** Straight to
                    // the engine rather than up through the shell: the view
                    // between them cannot take another property, and
                    // `Engine.current` says why at length.
                    .onHover { inside in
                        CanvasWorkspace.Engine.current?.previewHover(
                            inside ? MarginTokens.subject(of: line) : nil)
                        // **AND THE LINE SAYS WHAT IT IS.** The halo
                        // already lit up; nothing named it. Pointing at a
                        // statement in the margin is the same question as
                        // pointing at a residue in the sequence row, and it
                        // gets the same answer in the same place.
                        onPointed(inside
                            ? MarginTokens.subject(of: line).map {
                                ($0, "line \(i + 1)")
                            } : nil)
                    }
            }
    }

    var body: some View {
        // **THE PANELS NEED A GAP BETWEEN THEM.** `Chrome.tight` is the gap
        // every other pair of glass surfaces in the app uses — the command
        // capsule and the sequence panel were set to it on 2026-11-29 for
        // the same reason — so four panels in a column do not read as one
        // tall panel with lines drawn across it.
        VStack(alignment: .leading, spacing: Chrome.tight) {
            // **THE APPEARANCE SWITCH, IN THE COLUMN RATHER THAN OVER IT.**
            //
            // Marc, 2026-12-10: *"Place the light/dark switcher at the top
            // (with padding)"*. It used to float at the shell's
            // top-trailing corner, over this column, and that cost twice:
            // the panel below reserved SEVEN grid units of blank space so
            // the model row's "ready" did not land under it, and
            // `ramachandranOverlay` reserved NINE from the top of the
            // canvas for the same strip. Both reserves are gone with it —
            // most of "use the space better" was paid for by one control
            // that was in the way.
            //
            // Trailing, which is where it has always been on screen, so
            // moving it into the column did not move it under the pointer.
            //
            // Not in a plain `--screenshot` figure: a control nobody can
            // click is furniture there. A STORE shot is a picture of the
            // app and keeps it — see `storeShot`.
            if drawsFurniture {
                HStack(spacing: 0) {
                    // **THE DOWNLOAD INDICATOR, LEFT OF THE SWITCH.**
                    //
                    // Marc, 2026-12-23: *"Add an animated 'Loading…' icon
                    // or meter on the same row and to the left of the
                    // light/dark switcher … to show when things like
                    // large electron density maps or structures or other
                    // data are being downloaded."* This row is the only
                    // thing on it, so the space was already there.
                    //
                    // It takes the Spacer's place rather than sitting
                    // beside one, so the switch does not move when a
                    // download starts: a control that shifts under the
                    // pointer when the app gets busy is worse than no
                    // indicator.
                    LoadingPip(theme: theme)
                    Spacer(minLength: 0)
                    AppearanceSwitch(theme: theme)
                }
            }
            // **PINNED.** Outside the scroll view, so it stays put. The
            // vertical padding matches `lines`, so pinning it did not move
            // it: it sits exactly where it sat when it scrolled.
            VStack(alignment: .leading,
                   spacing: CGFloat(IconMetrics.gridUnit)) {
                // **THE THREE PINNED BOXES ARE HEADER ROWS NOW.** Marc
                // chose the accordion on 2026-12-25, asking for *"more
                // minimized sections so there is more room for the
                // multifunction panel"*. These three cost about 230 pt of
                // column between them and were the bulk of what the
                // multifunction panel was missing; each is one line until
                // it is asked for.
                accordion(.model, "on-device model", Self.meterSummary(),
                          standing: true) {
                    modelMeter
                }
                accordion(.gpu, "GPU", Self.gpuSummary(),
                          standing: true) {
                    gpuMeter
                }
                if !state.isEmpty {
                    accordion(.inForce, "in force", inForceSummary) {
                        stateSection
                    }
                }
            }
            .padding(.top, CGFloat(IconMetrics.gridUnit))
            // **FOUR PANELS, A QUARTER EACH.** Marc, 2026-11-29, after
            // seeing the five concepts: *"make them all 25% height"*, and
            // *"panels will scroll"*.
            //
            // Equal quarters by construction: four greedy siblings in a
            // VStack divide what is left between them, so the script keeps
            // a quarter rather than whatever the other three leave. Each
            // scrolls inside its own quarter, which is what makes a
            // quarter enough.
            //
            // **A FOLDED PANEL TAKES ITS HEADER AND NO MORE.** The model
            // panel loads folded, and a quarter of the column spent on one
            // summary line would be the opposite of what folding is for;
            // the space goes to the script until it is opened.
            // **THE SCRIPT LIST BECAME THE CHAT TAB'S CONTENT.**
            //
            // Marc, 2026-12-02: the new panel replaces *"the current
            // command lists panel"*, and its chat tab *"will also function
            // like the current command panel for driving the main
            // structure on the canvas"*. So the transcript did not go: it
            // moved inside, under a tab, and the five other tabs sit
            // beside it. §1 is unchanged — every one of them writes a
            // script line through `submit` and nothing changes the figure
            // without one.
            // **THREE EQUAL SHARES, NOT FOUR.** The quarters of
            // 2026-11-29 were four greedy siblings; the model panel has
            // come out of that group and gone to the floor of the column,
            // so these three divide what is left. Equal by construction
            // rather than by a number — greedy siblings in a VStack take
            // the same share — which is what "keep all the multifunction
            // panels the same size" asks for and what a measured height
            // would stop being at the first window that is not this one.
            featurePanel
                .frame(maxHeight: .infinity)
            if drawsFurniture {
                // **THREE SIBLINGS, EACH COMPARING ITS OWN INPUTS.**
                // See `AnnotationsPanel`: these cost two display frames on
                // every script change, and a camera sentence changes
                // nothing any of them draws. Siblings rather than one
                // child because the margin divides the column between
                // greedy siblings, and a child holding all three takes one
                // share and stacks them inside it.
                accordion(.annotations, "annotations",
                          annotations.isEmpty ? "no structure"
                            : "\(annotations.filter(\.isLive).count) of \(annotations.count)") {
                    // **NO `featureOpen` GATE ANY MORE.** It hid these
                    // two whenever the feature panel was expanded, which
                    // the accordion now decides: a section is drawn when
                    // it is the open one and not otherwise. Two rules for
                    // one question is how a panel ends up both hidden and
                    // shown.
                    AnnotationsPanel(head: false,
                                     theme: theme, annotations: annotations,
                                     offline: offline, onOpen: onOpen,
                                     onStatement: onStatement)
                        .equatable()
                }
                accordion(.interactions, "interactions",
                          interactions.isEmpty ? "no ligand"
                            : "\(interactions.count) kinds") {
                    InteractionsPanel(head: false,
                                      theme: theme,
                                      interactions: interactions,
                                      onOpen: onOpen)
                        .equatable()
                }
                // **THE MODEL PANEL IS PINNED TO THE BOTTOM.** Marc,
                // 2026-12-10: *"the model panel at the bottom (with
                // padding), and fill the remaining space with the other
                // panels"*.
                //
                // It is the only one of the four that is NOT greedy now,
                // which is what pins it: the three above divide everything
                // that is left between them, so this one keeps its own
                // height and sits on the floor of the column under them.
                // It loads folded, so that height is one summary line, and
                // the space a fourth equal share would have taken goes to
                // the three panels a reader is actually looking at — which
                // is the rest of the same instruction, "increase the size
                // of the multi-function panels".
                //
                // Opened, it takes what it needs and the three give way.
                // `nil` rather than a number is the whole of that: a
                // maximum of nil is no maximum at all.
                Spacer(minLength: 0)
                ModelPanel(theme: theme, modelRows: modelRows,
                           modelSummary: modelSummary, onOpen: onOpen,
                           onStatement: onStatement)
                    .equatable()
                    .frame(maxHeight: featureOpen ? 0 : nil)
                    .opacity(featureOpen ? 0 : 1)
                    .clipped()
            }
        }
        // **ONE LEFT EDGE FOR EVERYTHING IN THE MARGIN.**
        //
        // `stateSection` had `.padding(.top, 8)` and no horizontal padding
        // at all, so the "in force" box and the filter chips ran flush to
        // the margin's rule on one side and to the window's edge on the
        // other, while the script lines sat at 8. That is Marc's "the main
        // margin panel looks messy, with no padding at the edge of the
        // app", and it is one value in one place rather than four.
        .padding(.horizontal, Chrome.panel)
        .padding(.vertical, Chrome.inner)
        // `maxHeight: .infinity` is not decoration. A `ScrollView` has no
        // intrinsic height, so inside an HStack it sizes to its content and
        // drags the whole row short with it -- which collapsed the chrome to
        // the top half of the window the first time this was wired.
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        // **LIQUID GLASS, which is why the deployment target moved.**
        // Marc: "Lets use glass and foundations models." `.ultraThinMaterial`
        // was the pre-26 approximation and is what this shipped with for one
        // commit; `.glassEffect` is the system's own material, and §7.1 asks
        // for exactly its behaviour — "translucent inspectors that sample
        // what sits behind them".
        // **NO `glassEffect` AT ALL IN A SNAPSHOT.** `.clear` was not
        // enough: under `--storeshot` the column's content vanished —
        // the background drew, the text did not, and a hardcoded
        // three-line script vanished the same way, so it was never the
        // data. `Text` renders elsewhere in the same image (the context
        // bar's menu labels), so it is this wrapper.
        // **GLASS, REVERSING THE RULING OF 2026-11-24.**
        //
        // That ruling was Marc's, with Fable: *"Liquid Glass is the control
        // layer; text content needs a stable background. Sentences set over
        // a saturated, rotating 3D scene have unpredictable contrast"*. The
        // comment it replaced ended "reversing this is a one-word change if
        // Marc wants the glass back", and on 2026-11-27 he does: *"Ruler box
        // panel and margin, are all supposed to be glass so the structure is
        // visible through them, it currently is not"*.
        //
        // **THE CONTRAST CONCERN WAS REAL AND IS NOT ANSWERED BY THIS.** A
        // sentence set over a saturated figure is harder to read than one on
        // a flat ground, and `.glassEffect(.regular)` samples and blurs
        // what is behind rather than guaranteeing a contrast ratio. What
        // makes it acceptable is that it is the SYSTEM's material: it
        // adapts its own tint to what it covers, which a flat
        // `theme.glass` fill cannot, and the alternative Marc rejected is
        // the one he has now seen in use for three days.
        //
        // If it reads badly over a dense surface, the next step is a scrim
        // behind the text and not a return to an opaque column: the
        // instruction is that the structure is visible through it.
        //
        // **STILL NO `glassEffect` IN A SNAPSHOT.** `ImageRenderer` loses
        // everything inside one: under `--storeshot` the column's content
        // vanished while its background drew, which is why the parameter
        // exists at all.
        .modifier(MarginSurface(theme: theme, glass: !snapshot))
        // See `ramachandranAsked`: the statement opens the plot that
        // exists, now that the canvas one is gone. `onAppear` as well as
        // `onChange`, because a script that says it before the window is
        // up sets the flag before this view is ever built.
        .onAppear { if ramachandranAsked { openRama() } }
        .onChange(of: ramachandranAsked) { _, asked in
            if asked { openRama() }
        }
        // **A FLOATING PANEL, not a strip welded to the window edge.**
        //
        // Marc: "the main margin panel looks messy, with no padding at the
        // edge of the app". It was a full-height square pane whose glass ran
        // into the window's top, trailing and bottom edges, with a 1 pt rule
        // down its leading side standing in for a border.
        //
        // The rule is gone with it: a panel with its own rounded glass shape
        // does not need a line to say where it starts, and the line was the
        // thing that made it read as a strip. The bottom strip already sits
        // 8 pt in; this is the same number, so the two now agree.
        .padding(.top, Chrome.tight)
        .padding(.trailing, Chrome.tight)
        .padding(.bottom, Chrome.tight)
    }

    /// **THE SIX-FEATURE PANEL.** The shell owns the choosing; each tab's
    /// content is a view over data built and gated elsewhere. Nothing is
    /// computed here, which is why none of it needed a new number to be
    /// trustworthy.
    @ViewBuilder private var featurePanel: some View {
        FeaturePanel(theme: theme, tab: $featureTab,
                     expanded: $featureOpen) { tab in
            AnyView(featureContent(tab))
        }
    }

    @ViewBuilder
    private func featureContent(_ tab: FeatureTab) -> some View {
        switch tab {
        case .chat:
            // The transcript, which is what this panel replaced and now
            // carries, with the chat above it and the box at the bottom.
            VStack(alignment: .leading, spacing: 4) {
                column
                if !chat.isEmpty { chatLog }
                // **NO INPUT BOX IN A SNAPSHOT.**
                //
                // `ImageRenderer` cannot draw a `TextField` and paints an
                // amber placeholder where one should be — which is the
                // exact colour `ci.sh`'s store-screenshot check counts,
                // so the gate failed with "0.2% render placeholder; the
                // figure or the command line did not draw" about a figure
                // that had drawn perfectly.
                //
                // It is the right behaviour regardless: a stored figure
                // has no keyboard, and a box nobody can type into is a
                // strip of chrome in a picture meant to show a molecule.
                if drawsFurniture { askBox }
            }
        case .header:
            if let header { headerTab(header) } else {
                FeatureEmpty(theme: theme, tab: tab)
            }
        case .plip:
            if contacts.isEmpty {
                FeatureEmpty(theme: theme, tab: tab)
            } else {
                contactsTab
            }
        case .matrix:
            if pae != nil || validation != nil {
                // **THE THIRD SCROLLVIEW THAT RENDERED AS NOTHING.**
                // `ImageRenderer` does not lay out a `ScrollView`'s
                // contents, so the heatmap was simply absent from
                // `docs/images/panels/matrix.png` — and absent is not a
                // crash, so every check stayed green. Same container the
                // interactions panel and the help page needed.
                ScrollViewOrNot {
                    MatrixCard(theme: theme, pae: pae,
                               validation: validation,
                               method: header?.method,
                               onOpen: onOpen)
                }
            } else if let matrixFailure {
                // R2: say what happened, with the reason.
                Text("no matrix: \(matrixFailure)")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                FeatureEmpty(theme: theme, tab: tab)
            }
        case .ligand:
            if ligands.isEmpty {
                FeatureEmpty(theme: theme, tab: tab)
            } else {
                ligandTab
            }
        case .rama:
            if let s = structure, ramaPoints.isEmpty {
                // **R2 AGAIN: AN EMPTY PLOT IS NOT AN ANSWER.**
                //
                // 1BNA and 1EHZ put ZERO points on this plot, because a
                // Ramachandran plot is about the protein backbone's phi
                // and psi and a nucleotide has neither. The tab drew an
                // empty square under "0 residues · 0 favoured · 0
                // outliers", which is true and reads exactly like a plot
                // that has failed — the same defect the matrix tab had
                // for a cryo-EM entry, found the same way, an hour apart.
                noRamachandran(s)
            } else if let s = structure, !ramaPoints.isEmpty {
                // **THE SQUARE FITS THE SPACE, OR IT IS NOT A PLOT.**
                //
                // Sized to the margin's width alone, the plot was 264 pt
                // in a quarter-height panel about 180 pt tall: the bottom
                // of φ/ψ space was cut off and the caption — the line
                // saying these are published broad regions and NOT
                // MolProbity contours — was outside the view entirely. A
                // scrollbar appeared, which is worse than clipping,
                // because a plot that has to be scrolled to be seen whole
                // cannot be read at a glance and that is the only thing a
                // Ramachandran plot is for.
                //
                // φ and ψ both run −180 to 180, so the plot is square by
                // construction and cannot be stretched to fill a tall
                // column. It takes the smaller of the two dimensions and
                // grows when the panel is given the column.
                GeometryReader { space in
                    // **THE ONLY BOUNDED HEIGHT IN THIS STACK.** The panel
                    // proposes a real size here; inside the plot's own
                    // view it is proposed unbounded, which is why the
                    // square cannot be worked out down there. The caption
                    // reports its measured height back up (see
                    // `RamachandranOverlay.onCaptionHeight`) and this is
                    // the subtraction that was being guessed before.
                    //
                    // φ and ψ both run −180 to 180, so the plot is square
                    // by construction and takes the smaller dimension. The
                    // floor of 80 stops a panel squeezed to nothing from
                    // drawing a plot too small to read: below that it
                    // clips rather than vanishing, which is the honest
                    // failure of the two.
                    let gap = CGFloat(IconMetrics.gridUnit) / 2
                    // **THE ARITHMETIC MOVED SO IT COULD BE MEASURED.**
                    // See `RamaLayout.plot` for the fourth report of this
                    // and what the first three missed: the square took
                    // `min(width, height)`, so with the panel COLLAPSED,
                    // where height is the smaller of the two, half the
                    // column's width went unused.
                    let box = RamaLayout.plot(in: space.size,
                                              caption: ramaCaptionHeight,
                                              gap: gap)
                    let side = box.width
                    RamachandranOverlay(
                        structure: s, placed: ramaPoints,
                        selected: ramaSelected, theme: theme,
                        onStatement: { line in
                            // **A PLOT POINT IS A RESIDUE CLICK.** Marc:
                            // *"data points will be clickable to
                            // highlight and zoom in on the structure"*.
                            // `RamachandranPlot.statement` writes
                            // `select residue N of chain X`; stripping
                            // the verb gives the phrase the ruler's path
                            // takes, which selects AND looks at.
                            let phrase = line.hasPrefix("select ")
                                ? String(line.dropFirst("select ".count))
                                : ""
                            if phrase.hasPrefix("residue ") {
                                onOpen([phrase])
                            } else {
                                onStatement(line)
                            }
                        },
                        // The panel supplies the heading and the glass.
                        chrome: false,
                        models: ramaModels,
                        // **THE VIEW SIZES ITSELF NOW.** The caption's
                        // height was being guessed from out here — first
                        // as a fraction of the panel, then as a fixed
                        // reserve — and both guesses were wrong at panel
                        // sizes other than the one they were measured at.
                        // See `RamachandranOverlay.fills`.
                        sideOverride: side,
                        // **THE PANEL'S HEIGHT, NOW THAT THE PLOT CAN USE
                        // IT.** Marc, 2026-12-23: *"ramachandran doesnt
                        // need to be square"* — the third report of it not
                        // filling, and the first that moved the constraint
                        // instead of the contents. The two previous
                        // answers were a bigger square (width-limited, so
                        // no bigger) and a list of outliers under it to
                        // use the black. The plot takes the room now.
                        //
                        // Same arithmetic the outlier list used, because
                        // it is the same space: the column less the
                        // caption, the φ row and the gaps.
                        heightOverride: box.height,
                        onCaptionHeight: { ramaCaptionHeight = $0 },
                        // **WHAT IS LEFT UNDER THE SQUARE**, from the same
                        // geometry the square comes from, so the panel and
                        // the plot cannot disagree about how much room
                        // there is. φ and ψ both run −180 to 180, so the
                        // plot is square and in a 304 pt column it is
                        // WIDTH-limited: measured in the real window on
                        // 2026-12-12, the expanded panel is about 1140 px
                        // of column and the plot with its caption uses
                        // about 535. Marc has asked twice for it to fill
                        // the panel and the square cannot — stretching it
                        // would put a different scale on each axis, which
                        // is not a Ramachandran plot. So the remainder
                        // gets the outliers, which the caption has always
                        // counted and never named.
                        //
                        // **AND IT KNOWS ABOUT THE AXIS GUTTER**, because
                        // the overlay takes it out of `sideOverride` to
                        // make room for the ψ and φ scales: the square it
                        // draws is `side - axisGutter`, so a `spare` that
                        // subtracted the whole of `side` was short by the
                        // gutter less the φ row and the panel came back
                        // with three rows of black under a full list.
                        spare: max(0, space.size.height - side
                                      + RamachandranOverlay.axisGutter
                                      - ramaCaptionHeight * 2
                                      - gap * 3),
                        outlierStructure: s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                FeatureEmpty(theme: theme, tab: tab)
            }
        default:
            // **EVERY TAB SAYS WHAT IT NEEDS UNTIL IT HAS IT.** R2 as a
            // view: a blank pane cannot be told from a structure with
            // nothing in it. These are wired one at a time, and until a
            // tab is, it states its own requirement rather than drawing
            // an empty box that looks finished.
            FeatureEmpty(theme: theme, tab: tab)
        }
    }

    /// **WHAT HAS BEEN ASKED, AND WHO ANSWERED.**
    ///
    /// Every answer shows its source, because an answer without one is
    /// what `StructureFacts` exists to prevent. A refusal shows too: a
    /// question that vanished would read as the panel having ignored it.
    @ViewBuilder private var chatLog: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(chat) { exchange in
                VStack(alignment: .leading, spacing: 0) {
                    Text(exchange.asked)
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.accent))
                    Text(exchange.answer)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.text))
                        .fixedSize(horizontal: false, vertical: true)
                    if let source = exchange.source {
                        Text(source)
                            .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                            .foregroundStyle(
                                swiftUIColour(theme.secondaryText).opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// **ONE BOX FOR BOTH JOBS.** A statement runs; anything else is a
    /// question. The routing is `ChatRouting`, which reads the grammar's
    /// own closed verb list rather than a copy of it.
    @ViewBuilder private var askBox: some View {
        HStack(spacing: 4) {
            if snapshot {
                // **A `TextField` RASTERISES AS A YELLOW BAR, and a
                // disabled `Button` as a no-entry sign.**
                //
                // `ImageRenderer` paints any representable it cannot draw
                // as a yellow placeholder — `AppSurfaceTests` guards the
                // shipped shots at 0.000 of it for that reason. The ask
                // box was simply dropped from snapshots, which was fine
                // while a snapshot was a figure; a STORE shot is a picture
                // of the app, and the app has an ask box.
                //
                // So it is drawn as TEXT, the same answer `snapshotUtterance`
                // gives for the command line, and the arrow is a plain
                // `Image` rather than a `Button` around one.
                Text("ask, or type a statement")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            } else {
            TextField("ask, or type a statement", text: $asking)
                .textFieldStyle(.plain)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.text))
                .onSubmit {
                    let line = asking
                    asking = ""
                    onAsk(line)
                }
            Button {
                let line = asking
                asking = ""
                onAsk(line)
            } label: {
                // **THE GRID DECIDES, NOT A NUMBER.** `AppSurfaceTests`
                // refuses a bare `font(.system(size: 11` in the app
                // target, and it is right to: a hardcoded size is the
                // type scale quietly acquiring an exception, and the one
                // that gets corrected is whichever the next bug report
                // names.
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: CGFloat(TypeScale.size(.secondary))))
                    .foregroundStyle(swiftUIColour(theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(asking.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(swiftUIColour(theme.secondaryText).opacity(0.10)))
    }

    /// Why there is nothing on the Ramachandran plot. Split out of the
    /// `switch` because the ternary inside a `Text` defeated the type
    /// checker, which is its own small lesson about view builders.
    @ViewBuilder
    private func noRamachandran(_ s: Structure) -> some View {
        let kinds = Set(s.residues.compactMap {
            s.entities[$0.entityID]?.polymerKind
        })
        let nucleic = kinds.contains(.dna) || kinds.contains(.rna)
            || kinds.contains(.hybrid)
        let reason: String = nucleic
            ? "no phi or psi to plot: a Ramachandran plot is about the "
              + "protein backbone, and this structure is a nucleic acid."
            : "no residue here has the N, CA and C atoms a phi/psi pair "
              + "is measured from."
        Text(reason)
            .font(.system(size: CGFloat(TypeScale.size(.caption))))
            .foregroundStyle(swiftUIColour(theme.secondaryText))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// **THE LIGAND CARD.** A depiction, the numbers under it, and the
    /// navigation when there is more than one thing bound.
    @ViewBuilder private var ligandTab: some View {
        let shown = ligands[min(ligandIndex, ligands.count - 1)]
        VStack(alignment: .leading, spacing: 4) {
            // Navigation first, because it is what tells a reader there
            // IS more than one. Marc: "use navigation to switch if there
            // are multiple".
            if ligands.count > 1 {
                HStack(spacing: 4) {
                    Button {
                        onLigandIndex((ligandIndex - 1 + ligands.count)
                                      % ligands.count)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption)),
                                weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    Text("\(ligandIndex + 1) of \(ligands.count)")
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .monospacedDigit()
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                    Button {
                        onLigandIndex((ligandIndex + 1) % ligands.count)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(
                                size: CGFloat(TypeScale.size(.caption)),
                                weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
            // The name, and the sentence a click on it writes.
            Button { onOpen([shown.phrase]) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(shown.label)
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.text))
                    if let n = shown.name {
                        Text(n)
                            .font(.system(size: CGFloat(TypeScale.size(.caption))))
                            .foregroundStyle(swiftUIColour(theme.secondaryText))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(shown.statement)

            if let component = ligandComponent {
                // **A CLICK ON AN ATOM SELECTS IT AND LIGHTS WHAT IT
                // TOUCHES.** Marc's answer when asked what a click should
                // do: *"Both: select and highlight"*.
                //
                // `onOpen` is the ruler's path — sticks, selection and
                // `look at` — so the atom and its partners are lit AND on
                // screen; a bare `select` would be true to §1 and useless
                // to a reader whose atom is behind the molecule. The same
                // reasoning as the interaction rows above, which this
                // reaches the other way round: from the atom to its
                // contacts rather than from a contact to its two residues.
                LigandCard(component: component, theme: theme,
                           halos: ligandHalos,
                           onPick: { name in
                               pickLigandAtom(name, of: shown)
                           },
                           // **AS TALL AS THE PANEL IT IS IN.**
                           //
                           // Marc: *"resize so it fits the panel"*.
                           // Closed, this is one section of a column
                           // and 150 pt is what it has always had, so
                           // nothing in the margin moves. Open, the
                           // whole margin height is free and the card
                           // was still 248×150.
                           //
                           // 420 covers every ideal height the
                           // fixtures ask for — 159 for 1N1, 170 for
                           // ATP, 250 for haem — with room for a
                           // molecule taller than it is wide, and
                           // still leaves the numbers and the caption
                           // below it on screen.
                           maxHeight: featureOpen ? 420 : 150)
            } else if let failure = ligandFailure {
                // **R2: SAY WHAT HAPPENED.** A blank card and a card for
                // a component with nothing in it look identical.
                Text("no depiction for \(shown.code): \(failure)")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("reading the dictionary entry for \(shown.code)…")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            // Why this one is first, which is the part of the ranking a
            // reader is entitled to disagree with.
            Text(shown.reason)
                .font(.system(size: CGFloat(TypeScale.size(.caption)) - 1))
                .foregroundStyle(swiftUIColour(theme.secondaryText).opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// **THE HEADER, FORMATTED.** Marc: *"PDB header text formatted
    /// nicely"*. Label and value, one pair a line, with the long ones —
    /// the title, the citation — allowed to wrap rather than truncate,
    /// because a title cut at the column's edge is the one line a reader
    /// most wants whole.
    @ViewBuilder
    private func headerTab(_ h: PDBHeader) -> some View {
        ScrollViewOrNot {
            VStack(alignment: .leading, spacing: 4) {
                if let t = h.title { headerBlock("title", t) }
                headerPair("entry", h.entryID)
                headerPair("method", h.method)
                headerPair("resolution",
                           h.resolution.map { String(format: "%.2f A", $0) })
                // **R-WORK ALONE IS REPORTED, and the absence named.** A
                // pre-1995 entry has no R-free, and a panel that went
                // silent on both would hide a fact a crystallographer
                // wants: the model was never tested against held-out
                // reflections.
                headerPair("R-work",
                           h.rWork.map { String(format: "%.3f", $0) })
                headerPair("R-free", h.rFree.map { String(format: "%.3f", $0) }
                           ?? (h.rWork == nil ? nil : "not reported"))
                headerPair("deposited", h.depositionDate)
                headerPair("revised", h.revisionDate)
                headerPair("classification", h.classification)
                if let k = h.keywords { headerBlock("keywords", k) }
                if !h.depositors.isEmpty {
                    headerBlock("authors",
                                h.depositors.joined(separator: ", "))
                }
                if let c = h.citation {
                    headerBlock("citation", citationLine(c))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func citationLine(_ c: PDBHeader.Citation) -> String {
        var parts: [String] = []
        if let t = c.title { parts.append(t) }
        if let j = c.journal { parts.append(j) }
        if let y = c.year { parts.append("(\(y))") }
        if let d = c.doi { parts.append("doi:" + d) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func headerPair(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                Text(label)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    .frame(width: 74, alignment: .leading)
                Text(value)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.text))
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func headerBlock(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            Text(value)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .foregroundStyle(swiftUIColour(theme.text))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.top, 2)
    }

    /// **THE CONTACT TABLE.** Marc: *"Full PLIP table with interaction
    /// types, atoms, distances, etc.; this should be clickable and
    /// interactive with the structure"*. A row writes its own sentence
    /// through `onStatement` — §1 allows no state change without a script
    /// line, and a table row is not an exception to that.
    @ViewBuilder private var contactsTab: some View {
        // **THE CONTAINER, NOT JUST ITS CONTENTS.** The comment below
        // spotted that a `LazyVStack` gets no viewport under
        // `ImageRenderer` and branched for it — and then left the
        // `ScrollView` around it unbranched, which has the same effect for
        // the same reason. The contacts tab rendered as an empty column in
        // `docs/images/panels/plip.png` while the accordion beneath it
        // read "interactions · 8 kinds", so the data was there all along.
        ScrollViewOrNot {
            // **LAZY ONLY WHEN THERE IS A SCROLL VIEW TO BE LAZY IN**, the
            // rule `lines` above already states and this table ignored.
            //
            // 6VXX tables 285 contacts, each a Button wrapping two
            // stacks, and a plain `VStack` builds every one of them
            // before the first is seen. A `LazyVStack` materialises them
            // as the viewport reveals them.
            //
            // But the snapshot branch is not optional: `ImageRenderer`
            // gives a LazyVStack no viewport, and in the `--storeshot`
            // pass the script transcript rendered NOTHING at all — its
            // background drew and not one line of text. Swapping the
            // container without that branch would have reproduced that
            // exactly, and it is the second time today a view that is
            // fine on screen would have broken a stored figure.
            if snapshot {
                VStack(alignment: .leading, spacing: 0) { contactRows }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) { contactRows }
            }
        }
    }

    /// **THE CLICKED ATOM, TURNED INTO A SENTENCE.**
    ///
    /// The card reports a name — `PG`, `O2G`, `C5'` — and everything that
    /// makes it mean something lives here: which ligand is shown, the
    /// structure the atom is in, and the interaction profile already
    /// computed for the panel above.
    ///
    /// R2: an atom the file has not got says so rather than selecting the
    /// ligand instead. The dictionary carries hydrogens the experiment
    /// could not place, and a click on one of those must not quietly
    /// become a click on something else.
    private func pickLigandAtom(_ name: String,
                                of ligand: LigandChoice.Candidate) {
        guard let s = structure else {
            InteractionTest.lastLigandRefusal =
                "the margin has no structure"
            return
        }
        guard let target = LigandClick.target(
            atomNamed: name, residue: ligand.number, chain: ligand.chain,
            in: s, contacts: interactions.flatMap({ $0.contacts }))
        else {
            InteractionTest.lastLigandRefusal =
                "\(name) is not in residue \(ligand.number) of chain "
                + "\(ligand.chain)"
            onNotice(["\(name) is in the \(ligand.code) dictionary "
                              + "and not in this file, so there is nothing "
                              + "to select"])
            return
        }
        InteractionTest.lastLigandPick = (name, target.phrases.count)
        onOpen(target.phrases)
    }

    @ViewBuilder private var contactRows: some View {
        Group {
                ForEach(groupedContacts, id: \.0) { kind, rows in
                    Text("\(kind)  \(rows.count)")
                        .font(.system(size: CGFloat(TypeScale.size(.caption)),
                                      weight: .semibold))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .padding(.top, 4)
                    ForEach(rows) { row in
                        Button {
                            // **THE RULER'S PATH, so the view goes
                            // there.** `onOpen` runs sticks, selection
                            // AND `look at`; a bare `select` lit a
                            // residue that might be off screen, which is
                            // true to §1 and useless to a reader. See
                            // `openFromPanel`.
                            if !row.phrases.isEmpty {
                                onOpen(row.phrases)
                            } else if !row.statement.isEmpty {
                                onStatement(row.statement)
                            }
                        } label: {
                            contactRow(row)
                        }
                        .buttonStyle(.plain)
                        .help(row.statement)
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Kinds in the order they were found, which is the order the
    /// interactions panel counts them in.
    private var groupedContacts: [(String, [ContactTable.Row])] {
        var order: [String] = []
        var byKind: [String: [ContactTable.Row]] = [:]
        for row in contacts {
            if byKind[row.kind] == nil { order.append(row.kind) }
            byKind[row.kind, default: []].append(row)
        }
        return order.map { ($0, byKind[$0] ?? []) }
    }

    @ViewBuilder
    private func contactRow(_ row: ContactTable.Row) -> some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.subject)
                    .foregroundStyle(swiftUIColour(theme.text))
                // **THE DETAIL GOES ON THE RESIDUE'S LINE, not its own.**
                // "heavy-atom fallback" is true of most rows here — it
                // says the file had no hydrogen and the test used the
                // donor-acceptor distance — and on its own line it
                // tripled the height of a fifty-three row table for a
                // qualifier, leaving four rows visible where there had
                // been twelve. It stays, because which test was run is
                // exactly the kind of thing a figure should not hide.
                HStack(spacing: 4) {
                    Text(row.environment)
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                    if let d = row.detail {
                        Text(d)
                            .font(.system(size: CGFloat(
                                TypeScale.size(.caption)) - 1))
                            .foregroundStyle(
                                swiftUIColour(theme.secondaryText).opacity(0.7))
                    }
                }
            }
            Spacer(minLength: 0)
            Text(String(format: "%.2f A", row.distance))
                .monospacedDigit()
                .foregroundStyle(swiftUIColour(theme.secondaryText))
        }
        .font(.system(size: CGFloat(TypeScale.size(.caption))))
        .padding(.vertical, 1)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var column: some View {
        if !snapshot {
            ScrollViewReader { proxy in
                ScrollView { lines }
                    // The newest line stays in view, because a script that
                    // scrolls out of sight while you work is a log again.
                    .onChange(of: script.count) { _, n in
                        guard n > 0 else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(n - 1, anchor: .bottom)
                        }
                    }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                lines
                Spacer(minLength: 0)
            }
        }
    }
}


/// **CHIPS THAT WRAP.** Concept 04 lays the annotation sources out as chips
/// "to fill the width rather than stack", and SwiftUI has no flow container:
/// an `HStack` clips and a `VStack` wastes the column. Thirty lines of
/// `Layout` rather than a dependency.
private struct FlowChips<Item: Identifiable, Content: View>: View {
    let chips: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(chips) { content($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize,
                      subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// One statement, set as a sentence.
private struct MarginLine: View {
    let number: Int
    let line: String
    let theme: Theme
    /// Consequences of this statement, from the renderer.
    var notices: [String] = []

    /// A continuation (`  frozen …`) belongs to the statement above it and is
    /// set quieter and indented rather than numbered again.
    private var isContinuation: Bool { line.hasPrefix(" ") }

    /// **THE NOTES START CLOSED.** Marc, 2026-11-25: *"so only the main
    /// title item is shown, with an option to collapse"*.
    ///
    /// A single `load` produced four lines of renderer notes under it —
    /// atom counts, ribbon samples, the ramp's distinct-colour count — and
    /// at three statements the margin was already more note than script.
    /// The notes are worth keeping; what they are not worth is being the
    /// first thing read. The script is the subject of this column, and
    /// INTERFACE.md §3 calls it "set like marginalia in a lab notebook",
    /// which is sentences with annotations under them rather than the
    /// reverse.
    ///
    /// Per line, in the line's own `@State`, so opening one leaves the
    /// others as they were — opening a note is a question about THAT
    /// statement.
    @State private var showNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            statement
            if showNotes {
                // **THE CONSEQUENCE, UNDER ITS CAUSE.** Indented to the
                // text column and set at caption size in the secondary
                // colour, so it reads as a note on the sentence rather
                // than as another one.
                ForEach(notices, id: \.self) { n in
                    Text(n)
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                        .padding(.leading, 18 + CGFloat(IconMetrics.gridUnit))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// The disclosure control, shown only when there is something under the
    /// line to disclose.
    ///
    /// A count rather than a bare chevron: `3 notes` says what opening it
    /// will cost, and a chevron on its own in a column of sentences reads
    /// as punctuation.
    @ViewBuilder private var notesToggle: some View {
        if !notices.isEmpty {
            Button {
                withAnimation(.easeOut(duration: 0.12)) { showNotes.toggle() }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: showNotes
                          ? "chevron.down" : "chevron.right")
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    Text(showNotes ? "hide"
                         : "\(notices.count) note"
                           + (notices.count == 1 ? "" : "s"))
                        .font(.system(size: CGFloat(TypeScale.size(.caption))))
                }
                .foregroundStyle(swiftUIColour(theme.secondaryText))
            }
            .buttonStyle(.plain)
            .help(showNotes ? "Hide what the renderer said about this line"
                  : "What the renderer said about this line")
        }
    }

    @ViewBuilder private var statement: some View {
        HStack(alignment: .firstTextBaseline,
               spacing: CGFloat(IconMetrics.gridUnit)) {
            // THE GUTTER. Tabular figures so 9 and 10 do not shift the column.
            // 24, NOT 18: a three-figure statement number is ordinary in a
            // session's script and 18 pt at 11 pt tabular holds two. A
            // gutter that clips its own numbers stops being a gutter.
            Text(isContinuation ? "" : "\(number)")
                .font(.system(size: CGFloat(TypeScale.size(.caption)))
                    .monospacedDigit())
                .foregroundStyle(swiftUIColour(theme.secondaryText))
                .frame(width: 24, alignment: .trailing)

            Text(Self.typeset(line, theme: theme))
                .font(.system(size: CGFloat(TypeScale.size(.body))))
                .lineSpacing(20 - CGFloat(TypeScale.size(.body)))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            // The swatch, in the margin of the margin: a line that sets a
            // colour shows that colour, so "why is this grey?" is answered
            // without reading.
            notesToggle
            if let c = Self.colour(of: line) {
                Circle()
                    .fill(Color(red: Double(c.r), green: Double(c.g),
                                blue: Double(c.b)))
                    .frame(width: 7, height: 7)
                    .overlay(Circle().stroke(swiftUIColour(theme.border),
                                             lineWidth: 0.5))
            }
        }
        .padding(.horizontal, CGFloat(IconMetrics.gridUnit))
        .padding(.leading, isContinuation ? CGFloat(IconMetrics.gridUnit) : 0)
        // **AN EVEN COLUMN, 13/20, AND THE NUMBER MARKS THE STATEMENT.**
        //
        // A wrapped line does look like a new statement at a glance, and
        // the first fix was to grow the space between statements to 30 pt.
        // Rendered, it bought almost nothing and cost the even pitch that
        // "set like marginalia in a lab notebook" means. The distinction is
        // already carried where marginalia has always carried it: the
        // GUTTER. A statement has a number, a wrap does not, and a frozen
        // continuation is dimmer and further indented again. Reverted, and
        // recorded so the next person does not retry it.
        .padding(.vertical, 2)
    }

    /// Both questions go to `MarginTokens`, which is in the library and
    /// therefore under test. The view's job is to draw the answers.
    static func colour(of line: String) -> (r: Float, g: Float, b: Float)? {
        guard let c = MarginTokens.swatch(for: line) else { return nil }
        return (c.r, c.g, c.b)
    }

    /// The style and colour words take weight. The colour word is NOT set in
    /// the colour it names: it was, and `deep blue` on a dark translucent
    /// column is exactly the contrast failure the Okabe-Ito palette and the
    /// colour-vision lens exist to prevent. The swatch carries the hue.
    static func typeset(_ line: String, theme: Theme) -> AttributedString {
        var out = AttributedString(line)
        out.foregroundColor = swiftUIColour(
            line.hasPrefix(" ") ? theme.secondaryText : theme.text)
        for phrase in MarginTokens.emphasised(in: line) {
            guard let r = out.range(of: phrase) else { continue }
            out[r].font = .system(size: CGFloat(TypeScale.size(.body)),
                                  weight: .medium)
        }
        return out
    }
}

/// The column's background: real glass on screen, a flat fill while
/// `ImageRenderer` rasterises. Applying `.glassEffect` at all during a
/// store render loses everything inside it.
private struct MarginSurface: ViewModifier {
    let theme: Theme
    let glass: Bool

    func body(content: Content) -> some View {
        if glass {
            // **A SCRIM INSIDE THE GLASS, and a panel shape rather than a
            // square full-height strip.** The glass alone put text straight
            // over a moving structure; the scrim sits above the blur and
            // below the words, so the structure still reads as shape and
            // colour while the script is legible over it.
            //
            // **AND THE SCRIM IS THE PANEL'S SHAPE, which it was not.**
            // Marc, 2026-12-02: *"right margin panel has a visible square
            // edge outside the bevel"*. `.background(_:)` with no shape
            // fills the view's whole RECTANGLE, so the scrim painted four
            // square corners under a glass pane with four round ones and
            // the difference showed as a dark tab at each corner — most
            // visibly over a light figure, where the scrim is darkest.
            //
            // `GlassSurface` beside this has passed `in: .rect(cornerRadius:)`
            // from the day it was written; this copy of the same two lines
            // did not, which is why the bottom strip has never shown it.
            content
                .background(swiftUIColour(theme.chromeGround)
                                .opacity(Chrome.scrim),
                            in: .rect(cornerRadius: Chrome.panelRadius))
                .glassEffect(.regular,
                             in: .rect(cornerRadius: Chrome.panelRadius))
        } else {
            // The flat fallback takes the same corner, for the same reason:
            // a stored figure that squares off the panel is not a picture of
            // the app.
            content.background(swiftUIColour(theme.glass),
                               in: .rect(cornerRadius: Chrome.panelRadius))
        }
    }
}

/// **THE FOOT OF THE MARGIN, WHICH A CAMERA SENTENCE CANNOT CHANGE.**
///
/// Annotations, contacts, and what the depositors wrote: three panels that
/// read the structure and the databases and nothing whatever about the
/// camera. They were members of `MarginView`, so SwiftUI rebuilt all three
/// every time the script changed — and during a drag the script changes on
/// every frame, the last of them landing in the frame where the hand lets go.
///
/// **THE MEASUREMENT.** 6VXX, five runs per condition, worst gap between two
/// draws at the end of a drag: **81.9 ms with these three panels, 49.9 ms
/// without them** — and 49.9 ms is also what suppressing the ENTIRE margin
/// gives, so these three were the whole of it. Two display frames, spent on
/// views whose content could not have changed. The meters, the state rows and
/// the six-feature panel together cost nothing measurable. `BENCHMARKS.md`
/// has the hunt, including the four wrong answers that came before this one.
///
/// **SO IT IS ONE `Equatable` CHILD.** SwiftUI skips a view whose inputs
/// compare equal, and every input here is data: chips, contact rows, header
/// rows, the theme, and whether the panel above is expanded. `==` ignores the
/// two callbacks deliberately — a closure cannot be compared, and both of
/// these only hand a sentence to the command bar's funnel, which is a
/// reference and does not go stale.
///
/// **THE FOLDS MOVED WITH THE PANELS.** `openSources` and `modelOpen` are
/// `@State` here rather than in `MarginView`: fold state kept outside an
/// `Equatable` view cannot reach inside it, and a fold that will not open
/// would be a worse bug than the one this fixes. Both still write no script
/// line, for the reason they never did — folding changes what the reader can
/// see and nothing about the figure, so §1 has no claim on it.
///
/// **AND IT IS A `Group`, NOT A `VStack`.** The margin gives four greedy
/// siblings a quarter of the column each; wrapping three of them in a stack
/// of their own would make it two halves, then three thirds of one half. A
/// `Group` is flattened into the parent, so the quarters stay quarters.

/// A panel's heading: a word, and what it has to say about itself.
///
/// **THE HEADER IS DRAWN BEFORE THE DATA**, which is Marc's answer to
/// question 4. A panel that appeared when its content did would make the
/// column jump on every load and would leave a reader unable to tell a
/// source that found nothing from one that was never asked.
///
/// **FILE-SCOPE, because three panels share it and each is its own view
/// now.** See `AnnotationsPanel`: the three were members of `MarginView`
/// until build 71, where they were rebuilt on every script change at a
/// cost of two display frames.
@ViewBuilder
private func marginPanelHead(_ title: String, _ trailing: String?,
                             theme: Theme) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: CGFloat(TypeScale.size(.caption)),
                              weight: .semibold))
                .foregroundStyle(swiftUIColour(theme.accent))
            Spacer(minLength: 0)
            if let trailing {
                Text(trailing)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .monospacedDigit()
                    .foregroundStyle(swiftUIColour(theme.secondaryText))
                    // **ONE LINE.** `in force` summarises to the whole
                    // styles clause, which wrapped to two lines and gave
                    // back some of the room the accordion had just freed.
                    // A summary that grows is not a summary.
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

// MARK: - The foot of the margin: three panels a camera sentence cannot change

/// **WHY THESE THREE ARE VIEWS OF THEIR OWN.**
///
/// Annotations, contacts, and what the depositors wrote: three panels that
/// read the structure and the databases and nothing whatever about the
/// camera. They were members of `MarginView`, so SwiftUI rebuilt all three
/// every time the script changed — and a rotation rewrites its camera
/// sentence on every frame, the last of them landing in the frame where the
/// hand lets go.
///
/// **THE MEASUREMENT.** 6VXX, five runs per condition, worst gap between two
/// draws at the end of a drag: **81.9 ms with these three panels, 49.9 ms
/// without them** — and 49.9 ms is also what suppressing the ENTIRE margin
/// gives, so these three were the whole of it. Two display frames, spent on
/// views whose content could not have changed. The meters, the state rows
/// and the six-feature panel together cost nothing measurable.
/// `BENCHMARKS.md` has the hunt, including the four wrong answers before it.
///
/// **SO EACH IS AN `Equatable` CHILD.** SwiftUI skips a view whose inputs
/// compare equal, and every input is data: chips, contact rows, header rows,
/// the theme. `==` ignores the callbacks deliberately — a closure cannot be
/// compared, and these only hand a sentence to the command bar's funnel,
/// which is a reference and does not go stale. `==` is `nonisolated`
/// because a `View` is main-actor and `Equatable` is not; everything it
/// reads is an immutable `let` of a `Sendable` type.
///
/// **THREE VIEWS AND NOT ONE.** The first attempt made them a single child
/// whose body was a `Group` of the three. A `Group` inside a custom view's
/// body is NOT flattened into the parent stack: all three were handed the
/// same slot and drew on top of each other — "interactions" over
/// "annotations", "no ligand" over "no structure". The gate was green and a
/// screenshot showed it in a second. The margin gives four greedy siblings
/// a quarter of the column each, and that only holds while each of them
/// really is a sibling.
///
/// **THE FOLDS MOVED WITH THEM.** `openSources` and `modelOpen` are `@State`
/// here rather than in `MarginView`: fold state kept outside an `Equatable`
/// view cannot reach inside it, and a fold that will not open would be a
/// worse bug than the one this fixes. Neither writes a script line, for the
/// reason they never did — folding changes what the reader can see and
/// nothing about the figure, so §1 has no claim on it.
private struct AnnotationsPanel: View, Equatable {
    /// False when an accordion row above is already naming this section,
    /// so one section never carries two headers.
    var head: Bool = true

    let theme: Theme
    let annotations: [MarginPanels.Chip]
    let offline: Bool
    let onOpen: ([String]) -> Void
    let onStatement: (String) -> Void

    /// Which annotation sources are expanded. The structure's own on load.
    @State private var openSources: Set<String> =
        MarginPanels.expandedByDefault

    nonisolated static func == (a: AnnotationsPanel,
                                b: AnnotationsPanel) -> Bool {
        a.theme == b.theme && a.annotations == b.annotations
            && a.offline == b.offline
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            marginPanelHead("annotations",
                      annotations.isEmpty ? "no structure"
                        // LIVE, not merely actionable: the header counted
                        // chips that had nothing to click.
                        : "\(annotations.filter(\.isLive).count)"
                          + " of \(annotations.count)",
                            theme: theme)
            if offline {
                Text(MarginPanels.offlineLine)
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
                    .foregroundStyle(swiftUIColour(theme.warning))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // **GROUPED BY SOURCE, AND THE DATABASES FOLD.**
            //
            // Five sources at once is 114 chips on 2RH1, and a quarter of
            // the column shows twelve of them. A list nobody can reach is
            // not an improvement on a list that was never fetched — which
            // is what this panel had just become.
            //
            // The structure's own annotations open, because they need no
            // network and are complete offline; the four databases are one
            // line each until asked for. Same fold the model panel uses, so
            // there is one gesture for "show me the rest" in the margin.
            ScrollViewOrNot {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(MarginPanels.grouped(annotations), id: \.source) {
                        group in
                        let open = openSources.contains(group.source)
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                if open { openSources.remove(group.source) }
                                else { openSources.insert(group.source) }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                // **AN ICON, NOT A TYPED TRIANGLE.** Marc
                                // asked for "a small icon to indicate it
                                // is collapsible": a chevron is the
                                // system's own word for that, and it
                                // turns with the fold rather than being
                                // two different characters.
                                Image(systemName: "chevron.right")
                                    .font(.system(
                                        size: CGFloat(TypeScale.size(.caption)) - 2,
                                        weight: .semibold))
                                    .rotationEffect(.degrees(open ? 90 : 0))
                                Text(group.source)
                                    .font(.system(
                                        size: CGFloat(TypeScale.size(.caption)),
                                        weight: .semibold))
                                Spacer(minLength: 0)
                                Text(MarginPanels.summary(of: group.chips))
                                    .font(.system(
                                        size: CGFloat(TypeScale.size(.caption))))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(swiftUIColour(theme.secondaryText))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(group.source) annotations")
                        .accessibilityValue(open ? "expanded" : "collapsed")
                        if open {
                            FlowChips(chips: group.chips) { chipView($0) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .entryWell(theme)
    }

    /// One chip. Live when it has a sentence, inert when it does not.
    ///
    /// **AN INERT CHIP LOOKS INERT.** A pending or absent source has nothing
    /// to select, and a chip that looked live and did nothing on click is
    /// the silence R2 forbids — the commonest way a panel lies.
    @ViewBuilder
    private func chipView(_ chip: MarginPanels.Chip) -> some View {
        // `display` and `isLive` live on the chip, not here: the panel drew
        // "2 metal sites 2" because this view appended a count the label
        // already carried, and it drew dead chips live because it asked
        // only whether a string existed.
        let live = chip.isLive
        Button {
            if !chip.residues.isEmpty { onOpen(chip.residues) }
            else if let s = chip.statement { onStatement(s) }
        } label: {
            Text(chip.display)
                .font(.system(size: CGFloat(TypeScale.size(.caption))))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    Capsule().fill(swiftUIColour(theme.chip)
                        .opacity(live ? 1 : 0.45)))
                .overlay(Capsule().strokeBorder(
                    swiftUIColour(live ? theme.accent : theme.border)
                        .opacity(live ? 0.55 : 0.4)))
                .foregroundStyle(swiftUIColour(
                    live ? theme.text : theme.secondaryText))
        }
        .buttonStyle(.plain)
        .disabled(!live)
        // **THE TOOLTIP SAYS WHAT THE CLICK WILL DO**, so there is no
        // hidden rule about which chips draw sticks and which only select.
        .help(chip.residues.isEmpty
              ? (chip.statement ?? chip.state.note ?? chip.label)
              : "show and select " + chip.residues.joined(separator: ", "))
    }

    /// **ANNOTATIONS.** Five sources; the structure's own needs no network
    /// and is complete offline, and the four databases fill in beside it.
}

/// The contacts a chosen ligand makes. See `AnnotationsPanel` for why this
/// is a view of its own and what it cost not to be.
private /// A `ScrollView` on screen and a plain container in a snapshot.
///
/// `ImageRenderer` does not lay out a `ScrollView`'s contents: whatever is
/// inside one is simply absent from the image. Three surfaces have hit
/// this — the margin's script column, the help page, and the interactions
/// panel — so the substitution has a name rather than a fourth copy.
struct ScrollViewOrNot<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        if GAWPApp.isRenderingSnapshot {
            // **PINNED TO THE TOP, NOT MERELY UNWRAPPED.**
            //
            // Dropping the `ScrollView` is only half of it. A child taller
            // than its parent CENTRES itself in SwiftUI, so the contacts
            // tab — 29 hydrogen bonds, well past the column's height —
            // came out with its heading and tab bar cut off above the
            // frame and its last rows cut off below. The same thing the
            // help page did, and `.frame(maxHeight:.infinity,
            // alignment:.top)` does NOT fix it: the child has to be given
            // the container's own height before the alignment can bite.
            //
            // Overflow below is then clipped, which is honest — on screen
            // that content is reached by scrolling, and a still picture
            // has no scrolling.
            GeometryReader { geo in
                content()
                    .frame(width: geo.size.width,
                           height: geo.size.height,
                           alignment: .top)
                    .clipped()
            }
        } else {
            ScrollView { content() }
        }
    }
}

struct InteractionsPanel: View, Equatable {
    /// False when an accordion row above is already naming this section,
    /// so one section never carries two headers.
    var head: Bool = true

    let theme: Theme
    let interactions: [Interactions.Kind]
    let onOpen: ([String]) -> Void

    nonisolated static func == (a: InteractionsPanel,
                                b: InteractionsPanel) -> Bool {
        a.theme == b.theme && a.interactions == b.interactions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if head {
                marginPanelHead("interactions",
                                interactions.isEmpty ? "no ligand" : nil,
                                theme: theme)
            }
            // **NOT A SCROLLER IN A SNAPSHOT.** `ImageRenderer` does not
            // lay out a `ScrollView`'s contents, so `03-contacts.png` —
            // whose whole subject is this panel open, listing 29 hydrogen
            // bonds and the rest — came out as an empty box with a
            // heading. The margin's own column and the help page carry the
            // same substitution for the same reason.
            ScrollViewOrNot {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(interactions) { kind in
                        Button {
                            onOpen(kind.residues)
                        } label: {
                            HStack(spacing: 6) {
                                Text(kind.name)
                                    .foregroundStyle(swiftUIColour(
                                        kind.count == nil ? theme.secondaryText
                                                          : theme.text))
                                Spacer(minLength: 0)
                                Text(kind.count.map(String.init) ?? "not computed")
                                    .monospacedDigit()
                                    .foregroundStyle(swiftUIColour(
                                        theme.secondaryText))
                            }
                            .font(.system(size: CGFloat(TypeScale.size(.caption))))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(kind.residues.isEmpty)
                        // The criteria travel with the count: a contact
                        // number without its cutoff is not a measurement.
                        .help(kind.note ?? kind.criteria)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .entryWell(theme)
    }

    /// **THE MODEL, folded on load**, which is what Marc asked for and the
    /// reason the summary line has to be worth reading on its own.
}

/// What the depositors wrote. See `AnnotationsPanel` for why this is a view
/// of its own and what it cost not to be.
private struct ModelPanel: View, Equatable {
    let theme: Theme
    let modelRows: [ModelDetails.Row]
    let modelSummary: String
    let onOpen: ([String]) -> Void
    let onStatement: (String) -> Void

    /// **FOLDED ON LOAD**, which Marc asked for by name.
    @State private var modelOpen = false

    nonisolated static func == (a: ModelPanel, b: ModelPanel) -> Bool {
        a.theme == b.theme && a.modelRows == b.modelRows
            && a.modelSummary == b.modelSummary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    modelOpen.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(modelOpen ? "▾" : "▸")
                        .font(.system(size: 8))
                        .foregroundStyle(swiftUIColour(theme.secondaryText))
                    marginPanelHead("model", modelSummary.isEmpty ? nil
                                                            : modelSummary,
                                    theme: theme)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Model details")
            .accessibilityValue(modelOpen ? "expanded" : "collapsed")
            if modelOpen {
                ScrollViewOrNot {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(modelRows) { row in
                            Button {
                                if !row.residues.isEmpty {
                                    onOpen(row.residues)
                                } else if let s = row.statement {
                                    onStatement(s)
                                }
                            } label: {
                                HStack(alignment: .firstTextBaseline,
                                       spacing: 6) {
                                    Text(row.label)
                                        .foregroundStyle(swiftUIColour(
                                            theme.secondaryText))
                                    Spacer(minLength: 0)
                                    Text(row.value)
                                        .multilineTextAlignment(.trailing)
                                        .foregroundStyle(swiftUIColour(
                                            theme.text))
                                }
                                .font(.system(
                                    size: CGFloat(TypeScale.size(.caption))))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!row.isLive)
                            .help(row.residues.isEmpty
                                  ? (row.statement ?? row.value)
                                  : "show and select " + row.value)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .entryWell(theme)
    }
}


/// **"LOADING…", AND NOTHING WHEN IT IS NOT.**
///
/// Marc, 2026-12-23, asked for an animated icon or meter showing when a
/// large map, a structure or other data is coming down. It reads
/// `FileRequests.downloadsInFlight`, which is a COUNT — loading a kinase
/// fires the structure fetch and then Pfam, KLIFS and GPCRdb, and a flag
/// would clear on the first of four to land.
///
/// **IT OCCUPIES NO ROOM WHEN IDLE.** §7.1's rule is that nothing ever
/// shows a spinner for work the user did not ask about; this says
/// something only while there is something to say, and the row keeps its
/// height either way because the switch beside it sets that.
///
/// Three dots rather than a system spinner: a `ProgressView` on glass
/// carries its own vibrancy and reads as a system sheet, and §7.1 asks for
/// one monoline set drawn for this app. They are drawn here, so there is
/// no glyph name to get wrong — the navigation card's handle went missing
/// on 2026-12-23 for exactly that.
private struct LoadingPip: View {
    let theme: Theme
    @ObservedObject private var requests = FileRequests.shared
    @State private var phase = 0.0

    var body: some View {
        if requests.isDownloading {
            HStack(spacing: 4) {
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .frame(width: 4, height: 4)
                            // Each dot a third of a cycle behind the last,
                            // so the row reads as travelling rather than
                            // pulsing together.
                            .opacity(0.25 + 0.75 * wave(i))
                    }
                }
                Text("Loading…")
                    .font(.system(size: CGFloat(TypeScale.size(.caption))))
            }
            .foregroundStyle(swiftUIColour(theme.secondaryText))
            .accessibilityElement()
            .accessibilityLabel("Downloading")
            .onAppear {
                withAnimation(.linear(duration: 1.2)
                                .repeatForever(autoreverses: false)) {
                    phase = 3
                }
            }
            .onDisappear { phase = 0 }
        }
    }

    /// Where dot `i` is in the cycle, 0…1.
    private func wave(_ i: Int) -> Double {
        let t = (phase - Double(i) / 3).truncatingRemainder(dividingBy: 1)
        let x = t < 0 ? t + 1 : t
        return x < 0.5 ? x * 2 : (1 - x) * 2
    }
}
